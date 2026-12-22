// 本地语义输入 → 推荐菜谱基准与评分。
//
// 在 mobile/ 目录运行：
//   dart run tool/menu_semantic_benchmark.dart
//
// 范围：端侧本地规则/排序/整桌约束（不调用大模型 API），用于回答两个问题：
//   1. 用户给出不同语义输入时，本地引擎实际会端出什么菜？
//   2. 本地引擎在硬约束、意图理解、餐桌结构、多样性、排程可行性五方面各得多少分？
//
// 评分（总分 100）：
//   硬约束 30 分：菜数、预算、候选池归属、忌口/素食、主料不重复、保留菜、厨具可用。
//                任何一条不满足则整例记 0 分。
//   语义意图 25 分：用例显式声明的期望（想吃辣/不辣、清淡、素食、口味、食材、快捷等）
//                  按通过条数比例给分。
//   餐桌结构 15 分：mixPenalty 归零 10 分 + 核心菜类覆盖比例 5 分。
//   多样性   15 分：菜类/角色丰富度 7.5 分 + 非调味主料不重复 7.5 分。
//   排程可行 15 分：本地整桌排程 feasible=15、unresolved=7.5、infeasible=0。
//
// 注：默认 2 位备餐人、2 个灶口、全厨具、120 分钟可开工时间；
// 用例可单独覆盖这些值。预算类用例启用 requirePrices，与实际 App 口径一致。

import 'dart:io';
import 'dart:math' as math;

import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';
import 'package:zhiwei_kitchen/serving_plan.dart';
import 'package:zhiwei_kitchen/table_cooking.dart';

const _baseTime = '2026-12-22T17:00:00';

class _Scenario {
  const _Scenario(
    this.id,
    this.category,
    this.request, {
    this.avoid = '',
    this.savedTaste = '',
    this.goal = '',
    this.skill = '',
    this.scene = '家常',
    this.people = 4,
    this.count,
    this.budgetCents,
    this.explicitBudget = false,
    this.availableMinutes = 120,
    this.inventory = const {},
    this.locked = const {},
    this.recentSuggestions = const {},
    this.historyTastes = const {},
    this.expectSpicy,
    this.expectLight = false,
    this.expectVegan = false,
    this.expectMeatless = false,
    this.expectNoStaple = false,
    this.expectTastes = const {},
    this.expectFoodAny = const [],
    this.expectKeywordsAny = const [],
    this.expectDishIds = const {},
    this.expectExcludedTerms = const {},
    this.expectQuick = false,
    this.expectMealIdeas = false,
    this.expectCount,
    this.expectMinCount,
    this.expectSoup = false,
    this.minVegetables,
    this.expectReject = false,
    this.maxRecentOverlap,
    this.failNote,
  });

  final String id;
  final String category;
  final String request;
  final String avoid;
  final String savedTaste;
  final String goal;
  final String skill;
  final String scene;
  final int people;
  final int? count;
  final int? budgetCents;
  final bool explicitBudget;
  final int availableMinutes;
  final Set<String> inventory;
  final Set<String> locked;
  final Set<String> recentSuggestions;
  final Map<String, int> historyTastes;
  final bool? expectSpicy;
  final bool expectLight;
  final bool expectVegan;
  final bool expectMeatless;
  final bool expectNoStaple;
  final Set<String> expectTastes;
  final List<String> expectFoodAny;
  final List<String> expectKeywordsAny;
  final Set<String> expectDishIds;
  final Set<String> expectExcludedTerms;
  final bool expectQuick;
  final bool expectMealIdeas;
  final int? expectCount;
  final int? expectMinCount;
  final bool expectSoup;
  final int? minVegetables;
  final bool expectReject;
  final int? maxRecentOverlap;
  final String? failNote;
}

final _spicy = RegExp(r'辣|麻辣|香辣|酸辣|水煮牛肉|干锅');
final _light = RegExp(r'清淡|清蒸|清炒|白灼|水煮青菜|清爽|凉拌|沙拉|蒸');
final _heavy = RegExp(r'麻辣|香辣|干锅|油炸|糖醋|红油|红烧|辣');

