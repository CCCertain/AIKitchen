// 结构化需求意图 → 本地确定性筛选/整桌搭配基准。
//
// 用途：模拟大模型 /demo/requirement/parse 返回的 RequirementIntent，验证手机端
// 是否真的按结构化意图执行硬过滤、口味/食材召回、菜数与品类约束，而不是只验证 JSON 解析。
// 这里不联网、不调用模型；模型输出由用例中的 RequirementIntent 表示。
//
// 在 mobile/ 目录运行：
//   dart run tool/requirement_intent_benchmark.dart

import 'dart:io';

import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';
import 'package:zhiwei_kitchen/serving_plan.dart';
import 'package:zhiwei_kitchen/table_cooking.dart';

final _fish = RegExp(r'鱼(?!香|腥草|露)');
final _seafood = RegExp(r'虾|蟹|贝(?!贝南瓜)|蛤蜊|花甲|扇贝|生蚝|牡蛎|鱿鱼|章鱼|墨鱼|鱼(?!香|腥草|露)');
final _chicken = RegExp(r'鸡(?!蛋|精|粉|毛菜|腿菇)');
final _pork = RegExp(
  r'猪|五花肉|排骨|里脊|肉末|肉馅|瘦肉|培根|火腿|香肠|腊肉|叉烧|红烧肉|回锅肉|锅包肉|东坡肉|鱼香肉丝|咕噜肉',
);
final _allium = RegExp(r'葱|姜|蒜');
final _spicy = RegExp(r'麻辣|香辣|酸辣|水煮牛肉|干锅|辣|宫保|泡椒');
final _sweetSour = RegExp(r'糖醋|咕噜|酸甜|茄汁|番茄汁');
final _braised = RegExp(r'红烧|酱香|卤|照烧|焖');
final _light = RegExp(r'清淡|清蒸|清炒|白灼|凉拌|清爽|蒸');

String _dishText(Dish dish) => [
  dish.name,
  dish.kind,
  ...dish.tags,
  ...?dish.profile?.origins,
  dish.profile?.originalName ?? '',
  ...dish.ingredientNames,
  ...dish.amounts.map((item) => item.displayName),
].join(' ').toLowerCase();

Map<String, int> _tools() => {
  'wok': 1,
  'steamer': 1,
  'rice_cooker': 1,
  'oven': 1,
  'microwave': 1,
  'board': 1,
  'sink': 1,
  'prep_bowl': 1,
  'frying_pan': 1,
  'stockpot': 1,
  'air_fryer': 1,
  'pressure_cooker': 1,
  'blender': 1,
  'kettle': 1,
};

class _Case {
  const _Case(this.id, this.request, this.intent, this.check);
  final String id;
  final String request;
  final RequirementIntent intent;
  final String? Function(List<Dish> menu, MealBrief brief, List<Dish> pool)
  check;
}

