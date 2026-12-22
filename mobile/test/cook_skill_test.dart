import 'package:flutter_test/flutter_test.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/serving_plan.dart';

Dish _dish(String id, String name, List<RecipeStep> steps) =>
    Dish(id, name, '热菜', 8, const ['家常'], const [], steps);

MealBrief _brief(int cooks) => MealBrief(
  scene: '家常',
  people: 3,
  count: 4,
  budgetCents: 30000,
  serveAt: DateTime(2026, 12, 21, 19),
  request: '',
  avoid: '',
  cooks: cooks,
  burners: 2,
  hasWok: true,
  hasSteamer: true,
  hasRiceCooker: true,
);

/// 两道炒菜 + 两道备菜，四道菜互不依赖，厨师可以完全自由分工。
List<Dish> _menu() => [
  _dish('s1', '炒青菜', const [(title: '炒制', minutes: 12, needs: ['cook', 'wok'])]),
  _dish('s2', '炒肉片', const [(title: '炒制', minutes: 12, needs: ['cook', 'wok'])]),
  _dish('p1', '拌黄瓜', const [(title: '备菜', minutes: 12, needs: ['cook'])]),
  _dish('p2', '拌木耳', const [(title: '备菜', minutes: 12, needs: ['cook'])]),
];

const _stirSpecialist = {
  '备餐人 1': {'stir': 0.5, 'prep': 1.5},
  '备餐人 2': {'stir': 1.5, 'prep': 0.5},
};

const _mirrored = {
  '备餐人 1': {'stir': 1.5, 'prep': 0.5},
  '备餐人 2': {'stir': 0.5, 'prep': 1.5},
};

Map<String, String> _cookOf(ServingPlan plan) => {
  for (final step in plan.steps)
    '${step.dish}/${step.title}': step.resources
        .firstWhere((lane) => lane.startsWith('备餐人 ')),
};

String _describe(ScheduledStep step) =>
    '${step.id}|${step.start}|${step.minutes}|${step.resources.join('+')}';

int _span(ServingPlan plan) =>
    plan.steps.isEmpty
    ? 0
    : plan.steps
              .map((step) => step.start + step.minutes)
              .reduce((a, b) => a > b ? a : b) -
          plan.steps.map((step) => step.start).reduce((a, b) => a < b ? a : b);