String _dishText(Dish dish) => [
  dish.name,
  ...dish.tags,
  ...?dish.profile?.origins,
  if (dish.profile?.originalName case final String name) name,
  ...dish.ingredientNames,
  ...dish.amounts.map((item) => item.displayName),
].join(' ').toLowerCase();

String _menuText(List<Dish> menu) =>
    menu.map(_dishText).join(' ').toLowerCase();

class _ScoreRow {
  _ScoreRow({
    required this.scenario,
    required this.menu,
    required this.count,
    required this.hardErrors,
    required this.intentPassed,
    required this.intentTotal,
    required this.intentDetails,
    required this.structureScore,
    required this.diversityScore,
    required this.scheduleScore,
    required this.total,
    required this.rejected,
    required this.rejectMessage,
    required this.extraNote,
  });

  final _Scenario scenario;
  final List<Dish> menu;
  final int count;
  final List<String> hardErrors;
  final int intentPassed;
  final int intentTotal;
  final List<(String, bool)> intentDetails;
  final double structureScore;
  final double diversityScore;
  final double scheduleScore;
  final double total;
  final bool rejected;
  final String rejectMessage;
  final String extraNote;

  bool get hardPass => hardErrors.isEmpty;
}

final _scenarios = <_Scenario>[
  // ================= 辣味肯定 =================
  _Scenario('spicy-1', '辣味肯定', '想吃辣一点', count: 3, expectSpicy: true),
  _Scenario('spicy-2', '辣味肯定', '来点麻辣的，下饭', count: 3, expectSpicy: true),
  _Scenario('spicy-3', '辣味肯定', '无辣不欢', count: 3, expectSpicy: true),
  _Scenario(
    'spicy-4',
    '辣味肯定',
    '口味偏辣，朋友小聚',
    scene: '朋友小聚',
    count: 3,
    expectSpicy: true,
  ),
  _Scenario('spicy-5', '辣味肯定', '微辣就好', count: 3, expectSpicy: true),
  _Scenario(
    'spicy-6',
    '辣味肯定',
    '要酸辣的',
    count: 3,
    expectSpicy: true,
    expectTastes: {'酸辣'},
  ),
  // ================= 辣味否定 =================
  _Scenario('nose-spe-1', '辣味否定', '不想吃辣', count: 3, expectSpicy: false),
  _Scenario('nose-spe-2', '辣味否定', '不要麻辣', count: 3, expectSpicy: false),
  _Scenario('nose-spe-3', '辣味否定', '别放辣味', count: 3, expectSpicy: false),
  _Scenario('nose-spe-4', '辣味否定', '不要太辣', count: 3, expectSpicy: false),
  _Scenario('nose-spe-5', '辣味否定', '孩子吃，不辣', count: 3, expectSpicy: false),
  _Scenario('nose-spe-6', '辣味否定', '忌口酸辣', count: 3, expectSpicy: false),
  _Scenario('nose-spe-7', '辣味否定', '不要辣，也忌麻辣', count: 3, expectSpicy: false),
  // ================= 清淡 =================
  _Scenario('light-1', '清淡', '清淡一点，少油少盐', count: 3, expectLight: true),
  _Scenario('light-2', '清淡', '想吃清爽的', count: 3, expectLight: true),
  _Scenario('light-3', '清淡', '口味淡一些', count: 3, expectLight: true),
  _Scenario('light-4', '清淡', '今天想吃健康一点，少油', count: 3, expectLight: true),
  // ================= 素食 / 忌口 =================
  _Scenario(
    'diet-1',
    '素食忌口',
    '全素，三个人吃',
    people: 3,
    count: 3,
    expectVegan: true,
  ),
  _Scenario(
    'diet-2',
    '素食忌口',
    '今天吃素，不吃肉',
    count: 3,
    expectMeatless: true,
  ),
  _Scenario('diet-3', '素食忌口', '不吃辣，也不吃牛肉', count: 3, expectSpicy: false),
  _Scenario(
    'diet-4',
    '素食忌口',
    '鱼过敏',
    count: 3,
    expectExcludedTerms: {'鱼'},
  ),
  _Scenario(
    'diet-5',
    '素食忌口',
    '忌花生',
    count: 3,
    expectExcludedTerms: {'花生'},
  ),
  _Scenario(
    'diet-6',
    '素食忌口',
    '不吃葱姜蒜',
    count: 3,
    expectExcludedTerms: {'葱', '姜', '蒜'},
  ),
  _Scenario('diet-7', '素食忌口', '不吃主食', count: 3, expectNoStaple: true),
  _Scenario(
    'diet-8',
    '素食忌口',
    '海鲜过敏',
    count: 3,
    expectExcludedTerms: {'虾', '鱼'},
  ),
  _Scenario(
    'diet-9',
    '素食忌口',
    '只吃素菜，不吃肉',
    count: 3,
    expectMeatless: true,
  ),
  _Scenario(
    'diet-10',
    '素食忌口',
    '不吃猪肉',
    count: 3,
    expectExcludedTerms: {'猪'},
  ),
  _Scenario(
    'diet-11',
    '素食忌口',
    '不吃鸡肉',
    count: 3,
    expectExcludedTerms: {'鸡'},
  ),
  // ================= 餐桌结构语义 =================
  _Scenario(
    'course-1',
    '餐桌结构',
    '想喝汤，三菜一汤',
    count: 4,
    expectSoup: true,
    expectCount: 4,
  ),
  _Scenario(
    'course-2',
    '餐桌结构',
    '多来点蔬菜，三菜一汤',
    count: 4,
    minVegetables: 2,
    expectCount: 4,
  ),
  // ================= 场景 / 数量 / 预算 =================
  _Scenario(
    'scene-1',
    '桌数预算',
    '一家四口晚饭，三菜一汤，预算120元',
    people: 4,
    explicitBudget: true,
    budgetCents: 12000,
    expectCount: 4,
  ),
  _Scenario(
    'scene-2',
    '桌数预算',
    '两个人吃，三道菜，预算50元',
    people: 2,
    explicitBudget: true,
    budgetCents: 5000,
    expectCount: 3,
  ),
  _Scenario(
    'scene-3',
    '桌数预算',
    '朋友小聚，六个人，预算150元',
    scene: '朋友小聚',
    people: 6,
    explicitBudget: true,
    budgetCents: 15000,
    expectMinCount: 6,
  ),
  _Scenario(
    'scene-4',
    '桌数预算',
    '正式招待，预算300元，六道菜',
    scene: '正式招待',
    explicitBudget: true,
    budgetCents: 30000,
    expectCount: 6,
  ),
  _Scenario(
    'scene-5',
    '桌数预算',
    '八个人，八道菜，预算200元',
    people: 8,
    explicitBudget: true,
    budgetCents: 20000,
    expectCount: 8,
  ),
  _Scenario(
    'scene-6',
    '桌数预算',
    '两个人，两道菜，预算30元',
    people: 2,
    explicitBudget: true,
    budgetCents: 3000,
    expectCount: 2,
  ),
  // ================= 口味 / 菜系 / 食材 =================
  _Scenario(
    'taste-1',
    '口味食材',
    '想吃糖醋的',
    count: 3,
    expectTastes: {'酸甜'},
  ),
  _Scenario(
    'taste-2',
    '口味食材',
    '来点咖喱',
    count: 3,
    expectTastes: {'咖喱'},
  ),
  _Scenario(
    'taste-3',
    '口味食材',
    '想吃蒜蓉的',
    count: 3,
    expectTastes: {'蒜香'},
    expectKeywordsAny: ['蒜蓉', '蒜香', '蒜泥'],
  ),
  _Scenario(
    'taste-4',
    '口味食材',
    '想吃红烧的',
    count: 3,
    expectTastes: {'酱香'},
  ),
  _Scenario(
    'taste-5',
    '口味食材',
    '想吃川菜',
    count: 3,
    expectKeywordsAny: ['川菜', '四川', '麻辣', '宫保', '回锅', '川味'],
  ),
  _Scenario(
    'taste-6',
    '口味食材',
    '来点日式料理',
    count: 3,
    expectKeywordsAny: ['日式', '日本', '味噌', '寿司', '照烧', 'teriyaki', '日料'],
  ),
  _Scenario(
    'taste-7',
    '口味食材',
    '冰箱有鸡肉和土豆，推荐几道',
    count: 3,
    inventory: {'鸡肉', '土豆'},
    expectFoodAny: ['鸡', '土豆', '马铃薯'],
  ),
  _Scenario(
    'taste-8',
    '口味食材',
    '想吃鱼',
    count: 3,
    expectFoodAny: ['鱼'],
  ),
  // ================= 饮食目标 / 便捷度 =================
  _Scenario(
    'goal-1',
    '目标便捷',
    '减脂餐，清淡低脂',
    goal: '减脂',
    count: 3,
    expectLight: true,
  ),
  _Scenario(
    'goal-2',
    '目标便捷',
    '来几道快手菜',
    count: 3,
    availableMinutes: 45,
    expectQuick: true,
  ),
  _Scenario(
    'goal-3',
    '目标便捷',
    '简单点，越快越好',
    skill: '轻松',
    count: 3,
    availableMinutes: 45,
    expectQuick: true,
  ),
  _Scenario(
    'goal-4',
    '目标便捷',
    '晚上不知道吃什么，随便推荐',
    count: 3,
    expectMealIdeas: true,
  ),
  // ================= 偏好 / 锁定 / 优先级 =================
  _Scenario(
    'pref-1',
    '偏好优先级',
    '',
    savedTaste: '较辣',
    count: 3,
    expectSpicy: true,
  ),
  _Scenario(
    'pref-2',
    '偏好优先级',
    '想吃辣',
    savedTaste: '不辣',
    count: 3,
    expectSpicy: true,
  ),
  _Scenario(
    'pref-3',
    '偏好优先级',
    '不要辣',
    savedTaste: '较辣',
    count: 3,
    expectSpicy: false,
  ),
  _Scenario(
    'pref-3b',
    '偏好优先级',
    '',
    avoid: '辣',
    count: 3,
    expectSpicy: false,
  ),
  _Scenario(
    'pref-4',
    '偏好优先级',
    '家常菜',
    count: 3,
    locked: {'rice'},
    expectDishIds: {'rice'},
  ),
  _Scenario(
    'pref-5',
    '偏好优先级',
    '不要辣',
    count: 3,
    locked: {'kung_pao'},
    expectReject: true,
    failNote: '保留的宫保鸡丁（辣）与忌辣冲突，应明确拒绝',
  ),
  _Scenario(
    'pref-6',
    '偏好优先级',
    '家常菜',
    count: 3,
    recentSuggestions: {'rice', 'egg', 'broccoli'},
    maxRecentOverlap: 1,
  ),
  _Scenario(
    'pref-7',
    '偏好优先级',
    '',
    count: 3,
    historyTastes: {'清淡': 3},
    expectLight: true,
  ),
  // ================= 对抗性语义 =================
  _Scenario(
    'adv-1',
    '对抗语义',
    '微辣但不要太辣',
    count: 3,
    expectSpicy: true,
    failNote: '“微辣”表示要辣度但不要太重，不应被简单当成完全忌辣',
  ),
  _Scenario(
    'adv-2',
    '对抗语义',
    '全素，三菜一汤',
    count: 4,
    expectVegan: true,
    expectCount: 4,
  ),
  _Scenario(
    'adv-3',
    '对抗语义',
    '不要葱姜蒜，其他都可以',
    count: 3,
    expectExcludedTerms: {'葱', '姜', '蒜'},
    failNote: '候选若被过滤为空，应给出可执行提示而不是崩溃',
  ),
];

