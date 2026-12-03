import 'dart:math' as math;

import '../mobile/lib/meal_planner.dart';
import '../mobile/lib/recipe_guides.dart';
import '../mobile/lib/recipe_portions.dart' show scaleRecipeInstruction;
import '../mobile/lib/serving_plan.dart';

typedef CookingInstruction = ({String title, String detail});

class TableCooking {
  final tasks = <DishTask>[];
  final instructions = <String, List<CookingInstruction>>{};
  final dishes = <String, List<String>>{};

  Map<String, Object> explain(DishTask task) => {
    'dishIds': dishes[task.id] ?? [taskDishId(task.id)],
    'instructions': [
      for (final step in instructions[task.id] ?? const [])
        {'title': step.title, 'detail': step.detail},
    ],
    'previous': task.previous ?? '',
    'handsFree': !task.recipe.needs.contains('cook'),
  };
}

Map<String, List<String>> tableResources(MealBrief brief) => {
  ...brief.resources,
  'board': const ['菜板'],
};

bool isToolCleanup(DishTask task) => task.recipe.title == '清洗炒锅';

TableCooking buildTableCooking(
  MealBrief brief,
  List<Dish> menu,
  Set<String> prepared,
) {
  final result = TableCooking();
  final factors = mealPortionFactors(menu, brief.people);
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
      ),
  };
  final greens = menu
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
              final text = step.title + ' ' + step.detail;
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
    ('batch-tomato', ['egg', 'soup'], '一起备番茄和鸡蛋'),
    if (greens.length == 2) ('batch-greens', greens, '一起洗切两道青菜'),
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
        needs: const ['cook', 'board'],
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
    for (final (index, task) in source.indexed) {
      if (index == 0 && previous != null) continue;
      final next = source.elementAtOrNull(index + 1);
      // Finish the changeover before releasing the wok for the next dish.
      final includesWash =
          task.recipe.needs.contains('wok') &&
          next != null &&
          isToolCleanup(next);
      if (isToolCleanup(task) &&
          index > 0 &&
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
            detail: _portionLine(dish, brief.people, factors[dish.id] ?? 1),
          ),
        if (includesWash)
          (
            title: '盛出并腾出炒锅',
            detail: '关火、盛入干净的盘子。按锅具说明清理，清理并确认锅已经可以交给下一道菜后，再点完成。',
          ),
      ];
      previous = task.id;
    }
  }
  return result;
}

String _portionLine(Dish dish, int people, double factor) {
  final base = dish.portionBase(const {});
  return dish.amounts
      .map(
        (item) =>
            '${item.displayName} ${item.scaled(people * factor, base) ?? item.displayRaw}',
      )
      .join('、');
}

List<List<CookingInstruction>> _stepsForDish(
  Dish dish,
  List<DishTask> tasks,
  double people,
) {
  final profile = dish.profile;
  if (profile != null) {
    var offset = 0;
    return [
      for (final task in tasks)
        if (isToolCleanup(task))
          [(title: '清洗炒锅', detail: '关火后按锅具说明清理，清理完再交给下一道菜。')]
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
                  dish.portionBase(const {}),
                ),
              ));
              minutes += step.minutes;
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
