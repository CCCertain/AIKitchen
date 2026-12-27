import 'dart:math' as math;

import 'meal_planner.dart';

part 'serving_search.dart';

const minuteMs = 60000;

typedef DishTask = ({
  String id,
  String dish,
  String? previous,
  RecipeStep recipe,
  int? servingWindow,
  bool advancePrep,
});

typedef ActualWindow = ({int start, int end, List<String> lanes});
typedef ResourceInterval = ({int start, int end});

/// Keep the planned devices when free. If they are busy, one free device of
/// each required kind is enough to start; the fact records those actual lanes.
List<String>? freeTaskLanes(
  DishTask task,
  Map<String, List<String>> resources,
  Set<String> occupied,
  List<String> preferred,
) {
  final lanes = <String>[];
  for (final kind in task.recipe.needs.toSet()) {
    // A busy wok need not change the cook or burner. Fall back separately
    // for each kind, keeping all the other planned assignments.
    final free = resources[kind]?.where((id) => !occupied.contains(id));
    final lane =
        free?.where(preferred.contains).firstOrNull ?? free?.firstOrNull;
    if (lane == null) return null;
    lanes.add(lane);
  }
  return lanes;
}

/// Return a short prep window only while a solo cook has released both
/// hands. Overdue or paused timers need attention before suggesting more work.
int? soloPrepUntil(int cooks, Map facts, List<DishTask> tasks, int now) {
  if (cooks != 1) return null;
  int? until;
  for (final task in tasks) {
    final fact = facts[task.id] as Map?;
    if (fact?['status'] == 'paused') return null;
    if (fact?['status'] != 'running') continue;
    final deadline = fact!['deadline'] as int;
    if (needsCook(task.recipe) || deadline <= now) return null;
    until = until == null ? deadline : math.min(until, deadline);
  }
  return until;
}

/// The planned window itself stays untouched. Never pull hot finishing steps
/// forward just because the cook is free. Dependencies and lanes are checked
/// by the caller, and checked again on the actual start.
bool canSuggestNow(DishTask task, ActualWindow slot, int now, int? until,
    int serving) {
  if (slot.start <= now + minuteMs) return true;
  if (until == null || !needsCook(task.recipe)) return false;
  final end = now + slot.end - slot.start;
  if (end > until || task.recipe.needs.any(
      (n) => !const {'cook','board','sink','prep_bowl'}.contains(n))) {
    return false;
  }
  return task.servingWindow == null ||
      end + task.servingWindow! * minuteMs >= serving;
}

/// Greedily reserves lanes for as many ready tasks as can start together.
/// Earlier tasks in [tasks] keep their planned lanes when possible, and later
/// tasks only start if a free cook/device combination still exists.
Map<String, List<String>> parallelStartLanes(
  Iterable<DishTask> tasks,
  Map<String, List<String>> resources,
  Set<String> occupied, {
  Map<String, List<String>> preferred = const {},
}) {
  final reserved = {...occupied};
  final result = <String, List<String>>{};
  for (final task in tasks) {
    final lanes = freeTaskLanes(
      task,
      resources,
      reserved,
      preferred[task.id] ?? const [],
    );
    if (lanes == null) continue;
    result[task.id] = lanes;
    reserved.addAll(lanes);
  }
  return result;
}

Set<String> taskParents(
  DishTask task, [
  Map<String, Set<String>> additional = const {},
]) => {?task.previous, ...?additional[task.id]};

List<DishTask> mealTasks(List<Dish> menu) => [
  for (final dish in menu)
    for (final (index, step) in dish.steps.indexed)
      (
        id: '${dish.id}-$index',
        dish: dish.name,
        previous: index == 0 ? null : '${dish.id}-${index - 1}',
        recipe: step,
        servingWindow: index != _servingIndex(dish)
            ? null
            : switch (dish.kind) {
                '蔬菜' || '热菜' => 18,
                '凉菜' => 60,
                _ => 28,
              },
        advancePrep:
            index == 0 &&
            const {'greens', 'broccoli', 'noodle'}.contains(dish.id),
      ),
];

int _servingIndex(Dish dish) =>
    dish.steps.lastIndexWhere((step) => step.title != '清洗炒锅');

String taskDishId(String stepId) {
  final delimiter = stepId.lastIndexOf('-');
  return delimiter < 0 || stepId.startsWith('shared:')
      ? stepId
      : stepId.substring(0, delimiter);
}

/// Speed factor per task kind for one cook lane: 1.0 keeps the recipe time,
/// below 1.0 is faster, above 1.0 is slower. An empty map keeps every cook
/// interchangeable, which is exactly the behaviour before skills existed.
typedef CookSkills = Map<String, Map<String, double>>;

/// 用户填不出 0.75 这种系数，但能回答「谁更拿手」。三档定性档位映射到系数，
/// 取值来自基准扫描（`mobile/tool/planner_benchmark.dart` 的技能场景）：
/// 0.90/1.10 这类弱系数最差——跨度收益小、忙时极差却从 20 分钟涨到 57 分钟；
/// 0.75/1.25 处跨度降约 23%、最忙备餐人的忙时与无技能基本持平。
const cookSkillTiers = {'擅长': 0.75, '一般': 1.0, '生疏': 1.25};

/// 档位表转系数表。未知档位和「一般」都不写入，因此全是「一般」时得到空表，
/// 排程行为与没有技能时完全一致。
CookSkills cookSkillsFromTiers(Map<String, Map<String, String>> tiers) {
  final skills = <String, Map<String, double>>{};
  for (final entry in tiers.entries) {
    final factors = <String, double>{};
    for (final skill in entry.value.entries) {
      final factor = cookSkillTiers[skill.value];
      if (factor == null || factor == 1.0) continue;
      factors[skill.key] = factor;
    }
    if (factors.isNotEmpty) skills[entry.key] = factors;
  }
  return skills;
}

const cookSkillKindNames = {
  'prep': '备菜切配',
  'stir': '炒制',
  'steam': '蒸制',
  'staple': '主食',
  'bake': '烘烤加热',
  'wash': '清洗锅具',
};

/// Which kind of work a step is, used to look up a cook's skill factor.
/// Anything that is not a cooking device counts as prep, so plating and
/// seasoning fall under the same profile as washing and cutting.
String taskSkillKind(DishTask task) {
  final needs = task.recipe.needs;
  if (task.recipe.title.contains('清洗')) return 'wash';
  if (needs.contains('wok')) return 'stir';
  if (needs.contains('steamer')) return 'steam';
  if (needs.contains('rice_cooker')) return 'staple';
  if (needs.contains('oven') || needs.contains('microwave')) return 'bake';
  return 'prep';
}

/// Minutes this step takes when [lanes] supply its cook. Falls back to the
/// recipe time when no profile applies, so an empty [skills] map leaves every
/// duration untouched.
int taskMinutesFor(DishTask task, Iterable<String> lanes, CookSkills skills) {
  final nominal = task.recipe.minutes;
  if (skills.isEmpty) return nominal;
  for (final lane in lanes) {
    if (!lane.startsWith('备餐人 ')) continue;
    final factor = skills[lane]?[taskSkillKind(task)];
    if (factor == null) continue;
    final scaled = (nominal * factor).round();
    return scaled < 1 ? 1 : scaled;
  }
  return nominal;
}

