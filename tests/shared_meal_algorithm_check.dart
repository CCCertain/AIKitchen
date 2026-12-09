import 'dart:convert';
import 'dart:math' as math;

import '../mobile/lib/meal_planner.dart';
import '../mobile/lib/preference_ranker.dart';
import '../mobile/lib/serving_plan.dart';
import '../mobile/lib/table_cooking.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

const prep = (title: '备料', minutes: 6, needs: ['cook']);
const fry = (title: '翻炒出锅', minutes: 7, needs: ['cook', 'burner', 'wok']);

Dish profiled(
  String id,
  String name,
  List<RecipeAmount> amounts,
  List<RecipeDirection> guide,
) => Dish(
  id,
  name,
  '热菜',
  10,
  const [],
  const [],
  const [prep, fry],
  profile: RecipeProfile(
    'test',
    Uri.parse('https://example.invalid'),
    '',
    3,
    amounts,
    guide,
  ),
);

RecipeDirection action(String title, String detail, int minutes) => (
  title: title,
  detail: detail,
  minutes: minutes,
  needs: const ['cook'],
  image: null,
);

MealBrief brief(
  int diners,
  int count, {
  int burners = 1,
  int cooks = 1,
  int woks = 1,
}) => MealBrief(
  scene: '家常',
  people: diners,
  count: count,
  budgetCents: 30000,
  serveAt: DateTime(2026, 12, 8, 19),
  request: '',
  avoid: '',
  cooks: cooks,
  burners: burners,
  hasWok: true,
  hasSteamer: true,
  hasRiceCooker: true,
  toolQuantities: {'wok': woks, 'board': 2, 'sink': 1, 'prep_bowl': 2},
);

void validate(
  TableCooking graph,
  MealSchedule schedule,
  Map<String, List<String>> resources, {
  Set<String> fixed = const {},
}) {
  for (final task in graph.tasks) {
    final window = schedule.windows[task.id]!;
    if (!fixed.contains(task.id)) {
      check(
        task.recipe.needs.every(
          (need) => resources[need]!.any(window.lanes.contains),
        ),
        'Missing resource: ' + task.id,
      );
      for (final parent in taskParents(task, graph.dependencies)) {
        check(
          schedule.windows[parent]!.end <= window.start,
          'Dependency overlap: ' + task.id,
        );
      }
    }
    for (final other in schedule.windows.entries) {
      if (other.key == task.id ||
          other.value.lanes.every((lane) => !window.lanes.contains(lane)))
        continue;
      check(
        other.value.end <= window.start || window.end <= other.value.start,
        'Resource overlap',
      );
    }
  }
}

