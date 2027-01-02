import 'dart:math' as math;

import 'meal_planner.dart';
import 'staple_recipes.dart';
import 'recipe_guides.dart';
import 'recipe_portions.dart' show scaleRecipeInstruction;
import 'serving_plan.dart';

typedef CookingInstruction = ({String title, String detail});
typedef PrepPortion = ({
  String dishId,
  String ingredient,
  double amount,
  String unit,
});

const tableGraphVersion = 3;

class TableCooking {
  final tasks = <DishTask>[];
  final attendance = <String, Attendance>{};
  final timerAfter = <String, String>{};

  Attendance mode(DishTask task) =>
      attendance[task.id] ?? defaultAttendance(task.recipe);

  final instructions = <String, List<CookingInstruction>>{};
  final dishes = <String, List<String>>{};
  final dependencies = <String, Set<String>>{};
  final batches = <String, List<PrepPortion>>{};

  /// Called immediately before confirming the startup. No mutation here:
  /// Android and the web bridge commit both facts in a single user action.
  ({DishTask task, List<String> lanes})? handoff(
    DishTask startup,
    Map facts,
    Map<String, List<String>> resources,
  ) {
    final id = timerAfter[startup.id];
    final fact = facts[startup.id] as Map?;
    if (id == null ||
        facts.containsKey(id) ||
        !needsCook(startup.recipe) ||
        fact == null ||
        !const {'running', 'paused'}.contains(fact['status'])) {
      return null;
    }
    final next = tasks.where((t) => t.id == id).firstOrNull;
    if (next == null ||
        needsCook(next.recipe) ||
        taskDishId(id) != taskDishId(startup.id) ||
        next.previous != startup.id ||
        taskParents(next, dependencies).length != 1) {
      return null;
    }
    final current = (fact['lanes'] as List).cast<String>();
    final used = <String>{
      for (final entry in facts.entries)
        if (entry.key != startup.id &&
            const {'running', 'paused'}.contains(entry.value['status']))
          ...(entry.value['lanes'] as List).cast<String>(),
    };
    final lanes = <String>[];
    for (final kind in next.recipe.needs) {
      if (!startup.recipe.needs.contains(kind)) return null;
      final retained = resources[kind]?.where(current.contains).firstOrNull;
      if (retained == null || used.contains(retained)) return null;
      lanes.add(retained);
    }
    return (task: next, lanes: lanes);
  }

  Iterable<String> dishIds(DishTask task) =>
      dishes[task.id] ?? [taskDishId(task.id)];

  Map<String, Object> toJson() => {
    'version': tableGraphVersion,
    'tasks': [
      for (final task in tasks)
        {
          'id': task.id,
          'dish': task.dish,
          'title': task.recipe.title,
          'minutes': task.recipe.minutes,
          'needs': task.recipe.needs,
          'previous': task.previous,
          'serving': task.servingWindow,
          'advance': task.advancePrep,
          ...explain(task),
        },
    ],
  };

  static TableCooking restore(Map snapshot) {
    if (snapshot['version'] != tableGraphVersion && snapshot['version'] != 2) {
      throw const MealProblem('此做饭计划的工序版本无法读取。');
    }
    final result = TableCooking();
    for (final row in (snapshot['tasks'] as List).cast<Map>()) {
      final id = row['id'] as String;
      final previous = row['previous'] as String?;
      result.tasks.add((
        id: id,
        dish: row['dish'] as String,
        previous: previous == '' ? null : previous,
        recipe: (
          title: row['title'] as String,
          minutes: row['minutes'] as int,
          needs: (row['needs'] as List).cast<String>(),
        ),
        servingWindow: row['serving'] as int?,
        advancePrep: row['advance'] == true,
      ));
      if (row['attendance'] == 'light' &&
          !needsCook(result.tasks.last.recipe)) {
        result.attendance[id] = Attendance.light;
      }
      if (snapshot['version'] == tableGraphVersion &&
          row['timerAfter'] is String) {
        result.timerAfter[id] = row['timerAfter'] as String;
      }
      result.dishes[id] = (row['dishIds'] as List).cast<String>();
      result.dependencies[id] = (row['dependencies'] as List)
          .cast<String>()
          .toSet();
      result.instructions[id] = [
        for (final step in (row['instructions'] as List).cast<Map>())
          (title: step['title'] as String, detail: step['detail'] as String),
      ];
      if (row['batchPortions'] case final List portions) {
        result.batches[id] = [
          for (final part in portions.cast<Map>())
            (
              dishId: part['dishId'] as String,
              ingredient: part['ingredient'] as String,
              amount: (part['amount'] as num).toDouble(),
              unit: part['unit'] as String,
            ),
        ];
      }
    }
    return result;
  }

  Map<String, Object> explain(DishTask task) => {
    'dishIds': dishIds(task).toList(),
    'instructions': [
      for (final step in instructions[task.id] ?? const [])
        {'title': step.title, 'detail': step.detail},
    ],
    'previous': task.previous ?? '',
    'dependencies': taskParents(task, dependencies).toList(),
    if (batches[task.id] case final portions?)
      'batchPortions': [
        for (final part in portions)
          {
            'dishId': part.dishId,
            'ingredient': part.ingredient,
            'amount': part.amount,
            'unit': part.unit,
          },
      ],
    'handsFree': !needsCook(task.recipe),
    'attendance': mode(task).name,
    'timerAfter': ?timerAfter[task.id],
  };
}

Map<String, List<String>> tableResources(MealBrief brief) =>
    brief.dishOwners.isEmpty
    ? brief.resources
    : {
        ...brief.resources,
        for (var i = 1; i <= brief.cooks; i++) 'owner_$i': ['备餐人 $i'],
      };