/// Fastest this step can be done by any available cook, which keeps the lower
/// bound valid once skills make some cooks faster than the recipe time.
int fastestMinutes(
  DishTask task,
  Map<String, List<String>> resources,
  CookSkills skills,
) {
  final fixed=task.recipe.needs.where((n)=>n.startsWith('owner_')).firstOrNull;
  if(fixed!=null)return taskMinutesFor(task,resources[fixed]!,skills);
  if (skills.isEmpty || !task.recipe.needs.contains('cook')) {
    return task.recipe.minutes;
  }
  final lanes = resources['cook'] ?? const <String>[];
  if (lanes.isEmpty) return task.recipe.minutes;
  // A true minimum over the cooks who could take it. Starting from the recipe
  // time instead would break the bound whenever every cook is slower.
  var best = taskMinutesFor(task, [lanes.first], skills);
  for (final lane in lanes.skip(1)) {
    final minutes = taskMinutesFor(task, [lane], skills);
    if (minutes < best) best = minutes;
  }
  return best;
}

typedef DishServing = ({
  String dish,
  DateTime start,
  DateTime served,
  DateTime windowStart,
  DateTime windowEnd,
});

enum ServingStatus { feasible, infeasible, unresolved }

class ServingPlan {
  const ServingPlan({
    required this.steps,
    required this.begin,
    required this.readyAt,
    required this.target,
    required this.freshness,
    required this.status,
    required this.bottleneck,
    required this.freshnessPenalty,
    required this.dishes,
  });

  final List<ScheduledStep> steps;
  final DateTime begin;
  final DateTime readyAt;
  final DateTime target;
  final List<String> freshness;
  final ServingStatus status;
  final String bottleneck;
  final int freshnessPenalty;
  final List<DishServing> dishes;

  int get minutes => readyAt.difference(begin).inMinutes;
  int get lateMinutes => math.max(
    0,
    (readyAt.difference(target).inMilliseconds / minuteMs).ceil(),
  );
}

class MealSchedule {
  const MealSchedule(this.windows, this.ready, this.freshness, this.score);
  final Map<String, ActualWindow> windows;
  final int ready;
  final List<String> freshness;
  final List<int> score;
}

ServingPlan planForServing(
  MealBrief brief,
  List<Dish> menu, {
  required DateTime availableFrom,
  Set<String> prepared = const {},
  bool thorough = true,
  List<DishTask>? taskGraph,
  Map<String, List<String>>? kitchenResources,
  Map<String, Set<String>> dependencies = const {},
  Map<String, List<String>> taskDishes = const {},
  CookSkills cookSkills = const {},
}) {
  final tasks = taskGraph ?? mealTasks(menu);
  final resources = kitchenResources ?? brief.resources;
  final now =
      ((availableFrom.millisecondsSinceEpoch + minuteMs - 1) ~/ minuteMs) *
      minuteMs;
  final target = brief.serveAt.millisecondsSinceEpoch;
  final done = <String, ActualWindow>{
    for (final task in tasks)
      if (task.advancePrep && prepared.contains(task.id))
        task.id: (start: now, end: now, lanes: const []),
  };
  final schedule = scheduleForServing(
    tasks,
    resources,
    now,
    target,
    done: done,
    thorough: thorough,
    dependencies: dependencies,
    cookSkills: cookSkills,
  );
  final pending = tasks.where((task) => !done.containsKey(task.id)).toList()
    ..sort(
      (a, b) => schedule.windows[a.id]!.start.compareTo(
        schedule.windows[b.id]!.start,
      ),
    );
  final first = pending.isEmpty
      ? now
      : schedule.windows[pending.first.id]!.start;
  final lastOnLane = <String, String>{};
  final steps = <ScheduledStep>[];
  for (final task in pending) {
    final slot = schedule.windows[task.id]!;
    steps.add(
      ScheduledStep(
        id: task.id,
        dish: task.dish,
        title: task.recipe.title,
        start: (slot.start - first) ~/ minuteMs,
        minutes: (slot.end - slot.start) ~/ minuteMs,
        resources: slot.lanes,
        dependencies: {
          for (final parent in taskParents(task, dependencies))
            if (!done.containsKey(parent)) parent,
          for (final lane in slot.lanes)
            if (lastOnLane[lane] != null) lastOnLane[lane]!,
        },
      ),
    );
    for (final lane in slot.lanes) {
      lastOnLane[lane] = task.id;
    }
  }
  final limits = <String, ({int current, int extra})>{};
  final required = _lowerBound(
    pending,
    resources,
    dependencies,
    limits: limits,
    cookSkills: cookSkills,
  );
  final status = schedule.ready <= target && schedule.freshness.isEmpty
      ? ServingStatus.feasible
      : now + required.minutes * minuteMs > target
      ? ServingStatus.infeasible
      : ServingStatus.unresolved;
  final openMinutes = math.max(0, (target - now) ~/ minuteMs);
  return ServingPlan(
    steps: steps,
    begin: DateTime.fromMillisecondsSinceEpoch(first),
    readyAt: DateTime.fromMillisecondsSinceEpoch(schedule.ready),
    target: brief.serveAt,
    status: status,
    freshness: schedule.freshness,
    freshnessPenalty: schedule.score[2],
    dishes: [
      for (final dish in menu)
        _dishServing(dish, tasks, schedule, done, target, taskDishes),
    ],
    bottleneck: _bottleneckMessage(
      required,
      resources,
      openMinutes,
      schedule.ready,
      target,
      limits: limits,
      currentSpan: schedule.score[3],
      evaluateUpgrade: (kind) {
        final lanes = resources[kind];
        if (lanes == null || lanes.isEmpty) return null;
        final extra = kind == 'cook'
            ? '备餐人 ${lanes.length + 1}'
            : '${kitchenResourceNames[kind] ?? kind} ${lanes.length + 1}';
        final upgraded = {
          ...resources,
          kind: [...lanes, extra],
        };
        try {
          final trial = scheduleForServing(
            tasks,
            upgraded,
            now,
            target,
            done: done,
            dependencies: dependencies,
            thorough: false,
            cookSkills: cookSkills,
          );
          return (ready: trial.ready, span: trial.score[3]);
        } on MealProblem {
          return null;
        }
      },
    ),
  );
}