void main() {
  final features = <String, Set<String>>{
    'favorite': {'taste:light', 'method:steam', 'ingredient:ginger'},
    'similar': {'taste:light', 'method:steam', 'ingredient:fish'},
    'negative': {'taste:hot', 'method:fry', 'ingredient:pepper'},
    'undesired': {'taste:hot', 'method:fry', 'ingredient:beef'},
  };
  final cold = PreferenceRanker(
    features,
    favorites: {},
    lessLiked: {},
    cooked: {},
  );
  final trained = PreferenceRanker(
    features,
    favorites: {'favorite'},
    lessLiked: {'negative'},
    cooked: {},
  );
  final cookedOnly = PreferenceRanker(
    features,
    favorites: {},
    lessLiked: {},
    cooked: {'favorite': 1},
  );
  check(
    cold.score('similar') == 0 && cold.score('undesired') == 0,
    'Unseen dishes are not dislikes',
  );
  check(
    trained.score('similar') > trained.score('undesired'),
    'Learned similarities',
  );
  check(
    cookedOnly.score('similar') > cookedOnly.score('undesired'),
    'Completed meal adjusts similarities',
  );
  final restricted = MealBrief(
    scene: '家常',
    people: 3,
    count: 2,
    budgetCents: 1200,
    serveAt: DateTime(2026, 12, 8, 19),
    request: '番茄炒蛋',
    avoid: '虾',
    cooks: 1,
    burners: 1,
    hasWok: true,
    hasSteamer: false,
    hasRiceCooker: false,
    locked: {'egg'},
    favorites: {'shrimp', 'fish'},
    lessLiked: {'egg'},
  );
  final eligible = restricted.candidates();
  check(
    !eligible.any((dish) => {'shrimp', 'fish', 'rice'}.contains(dish.id)),
    'Hard filters precede ML',
  );
  check(
    shortlistRecipes(restricted, eligible, 25).first.id == 'egg',
    'Named dish stays pinned',
  );

  final names = {for (final dish in dishes) dish.id: dish};
  final four = [
    for (final id in ['egg', 'soup', 'broccoli', 'rice']) names[id]!,
  ];
  final eight = [
    for (final id in [
      'egg',
      'soup',
      'greens',
      'tofu',
      'chicken',
      'broccoli',
      'fish',
      'rice',
    ])
      names[id]!,
  ];
  final batch = buildTableCooking(brief(3, 4), four, {});
  final tomato = batch.tasks.singleWhere(
    (task) => task.recipe.title == '一起洗净番茄',
  );
  final restored = TableCooking.restore(
    jsonDecode(jsonEncode(batch.toJson())) as Map,
  );
  for (final id in ['egg-0', 'soup-0']) {
    check(
      restored.dependencies[id]!.contains(tomato.id),
      'Each cut step waits for washing',
    );
  }
  check(
    restored.batches[tomato.id]!.length == 2,
    'A distinct portion for each dish',
  );
  check(
    restored.instructions['egg-0']!.first.title.contains('切块') &&
        restored.instructions['soup-0']!.first.title.contains('切小块'),
    'Preserve different cuts',
  );
  final distinctMinutes = buildTableCooking(brief(3, 4), four, {'egg-0'});
  check(
    distinctMinutes.batches.isEmpty,
    'Confirmed prep omitted from grouping',
  );

  final recipes = [
    for (final (id, name, count) in [('one', '甲', 12.0), ('two', '乙', 24.0)])
      profiled(
        id,
        name,
        [
          RecipeAmount('番茄', quantity: 100, unit: '克'),
          RecipeAmount('蒜', quantity: count, unit: '克'),
          RecipeAmount('生抽', quantity: count, unit: 'mL', seasoning: true),
          RecipeAmount('香醋', quantity: count / 2, unit: 'mL', seasoning: true),
        ],
        [
          action('番茄洗净', '番茄洗净。', 2),
          action('蒜切末', '蒜切末。', 2),
          action('调碗汁', '碗汁：将生抽和香醋全部混合调匀。', 2),
          action('翻炒出锅', '按菜谱下锅', 7),
        ],
      ),
  ];
  final constructed = buildTableCooking(brief(3, 2), recipes, {});
  check(
    constructed.batches.length == 3 &&
        constructed.dependencies['one-0']!.length == 3,
    'Generic washing, mincing, identical sauce ratios and multi-parent dependencies',
  );
  check(
    !constructed.instructions['one-0']!.any((s) => s.title == '调碗汁'),
    'Shared instruction handled once',
  );

  final available = DateTime(2026, 12, 8, 17, 40);
  for (final meal in [(brief(3, 4), four), (brief(6, 8, cooks: 2), eight)]) {
    final (request, menu) = meal;
    final graph = buildTableCooking(request, menu, {});
    final resources = tableResources(request);
    final now = available.millisecondsSinceEpoch;
    final target = request.serveAt.millisecondsSinceEpoch;
    final original = buildTableCooking(request, menu, {}, legacy: true);
    for (final (label, candidate) in [
      ('legacy', original),
      ('shared', graph),
    ]) {
      final schedule = scheduleForServing(
        candidate.tasks,
        resources,
        now,
        target,
        dependencies: candidate.dependencies,
      );
      validate(candidate, schedule, resources);
      final first = schedule.windows.values
          .map((window) => window.start)
          .reduce(math.min);
      final busy = candidate.tasks
          .where((task) => task.recipe.needs.contains('cook'))
          .fold(0, (total, task) => total + task.recipe.minutes);
      final wait = candidate.tasks
          .where((task) => task.servingWindow != null)
          .fold(
            0,
            (total, task) =>
                total +
                (schedule.ready - schedule.windows[task.id]!.end) ~/ minuteMs,
          );
      print(
        'dishes=${menu.length} graph=$label grouped=${candidate.batches.length} handsOn=$busy '
        'elapsed=${(schedule.ready - first) ~/ minuteMs} totalDishWait=$wait late=${(schedule.ready - target) ~/ minuteMs}',
      );
    }
    final fixed = <String, ActualWindow>{
      'rice-1': (start: now, end: now + 41 * minuteMs, lanes: const ['电饭锅']),
    };
    final done = <String, ActualWindow>{
      'rice-0': (
        start: now - 4 * minuteMs,
        end: now,
        lanes: const ['备餐人 1', '电饭锅'],
      ),
    };
    final timings = <int>[], live = <int>[];
    for (var run = 0; run < 25; run++) {
      var watch = Stopwatch()..start();
      final plan = planTableForServing(request, menu, availableFrom: available);
      timings.add(watch.elapsedMicroseconds);
      check(plan.steps.isNotEmpty, 'Plan generated');
      watch = Stopwatch()..start();
      final replanned = scheduleForServing(
        graph.tasks,
        resources,
        now,
        target,
        done: done,
        active: fixed,
        thorough: false,
        dependencies: graph.dependencies,
      );
      live.add(watch.elapsedMicroseconds);
      check(
        replanned.windows['rice-1'] == fixed['rice-1'],
        'In-progress reservation unchanged',
      );
      check(
        replanned.windows['rice-0'] == done['rice-0'],
        'Completed reservation unchanged',
      );
      validate(
        graph,
        replanned,
        resources,
        fixed: {...fixed.keys, ...done.keys},
      );
    }
    timings.sort();
    live.sort();
    print(
      'dishes=${menu.length} plan_p95_ms=${timings[23] / 1000} replan_p95_ms=${live[23] / 1000}',
    );
  }

  for (final burners in [1, 2]) {
    final resources = tableResources(
      brief(3, 2, burners: burners, cooks: 2, woks: 2),
    );
    final target = DateTime(2026, 12, 8, 19).millisecondsSinceEpoch;
    final flat = mealTasks(recipes)
        .where((task) => task.servingWindow != null)
        .map(
          (task) => (
            id: task.id,
            dish: task.dish,
            previous: null as String?,
            recipe: task.recipe,
            servingWindow: task.servingWindow,
            advancePrep: false,
          ),
        )
        .toList();
    final schedule = scheduleForServing(
      flat,
      resources,
      target - 30 * minuteMs,
      target,
    );
    final a = schedule.windows[flat.first.id]!,
        b = schedule.windows[flat.last.id]!;
    check(
      (a.start < b.end && b.start < a.end) == (burners == 2),
      'Independent stove and work capacity',
    );
    final used = {'备餐人 1', '灶口 1', '炒锅'};
    final alternative = freeTaskLanes(
      flat.last,
      resources,
      used,
      used.toList(),
    );
    check(
      burners == 1
          ? alternative == null
          : alternative?.toSet().containsAll({'备餐人 2', '灶口 2', '炒锅 2'}) == true,
      'Starting can take another free tool when and only when the cook and stove both permit it',
    );
  }
}