ServingPlan planTableForServing(
  MealBrief brief,
  List<Dish> menu, {
  required DateTime availableFrom,
  Set<String> prepared = const {},
  Map<String, int> portionBases = const {},
  Map<String, double>? portionFactors,
  bool thorough = true,
  CookSkills? cookSkills,
}) {
  final graph = buildTableCooking(
    brief,
    menu,
    prepared,
    portionBases: portionBases,
    portionFactors: portionFactors,
  );
  return planForServing(
    brief,
    menu,
    availableFrom: availableFrom,
    prepared: prepared,
    thorough: thorough,
    taskGraph: graph.tasks,
    kitchenResources: tableResources(brief),
    dependencies: graph.dependencies,
    taskDishes: graph.dishes,
    cookSkills: cookSkills ?? brief.cookSkills,
  );
}

/// 「现在开始」模式专用排程：
/// 按与 `planForServing` 一致的分钟向上取整粒度，从当前时刻立即可开工排起；
/// 保留所有依赖、人员/厨具互斥、连续交接与出菜保鲜窗口，同时避免反向右移导致
/// 首项可开工步骤被向后推迟（例如 17:40 点现在开始却把首步排到 17:48）。
ServingPlan planTableStartingNow(
  MealBrief brief,
  List<Dish> menu, {
  required DateTime availableFrom,
  Set<String> prepared = const {},
  Map<String, int> portionBases = const {},
  Map<String, double>? portionFactors,
  bool thorough = true,
  CookSkills? cookSkills,
}) {
  final nowMs =
      ((availableFrom.millisecondsSinceEpoch + minuteMs - 1) ~/ minuteMs) *
      minuteMs;
  final now = DateTime.fromMillisecondsSinceEpoch(nowMs);
  final probe = planTableForServing(
    brief.copyWith(serveAt: now.add(const Duration(minutes: 1))),
    menu,
    availableFrom: availableFrom,
    prepared: prepared,
    portionBases: portionBases,
    portionFactors: portionFactors,
    thorough: thorough,
    cookSkills: cookSkills,
  );
  if (probe.steps.isEmpty) {
    return ServingPlan(
      steps: const [],
      begin: now,
      readyAt: now,
      target: now,
      freshness: const [],
      status: ServingStatus.feasible,
      bottleneck: '',
      freshnessPenalty: 0,
      dishes: probe.dishes,
    );
  }

  final alignedTarget = probe.readyAt.isAfter(now)
      ? probe.readyAt
      : now.add(const Duration(minutes: 1));
  final aligned = planTableForServing(
    brief.copyWith(serveAt: alignedTarget),
    menu,
    availableFrom: availableFrom,
    prepared: prepared,
    portionBases: portionBases,
    portionFactors: portionFactors,
    thorough: thorough,
    cookSkills: cookSkills,
  );

  // 优先选择保鲜惩罚更低、同等保鲜下整桌跨度更短的可行排程。
  final chosen =
      aligned.freshnessPenalty < probe.freshnessPenalty ||
          (aligned.freshnessPenalty == probe.freshnessPenalty &&
              aligned.minutes <= probe.minutes)
      ? aligned
      : probe;

  // 所有依赖、资源互斥与相对出菜保鲜窗口均为平移不变约束；
  // 若反向对齐把整块排程整体右移到 `now` 之后，则整体左移回 `now`，
  // 保证首项满足依赖且人手/厨具可用的步骤在 `now` 即刻可开工。
  final shift = chosen.begin.isAfter(now)
      ? chosen.begin.difference(now)
      : Duration.zero;
  final begin = shift == Duration.zero ? chosen.begin : now;
  final readyAt = shift == Duration.zero
      ? chosen.readyAt
      : chosen.readyAt.subtract(shift);

  final rawSteps = chosen.steps;
  final graph = buildTableCooking(
    brief.copyWith(serveAt: readyAt),
    menu,
    prepared,
    portionBases: portionBases,
    portionFactors: portionFactors,
  );
  final tasksById = {for (final t in graph.tasks) t.id: t};
  final timerLinked = <String>{
    ...graph.timerAfter.keys,
    ...graph.timerAfter.values,
  };
  const purePrepNeeds = {'cook', 'board', 'sink', 'prep_bowl'};
  bool isPurePrep(String id) {
    final task = tasksById[id];
    if (task == null || task.servingWindow != null) return false;
    if (timerLinked.contains(id)) return false;
    return task.recipe.needs.every(
      (n) => purePrepNeeds.contains(n) || n.startsWith('owner_'),
    );
  }

  // 在「现在开始」模式下，把无热灶占用的纯备菜步骤尽量左靠到当前可开工空档，
  // 让所有具备前置条件且有空闲厨具/人手的备餐人立刻开工，同时保持全部热灶/出菜步骤
  // 的保鲜窗口与整桌完工时刻完全不变。
  final starts = {for (final s in rawSteps) s.id: s.start};
  final ends = {for (final s in rawSteps) s.id: s.end};
  final byStart = [...rawSteps]..sort((a, b) => a.start.compareTo(b.start));
  for (final step in byStart) {
    if (!isPurePrep(step.id) || step.start == 0) continue;
    var earliest = 0;
    for (final parent in taskParents(tasksById[step.id]!, graph.dependencies)) {
      final parentEnd = ends[parent];
      if (parentEnd != null && parentEnd > earliest) earliest = parentEnd;
    }
    if (earliest >= step.start) continue;
    // 在 [earliest, step.start) 中找所有资源通道均空闲的最早连续区间 [t, t + minutes)
    var candidate = earliest;
    while (candidate < step.start) {
      var conflictEnd = -1;
      for (final other in rawSteps) {
        if (other.id == step.id) continue;
        final sharesLane = step.resources.any(other.resources.contains);
        if (!sharesLane) continue;
        final oStart = starts[other.id]!;
        final oEnd = ends[other.id]!;
        if (candidate < oEnd && candidate + step.minutes > oStart) {
          if (oEnd > conflictEnd) conflictEnd = oEnd;
        }
      }
      if (conflictEnd < 0) break;
      candidate = conflictEnd;
    }
    if (candidate < step.start) {
      starts[step.id] = candidate;
      ends[step.id] = candidate + step.minutes;
    }
  }

  final compacted =
      [
        for (final step in rawSteps)
          ScheduledStep(
            id: step.id,
            dish: step.dish,
            title: step.title,
            start: starts[step.id]!,
            minutes: step.minutes,
            resources: step.resources,
            dependencies: step.dependencies,
          ),
      ]..sort((a, b) {
        final cmp = a.start.compareTo(b.start);
        return cmp != 0 ? cmp : a.id.compareTo(b.id);
      });

  // 按最终重排顺序重建资源先后依赖集合，确保 forecastSteps / 延误模拟严格一致
  final lastOnLane = <String, String>{};
  final finalSteps = <ScheduledStep>[];
  for (final step in compacted) {
    final task = tasksById[step.id];
    final deps = <String>{
      if (task != null)
        for (final p in taskParents(task, graph.dependencies))
          if (starts.containsKey(p)) p,
      for (final lane in step.resources)
        if (lastOnLane[lane] != null) lastOnLane[lane]!,
    };
    finalSteps.add(
      ScheduledStep(
        id: step.id,
        dish: step.dish,
        title: step.title,
        start: step.start,
        minutes: step.minutes,
        resources: step.resources,
        dependencies: deps,
      ),
    );
    for (final lane in step.resources) {
      lastOnLane[lane] = step.id;
    }
  }

  final beginMs = begin.millisecondsSinceEpoch;
  final readyAtMs = readyAt.millisecondsSinceEpoch;
  final stepById = {for (final step in finalSteps) step.id: step};
  // 在所有工序位置最终确定后，基于同一份 finalSteps 统一生成逐菜开工与出菜摘要；
  // 共享备菜（graph.dishes[task.id]）按实际关联菜品归属，已完成备菜不计入待做开工时间。
  final finalDishes = <DishServing>[
    for (final dish in menu)
      () {
        final dishTasks = graph.tasks.where(
          (task) => (graph.dishes[task.id] ?? [taskDishId(task.id)]).contains(
            dish.id,
          ),
        );
        final plated = dishTasks.singleWhere(
          (task) => task.servingWindow != null,
        );
        final platedStep = stepById[plated.id];
        final servedMs = platedStep != null
            ? beginMs + platedStep.end * minuteMs
            : readyAtMs;
        var firstStartMs = platedStep != null
            ? beginMs + platedStep.start * minuteMs
            : beginMs;
        var foundPending = false;
        for (final task in dishTasks) {
          final step = stepById[task.id];
          if (step == null) continue;
          final sMs = beginMs + step.start * minuteMs;
          if (!foundPending || sMs < firstStartMs) {
            firstStartMs = sMs;
            foundPending = true;
          }
        }
        return (
          dish: dish.name,
          start: DateTime.fromMillisecondsSinceEpoch(firstStartMs),
          served: DateTime.fromMillisecondsSinceEpoch(servedMs),
          windowStart: DateTime.fromMillisecondsSinceEpoch(
            readyAtMs - plated.servingWindow! * minuteMs,
          ),
          windowEnd: DateTime.fromMillisecondsSinceEpoch(readyAtMs),
        );
      }(),
  ];

  return ServingPlan(
    steps: finalSteps,
    begin: begin,
    readyAt: readyAt,
    target: readyAt,
    freshness: chosen.freshness,
    status: chosen.freshness.isEmpty ? ServingStatus.feasible : chosen.status,
    bottleneck: chosen.bottleneck,
    freshnessPenalty: chosen.freshnessPenalty,
    dishes: finalDishes,
  );
}