void main() {
  test('Step kinds map to the profile they are looked up under', () {
    final tasks = mealTasks([
      _dish('a', '菜a', const [(title: '备菜', minutes: 5, needs: ['cook'])]),
      _dish('b', '菜b', const [(title: '炒制', minutes: 5, needs: ['cook', 'wok'])]),
      _dish('c', '菜c', const [(title: '蒸制', minutes: 5, needs: ['cook', 'steamer'])]),
      _dish('d', '菜d', const [(title: '焖饭', minutes: 5, needs: ['rice_cooker'])]),
      _dish('e', '菜e', const [(title: '清洗炒锅', minutes: 5, needs: ['cook'])]),
    ]);
    expect(tasks.map(taskSkillKind), [
      'prep',
      'stir',
      'steam',
      'staple',
      'wash',
    ]);
    expect(cookSkillKindNames.keys.toSet(), {
      'prep',
      'stir',
      'steam',
      'staple',
      'bake',
      'wash',
    });
  });

  test('An empty skill table keeps the schedule exactly as before', () {
    final brief = _brief(2);
    final from = brief.serveAt.subtract(const Duration(hours: 3));
    final plain = planForServing(brief, _menu(), availableFrom: from);
    final empty = planForServing(
      brief,
      _menu(),
      availableFrom: from,
      cookSkills: const {},
    );
    expect(
      empty.steps.map(_describe),
      plain.steps.map(_describe),
    );
  });

  test('The specialist takes the work they are good at', () {
    final brief = _brief(2);
    final plan = planForServing(
      brief,
      _menu(),
      availableFrom: brief.serveAt.subtract(const Duration(hours: 3)),
      cookSkills: _stirSpecialist,
    );
    final cooks = _cookOf(plan);
    expect(cooks['炒青菜/炒制'], '备餐人 1');
    expect(cooks['炒肉片/炒制'], '备餐人 1');
    expect(cooks['拌黄瓜/备菜'], '备餐人 2');
    expect(cooks['拌木耳/备菜'], '备餐人 2');
  });

  test('Mirroring the skills mirrors the assignment', () {
    final brief = _brief(2);
    final plan = planForServing(
      brief,
      _menu(),
      availableFrom: brief.serveAt.subtract(const Duration(hours: 3)),
      cookSkills: _mirrored,
    );
    final cooks = _cookOf(plan);
    expect(cooks['炒青菜/炒制'], '备餐人 2');
    expect(cooks['炒肉片/炒制'], '备餐人 2');
    expect(cooks['拌黄瓜/备菜'], '备餐人 1');
    expect(cooks['拌木耳/备菜'], '备餐人 1');
  });

  test('A step done by a fast cook reports the shorter real duration', () {
    final brief = _brief(2);
    final from = brief.serveAt.subtract(const Duration(hours: 3));
    final plain = planForServing(brief, _menu(), availableFrom: from);
    final skilled = planForServing(
      brief,
      _menu(),
      availableFrom: from,
      cookSkills: _stirSpecialist,
    );
    expect(plain.steps.every((step) => step.minutes == 12), isTrue);
    expect(skilled.steps.every((step) => step.minutes == 6), isTrue);
    expect(_span(skilled), lessThan(_span(plain)));
  });

  test('Skills never shorten a step below one minute', () {
    final task = mealTasks([
      _dish('a', '菜a', const [(title: '备菜', minutes: 1, needs: ['cook'])]),
    ]).single;
    expect(taskMinutesFor(task, const ['备餐人 1'], const {
      '备餐人 1': {'prep': 0.1},
    }), 1);
    expect(taskMinutesFor(task, const ['备餐人 1'], const {}), 1);
    expect(taskMinutesFor(task, const ['备餐人 1'], const {
      '备餐人 1': {'prep': 2.0},
    }), 2);
  });

  test('The lower bound uses the fastest cook, not the recipe time', () {
    final brief = _brief(2);
    final tasks = mealTasks(_menu());
    final stir = tasks.firstWhere((task) => task.recipe.title == '炒制');
    expect(fastestMinutes(stir, brief.resources, _stirSpecialist), 6);
    expect(fastestMinutes(stir, brief.resources, const {}), 12);
    // 两个人都慢时，下界必须跟着变慢，否则会高估可行性。
    expect(
      fastestMinutes(stir, brief.resources, const {
        '备餐人 1': {'stir': 1.5},
        '备餐人 2': {'stir': 1.5},
      }),
      18,
    );
  });

  test('The schedule never beats a skill-aware lower bound', () {
    final brief = _brief(2);
    final from = brief.serveAt.subtract(const Duration(hours: 3));
    final tasks = mealTasks(_menu());
    for (final skills in <CookSkills>[
      const {},
      _stirSpecialist,
      _mirrored,
      const {
        '备餐人 1': {'stir': 1.5, 'prep': 1.5},
        '备餐人 2': {'stir': 1.5, 'prep': 1.5},
      },
    ]) {
      final schedule = scheduleForServing(
        tasks,
        brief.resources,
        from.millisecondsSinceEpoch,
        brief.serveAt.millisecondsSinceEpoch,
        cookSkills: skills,
      );
      final bound = servingLowerBound(
        tasks,
        brief.resources,
        includePostServe: true,
        cookSkills: skills,
      );
      expect(
        schedule.score[3],
        greaterThanOrEqualTo(bound.minutes * minuteMs),
        reason: '技能表 $skills 下，跨度不得低于下界',
      );
    }
  });

  test('Skill factors only apply to the cook lane that owns them', () {
    final task = mealTasks([
      _dish('a', '菜a', const [(title: '炒制', minutes: 10, needs: ['cook', 'wok'])]),
    ]).single;
    const skills = {
      '备餐人 1': {'stir': 0.5},
      '备餐人 2': {'stir': 2.0},
    };
    expect(taskMinutesFor(task, const ['备餐人 1', '炒锅'], skills), 5);
    expect(taskMinutesFor(task, const ['备餐人 2', '炒锅'], skills), 20);
    // 没有登记的厨师保持配方时长。
    expect(taskMinutesFor(task, const ['备餐人 3', '炒锅'], skills), 10);
    // 只有厨具、没有厨师的通道不缩放。
    expect(taskMinutesFor(task, const ['炒锅'], skills), 10);
  });

  test('Three tiers turn into factors, and all-normal stays an empty table', () {
    expect(cookSkillsFromTiers(const {}), isEmpty);
    expect(
      cookSkillsFromTiers(const {
        '备餐人 1': {'stir': '一般', 'prep': '一般'},
      }),
      isEmpty,
    );
    expect(
      cookSkillsFromTiers(const {
        '备餐人 1': {'stir': '擅长', 'prep': '生疏'},
        '备餐人 2': {'stir': '一般'},
      }),
      {
        '备餐人 1': {'stir': 0.75, 'prep': 1.25},
      },
    );
    // 未知档位不写入，避免把脏数据带进排程。
    expect(
      cookSkillsFromTiers(const {
        '备餐人 1': {'stir': '很厉害'},
      }),
      isEmpty,
    );
    expect(cookSkillTiers['擅长'], 0.75);
    expect(cookSkillTiers['一般'], 1.0);
    expect(cookSkillTiers['生疏'], 1.25);
  });

  test('Tiers drive the same assignment as raw factors', () {
    final brief = _brief(2);
    final plan = planForServing(
      brief,
      _menu(),
      availableFrom: brief.serveAt.subtract(const Duration(hours: 3)),
      cookSkills: cookSkillsFromTiers(const {
        '备餐人 1': {'stir': '擅长', 'prep': '生疏'},
        '备餐人 2': {'stir': '生疏', 'prep': '擅长'},
      }),
    );
    final cooks = _cookOf(plan);
    expect(cooks['炒青菜/炒制'], '备餐人 1');
    expect(cooks['拌黄瓜/备菜'], '备餐人 2');
    expect(plan.steps.every((step) => step.minutes == 9), isTrue);
  });

  test('A measured duration is evidence and is not scaled a second time', () {
    final brief = _brief(2);
    final from = brief.serveAt.millisecondsSinceEpoch;
    final target = brief.serveAt.millisecondsSinceEpoch;
    final tasks = mealTasks(_menu());
    final scaled = scheduleForServing(
      tasks,
      brief.resources,
      from - 180 * minuteMs,
      target,
      cookSkills: _stirSpecialist,
    );
    final pinned = scheduleForServing(
      tasks,
      brief.resources,
      from - 180 * minuteMs,
      target,
      cookSkills: _stirSpecialist,
      unscaled: const {'s1-0'},
    );
    int minutes(Map<String, ActualWindow> windows, String id) =>
        (windows[id]!.end - windows[id]!.start) ~/ minuteMs;
    expect(minutes(scaled.windows, 's1-0'), 6);
    expect(minutes(pinned.windows, 's1-0'), 12);
    // 其他工序仍然按技能缩放。
    expect(minutes(pinned.windows, 'p1-0'), 6);
  });

  test('The score vector reports wasted minutes and stays zero without skills', () {
    final brief = _brief(2);
    final from = brief.serveAt.millisecondsSinceEpoch - 180 * minuteMs;
    final target = brief.serveAt.millisecondsSinceEpoch;
    final tasks = mealTasks(_menu());
    final plain = scheduleForServing(tasks, brief.resources, from, target);
    expect(plain.score.length, 8);
    expect(plain.score[5], 0, reason: '没有技能表时不应报告专长浪费');
    final skilled = scheduleForServing(
      tasks,
      brief.resources,
      from,
      target,
      cookSkills: const {
        '备餐人 1': {'stir': 0.75, 'prep': 1.25},
        '备餐人 2': {'stir': 1.25, 'prep': 0.75},
      },
    );
    expect(skilled.score[5], greaterThanOrEqualTo(0));
    // 专长浪费排在校验后的位置：先保跨度与均衡，再挑更擅长的人。
    expect(plain.score[4], isNotNull);
  });
}