String _bottleneckMessage(
  ({String name, int minutes, int chain, Map<String, int> busy}) lowerBound,
  Map<String, List<String>> resources,
  int openMinutes,
  int readyAt,
  int target, {
  required Map<String, ({int current, int extra})> limits,
  int currentSpan = 0,
  ({int ready, int span})? Function(String kind)? evaluateUpgrade,
}) {
  if (lowerBound.minutes <= 0) return '';
  final base =
      '${lowerBound.name}至少要 ${lowerBound.minutes} 分钟，距开饭还有 $openMinutes 分钟。';
  final lateMinutes = readyAt > target
      ? (readyAt - target + minuteMs - 1) ~/ minuteMs
      : 0;
  final lateNote = lateMinutes > 0 ? '按目前计划预计晚 $lateMinutes 分钟开饭。' : '';
  final resourceBounds =
      <
        ({
          String kind,
          String label,
          int lanes,
          int minutes,
          int rawWithOneMore,
          int withOneMore,
          int saving,
        })
      >[];
  for (final entry in lowerBound.busy.entries) {
    final lanes = resources[entry.key]?.length ?? 0;
    if (lanes < 1) continue;
    final minutes = limits[entry.key]!.current;
    final rawWithOneMore = limits[entry.key]!.extra;
    resourceBounds.add((
      kind: entry.key,
      label: kitchenResourceNames[entry.key] ?? entry.key,
      lanes: lanes,
      minutes: minutes,
      rawWithOneMore: rawWithOneMore,
      withOneMore: rawWithOneMore,
      saving: 0,
    ));
  }
  resourceBounds.sort((a, b) {
    final minutes = b.minutes.compareTo(a.minutes);
    return minutes == 0 ? a.kind.compareTo(b.kind) : minutes;
  });
  final top = resourceBounds.firstOrNull;
  if(top!=null&&top.kind.startsWith('owner_')&&top.minutes>lowerBound.chain){
    return '$base$lateNote这位下厨人需要 ${top.minutes} 分钟，试试调整整道菜的分工。';
  }
  if (top != null && top.minutes > lowerBound.chain) {
    final otherMax = resourceBounds
        .skip(1)
        .fold<int>(0, (best, bound) => math.max(best, bound.minutes));
    final nextBound = math.max(
      math.max(lowerBound.chain, otherMax),
      top.rawWithOneMore,
    );
    final saving = math.max(0, lowerBound.minutes - nextBound);
    final unit = _resourceUnits[top.kind] ?? '个';
    final extra = saving > 0
        ? '理论上再加 1 $unit可把理论下界降到 $nextBound 分钟'
              '（理论下界最多降低 $saving 分钟）。'
        : '';
    final simulated = evaluateUpgrade?.call(top.kind);
    final actual = simulated == null
        ? ''
        : _upgradeNote(
            unit: unit,
            currentReady: readyAt,
            currentSpan: currentSpan,
            target: target,
            simulated: simulated,
          );
    return '$base$lateNote当前最紧的是${top.label}：共需 ${lowerBound.busy[top.kind]} 分钟，'
        '只有 ${top.lanes} $unit可用，理论下界 ${lowerBound.minutes} 分钟。$extra$actual'
        '如果无法增加厨具或人手，优先提前开始或替换耗时的菜。';
  }
  final resourceNote =
      top == null || top.minutes < math.max(1, lowerBound.minutes * 0.6)
      ? ''
      : '另外${top.label}单独理论下界 ${top.minutes} 分钟'
            '${top.rawWithOneMore < top.minutes ? '，加 1 ${_resourceUnits[top.kind] ?? '个'}可把该资源下界降到 ${top.rawWithOneMore} 分钟（整体仍受前置链限制）' : ''}。';
  return '$base$lateNote主要受${lowerBound.name}这条前置链限制，'
      '增加人手或厨具无法缩短它；想更快需要提前开始、简化步骤或换做法更快的菜。$resourceNote';
}

String _upgradeNote({
  required String unit,
  required int currentReady,
  required int currentSpan,
  required int target,
  required ({int ready, int span}) simulated,
}) {
  final currentLate = math.max(
    0,
    (currentReady - target + minuteMs - 1) ~/ minuteMs,
  );
  final nextLate = math.max(
    0,
    (simulated.ready - target + minuteMs - 1) ~/ minuteMs,
  );
  final savedLate = math.max(0, currentLate - nextLate);
  if (savedLate > 0) {
    final ending = nextLate == 0 ? '准点开饭' : '晚 $nextLate 分钟';
    return '按当前菜单重排，加 1 $unit可把开饭时间提前 $savedLate 分钟'
        '（从晚 $currentLate 分钟变为$ending）。';
  }
  final savedSpan = math.max(0, (currentSpan - simulated.span) ~/ minuteMs);
  if (savedSpan > 0) {
    final before = (currentSpan / minuteMs).ceil();
    final after = (simulated.span / minuteMs).ceil();
    return '按当前菜单重排，加 1 $unit可把整桌占用从 $before 分钟缩短到 '
        '$after 分钟（可晚 $savedSpan 分钟再开工）。';
  }
  return '按当前菜单重排，加 1 $unit暂不能缩短总时间，瓶颈还在其他工序或厨具上。';
}

const _resourceUnits = {
  'cook': '名',
  'wok': '口',
  'steamer': '口',
  'stockpot': '口',
  'frying_pan': '口',
};

DishServing _dishServing(
  Dish dish,
  List<DishTask> tasks,
  MealSchedule schedule,
  Map<String, ActualWindow> done,
  int target,
  Map<String, List<String>> taskDishes,
) {
  final dishTasks = tasks.where(
    (task) => (taskDishes[task.id] ?? [taskDishId(task.id)]).contains(dish.id),
  );
  final plated = dishTasks.singleWhere((task) => task.servingWindow != null);
  final first = dishTasks
      .where((task) => !done.containsKey(task.id))
      .fold(
        schedule.windows[plated.id]!.start,
        (start, task) => math.min(start, schedule.windows[task.id]!.start),
      );
  DateTime asTime(int stamp) => DateTime.fromMillisecondsSinceEpoch(stamp);
  return (
    dish: dish.name,
    start: asTime(first),
    served: asTime(schedule.windows[plated.id]!.end),
    windowStart: asTime(target - plated.servingWindow! * minuteMs),
    windowEnd: asTime(target),
  );
}

// With one or two lanes, allow every task to use its fastest cook and
// ignore other resources. For each possible split across lanes, earliest
// release order minimises that lane's finish time. This relaxed problem is
// a lower bound even when the real kitchen has extra constraints.
int _laneBound(List<({int release, int length})> jobs, int lanes, int total) {
  final load = (total / lanes).ceil();
  if (lanes > 2 || jobs.length > 32) return load;
  jobs.sort((a, b) => a.release.compareTo(b.release));
  if (lanes == 1) {
    return jobs.fold(0, (end, job) => math.max(end, job.release) + job.length);
  }
  // Store sorted finish pairs. At a given earlier finish, a later second
  // finish cannot improve the result. Drop dominated pairs after each job.
  var states = {0: 0};
  for (final job in jobs) {
    final next = <int, int>{};
    void add(int a, int b) {
      final first = math.min(a, b), second = math.max(a, b);
      if (!next.containsKey(first) || next[first]! > second) {
        next[first] = second;
      }
    }

    for (final pair in states.entries) {
      add(math.max(pair.key, job.release) + job.length, pair.value);
      add(pair.key, math.max(pair.value, job.release) + job.length);
    }
    states = {};
    int? earliest;
    for (final first in next.keys.toList()..sort()) {
      final second = next[first]!;
      if (earliest == null || second < earliest) {
        states[first] = second;
        earliest = second;
      }
    }
  }
  return states.values.reduce(math.min);
}