bool isToolCleanup(DishTask task) => task.recipe.title == '清洗炒锅';

TableCooking buildTableCooking(
  MealBrief brief,
  List<Dish> menu,
  Set<String> prepared, {
  bool legacy = false,
  Map<String, int> portionBases = const {},
  Map<String, double>? portionFactors,
}) {
  final result = TableCooking();
  final usesSink = (brief.toolQuantities['sink'] ?? 0) > 0;
  final usesBowls = (brief.toolQuantities['prep_bowl'] ?? 0) > 0;
  final factors =
      portionFactors ??
      mealPortionFactors(menu, brief.people, portionBases: portionBases);
  final baseTasks = mealTasks(menu);
  final byDish = <String, List<DishTask>>{};
  final byId = {for (final dish in menu) dish.id: dish};
  for (final task in baseTasks) {
    (byDish[taskDishId(task.id)] ??= []).add(task);
  }

  final byInstructions = {
    for (final dish in menu)
      dish.id: _stepsForDish(
        dish,
        byDish[dish.id]!,
        brief.people * (factors[dish.id] ?? 1),
        portionBases,
      ),
  };
  final greens = (legacy ? menu : const <Dish>[])
      .where((dish) {
        final tasks = byDish[dish.id]!;
        final steps = byInstructions[dish.id]!.first;
        return dish.kind == '蔬菜' &&
            tasks.length > 1 &&
            !prepared.contains(tasks.first.id) &&
            tasks.first.recipe.needs.length == 1 &&
            tasks.first.recipe.needs.contains('cook') &&
            steps.isNotEmpty &&
            steps.every((step) {
              final text = '${step.title} ${step.detail}';
              return RegExp('洗|切|掰|择|摘').hasMatch(text) &&
                  !RegExp('开火|下锅|焯|煮|蒸|炒|腌|鸡蛋|鱼肉|牛肉|鸡肉|猪肉|虾|花生').hasMatch(text);
            });
      })
      .map((dish) => dish.id)
      .take(2)
      .toList();

  final batchForDish = <String, String>{};
  // Keep distinct portions and methods when combining work at the board.
  for (final (id, members, title) in [
    if (legacy) ('batch-tomato', ['egg', 'soup'], '一起备番茄和鸡蛋'),
    if (legacy && greens.length == 2) ('batch-greens', greens, '一起洗切两道青菜'),
  ]) {
    if (!members.every(
      (dishId) => byDish.containsKey(dishId) && !prepared.contains('$dishId-0'),
    )) {
      continue;
    }
    final dishes = members.map((dishId) => byId[dishId]!).toList();
    final steps = members.map((dishId) => byDish[dishId]!.first).toList();
    final minutes = steps.fold(0, (total, step) => total + step.recipe.minutes);
    result.tasks.add((
      id: id,
      dish: '共同备菜',
      previous: null,
      recipe: (
        title: title,
        minutes: minutes - 1,
        needs: [
          'cook',
          'board',
          if (usesSink) 'sink',
          if (usesBowls) 'prep_bowl',
        ],
      ),
      servingWindow: null,
      advancePrep: false,
    ));
    result.dishes[id] = members;
    result.instructions[id] = [
      if (id == 'batch-tomato')
        (
          title: '先洗切番茄，再打蛋',
          detail: '一次洗净并去蒂。炒菜用的切成一口大小，做汤用的切得小一些，分别装碗。用干净的碗打蛋，按下面的份量分成炒蛋和淋汤两份，和番茄分开放。',
        )
      else
        (
          title: '一次备好干净菜板和分装碗',
          detail: '先一起清洗并沥水，按各道菜的切法分别处理。每道菜用独立的碗装好。生食和熟食分开。',
        ),
      for (final dish in dishes) ...[
        if (id != 'batch-tomato') ...byInstructions[dish.id]!.first,
        (
          title: '分给${dish.name}',
          detail: _portionLine(dish, brief.people, factors[dish.id] ?? 1),
        ),
      ],
    ];
    for (final dish in members) {
      batchForDish[dish] = id;
    }
  }

  for (final dish in menu) {
    final source = byDish[dish.id]!;
    final instructions = byInstructions[dish.id]!;
    var previous = batchForDish[dish.id];
    final explicit = dish.profile?.parents.isNotEmpty ?? false;
    bool referencedLater(int sourceIndex) =>
        dish.profile?.parents.values.any(
          (parents) => parents.contains(sourceIndex),
        ) ??
        false;
    for (final (index, task) in source.indexed) {
      if (index == 0 && previous != null) continue;
      if (dish.profile?.parents[index] case final parents?) {
        previous = parents.isEmpty ? null : source[parents.first].id;
        result.dependencies[task.id] = {
          for (final p in parents.skip(1)) source[p].id,
        };
      }
      if (dish.profile?.attendance[index] case final mode?) {
        result.attendance[task.id] = mode;
      }
      final parallelPrep = dish.profile?.waitSteps[index - 1] ?? 0;
      if (!legacy && parallelPrep > 0) {
        // The timer and the prep chain both start after the hands-on action.
        // Rejoin at the first step requiring the rested ingredient.
        final timer = source[index - 1];
        previous = timer.previous;
        final join = source[index + parallelPrep];
        result.dependencies.putIfAbsent(join.id, () => {}).add(timer.id);
      }
      final next = source.elementAtOrNull(index + 1);
      // Finish the changeover before releasing the wok for the next dish.
      final includesWash =
          (!explicit ||
              (task.recipe.needs.contains('burner') &&
                  !referencedLater(index))) &&
          needsCook(task.recipe) &&
          task.recipe.needs.contains('wok') &&
          next != null &&
          isToolCleanup(next);
      if (isToolCleanup(task) &&
          index > 0 &&
          needsCook(source[index - 1].recipe) &&
          (!explicit ||
              (source[index - 1].recipe.needs.contains('burner') &&
                  !referencedLater(index - 1))) &&
          source[index - 1].recipe.needs.contains('wok')) {
        continue;
      }
      final guide = instructions[index];
      final prepOnBoard =
          task.recipe.needs.length == 1 &&
          task.recipe.needs.contains('cook') &&
          guide.any((step) => RegExp('切|剁|刮|鱼').hasMatch(step.title));
      final needs = [
        ...(dish.id == 'fish' && index == 3
            ? const ['cook']
            : task.recipe.needs),
        if (prepOnBoard) 'board',
        if (needsCook(task.recipe) &&
            usesSink &&
            !task.recipe.needs.contains('sink') &&
            (includesWash ||
                guide.any(
                  (step) => RegExp(r'清洗|洗净|淘米|洗切').hasMatch(step.title),
                )))
          'sink',
        if (needsCook(task.recipe) &&
            usesBowls &&
            !task.recipe.needs.contains('prep_bowl') &&
            guide.any(
              (step) => RegExp(r'调酱|调汁|碗汁|打蛋|打散|腌制').hasMatch(step.title),
            ))
          'prep_bowl',
        if (dish.id == 'ribs' && index == 0) ...['burner', 'wok'],
      ];
      final title = guide.firstOrNull?.title ?? task.recipe.title;
      result.tasks.add((
        id: task.id,
        dish: task.dish,
        previous: previous,
        recipe: (
          title: includesWash ? '$title、出锅后清锅' : title,
          minutes:
              task.recipe.minutes + (includesWash ? next.recipe.minutes : 0),
          needs: needs,
        ),
        servingWindow: task.servingWindow,
        advancePrep: task.advancePrep,
      ));
      result.instructions[task.id] = [
        ...guide,
        if (index == 0 && !isToolCleanup(task))
          (
            title: '这道菜的用量',
            detail: _portionLine(
              dish,
              brief.people,
              factors[dish.id] ?? 1,
              portionBases,
            ),
          ),
        if (includesWash)
          (
            title: '盛出并腾出炒锅',
            detail: '关火、盛入干净的盘子。按锅具说明清理，清理并确认锅已经可以交给下一道菜后，再点完成。',
          ),
      ];
      // A continuous stir-fry cannot release a loaded wok between two
      // instructions. Retain every guide and the plating/cleanup boundary.
      final last = result.tasks.last;
      final prior = result.tasks.length > 1
          ? result.tasks[result.tasks.length - 2]
          : null;
      bool onHeat(DishTask item) =>
          item.recipe.needs.contains('wok') &&
          item.recipe.needs.contains('burner') &&
          item.recipe.needs.contains('cook');
      if (!legacy &&
          (!explicit ||
              (!referencedLater(index - 1) && !referencedLater(index))) &&
          dish.profile != null &&
          !result.dependencies.containsKey(last.id) &&
          !dish.profile!.waitSteps.containsKey(index + 1) &&
          prior != null &&
          last.previous == prior.id &&
          prior.servingWindow == null &&
          onHeat(prior) &&
          onHeat(last) &&
          prior.recipe.minutes + last.recipe.minutes <= 720) {
        result.tasks.removeLast();
        result.tasks.last = (
          id: prior.id,
          dish: prior.dish,
          previous: prior.previous,
          recipe: (
            title: includesWash
                ? '${prior.recipe.title}、出锅后清锅'
                : prior.recipe.title,
            minutes: prior.recipe.minutes + last.recipe.minutes,
            needs: {...prior.recipe.needs, ...last.recipe.needs}.toList(),
          ),
          servingWindow: last.servingWindow,
          advancePrep: prior.advancePrep,
        );
        result.instructions[prior.id]!.addAll(
          result.instructions.remove(last.id)!,
        );
      }
      previous = result.tasks.last.id;
    }
  }
  if (brief.dishOwners.isNotEmpty) {
    // Keep each dish's preparation separate when its cook is fixed.
    for (final (index, t) in result.tasks.indexed) {
      final owner = brief.dishOwners[result.dishIds(t).single];
      if (owner == null || owner < 1 || owner > brief.cooks)
        throw const MealProblem('请为每道菜选择下厨人。');
      if (!t.recipe.needs.contains('cook')) continue;
      result.tasks[index] = (
        id: t.id,
        dish: t.dish,
        previous: t.previous,
        advancePrep: t.advancePrep,
        servingWindow: t.servingWindow,
        recipe: (
          title: t.recipe.title,
          minutes: t.recipe.minutes,
          needs: [
            for (final kind in t.recipe.needs)
              kind == 'cook' ? 'owner_$owner' : kind,
          ],
        ),
      );
    }
  } else if (!legacy) {
    _mergePreparation(result, menu, prepared, brief, factors, portionBases);
  }
  // Only a single, unambiguous timer can inherit the actual equipment.
  // A reviewed waitAfter may also fork to an independent prep branch.
  final children = <String, List<DishTask>>{};
  for (final t in result.tasks) {
    for (final p in taskParents(t, result.dependencies)) {
      (children[p] ??= []).add(t);
    }
  }
  for (final task in result.tasks) {
    if (!needsCook(task.recipe)) continue;
    final next = children[task.id] ?? const <DishTask>[];
    final timers = next.where((t) => !needsCook(t.recipe)).toList();
    if (timers.length != 1) continue;
    final timer = timers.single;
    final dishId = taskDishId(timer.id);
    final nested =
        byId[dishId]?.profile?.waitSteps.containsKey(
          int.tryParse(timer.id.split('-').last),
        ) ??
        false;
    if ((next.length == 1 || nested) &&
        taskParents(timer, result.dependencies).length == 1 &&
        taskDishId(task.id) == dishId &&
        timer.recipe.needs.every(task.recipe.needs.contains)) {
      result.timerAfter[task.id] = timer.id;
    }
  }
  return result;
}