final _cases = <_Case>[
  _Case(
    'soup-count',
    '三菜一汤',
    const RequirementIntent(
      people: 4,
      dishCount: 4,
      budgetCents: 20000,
      scene: '家常',
      mustHaveCourses: ['soup'],
    ),
    (menu, brief, pool) =>
        menu.length == 4 &&
            menu.any((dish) => dish.mealCourse == MealCourse.soup)
        ? null
        : '应为 4 道且含汤：${menu.map((d) => d.name).toList()}',
  ),
  _Case(
    'seafood-allergy',
    '海鲜过敏',
    const RequirementIntent(
      people: 4,
      dishCount: 3,
      budgetCents: 20000,
      excludeTerms: ['虾', '蟹', '贝', '鱼'],
    ),
    (menu, brief, pool) =>
        menu.any((dish) => _seafood.hasMatch(_dishText(dish)))
        ? '出现海鲜类菜：${menu.map((d) => d.name).toList()}'
        : null,
  ),
  _Case(
    'no-allium',
    '不吃葱姜蒜',
    const RequirementIntent(
      people: 4,
      dishCount: 3,
      budgetCents: 20000,
      excludeTerms: ['葱', '姜', '蒜'],
    ),
    (menu, brief, pool) => menu.any((dish) => _allium.hasMatch(_dishText(dish)))
        ? '出现葱姜蒜：${menu.map((d) => d.name).toList()}'
        : null,
  ),
  _Case(
    'no-pork',
    '不吃猪肉',
    const RequirementIntent(
      people: 4,
      dishCount: 3,
      budgetCents: 20000,
      excludeTerms: ['猪肉'],
    ),
    (menu, brief, pool) => menu.any((dish) => _pork.hasMatch(_dishText(dish)))
        ? '出现猪肉：${menu.map((d) => d.name).toList()}'
        : null,
  ),
  _Case(
    'no-chicken',
    '不吃鸡肉',
    const RequirementIntent(
      people: 4,
      dishCount: 3,
      budgetCents: 20000,
      excludeTerms: ['鸡肉'],
    ),
    (menu, brief, pool) {
      if (menu.any((dish) => _chicken.hasMatch(_dishText(dish)))) {
        return '出现鸡肉：${menu.map((d) => d.name).toList()}';
      }
      if (menu.any((dish) => _dishText(dish).contains('鸡蛋'))) return null;
      return null;
    },
  ),
  _Case(
    'sweet-sour',
    '想吃糖醋的',
    const RequirementIntent(
      people: 4,
      dishCount: 3,
      budgetCents: 20000,
      tastes: ['酸甜'],
      keywords: ['糖醋'],
    ),
    (menu, brief, pool) =>
        menu.any(
          (dish) =>
              _sweetSour.hasMatch(_dishText(dish)) ||
              recipeTastes(dish).contains('酸甜'),
        )
        ? null
        : '没有糖醋/酸甜菜：${menu.map((d) => d.name).toList()}',
  ),
  _Case(
    'braised',
    '想吃红烧的',
    const RequirementIntent(
      people: 4,
      dishCount: 3,
      budgetCents: 20000,
      tastes: ['酱香'],
      keywords: ['红烧'],
    ),
    (menu, brief, pool) =>
        menu.any(
          (dish) =>
              _braised.hasMatch(_dishText(dish)) ||
              recipeTastes(dish).contains('酱香'),
        )
        ? null
        : '没有红烧/酱香菜：${menu.map((d) => d.name).toList()}',
  ),
  _Case(
    'fish',
    '想吃鱼',
    const RequirementIntent(
      people: 4,
      dishCount: 3,
      budgetCents: 20000,
      includeIngredients: ['鱼'],
    ),
    (menu, brief, pool) => menu.any((dish) => _fish.hasMatch(_dishText(dish)))
        ? null
        : '没有鱼菜：${menu.map((d) => d.name).toList()}',
  ),
  _Case(
    'mild-spicy',
    '微辣但不要太辣',
    const RequirementIntent(
      people: 4,
      dishCount: 3,
      budgetCents: 20000,
      spiceLevel: 'mild',
    ),
    (menu, brief, pool) => menu.any((dish) => _spicy.hasMatch(_dishText(dish)))
        ? null
        : '没有辣菜：${menu.map((d) => d.name).toList()}',
  ),
  _Case(
    'more-vegetables',
    '多来点蔬菜，三菜一汤',
    const RequirementIntent(
      people: 4,
      dishCount: 4,
      budgetCents: 20000,
      mustHaveCourses: ['soup', 'vegetable'],
      minVegetables: 2,
    ),
    (menu, brief, pool) {
      final vegetables = menu
          .where((dish) => dish.tableRole == TableRole.vegetable)
          .length;
      final soup = menu.any((dish) => dish.mealCourse == MealCourse.soup);
      return menu.length == 4 && vegetables >= 2 && soup
          ? null
          : '菜数/蔬菜/汤不满足（菜=$vegetables 汤=$soup）：${menu.map((d) => d.name).toList()}';
    },
  ),
  _Case(
    'vegan',
    '全素',
    const RequirementIntent(
      people: 4,
      dishCount: 3,
      budgetCents: 20000,
      vegan: true,
      meatless: true,
    ),
    (menu, brief, pool) =>
        menu.any(
          (dish) =>
              dish.containsAnimalFlesh ||
              dish.usesUnverifiedStock ||
              dish.containsEggOrDairy,
        )
        ? '出现动物性或蛋奶食材：${menu.map((d) => d.name).toList()}'
        : null,
  ),
  _Case(
    'light',
    '清淡少油',
    const RequirementIntent(
      people: 4,
      dishCount: 3,
      budgetCents: 20000,
      goal: '清淡',
      tastes: ['清淡'],
    ),
    (menu, brief, pool) {
      final lightCount = menu
          .where((dish) => _light.hasMatch(_dishText(dish)))
          .length;
      final spicyCount = menu
          .where((dish) => _spicy.hasMatch(_dishText(dish)))
          .length;
      return lightCount >= 1 && spicyCount == 0
          ? null
          : '清淡菜=$lightCount 辣菜=$spicyCount：${menu.map((d) => d.name).toList()}';
    },
  ),
];