({String name, int minutes, int chain, Map<String, int> busy}) _lowerBound(
  List<DishTask> tasks,
  Map<String, List<String>> resources,
  Map<String, Set<String>> dependencies, {
  Map<String, ({int current, int extra})>? limits,
  bool includePostServe = false,
  CookSkills cookSkills = const {},
}) {
  final critical = <String, int>{};
  final busy = <String, int>{};
  final jobs = <String, List<({int release, int length})>>{};
  var bound = (name: '', minutes: 0);
  var chain = 0;
  final byId = {for (final task in tasks) task.id: task};
  void visit(DishTask task) {
    if (critical.containsKey(task.id)) return;
    var predecessorLength = 0;
    for (final parent in taskParents(task, dependencies)) {
      if (byId[parent] case final predecessor?) {
        visit(predecessor);
        predecessorLength = math.max(predecessorLength, critical[parent]!);
      }
    }
    // Cleanup after plating may move past serving time. Leaving it out makes
    // this a lower bound even when some cleanup must happen earlier.
    final minutes = fastestMinutes(task, resources, cookSkills);
    final end = predecessorLength + minutes;
    critical[task.id] = end;
    chain = math.max(chain, end);
    if (end > bound.minutes) bound = (name: '${task.dish}的前置步骤', minutes: end);
    for (final resource in task.recipe.needs.toSet()) {
      (jobs[resource] ??= []).add((
        release: predecessorLength,
        length: minutes,
      ));
      busy.update(
        resource,
        (total) => total + minutes,
        ifAbsent: () => minutes,
      );
    }
  }

  for (final task in tasks) {
    if (includePostServe || task.servingWindow != null) visit(task);
  }
  for (final entry in busy.entries) {
    final minutes = _laneBound(
      jobs[entry.key]!,
      resources[entry.key]!.length,
      entry.value,
    );
    if (limits != null) {
      limits[entry.key] = (
        current: minutes,
        extra: _laneBound(
          jobs[entry.key]!,
          resources[entry.key]!.length + 1,
          entry.value,
        ),
      );
    }
    if (minutes > bound.minutes) {
      bound = (
        name: kitchenResourceNames[entry.key] ?? entry.key,
        minutes: minutes,
      );
    }
  }
  return (
    name: bound.name,
    minutes: bound.minutes,
    chain: chain,
    busy: Map.unmodifiable(busy),
  );
}

/// The lower bound the planner itself uses for its feasibility certificate and
/// bottleneck message, exposed so benchmarks and diagnostics share one
/// definition instead of drifting apart.
///
/// By default it only counts work that must finish before the dishes are
/// served, so cleanup after plating stays out of the bound — that is the
/// right question for "can dinner start on time". Pass
/// [includePostServe] to also count post-serve cleanup, which is the tighter
/// bound for the total span, because the span runs until cleanup ends.
({String name, int minutes, int chain, Map<String, int> busy})
servingLowerBound(
  List<DishTask> tasks,
  Map<String, List<String>> resources, {
  Map<String, Set<String>> dependencies = const {},
  bool includePostServe = false,
  CookSkills cookSkills = const {},
}) => _lowerBound(
  tasks,
  resources,
  dependencies,
  includePostServe: includePostServe,
  cookSkills: cookSkills,
);