typedef _PrepOperation = ({
  Dish dish,
  DishTask task,
  int instruction,
  String key,
  String operation,
  List<PrepPortion> portions,
  List<CookingInstruction> remainder,
});

const _washable = {
  '番茄',
  '黄瓜',
  '西兰花',
  '胡萝卜',
  '彩椒',
  '土豆',
  '香菇',
  '蘑菇',
  '青椒',
  '洋葱',
};
const _choppable = {..._washable, '蒜', '姜'};

String _prepIngredient(String name) => switch (name.trim().toLowerCase()) {
  'tomato' || 'tomatoes' => '番茄',
  'garlic' => '蒜',
  'ginger' => '姜',
  'cucumber' => '黄瓜',
  'carrot' || 'carrots' => '胡萝卜',
  final label => normalizeFood(label),
};

PrepPortion? _prepPortion(Dish dish, RecipeAmount item, double scale) {
  final quantity = item.quantity;
  if (quantity == null ||
      quantity <= 0 ||
      !quantity.isFinite ||
      (item.maximum != null && item.maximum != quantity)) {
    return null;
  }
  final (unit, multiplier) = switch (item.unit?.toLowerCase()) {
    'g' || '克' || 'gram' || 'grams' => ('克', 1),
    'kg' || '千克' || '公斤' => ('克', 1000),
    'ml' || '毫升' => ('mL', 1),
    'l' || '升' => ('mL', 1000),
    '个' || '瓣' || '根' => (item.unit!, 1),
    _ => ('', 0),
  };
  if (unit.isEmpty || !scale.isFinite || scale <= 0) return null;
  return (
    dishId: dish.id,
    ingredient: _prepIngredient(item.displayName),
    amount: quantity * scale * multiplier,
    unit: unit,
  );
}