void main() {
  final catalog = readRecipeData(
    File(recipeDataAsset).readAsStringSync(),
    localization: File(recipeLocalizationAsset).readAsStringSync(),
  );
  installRecipeData(catalog);
  try {
    final from = DateTime.parse('2026-12-22T17:00:00');
    var passed = 0;
    var schedulePassed = 0;
    final failures = <String>[];
    for (final testCase in _cases) {
      final count = testCase.intent.dishCount ?? 3;
      final brief = MealBrief(
        scene: testCase.intent.scene ?? '家常',
        people: testCase.intent.people ?? 4,
        count: count,
        budgetCents: testCase.intent.budgetCents ?? 20000,
        serveAt: from.add(const Duration(minutes: 180)),
        request: testCase.request,
        avoid: '',
        cooks: 2,
        burners: 2,
        hasWok: true,
        hasSteamer: true,
        hasRiceCooker: true,
        hasOven: true,
        hasMicrowave: true,
        toolQuantities: _tools(),
        goal: testCase.intent.goal ?? '',
        skill: testCase.intent.skill ?? '',
        intent: testCase.intent,
      );
      final pool = brief.candidates(
        requirePrices: testCase.intent.budgetCents != null,
      );
      String? error;
      List<Dish> menu = const [];
      try {
        menu = chooseMenu(brief, pool);
        error = testCase.check(menu, brief, pool);
        if (error == null) {
          final plan = planTableForServing(
            brief,
            menu,
            availableFrom: from,
            portionBases: const {},
            cookSkills: const {},
          );
          final feasible = plan.status == ServingStatus.feasible;
          if (feasible) schedulePassed++;
          stdout.writeln(
            'PASS ${testCase.id} | 菜数=${menu.length} | 排程=${feasible ? '可行' : plan.status.name} '
            '| ${menu.map((d) => d.name).join('、')}',
          );
        }
      } on MealProblem catch (caught) {
        error = caught.message;
      }
      if (error == null) {
        passed++;
      } else {
        failures.add('${testCase.id} | ${testCase.request} | $error');
        stdout.writeln('FAIL ${testCase.id} | $error');
      }
    }
    stdout.writeln(
      '\n=== 结构化需求意图基准 ===\n'
      'cases=${_cases.length} 通过=$passed/${_cases.length} 排程可行=$schedulePassed/${_cases.length}',
    );
    if (failures.isNotEmpty) {
      stdout.writeln('\n--- 失败用例 ---');
      for (final line in failures) {
        stdout.writeln(line);
      }
    }
  } finally {
    installRecipeData(const []);
  }
}