MealSchedule scheduleForServing(
  List<DishTask> tasks,
  Map<String, List<String>> resources,
  int from,
  int target, {
  Map<String, ActualWindow> done = const {},
  Map<String, ActualWindow> active = const {},
  Set<String> cancelled = const {},
  bool thorough = true,
  Map<String, Set<String>> dependencies = const {},
  CookSkills cookSkills = const {},
  Set<String> unscaled = const {},
  Map<String, ActualWindow> confirmed = const {},
}) {
  final stopwatch = Stopwatch()..start();
  final budget = thorough ? 700 : 200;
  final parents = {
    for (final task in tasks) task.id: taskParents(task, dependencies),
  };
  if (parents.length != tasks.length ||
      parents.values.any((ids) => ids.any((id) => !parents.containsKey(id)))) {
    throw const MealProblem('有工序的前置步骤无法找到，请重新生成计划。');
  }
  final servingTasks = tasks
      .where(
        (task) => task.servingWindow != null && !cancelled.contains(task.id),
      )
      .toList();
  final fixed = {...done, ...active};
  for (final task in tasks) {
    if (!fixed.containsKey(task.id) || cancelled.contains(task.id)) continue;
    for (final parent in parents[task.id]!) {
      if (cancelled.contains(parent)) continue;
      if (!fixed.containsKey(parent)) {
        throw MealProblem(
          '工序「${task.dish}」已完成或进行中，但前置步骤「$parent」尚未开始，请先取消或重置该工序。',
        );
      }
    }
  }
  final pending = tasks.where((task) => !fixed.containsKey(task.id)).toList();
  final lanesByNeeds = <String, List<List<String>>>{};
  final laneOptions = {
    for (final task in pending)
      task.id: lanesByNeeds.putIfAbsent(
        task.recipe.needs.join(','),
        () => _availableLanes(task, resources),
      ),
  };
  final lanesByOption = <List<List<String>>, Set<String>>{};
  final watchedLanes = {
    for (final entry in laneOptions.entries)
      entry.key: lanesByOption.putIfAbsent(
        entry.value,
        () => entry.value.expand((lanes) => lanes).toSet(),
      ),
  };
  final byId = {for (final task in pending) task.id: task};
  final order = {for (final (index, task) in pending.indexed) task.id: index};
  // 中途重排时把已完成/进行中的工作计入初始负载，新加入的帮手才能分到
  // 更多剩余工序，而不是只按剩余任务平摊。
  final initialLoad = <String, int>{};
  for (final task in tasks) {
    if (cancelled.contains(task.id) || !task.recipe.needs.contains('cook')) {
      continue;
    }
    final slot = fixed[task.id];
    if (slot == null) continue;
    // Use the recorded window, so a skilled cook's shorter run counts as the
    // work it actually took rather than the recipe estimate.
    final minutes = (slot.end - slot.start) ~/ minuteMs;
    for (final lane in slot.lanes) {
      if (lane.startsWith('备餐人 ')) {
        initialLoad.update(
          lane,
          (load) => load + minutes,
          ifAbsent: () => minutes,
        );
      }
    }
  }
  final demand = <String, int>{};
  for (final task in pending) {
    for (final kind in task.recipe.needs) {
      demand.update(
        kind,
        (load) => load + task.recipe.minutes,
        ifAbsent: () => task.recipe.minutes,
      );
    }
  }
  final pressure = {
    for (final task in pending)
      task.id: task.recipe.needs.fold(
        0,
        (load, kind) => math.max(
          load,
          demand[kind]! ~/ math.max(1, resources[kind]?.length ?? 0),
        ),
      ),
  };
  final successors = <String, List<String>>{};
  for (final task in pending) {
    for (final previous in parents[task.id]!) {
      (successors[previous] ??= []).add(task.id);
    }
  }
  final tail = <String, int>{};
  final visiting = <String>{};
  int measureTail(DishTask task) {
    if (tail[task.id] case final cached?) return cached;
    if (!visiting.add(task.id)) {
      throw const MealProblem('工序存在循环依赖，请重新生成计划。');
    }
    final next = successors[task.id] ?? const [];
    final minutes =
        task.recipe.minutes +
        next.fold<int>(0, (best, id) => math.max(best, measureTail(byId[id]!)));
    visiting.remove(task.id);
    return tail[task.id] = minutes;
  }

  for (final task in pending) {
    measureTail(task);
  }
  final head = <String, int>{};
  int measureHead(DishTask task) {
    if (head[task.id] case final cached?) return cached;
    var before = 0;
    for (final parent in taskParents(task, dependencies)) {
      if (byId[parent] case final predecessor?) {
        before = math.max(before, measureHead(predecessor));
      }
    }
    return head[task.id] = before + task.recipe.minutes;
  }

  for (final task in pending) {
    measureHead(task);
  }

  MealSchedule? best;
  int? earliest;
  final timers = pending.where((task) {
    return task.previous != null && !needsCook(task.recipe) &&
        parents[task.id]!.length == 1;
  }).toList();

  // A loaded device stays on its original lane through unattended cooking.
  // A timer with a different set of devices is a separate operation.
  final handoffs = <String, DishTask>{};
  final allTasks = {for (final task in tasks) task.id: task};
  for (final timer in timers) {
    final startup = allTasks[timer.previous]!;
    if (!needsCook(startup.recipe) || cancelled.contains(startup.id) ||
        !timer.recipe.needs.every(startup.recipe.needs.contains) ||
        successors[startup.id]!.where((id) => !needsCook(byId[id]!.recipe)).length != 1) {
      continue;
    }
    if (fixed[startup.id] case final prior?) {
      if (!timer.recipe.needs.every((kind) =>
          resources[kind]!.any(prior.lanes.contains))) {
        continue;
      }
      // After a historical startup the user may already have reused a
      // device. Do not retroactively reserve it over a real running task.
      if (done.containsKey(startup.id) && active.values.any((slot) =>
          slot.end > from && slot.lanes.any((lane) =>
            prior.lanes.contains(lane) && timer.recipe.needs.any(
              (kind) => resources[kind]!.contains(lane))))) {
        continue;
      }
    }
    handoffs[startup.id] = timer;
  }

  // Independent work branching off the same startup can run while
  // equipment is busy. Prefer covering that work before the timer expires.
  final branches = [
    if (resources['cook']?.length == 1)
      for (final timer in timers)
        for (final id in successors[timer.previous] ?? const <String>[])
          if (needsCook(byId[id]!.recipe) && parents[id]!.length == 1)
            (timer: timer.id, prep: id),
  ];
  int uncovered(Map<String, ActualWindow> windows) {
    var cost = 0;
    for (final branch in branches) {
      final prep = windows[branch.prep]!;
      final timer = windows[branch.timer]!;
      final overlap = math.max<int>(0, math.min(prep.end, timer.end) -
          math.max(prep.start, timer.start));
      cost += math.min(prep.end - prep.start, timer.end - timer.start) - overlap;
    }
    return cost;
  }

  void consider(Map<String, ActualWindow> windows, {bool approved = false}) {
    // Backward scheduling can leave a gap after the food is put to rest.
    // Move only pending timers, keeping fixed facts and approved slots intact.
    if (!approved) {
      for (final timer in timers) {
        final slot = windows[timer.id]!;
        final start = parents[timer.id]!.fold(
          from,
          (time, parent) => math.max(time, windows[parent]!.end),
        );
        if (start > slot.start) continue;
        final prior = windows[timer.previous]!;
        final retained = [
          for (final kind in timer.recipe.needs)
            ?resources[kind]?.where(prior.lanes.contains).firstOrNull,
        ];
        final end = start + (slot.end - slot.start);
        if (retained.length != slot.lanes.length ||
            (retained.isNotEmpty && windows.entries.any((entry) =>
                entry.key != timer.id && entry.value.start < end &&
                entry.value.end > start &&
                entry.value.lanes.any(retained.contains)))) {
          continue;
        }
        windows[timer.id] = (start: start, end: end, lanes: retained);
      }
    }
    for (final link in handoffs.entries) {
      final prior = windows[link.key]!;
      final timer = windows[link.value.id]!;
      if (timer.start != math.max(from, prior.end) ||
          !timer.lanes.every(prior.lanes.contains)) {
        return;
      }
    }
    final serving = math.max(target, _readyAt(servingTasks, windows, from));
    final warnings = <String>[];
    var penalty = 0;
    var late = 0;
    var waiting = 0;
    for (final task in servingTasks) {
      final end = windows[task.id]!.end;
      final allowed = task.servingWindow!;
      late = math.max(late, end - target);
      waiting += serving - end;
      final excess = serving - end - allowed * minuteMs;
      if (excess > 0) {
        penalty += excess;
        warnings.add(
          '${task.dish}预计提前 ${((serving - end) / minuteMs).ceil()} 分钟出菜，建议在上桌前 $allowed 分钟内完成。',
        );
      }
    }
    final first = pending.fold<int>(
      serving,
      (start, task) => math.min(start, windows[task.id]!.start),
    );
    final last = pending.fold<int>(
      from,
      (end, task) => math.max(end, windows[task.id]!.end),
    );
    final switches = _cookSwitches(pending, windows);
    final skillMiss = _skillMiss(pending, windows, resources, cookSkills);
    final cookSpread = _cookLoadSpread(
      tasks,
      windows,
      resources,
      cancelled: cancelled,
    );
    final score = [
      late > 0 ? 1 : 0,
      late,
      penalty,
      math.max(last, serving) - first,
      cookSpread,
      skillMiss,
      waiting,
      switches,
    ];
    final trial = MealSchedule(windows, serving, warnings, score);
    final incumbent = best;
    int compare() {
      if (incumbent == null) return -1;
      if (branches.isNotEmpty && late == 0 && penalty == 0 &&
          incumbent.score[1] == 0 && incumbent.score[2] == 0) {
        final coverage = uncovered(windows).compareTo(uncovered(incumbent.windows));
        if (coverage != 0) return coverage;
      }
      return compareScheduleScore(score, incumbent.score);
    }
    if (compare() < 0) {
      best = trial;
    }
  }

  // Starting a timer should not silently replace the schedule the user
  // reviewed. Reject stale or partial snapshots before considering reuse.
  // Confirmed slots use 1-minute granularity: a slot starting in the same
  // minute as [from] (e.g. 15:11:00 when entering cooking at 15:11:01.079)
  // is still active and valid, whereas crossing into the next minute
  // (from - slot.start >= minuteMs or slot.start < minuteFloor(from))
  // marks the snapshot expired and triggers a fresh replan.
  bool canReuse() {
    if (confirmed.isEmpty ||
        confirmed.length != pending.length ||
        active.isNotEmpty ||
        cancelled.isNotEmpty ||
        unscaled.isNotEmpty) {
      return false;
    }
    final reuseFloor = (from ~/ minuteMs) * minuteMs;
    final busy = <String, List<ActualWindow>>{};
    for (final task in pending) {
      final slot = confirmed[task.id];
      if (slot == null ||
          slot.start < reuseFloor ||
          from - slot.start >= minuteMs ||
          slot.end - slot.start !=
              taskMinutesFor(task, slot.lanes, cookSkills) * minuteMs ||
          !laneOptions[task.id]!.any(
            (option) =>
                option.length == slot.lanes.length &&
                option.every(slot.lanes.contains),
          )) {
        return false;
      }
      for (final parent in parents[task.id]!) {
        final prior = fixed[parent] ?? confirmed[parent];
        if (prior == null || prior.end > slot.start) return false;
      }
      for (final lane in slot.lanes) {
        final intervals = busy.putIfAbsent(lane, () => []);
        if (intervals.any(
          (other) => slot.start < other.end && other.start < slot.end,
        )) {
          return false;
        }
        intervals.add(slot);
      }
    }
    return true;
  }

  if (canReuse()) {
    consider({...fixed, ...confirmed}, approved: true);
    if (best != null) return best!;
  }

  final attempts = thorough ? 12 : 2;
  final forwardPlans = <Map<String, ActualWindow>>[];
  for (var preference = 0; preference < attempts; preference++) {
    if (preference > 0 && stopwatch.elapsedMilliseconds >= budget) break;
    final forward = _trial(
      pending,
      byId,
      parents,
      successors,
      tail,
      head,
      laneOptions,
      watchedLanes,
      order,
      pressure,
      fixed,
      active,
      from,
      target,
      backwards: false,
      handoffs: handoffs,
      resources: resources,
      preference: preference,
      initialLoad: initialLoad,
      skills: cookSkills,
      unscaled: unscaled,
      expired: preference == 0
          ? null
          : () => stopwatch.elapsedMilliseconds >= budget,
    );
    if (forward == null) {
      if (best != null) break;
      throw const MealProblem('找不到满足工序依赖和厨具条件的安排。');
    }
    consider(forward);
    forwardPlans.add(forward);
    final ready = _readyAt(servingTasks, forward, from);
    earliest = earliest == null ? ready : math.min(earliest, ready);
  }
  final horizon = math.max(target, earliest ?? from);
  for (final forward in forwardPlans) {
    final anchor = math.max(target, _readyAt(servingTasks, forward, from));
    consider(_rightShift(pending, successors, forward, active, anchor));
  }
  for (final anchor in {target, horizon}) {
    if (anchor < from) continue;
    for (var preference = 0; preference < attempts; preference++) {
      if (stopwatch.elapsedMilliseconds >= budget) break;
      final backward = _trial(
        pending,
        byId,
        parents,
        successors,
        tail,
        head,
        laneOptions,
        watchedLanes,
        order,
        pressure,
        fixed,
        active,
        from,
        anchor,
        backwards: true,
        preference: preference,
        initialLoad: initialLoad,
        skills: cookSkills,
        unscaled: unscaled,
        expired: () => stopwatch.elapsedMilliseconds >= budget,
      );
      if (backward != null) consider(backward);
    }
  }
  if (thorough &&
      fixed.isEmpty &&
      cancelled.isEmpty &&
      unscaled.isEmpty &&
      tasks.length >= 3 &&
      tasks.length <= 48 &&
      servingTasks.isNotEmpty &&
      (best!.ready > target || best!.freshness.isNotEmpty) &&
      stopwatch.elapsedMilliseconds < budget) {
    final initial = best!;
    final openMinutes = (target - from) ~/ minuteMs;
    final urgent =
        initial.ready > target &&
        _lowerBound(
              tasks,
              resources,
              dependencies,
              cookSkills: cookSkills,
            ).minutes <=
            openMinutes;
    _refineServing(
      tasks: tasks,
      parents: parents,
      resources: resources,
      skills: cookSkills,
      from: from,
      target: target,
      seed: initial,
      urgent: urgent,
      expired: () => stopwatch.elapsedMilliseconds >= budget,
      submit: consider,
    );
    final cooks = resources['cook'] ?? const <String>[];
    int workers(MealSchedule schedule) => schedule.windows.values
        .expand((s) => s.lanes)
        .where(cooks.contains)
        .toSet()
        .length;
    if (workers(best!) < workers(initial)) best = initial;
  }
  // Also balance on-time plans, including when the search budget expired.
  // Never move approved, ongoing, measured or completed work.
  final cooks = resources['cook'] ?? const <String>[];
  if (cooks.length > 1 && fixed.isEmpty && unscaled.isEmpty &&
      cancelled.isEmpty && best!.score[4] > 1) {
    final balanced = _balanceCooks(tasks, best!.windows, cooks, cookSkills);
    consider(balanced);
  }
  return best!;
}