Iterable<_PrepOperation> _candidatesForPreparation(
  Dish dish,
  DishTask task,
  List<CookingInstruction> guide,
  double scale,
) sync* {
  final byIngredient = <String, PrepPortion?>{
    for (final item in dish.amounts)
      _prepIngredient(item.displayName): _prepPortion(dish, item, scale),
  };
  final amounts = byIngredient.values.whereType<PrepPortion>().toList();
  final servings = dish.id == 'egg' || dish.id == 'soup';
  if (byIngredient['番茄'] case final tomato? when servings) {
    yield (
      dish: dish,
      task: task,
      instruction: 0,
      key: '洗净:番茄:${tomato.unit}',
      operation: '洗净',
      portions: [tomato],
      remainder: [
        dish.id == 'egg'
            ? (
                title: '将番茄切块，打散鸡蛋',
                detail: '拿本菜分装的番茄，去蒂切成一口大小。另用干净碗打散本菜的鸡蛋，蛋液与番茄分碗。',
              )
            : (
                title: '将番茄切小块，备好蛋液',
                detail: '拿本菜分装的番茄，去蒂切小块。用另一只干净碗打散本菜的鸡蛋，备好汤底调味。',
              ),
      ],
    );
    return;
  }
  final occurrences = <String, int>{};
  for (final item in dish.amounts) {
    occurrences.update(
      _prepIngredient(item.displayName),
      (n) => n + 1,
      ifAbsent: () => 1,
    );
  }
  for (final (index, step) in guide.indexed) {
    if (step.title == '这道菜的用量') continue;
    final title = step.title.replaceAll(RegExp(r'[\s。．.]'), '');
    final detail = step.detail.trim();
    // These legacy instructions contain a separately authored aromatics clause.
    // Keep the rest of the original instruction verbatim when moving that clause.
    final verifiedClause = switch (dish.id) {
      'greens' => (ingredient: '蒜', operation: '切末', sentence: '蒜切末放一边。'),
      'tofu' => (ingredient: '蒜', operation: '切末', sentence: '，蒜切细'),
      'broccoli' => (ingredient: '姜', operation: '切片', sentence: '，姜切片'),
      'chicken' => (ingredient: '姜', operation: '切片', sentence: '，姜切片'),
      _ => null,
    };
    if (verifiedClause != null &&
        detail.contains(verifiedClause.sentence) &&
        occurrences[verifiedClause.ingredient] == 1) {
      if (byIngredient[verifiedClause.ingredient] case final part?) {
        final remainder = detail
            .replaceFirst(verifiedClause.sentence, '')
            .trim();
        yield (
          dish: dish,
          task: task,
          instruction: index,
          key: '${verifiedClause.operation}:${part.ingredient}:${part.unit}',
          operation: verifiedClause.operation,
          portions: [part],
          remainder: [(title: step.title, detail: remainder)],
        );
      }
    }
    // Only move a whole, isolated instruction. Other sentences stay with the dish.
    for (final part in amounts) {
      final food = part.ingredient;
      if (occurrences[food] != 1) continue;
      final labels =
          dish.amounts
              .map((item) => item.displayName)
              .where((name) => _prepIngredient(name) == food)
              .toSet()
            ..add(food);
      for (final operation in [
        '洗净',
        '切丁',
        '切丝',
        '切块',
        '切小块',
        '切片',
        '切末',
        '切碎',
      ]) {
        final allowed = operation == '洗净' ? _washable : _choppable;
        if (!allowed.contains(food)) continue;
        final phrases = {
          for (final label in labels) ...[
            '$label$operation',
            '$operation$label',
          ],
        };
        if (!phrases.contains(title) ||
            !(detail.isEmpty ||
                phrases.contains(detail.replaceAll(RegExp(r'[\s。．.]'), '')))) {
          continue;
        }
        yield (
          dish: dish,
          task: task,
          instruction: index,
          key: '$operation:$food:${part.unit}',
          operation: operation,
          portions: [part],
          remainder: const [],
        );
      }
    }

    // A sauce is shareable only when the source says to use the entire amount
    // of each named component. Being listed as a seasoning is insufficient.
    final dressing = RegExp(r'^(?:(蘸汁|料汁|碗汁|拌汁)[：:])?(?:将|把)(.+?)全部混合调匀[。.]?$')
        .firstMatch(detail);
    if (dressing == null || !RegExp('调|拌').hasMatch(title)) continue;
    final names = dressing
        .group(2)!
        .split(RegExp('[、，,]|和|与'))
        .map(_prepIngredient)
        .toSet();
    if (names.length < 2) continue;
    final portions = <PrepPortion>[
      for (final item in dish.amounts)
        if (item.seasoning &&
            names.contains(_prepIngredient(item.displayName)) &&
            occurrences[_prepIngredient(item.displayName)] == 1)
          ?_prepPortion(dish, item, scale),
    ]..sort((a, b) => a.ingredient.compareTo(b.ingredient));
    if (portions.length != names.length) continue;
    final ratio = portions
        .map(
          (part) =>
              '${part.ingredient}:${part.unit}:${(part.amount / portions.first.amount).toStringAsFixed(5)}',
        )
        .join('/');
    yield (
      dish: dish,
      task: task,
      instruction: index,
      key: '调汁:${dressing.group(1) ?? title}:$ratio',
      operation: '调汁',
      portions: portions,
      remainder: const [],
    );
  }
}