Map<String, int> _defaultTools() => {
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

MealBrief _makeBrief(
  _Scenario scenario,
  int count,
  DateTime from,
) => MealBrief(
  scene: scenario.scene,
  people: scenario.people,
  count: count,
  budgetCents: scenario.budgetCents ?? scenario.people * 4000,
  serveAt: from.add(Duration(minutes: scenario.availableMinutes)),
  request: scenario.request,
  avoid: scenario.avoid,
  cooks: 2,
  burners: 2,
  hasWok: true,
  hasSteamer: true,
  hasRiceCooker: true,
  hasOven: true,
  hasMicrowave: true,
  toolQuantities: _defaultTools(),
  inventory: scenario.inventory,
  locked: scenario.locked,
  favorites: const {},
  lessLiked: const {},
  recentSuggestions: scenario.recentSuggestions,
  historyTastes: scenario.historyTastes,
  goal: scenario.goal,
  skill: scenario.skill,
  savedTaste: scenario.savedTaste,
);

({List<Dish> menu, MealBrief brief, int count}) _choose(_Scenario scenario, DateTime from) {
  final requestedCount = recipeRequest(scenario.request).requestedCount;
  final fixed = scenario.count ?? requestedCount;
  final preferred = fixed ??
      (scenario.people + 1 + (scenario.scene == '朋友小聚' || scenario.scene == '正式招待' ? 1 : 0))
          .clamp(1, 8);
  final floor = math.max(1, scenario.locked.length);
  Object? lastError;
  for (var count = preferred; count >= floor; count--) {
    if (fixed != null && count != fixed) break;
    final brief = _makeBrief(scenario, count, from);
    final pool = brief.candidates(requirePrices: scenario.explicitBudget);
    try {
      return (
        menu: chooseMenu(brief, pool),
        brief: brief,
        count: count,
      );
    } on MealProblem catch (error) {
      lastError = error;
      if (fixed != null) rethrow;
    }
  }
  throw lastError ?? const MealProblem('没有选出菜单');
}

List<String> _hardErrors(
  MealBrief brief,
  List<Dish> pool,
  List<Dish> menu, {
  required bool requirePrices,
}) {
  final errors = <String>[];
  final poolIds = pool.map((dish) => dish.id).toSet();
  if (menu.length != brief.count) {
    errors.add('菜数 ${menu.length} != ${brief.count}');
  }
  if (menu.map((dish) => dish.id).toSet().length != menu.length) {
    errors.add('出现重复菜');
  }
  if (menu.map((dish) => dish.family).toSet().length != menu.length) {
    errors.add('出现重复主料');
  }
  for (final dish in menu) {
    if (!poolIds.contains(dish.id)) errors.add('不在候选池: ${dish.name}');
    if (requirePrices && !dish.hasPrice) errors.add('预算口径缺价格: ${dish.name}');
    final cost = dish.costCents(brief.people);
    if (cost > brief.budgetCents) errors.add('超预算: ${dish.name}');
  }
  final total = menu.fold<int>(
    0,
    (sum, dish) => sum + dish.costCents(brief.people),
  );
  if (total > brief.budgetCents) {
    errors.add('总价 $total > 预算 ${brief.budgetCents}');
  }
  if (!menu.map((dish) => dish.id).toSet().containsAll(brief.locked)) {
    errors.add('未保留锁定菜');
  }
  for (final dish in menu) {
    if (!brief.allowsIngredients(dish)) errors.add('违反忌口: ${dish.name}');
    if (brief.vegan &&
        (dish.containsAnimalFlesh ||
            dish.containsEggOrDairy ||
            dish.usesUnverifiedStock)) {
      errors.add('违反全素: ${dish.name}');
    }
    if (brief.meatless && dish.containsAnimalFlesh) {
      errors.add('违反不吃肉: ${dish.name}');
    }
    for (final need in dish.steps.expand((step) => step.needs)) {
      if (!brief.resources.containsKey(need)) errors.add('缺少资源 $need: ${dish.name}');
    }
  }
  return errors;
}

List<(String, bool)> _intentChecks(
  _Scenario scenario,
  MealBrief brief,
  List<Dish> menu,
) {
  final checks = <(String, bool)>[];
  final text = _menuText(menu);
  void add(String label, bool pass) => checks.add((label, pass));

  if (scenario.expectSpicy != null) {
    final has = menu.any((dish) => _spicy.hasMatch(_dishText(dish)));
    add(scenario.expectSpicy! ? '想吃辣' : '不要辣', has == scenario.expectSpicy);
  }
  if (scenario.expectLight) {
    final hasLight = menu.any((dish) => _light.hasMatch(_dishText(dish)));
    final hasHeavy = menu.any((dish) => _heavy.hasMatch(_dishText(dish)));
    add('清淡且避重口', hasLight && !hasHeavy);
  }
  if (scenario.expectVegan) {
    final pass = menu.every(
      (dish) =>
          !dish.containsAnimalFlesh &&
          !dish.containsEggOrDairy &&
          !dish.usesUnverifiedStock,
    );
    add('全素', pass);
  }
  if (scenario.expectMeatless) {
    add('不吃肉', menu.every((dish) => !dish.containsAnimalFlesh));
  }
  if (scenario.expectNoStaple) {
    add('不吃主食', menu.every((dish) => dish.mealCourse != MealCourse.staple));
  }
  for (final taste in scenario.expectTastes) {
    final pass = menu.any((dish) => recipeTastes(dish).contains(taste));
    add('口味:$taste', pass);
  }
  if (scenario.expectFoodAny.isNotEmpty) {
    final pass = scenario.expectFoodAny.any((term) => text.contains(term));
    add('食材:${scenario.expectFoodAny.join('/')}', pass);
  }
  if (scenario.expectKeywordsAny.isNotEmpty) {
    final pass = scenario.expectKeywordsAny.any(
      (term) => text.contains(term.toLowerCase()),
    );
    add('关键词:${scenario.expectKeywordsAny.take(3).join('/')}', pass);
  }
  for (final id in scenario.expectDishIds) {
    add('保留:$id', menu.any((dish) => dish.id == id));
  }
  if (scenario.expectExcludedTerms.isNotEmpty) {
    bool excluded(String term) =>
        brief.excluded.any((item) => item.contains(term) || term.contains(item));
    final pass = scenario.expectExcludedTerms.every(excluded);
    add('忌口解析:${scenario.expectExcludedTerms.join('')}', pass);
  }
  if (scenario.expectQuick) {
    final average = menu.isEmpty
        ? 999
        : menu.fold<int>(0, (sum, dish) => sum + dish.estimatedMinutes) ~/ menu.length;
    add('快捷(均≤35分钟)', average <= 35);
  }
  if (scenario.expectMealIdeas) {
    add('需要推荐方向', needsMealIdeas(scenario.request));
  }
  if (scenario.expectCount != null) {
    add('菜数=${scenario.expectCount}', menu.length == scenario.expectCount);
  }
  if (scenario.expectMinCount != null) {
    add('菜数≥${scenario.expectMinCount}', menu.length >= scenario.expectMinCount!);
  }
  if (scenario.expectSoup) {
    add('含汤', menu.any((dish) => dish.mealCourse == MealCourse.soup));
  }
  if (scenario.minVegetables != null) {
    final vegetables = menu.where((dish) => dish.mealCourse == MealCourse.vegetable).length;
    add('蔬菜≥${scenario.minVegetables}', vegetables >= scenario.minVegetables!);
  }
  if (scenario.maxRecentOverlap != null) {
    final overlap = menu.where((dish) => scenario.recentSuggestions.contains(dish.id)).length;
    add('减少重复(≤${scenario.maxRecentOverlap})', overlap <= scenario.maxRecentOverlap!);
  }
  return checks;
}

double _structureScore(MealBrief brief, List<Dish> menu) {
  if (menu.isEmpty) return 0;
  final penalty = menuMixPenalty(brief, menu);
  final mixScore = (10 * (1 - math.min(1, penalty / 24))).clamp(0, 10);
  final courses = menu.map((dish) => dish.mealCourse).toSet();
  final expected = math.min(menu.length, math.min(3, mealCoreCourses.length));
  final coverage = expected == 0
      ? 0.0
      : (courses.intersection(mealCoreCourses).length / expected).clamp(0.0, 1.0);
  return mixScore.toDouble() + coverage * 5;
}

double _diversityScore(List<Dish> menu) {
  if (menu.isEmpty) return 0;
  final roles = menu.map((dish) => dish.tableRole).toSet().length;
  final roleScore = (roles / math.min(menu.length, 4)).clamp(0.0, 1.0) * 7.5;
  final mains = <String>[];
  for (final dish in menu) {
    for (final item in dish.amounts.where((item) => !item.seasoning).take(2)) {
      mains.add(normalizeFood(item.displayName));
    }
  }
  final repeats = mains.length - mains.toSet().length;
  final ingredientScore = mains.isEmpty
      ? 0.0
      : (1 - repeats / mains.length).clamp(0.0, 1.0) * 7.5;
  return roleScore + ingredientScore;
}

({double score, String note}) _scheduleScore(MealBrief brief, List<Dish> menu, DateTime from) {
  try {
    final plan = planTableForServing(brief, menu, availableFrom: from, portionBases: const {});
    switch (plan.status) {
      case ServingStatus.feasible:
        return (score: 15, note: 'feasible');
      case ServingStatus.unresolved:
        return (score: 7.5, note: 'unresolved');
      case ServingStatus.infeasible:
        return (score: 0, note: 'infeasible');
    }
  } on MealProblem catch (error) {
    return (score: 0, note: '排程失败:${error.message}');
  }
}

_ScoreRow _scoreScenario(_Scenario scenario, DateTime from) {
  List<Dish> menu = const [];
  MealBrief? brief;
  List<String> hardErrors = const [];
  var rejected = false;
  var rejectMessage = '';
  var extraNote = '';
  try {
    final selected = _choose(scenario, from);
    menu = selected.menu;
    brief = selected.brief;
  } on MealProblem catch (error) {
    rejected = true;
    rejectMessage = error.message;
    extraNote = '异常: ${error.message}';
  }
  if (scenario.expectReject) {
    final ok = rejected && rejectMessage.contains('冲突');
    final row = _ScoreRow(
      scenario: scenario,
      menu: const [],
      count: scenario.count ?? 0,
      hardErrors: ok ? const [] : ['预期拒绝但得到菜单或错误文案不符'],
      intentPassed: ok ? 1 : 0,
      intentTotal: 1,
      intentDetails: [('冲突应被明确拒绝', ok)],
      structureScore: ok ? 15 : 0,
      diversityScore: ok ? 15 : 0,
      scheduleScore: ok ? 15 : 0,
      total: ok ? 100 : 0,
      rejected: rejected,
      rejectMessage: rejectMessage,
      extraNote: ok ? '已拒绝: $rejectMessage' : extraNote,
    );
    return row;
  }
  if (brief == null) {
    return _ScoreRow(
      scenario: scenario,
      menu: const [],
      count: 0,
      hardErrors: [extraNote],
      intentPassed: 0,
      intentTotal: 1,
      intentDetails: const [('可生成菜单', false)],
      structureScore: 0,
      diversityScore: 0,
      scheduleScore: 0,
      total: 0,
      rejected: rejected,
      rejectMessage: rejectMessage,
      extraNote: extraNote,
    );
  }
  final pool = brief.candidates(requirePrices: scenario.explicitBudget);
  hardErrors = _hardErrors(
    brief,
    pool,
    menu,
    requirePrices: scenario.explicitBudget,
  );
  if (scenario.expectExcludedTerms.isNotEmpty) {
    bool excluded(String term) =>
        brief!.excluded.any((item) => item.contains(term) || term.contains(item));
    final missing = scenario.expectExcludedTerms.where((term) => !excluded(term)).toList();
    if (missing.isNotEmpty) {
      hardErrors = [...hardErrors, '用户原话忌口未识别: ${missing.join('')}'];
    }
  }
  final intent = _intentChecks(scenario, brief, menu);
  final passed = intent.where((item) => item.$2).length;
  final structure = _structureScore(brief, menu);
  final diversity = _diversityScore(menu);
  final schedule = _scheduleScore(brief, menu, from);
  final hardPass = hardErrors.isEmpty;
  final double total = hardPass
      ? (30 +
                (intent.isEmpty ? 0 : 25 * passed / intent.length) +
                structure +
                diversity +
                schedule.score)
            .toDouble()
      : 0.0;
  final failedIntent = intent.where((item) => !item.$2).map((item) => item.$1).toList();
  if (failedIntent.isNotEmpty) extraNote = '未达语义: ${failedIntent.join('、')}';
  if (schedule.note != 'feasible') {
    extraNote = [extraNote, '排程:${schedule.note}'].where((item) => item.isNotEmpty).join('; ');
  }
  return _ScoreRow(
    scenario: scenario,
    menu: menu,
    count: brief.count,
    hardErrors: hardErrors,
    intentPassed: passed,
    intentTotal: intent.length,
    intentDetails: intent,
    structureScore: structure,
    diversityScore: diversity,
    scheduleScore: schedule.score,
    total: total,
    rejected: rejected,
    rejectMessage: rejectMessage,
    extraNote: extraNote,
  );
}

void main() {
  final catalog = readRecipeData(
    File(recipeDataAsset).readAsStringSync(),
    localization: File(recipeLocalizationAsset).readAsStringSync(),
  );
  installRecipeData(catalog);
  try {
    final from = DateTime.parse(_baseTime);
    final rows = [for (final scenario in _scenarios) _scoreScenario(scenario, from)];
    final totalScore = rows.fold<double>(0, (sum, row) => sum + row.total);
    final hardPass = rows.where((row) => row.hardPass).length;
    final exactIntent = rows
        .where((row) => row.intentPassed == row.intentTotal)
        .length;
    final intentPassed = rows.fold<int>(0, (sum, row) => sum + row.intentPassed);
    final intentTotal = rows.fold<int>(0, (sum, row) => sum + row.intentTotal);
    final scheduleFeasible = rows.where((row) => row.scheduleScore == 15).length;
    final avg = totalScore / rows.length;

    stdout.writeln('=== 本地语义推荐菜谱基准 ===');
    stdout.writeln(
      'cases=${rows.length} 平均分=${avg.toStringAsFixed(1)} '
      '硬约束通过=$hardPass/${rows.length} '
      '语义全通过=$exactIntent/${rows.length} '
      '语义小项=$intentPassed/$intentTotal '
      '排程可行=$scheduleFeasible/${rows.length}',
    );
    stdout.writeln('\n--- 分类汇总 ---');
    final categories = <String>[];
    for (final row in rows) {
      if (!categories.contains(row.scenario.category)) categories.add(row.scenario.category);
    }
    for (final category in categories) {
      final group = rows.where((row) => row.scenario.category == category).toList();
      final mean = group.fold<double>(0, (sum, row) => sum + row.total) / group.length;
      final hard = group.where((row) => row.hardPass).length;
      final intentPass = group.fold<int>(0, (sum, row) => sum + row.intentPassed);
      final intentTotal = group.fold<int>(0, (sum, row) => sum + row.intentTotal);
      final feasible = group.where((row) => row.scheduleScore == 15).length;
      stdout.writeln(
        '$category\t平均=${mean.toStringAsFixed(1)}\t硬约束=$hard/${group.length}\t'
        '语义=$intentPass/$intentTotal\t排程可行=$feasible/${group.length}',
      );
    }

    stdout.writeln('\n--- 逐条结果 ---');
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      final names = row.menu.map((dish) => dish.name).join('、');
      stdout.writeln(
        '${i + 1}\t${row.scenario.id}\t${row.scenario.category}\t'
        '${row.scenario.request.isEmpty ? '（默认）' : row.scenario.request}\t'
        '菜数=${row.count}\t总分=${row.total.toStringAsFixed(1)}\t'
        '硬约束=${row.hardPass ? '通过' : row.hardErrors.join('|')}\t'
        '语义=${row.intentPassed}/${row.intentTotal}\t'
        '结构=${row.structureScore.toStringAsFixed(1)}\t'
        '多样=${row.diversityScore.toStringAsFixed(1)}\t'
        '排程=${row.scheduleScore.toStringAsFixed(1)}\t'
        '菜单=${names.isEmpty ? '（无）' : names}\t'
        '备注=${row.extraNote}',
      );
    }

    stdout.writeln('\n--- 失败用例集合 ---');
    for (final row in rows) {
      if (row.total >= 80) continue;
      final failed = row.intentDetails.where((item) => !item.$2).map((item) => item.$1).toList();
      stdout.writeln(
        '${row.scenario.id}\t${row.total.toStringAsFixed(1)}分\t'
        '硬约束=${row.hardErrors.isEmpty ? '通过' : row.hardErrors.join('|')}\t'
        '未达期望=${failed.isEmpty ? '-' : failed.join('、')}\t'
        '${row.scenario.failNote ?? ''}',
      );
    }
  } finally {
    installRecipeData(const []);
  }
}