int _cookSwitches(List<DishTask> tasks, Map<String, ActualWindow> windows) {
  final lanes = <String, List<DishTask>>{};
  for (final task in tasks) {
    if (!task.recipe.needs.contains('cook')) continue;
    for (final lane in windows[task.id]!.lanes) {
      if (lane.startsWith('备餐人 ')) (lanes[lane] ??= []).add(task);
    }
  }
  var switches = 0;
  for (final work in lanes.values) {
    work.sort((a, b) => windows[a.id]!.start.compareTo(windows[b.id]!.start));
    for (var i = 1; i < work.length; i++) {
      if (work[i].dish != work[i - 1].dish) switches++;
    }
  }
  return switches;
}

/// Difference between the busiest and least busy cook, in minutes. A lower
/// spread means helpers share the work instead of one person doing everything.
int _cookLoadSpread(
  List<DishTask> tasks,
  Map<String, ActualWindow> windows,
  Map<String, List<String>> resources, {
  Set<String> cancelled = const {},
}) {
  final cookLanes = resources['cook'] ?? const <String>[];
  if (cookLanes.length < 2) return 0;
  final loads = {for (final lane in cookLanes) lane: 0};
  for (final task in tasks) {
    if (cancelled.contains(task.id) || !task.recipe.needs.contains('cook')) {
      continue;
    }
    final slot = windows[task.id];
    if (slot == null) continue;
    // Count the time the slot actually occupies, so skill-shortened work is
    // weighed against the minutes it really took.
    final minutes = (slot.end - slot.start) ~/ minuteMs;
    for (final lane in slot.lanes) {
      if (loads.containsKey(lane)) loads[lane] = loads[lane]! + minutes;
    }
  }
  final values = loads.values;
  return values.reduce(math.max) - values.reduce(math.min);
}

/// Minutes this plan wastes by handing work to someone slower than the best
/// available cook. Zero whenever no skill table applies, so the dimension
/// never changes behaviour for plans without skills.
int _skillMiss(
  List<DishTask> tasks,
  Map<String, ActualWindow> windows,
  Map<String, List<String>> resources,
  CookSkills skills,
) {
  if (skills.isEmpty) return 0;
  final cookLanes = resources['cook'] ?? const <String>[];
  if (cookLanes.length < 2) return 0;
  var miss = 0;
  for (final task in tasks) {
    if (!task.recipe.needs.contains('cook')) continue;
    final slot = windows[task.id];
    if (slot == null) continue;
    final lane = slot.lanes
        .where((name) => name.startsWith('备餐人 '))
        .firstOrNull;
    if (lane == null) continue;
    final kind = taskSkillKind(task);
    var bestLane = cookLanes.first;
    var bestFactor = skills[bestLane]?[kind] ?? 1.0;
    for (final cook in cookLanes.skip(1)) {
      final factor = skills[cook]?[kind] ?? 1.0;
      if (factor < bestFactor) {
        bestFactor = factor;
        bestLane = cook;
      }
    }
    if ((skills[lane]?[kind] ?? 1.0) <= bestFactor) continue;
    final ideal = taskMinutesFor(task, [bestLane], skills);
    final actual = (slot.end - slot.start) ~/ minuteMs;
    miss += math.max(0, actual - ideal);
  }
  return miss;
}