void _mergePreparation(
  TableCooking table,
  List<Dish> menu,
  Set<String> prepared,
  MealBrief brief,
  Map<String, double> factors,
  Map<String, int> bases,
) {
  final dishes = {for (final dish in menu) dish.id: dish};
  final groups = <String, List<_PrepOperation>>{};
  for (final task in table.tasks) {
    if (taskParents(task, table.dependencies).isNotEmpty ||
        task.servingWindow != null ||
        prepared.contains(task.id) ||
        !task.recipe.needs.contains('cook') ||
        task.recipe.needs.any(
          (need) =>
              !const {'cook', 'board', 'sink', 'prep_bowl'}.contains(need),
        )) {
      continue;
    }
    final dish = dishes[taskDishId(task.id)]!;
    if (isCuratedStapleOverrideId(dish.id)) continue;
    final base = dish.portionBase(bases);
    if (base == null || base <= 0) continue;
    final scale = brief.people * (factors[dish.id] ?? 1) / base;
    for (final operation in _candidatesForPreparation(
      dish,
      task,
      table.instructions[task.id]!,
      scale,
    )) {
      groups.putIfAbsent(operation.key, () => []).add(operation);
    }
  }
  final replacements = <String, Map<int, List<CookingInstruction>>>{};
  final washes = <String, String>{};
  final shared = <DishTask>[];
  final sortedKeys = groups.keys.toList()
    ..sort((a, b) {
      final order = (a.startsWith('洗净') ? 0 : 1).compareTo(
        b.startsWith('洗净') ? 0 : 1,
      );
      return order == 0 ? a.compareTo(b) : order;
    });
  for (final key in sortedKeys) {
    final members = groups[key]!;
    final distinct = members.map((part) => part.dish.id).toSet();
    if (distinct.length < 2 ||
        distinct.length != members.length ||
        members.any(
          (part) =>
              replacements[part.task.id]?.containsKey(part.instruction) ??
              false,
        )) {
      continue;
    }
    final operation = members.first.operation;
    final ingredient = members.first.portions.first.ingredient;
    final mix = operation == '调汁';
    final wash = operation == '洗净';
    final title = mix ? '一起调汁，按菜分装' : '一起$operation$ingredient';
    final ids = distinct.toList()..sort();
    // Escaping gives a deterministic, platform-independent identifier.
    final id = 'shared:${Uri.encodeComponent(key)}:${ids.join(",")}';
    final portions = [for (final member in members) ...member.portions];
    final total = <(String, String), double>{};
    for (final part in portions) {
      final item = (part.ingredient, part.unit);
      total.update(item, (n) => n + part.amount, ifAbsent: () => part.amount);
    }
    table.batches[id] = portions;
    table.dishes[id] = ids;
    final quantities = [
      for (final entry in total.entries)
        '${entry.key.$1} ${recipeQuantity(entry.value, entry.key.$2)}',
    ].join('、');
    table.instructions[id] = [
      (
        title: mix ? '按原配方合并调匀' : '$operation$ingredient',
        detail: '$quantities。用干净的用具，和生肉、生鱼分开操作。完成后按下列用量分别分装。',
      ),
      for (final part in portions)
        (
          title: '留给${dishes[part.dishId]!.name}',
          detail:
              '${part.ingredient} ${recipeQuantity(part.amount, part.unit)}',
        ),
    ];
    table.dependencies[id] = {
      if (!wash && !mix)
        for (final member in members) ?washes['${member.task.id}:$ingredient'],
    };
    for (final member in members) {
      if (wash) washes['${member.task.id}:$ingredient'] = id;
      table.dependencies.putIfAbsent(member.task.id, () => {}).add(id);
      replacements.putIfAbsent(member.task.id, () => {})[member.instruction] =
          member.remainder;
    }
    shared.add((
      id: id,
      dish: '共同备菜',
      previous: null,
      recipe: (
        title: title,
        minutes: math.max(1, members.length - 1),
        needs: [
          'cook',
          if (wash && (brief.toolQuantities['sink'] ?? 0) > 0) 'sink',
          if (!wash && !mix) 'board',
          if (mix && (brief.toolQuantities['prep_bowl'] ?? 0) > 0) 'prep_bowl',
        ],
      ),
      servingWindow: null,
      advancePrep: false,
    ));
  }
  for (final (index, task) in table.tasks.indexed) {
    final moved = replacements[task.id];
    if (moved == null) continue;
    final guide = table.instructions[task.id]!;
    table.instructions[task.id] = [
      for (final (index, instruction) in guide.indexed)
        ...(moved[index] ?? [instruction]),
    ];
    if (table.instructions[task.id]!.every((item) => item.title == '这道菜的用量')) {
      table.instructions[task.id]!.insert(0, (
        title: '核对本菜的分装',
        detail: '取出共同备菜时留给这道菜的一份，按原菜谱备齐其余食材。',
      ));
    }
    table.tasks[index] = (
      id: task.id,
      dish: task.dish,
      previous: task.previous,
      recipe: (
        title: table.instructions[task.id]!.first.title,
        minutes: math.max(1, task.recipe.minutes - moved.length),
        needs: task.recipe.needs,
      ),
      servingWindow: task.servingWindow,
      advancePrep: task.advancePrep,
    );
  }
  table.tasks.insertAll(0, shared);
}

String _portionLine(
  Dish dish,
  int people,
  double factor, [
  Map<String, int> bases = const {},
]) {
  final base = dish.portionBase(bases);
  return dish.amounts
      .map(
        (item) =>
            '${item.displayName} ${item.scaled(people * factor, base) ?? item.displayRaw}',
      )
      .join('、');
}

String timerAdvice(DishTask task, Attendance? level) {
  final note = level == Attendance.light
      ? '留在厨房，间歇检查水量，防止烧干或溢锅。'
      : task.recipe.needs.contains('burner')
      ? '留在厨房，留意火候和水量，勿让锅烧干。'
      : '计时中可处理其他工序。';
  return '$note约 ${task.recipe.minutes} 分钟后检查，按实际情况延时或确认完成。';
}

List<List<CookingInstruction>> _stepsForDish(
  Dish dish,
  List<DishTask> tasks,
  double people,
  Map<String, int> bases,
) {
  final profile = dish.profile;
  if (profile != null) {
    var offset = 0;
    return [
      for (final (taskIndex, task) in tasks.indexed)
        if (isToolCleanup(task))
          [(title: '清洗炒锅', detail: '关火后按锅具说明清理，清理完再交给下一道菜。')]
        else if (profile.finishDetails[taskIndex] case final detail?)
          [(title: task.recipe.title, detail: detail)]
        else if (profile.waitSteps.containsKey(taskIndex))
          [
            (
              title: task.recipe.title,
              detail: timerAdvice(task, profile.attendance[taskIndex]),
            ),
          ]
        else
          () {
            final steps = <CookingInstruction>[];
            var minutes = 0;
            while (offset < profile.directions.length &&
                minutes < task.recipe.minutes) {
              final index = offset++;
              final step = profile.directions[index];
              steps.add((
                title: step.title,
                detail: scaleRecipeInstruction(
                  profile.translatedSteps.elementAtOrNull(index) ?? step.detail,
                  people,
                  dish.portionBase(bases),
                ),
              ));
              minutes += step.minutes;
            }
            if (profile.waitSteps.containsKey(taskIndex + 1)) {
              steps.add((
                title: '接着开始计时',
                detail:
                    '完成启动操作就点确认，接着计时「${tasks[taskIndex + 1].recipe.title}」。到点还需检查。',
              ));
            }
            return steps;
          }(),
    ];
  }

  const rice = <List<CookingInstruction>>[
    [
      (
        title: '淘米、加水，启动煮饭',
        detail: '取下方整餐分给米饭的大米量，按电饭锅说明淘洗和加水。擦干内胆外壁再放入，合盖选煮饭。机器开始运转以后，再确认这一步。',
      ),
    ],
    [
      (
        title: '电饭锅煮饭',
        detail: '保持盖子合上。可做列表中其他标记为可开始的工序。计时到时看电饭锅是否结束，再按实况延时或确认完成。',
      ),
    ],
    [(title: '检查米饭并盛出', detail: '确认程序已经结束并且米粒软熟，再用饭勺翻松，按用餐人数分装。')],
  ];
  const fish = <List<CookingInstruction>>[
    [
      (
        title: '处理鲈鱼和姜葱',
        detail: '按菜谱预处理鲈鱼，擦干鱼身，切好姜葱，鱼放在铺有姜片的蒸盘上。生鱼用过的刀板及时清洗，熟食盘另备。',
      ),
    ],
    [(title: '等蒸锅上汽后放鱼', detail: '蒸锅加足水，看到蒸汽稳定冒出后放入蒸盘，盖好盖子。盖好后确认这一步并开始蒸制计时。')],
    [
      (
        title: '蒸制鲈鱼',
        detail: '保持稳定蒸汽并留意锅内水量。到点检查鱼背最厚处，按实际情况延时。确认蒸熟后先安全取出鱼盘、关火，再点完成。',
      ),
    ],
    [(title: '淋调味上桌', detail: '留意蒸汽和盘底热水。适当倒掉盘中水，按菜谱摆姜葱、淋蒸鱼豉油，装盘上桌。')],
  ];
  if (dish.id == 'rice') return rice;
  if (dish.id == 'fish') return fish;

  final guide = recipeGuides[dish.id]?.steps ?? const <CookingInstruction>[];
  final actions = tasks.where((task) => !isToolCleanup(task)).length;
  var index = 0;
  return [
    for (final task in tasks)
      if (isToolCleanup(task))
        [(title: '清洗炒锅', detail: '关火后按锅具说明清理，清理完再交给下一道菜。')]
      else if (guide.isEmpty)
        [(title: task.recipe.title, detail: '这一步暂无细分做法，可以展开这道菜的完整菜谱，核对份量及操作。')]
      else
        () {
          final start = index;
          index += 1;
          final end = index == actions
              ? guide.length
              : math.min(index, guide.length);
          return start < end ? guide.sublist(start, end) : [guide.last];
        }(),
  ];
}