Map<String, ActualWindow> _rightShift(
  List<DishTask> pending,
  Map<String, List<String>> successors,
  Map<String, ActualWindow> forward,
  Map<String, ActualWindow> active,
  int target,
) {
  final shifted = {...forward};
  final ordered = [...pending]
    ..sort((a, b) => forward[b.id]!.start.compareTo(forward[a.id]!.start));
  final nextOnLane = <String, int>{};
  for (final task in ordered) {
    final original = forward[task.id]!;
    final length = original.end - original.start;
    var end = target + (task.servingWindow == null ? length : 0);
    for (final next in successors[task.id] ?? const <String>[]) {
      end = math.min(end, shifted[next]!.start);
    }
    for (final lane in original.lanes) {
      end = math.min(end, nextOnLane[lane] ?? end);
      for (final reservation in active.values) {
        if (reservation.start >= original.end &&
            reservation.lanes.contains(lane)) {
          end = math.min(end, reservation.start);
        }
      }
    }
    // A feasible forward plan may have a long tail of post-serve cleanup.
    end = math.max(end, original.end);
    final start = end - length;
    shifted[task.id] = (start: start, end: end, lanes: original.lanes);
    for (final lane in original.lanes) {
      nextOnLane[lane] = start;
    }
  }
  return shifted;
}

int _readyAt(
  List<DishTask> tasks,
  Map<String, ActualWindow> windows,
  int fallback,
) => tasks.fold(
  fallback,
  (value, task) => math.max(value, windows[task.id]!.end),
);

int compareScheduleScore(List<int> left, List<int> right) {
  for (var index = 0; index < left.length; index++) {
    final comparison = left[index].compareTo(right[index]);
    if (comparison != 0) return comparison;
  }
  return 0;
}

Map<String, ActualWindow>? _trial(
  List<DishTask> pending,
  Map<String, DishTask> byId,
  Map<String, Set<String>> parents,
  Map<String, List<String>> successors,
  Map<String, int> tail,
  Map<String, int> head,
  Map<String, List<List<String>>> laneOptions,
  Map<String, Set<String>> watchedLanes,
  Map<String, int> order,
  Map<String, int> pressure,
  Map<String, ActualWindow> fixed,
  Map<String, ActualWindow> active,
  int from,
  int target, {
  required bool backwards,
  Map<String, DishTask> handoffs = const {},
  Map<String, List<String>> resources = const {},
  required int preference,
  Map<String, int> initialLoad = const {},
  CookSkills skills = const {},
  Set<String> unscaled = const {},
  bool Function()? expired,
}) {
  final placed = {...fixed};
  final used = <String, List<ResourceInterval>>{};
  final laneLoad = <String, int>{...initialLoad};
  final tie = preference >= 8
      ? {
          for (final task in pending)
            task.id: _stableHash('$preference:${task.id}'),
        }
      : const <String, int>{};
  final updated = <String, int>{};
  var revision = 0;
  void reserve(ActualWindow slot) {
    if (slot.start >= slot.end) return;
    revision++;
    for (final lane in slot.lanes) {
      _reserve(used.putIfAbsent(lane, () => []), slot);
      updated[lane] = revision;
    }
  }

  for (final slot in active.values) {
    reserve(slot);
  }
  // Reserve the timer before choosing any other job. The cook and any
  // non-retained tools are released at the end of the startup itself.
  final reservedTimers = <String, ActualWindow>{};
  void reserveTimer(String startup, ActualWindow window) {
    final timer = handoffs[startup];
    if (timer == null) return;
    final start = math.max(from, window.end);
    final slot = (
      start: start,
      end: start + timer.recipe.minutes * minuteMs,
      lanes: [
        for (final kind in timer.recipe.needs)
          resources[kind]!.firstWhere(window.lanes.contains),
      ],
    );
    reservedTimers[timer.id] = slot;
    reserve(slot);
  }
  for (final entry in fixed.entries) {
    reserveTimer(entry.key, entry.value);
  }
  final blockers = <String, int>{
    for (final task in pending)
      task.id: backwards
          ? (successors[task.id]?.length ?? 0)
          : parents[task.id]!.where(byId.containsKey).length,
  };
  final ready = [
    for (final task in pending)
      if (blockers[task.id] == 0) task,
  ];
  final cached =
      <String, ({int revision, String? preferred, ActualWindow slot})>{};
  var remaining = pending.length;
  String? lastPrep;
  while (ready.isNotEmpty) {
    if (expired?.call() ?? false) return null;
    DishTask? chosen;
    ActualWindow? bestSlot;
    List<int>? bestScore;
    for (final task in ready) {
      final next = successors[task.id] ?? const <String>[];
      final previous = parents[task.id]!;
      final floor = previous.fold(
        from,
        (start, id) => math.max(start, fixed[id]?.end ?? from),
      );
      final nominal = task.recipe.minutes * minuteMs;
      // A task whose duration was measured or set by hand is evidence, not a
      // prediction: skill factors must not scale it a second time.
      int lengthFor(List<String> lanes) => unscaled.contains(task.id)
          ? nominal
          : taskMinutesFor(task, lanes, skills) * minuteMs;
      final boundary = backwards
          ? next.isEmpty
                ? (task.servingWindow == null ? target + nominal : target)
                : next.map((id) => placed[id]!.start).reduce(math.min)
          : previous.fold(floor, (end, id) => math.max(end, placed[id]!.end));
      if (laneOptions[task.id]!.isEmpty) return null;
      String? preferredCook;
      for (final relatedId in [...previous, ...next]) {
        final related = placed[relatedId];
        if (related == null) continue;
        for (final lane in related.lanes) {
          if (lane.startsWith('备餐人 ')) {
            preferredCook = lane;
            break;
          }
        }
        if (preferredCook != null) break;
      }
      final version = watchedLanes[task.id]!.fold(
        0,
        (value, lane) => math.max(value, updated[lane] ?? 0),
      );
      final saved = cached[task.id];
      final slot = reservedTimers[task.id] ?? (
          saved?.revision == version && saved?.preferred == preferredCook
          ? saved!.slot
          : _findSlot(
              laneOptions[task.id]!,
              lengthFor,
              used,
              boundary,
              backwards,
              laneLoad,
              // Try both continuity and load-first schedules. The final
              // score still puts deadlines and freshness ahead of balance.
              preference == 1 || preference == 3 || preference == 8
                  ? null
                  : preferredCook,
              handoffs[task.id], resources,
            ));
      cached[task.id] = (
        revision: version,
        preferred: preferredCook,
        slot: slot,
      );
      if (backwards && slot.start < floor) return null;
      final window =
          task.servingWindow ??
          next.fold<int>(
            75,
            (shortest, id) => math.min(shortest, byId[id]?.servingWindow ?? 75),
          );
      final edge = backwards ? -slot.end : slot.start;
      final priority = backwards ? window : -tail[task.id]!;
      final score = switch (preference) {
        1 => [priority, edge, -nominal],
        2 => [edge, -nominal, priority],
        3 => [edge, priority, nominal],
        4 => [edge, -pressure[task.id]!, priority, -nominal],
        5 =>
          backwards
              ? [priority, -nominal, edge]
              : [
                  edge + math.min(15, 30 - tail[task.id]!) * minuteMs,
                  -pressure[task.id]!,
                  edge,
                ],
        6 =>
          backwards
              ? [-head[task.id]!, priority, -nominal, edge]
              : [edge, -tail[task.id]!, -pressure[task.id]!, -nominal],
        7 =>
          backwards
              ? [-head[task.id]!, -nominal, priority, edge]
              : [edge, -(tail[task.id]! + pressure[task.id]!), -nominal],
        8 =>
          backwards
              ? [-head[task.id]!, priority, edge, tie[task.id]!]
              : [edge, -tail[task.id]!, -pressure[task.id]!, tie[task.id]!],
        9 =>
          backwards
              ? [priority, -head[task.id]!, -nominal, tie[task.id]!]
              : [edge, -pressure[task.id]!, -tail[task.id]!, tie[task.id]!],
        10 =>
          backwards ? [-head[task.id]!, tie[task.id]!] : [edge, tie[task.id]!],
        11 =>
          backwards
              ? [priority, -head[task.id]!, edge, tie[task.id]!]
              : [edge, -nominal, tie[task.id]!],
        _ => [edge, priority, -nominal],
      };
      if (!backwards && preference == 1) {
        final parallelPrep = previous.length == 1 && needsCook(task.recipe) &&
            (successors[previous.single] ?? const <String>[]).any(
              (id) => !needsCook(byId[id]!.recipe));
        score.insert(0, parallelPrep ? 0 : 1);
      }
      if (preference < 8) {
        if (lastPrep != null && taskSkillKind(task) == 'prep' &&
            needsCook(task.recipe)) {
          score.add(task.dish == lastPrep ? 0 : 1);
        } else {
          score.add(1);
        }
        score.add(order[task.id]!);
      }
      if (bestScore == null || compareScheduleScore(score, bestScore) < 0) {
        bestSlot = slot;
        bestScore = score;
        chosen = task;
      }
    }
    if (chosen == null || bestSlot == null) return null;
    final placedTask = chosen;
    if (needsCook(placedTask.recipe) &&
        laneOptions[placedTask.id]!.length == 1 &&
        placedTask.recipe.needs.contains('cook')) {
      lastPrep = taskSkillKind(placedTask) == 'prep' ? placedTask.dish : null;
    }
    placed[placedTask.id] = bestSlot;
    if (!reservedTimers.containsKey(placedTask.id)) reserve(bestSlot);
    reserveTimer(placedTask.id, bestSlot);
    for (final lane in bestSlot.lanes) {
      if (lane.startsWith('备餐人 ')) {
        final worked = (bestSlot.end - bestSlot.start) ~/ minuteMs;
        laneLoad.update(lane, (load) => load + worked, ifAbsent: () => worked);
      }
    }
    ready.remove(placedTask);
    remaining--;
    final unlocked = backwards
        ? parents[placedTask.id]!
        : successors[placedTask.id] ?? const [];
    for (final id in unlocked) {
      if (!blockers.containsKey(id)) continue;
      if (blockers.update(id, (count) => count - 1) == 0) ready.add(byId[id]!);
    }
  }
  return remaining == 0 ? placed : null;
}

int _stableHash(String input) {
  var hash = 2166136261;
  for (final code in input.codeUnits) {
    hash ^= code;
    hash = (hash * 16777619) & 0x7fffffff;
  }
  return hash;
}

void _reserve(List<ResourceInterval> slots, ActualWindow window) {
  var start = window.start;
  var end = window.end;
  final first = _intervalBoundary(slots, (slot) => slot.end >= start);
  var next = first;
  while (next < slots.length && slots[next].start <= end) {
    start = math.min(start, slots[next].start);
    end = math.max(end, slots[next].end);
    next++;
  }
  slots.replaceRange(first, next, [(start: start, end: end)]);
}

int _intervalBoundary(
  List<ResourceInterval> slots,
  bool Function(ResourceInterval) accepts,
) {
  var low = 0;
  var high = slots.length;
  while (low < high) {
    final middle = (low + high) ~/ 2;
    if (accepts(slots[middle])) {
      high = middle;
    } else {
      low = middle + 1;
    }
  }
  return low;
}

List<List<String>> _availableLanes(
  DishTask task,
  Map<String, List<String>> resources,
) {
  var choices = <List<String>>[const []];
  for (final need in task.recipe.needs.toSet()) {
    final available = resources[need] ?? const [];
    choices = [
      for (final prefix in choices)
        for (final lane in available) [...prefix, lane],
    ];
  }
  return choices;
}

ActualWindow _findSlot(
  List<List<String>> choices,
  int Function(List<String> lanes) lengthFor,
  Map<String, List<ResourceInterval>> used,
  int boundary,
  bool backwards, [
  Map<String, int> laneLoad = const {},
  String? preferredCook,
  DishTask? timer,
  Map<String,List<String>> resources = const {},
]) {
  ActualWindow? best;
  int? bestLoad;
  int? bestHandoff;
  for (final lanes in choices) {
    final length = lengthFor(lanes);
    var start = backwards ? boundary - length : boundary;
    final busy = [for (final lane in lanes) if (used.containsKey(lane)) lane];
    while (true) {
      var moved = start;
      for (final lane in busy) {
        final slots = used[lane]!;
        if (backwards) {
          final before = _intervalBoundary(
            slots,
            (slot) => slot.start >= start + length,
          );
          if (before > 0 && slots[before - 1].end > start) {
            moved = math.min(moved, slots[before - 1].start - length);
          }
        } else {
          final after = _intervalBoundary(slots, (slot) => slot.end > start);
          final retained = timer != null && timer.recipe.needs.any(
              (kind) => resources[kind]!.contains(lane));
          final end = start + length + (retained ? timer.recipe.minutes * minuteMs : 0);
          if (after < slots.length && slots[after].start < end) {
            moved = math.max(moved, slots[after].end);
          }
        }
      }
      if (moved == start) break;
      start = moved;
    }
    final load = lanes.fold<int>(
      0,
      (total, lane) =>
          total + (lane.startsWith('备餐人 ') ? (laneLoad[lane] ?? 0) : 0),
    );
    final handoff = preferredCook == null || lanes.contains(preferredCook)
        ? 0
        : 1;
    final end = start + length;
    final tieBetter =
        handoff < (bestHandoff ?? 1) ||
        (handoff == bestHandoff && (bestLoad == null || load < bestLoad));
    // Forward plans compare completion time, because a slower cook can start
    // earlier and still finish later. Backward plans are pinned at the
    // boundary, so the later start is the shorter and better slot. With equal
    // durations both reduce to the previous "earliest start" rule.
    bool better;
    if (best == null) {
      better = true;
    } else if (backwards) {
      better = start > best.start || (start == best.start && tieBetter);
    } else {
      better =
          end < best.end ||
          (end == best.end &&
              (start < best.start || (start == best.start && tieBetter)));
    }
    if (better) {
      best = (start: start, end: end, lanes: lanes);
      bestLoad = load;
      bestHandoff = handoff;
    }
  }
  return best!;
}
