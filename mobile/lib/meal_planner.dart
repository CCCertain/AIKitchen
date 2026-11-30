import 'dart:math' as math;

import 'recipe_portions.dart';

export 'recipe_portions.dart' show RecipeAmount, recipeQuantity;

typedef Ingredient = ({String name, int grams});
typedef RecipeStep = ({String title, int minutes, List<String> needs});

const kitchenResourceNames = {
  'cook': '下厨人手',
  'burner': '灶口',
  'wok': '炒锅',
  'steamer': '蒸锅',
  'rice_cooker': '电饭锅',
  'oven': '烤箱',
  'microwave': '微波炉',
};

typedef RecipeDirection = ({
  String title,
  String detail,
  int minutes,
  List<String> needs,
  int? image,
});

class RecipeProfile {
  const RecipeProfile(
    this.collection,
    this.source,
    this.license,
    this.servings,
    this.amounts,
    this.directions, {
    this.illustrated = false,
    this.originalName,
    this.origins = const [],
    this.translatedSteps = const [],
  });
  final String collection;
  final Uri source;
  final String license;
  final int? servings;
  final List<RecipeAmount> amounts;
  final List<RecipeDirection> directions;
  final bool illustrated;
  final String? originalName;
  final List<String> origins;
  final List<String?> translatedSteps;

  String? get originLabel => origins.isNotEmpty
      ? origins.join('、')
      : originalName == null
      ? null
      : '国家或地区未注明';
}

enum MealCourse {
  staple('主食'),
  vegetable('蔬菜'),
  protein('蛋白质菜'),
  soup('汤'),
  other('其他');

  const MealCourse(this.label);
  final String label;
}

const mealCoreCourses = {
  MealCourse.staple,
  MealCourse.vegetable,
  MealCourse.protein,
};

final _proteinFood = RegExp(
  r'牛肉|猪肉|羊肉|排骨|五花肉|肉末|瘦肉|鱼|鸡胸|鸡翅|鸡腿|鸡肉|鸭肉|虾|鸡蛋|豆腐|鹰嘴豆|扁豆|\b(beef|pork|lamb|chicken|duck|fish|salmon|tuna|shrimp|prawns?|eggs?|tofu|chickpeas?|lentils?)\b',
  caseSensitive: false,
);
final _vegetableFood = RegExp(
  r'青菜|生菜|白菜|菠菜|菜心|菜苔|油麦菜|黄瓜|西兰花|花椰菜|番茄|西红柿|茄子|胡萝卜|西葫芦|西芹|芦笋|包菜|卷心菜|豆角|四季豆|秋葵|彩椒|韭菜|空心菜|冬瓜|萝卜|\b(cucumber|broccoli|spinach|cabbage|lettuce|zucchini|aubergine|eggplant|carrots?|cauliflower|asparagus|tomato(?:es)?)\b',
  caseSensitive: false,
);

// Starting targets for home meal prep, in raw grams per diner.
const _foodByCourse = {
  MealCourse.staple: 55.0,
  MealCourse.vegetable: 85.0,
  MealCourse.protein: 95.0,
  MealCourse.soup: 45.0,
  MealCourse.other: 45.0,
};
const _referenceFoodPerServing = {
  MealCourse.staple: 80.0,
  MealCourse.vegetable: 120.0,
  MealCourse.protein: 150.0,
  MealCourse.soup: 95.0,
  MealCourse.other: 80.0,
};
const _tableFoodPerDiner = 260.0;
const _brothPerDiner = 120.0;
final _waterOrStock = RegExp(
  r'^(?:清水|水|凉水|温水|热水)$|高汤|上汤|鸡汤|蔬菜汤底|\b(water|stock|broth)\b',
  caseSensitive: false,
);
final _lightSeasoning = RegExp(
  r'^(?:盐|油|葱|姜|蒜|蒜末|小葱|香葱|生姜|大蒜|料酒|醋|生抽|老抽|蚝油|胡椒|白糖)$|\b(garlic|ginger|scallion|shallot|nutmeg)s?\b',
  caseSensitive: false,
);

bool _brothIngredient(RecipeAmount item) =>
    _waterOrStock.hasMatch(item.displayName) ||
    _waterOrStock.hasMatch(item.name);

Iterable<RecipeAmount> _mainIngredients(Dish dish) => dish.amounts.where(
  (item) =>
      !item.seasoning &&
      !_brothIngredient(item) &&
      !_lightSeasoning.hasMatch(item.displayName) &&
      !_lightSeasoning.hasMatch(item.name),
);

double? _recipeAmountInBaseUnit(
  Iterable<RecipeAmount> items,
  Map<String, double> units,
) {
  if (items.isEmpty) return null;
  var total = 0.0;
  for (final item in items) {
    final unit = units[item.unit];
    if (unit == null || item.quantity == null) return null;
    // A range is allocated using its upper end so the plate stays within budget.
    total += (item.maximum ?? item.quantity!) * unit;
  }
  return total > 0 ? total : null;
}

typedef _RecipeYield = ({int? base, double? food, double? broth});

Map<String, double> mealPortionFactors(
  List<Dish> menu,
  int people, {
  Map<String, int> portionBases = const {},
  Map<String, double> fixedFactors = const {},
}) {
  if (menu.length <= 1) return {};
  final groups = <MealCourse, List<Dish>>{};
  for (final dish in menu) {
    groups.putIfAbsent(dish.mealCourse, () => []).add(dish);
  }
  final totalTargets = groups.keys.fold(
    0.0,
    (sum, role) => sum + _foodByCourse[role]!,
  );
  final tableScale = math.min(1.0, _tableFoodPerDiner / totalTargets);
  final result = <String, double>{};
  for (final entry in groups.entries) {
    final role = entry.key;
    final dishes = entry.value;
    final yields = <String, _RecipeYield>{
      for (final dish in dishes)
        dish.id: (
          base: dish.portionBase(portionBases),
          food: _recipeAmountInBaseUnit(_mainIngredients(dish), const {
            '克': 1,
            '千克': 1000,
            '盎司': 28.3495,
            '磅': 453.592,
          }),
          broth: role != MealCourse.soup
              ? null
              : _recipeAmountInBaseUnit(
                  dish.amounts.where(_brothIngredient),
                  const {'克': 1, '千克': 1000, 'mL': 1, 'L': 1000},
                ),
        ),
    };
    var foodLeft = _foodByCourse[role]! * tableScale * people;
    var brothLeft = _brothPerDiner * people;
    var platesLeft = dishes.length;
    for (final dish in dishes) {
      final factor = fixedFactors[dish.id];
      if (factor == null) continue;
      final original = yields[dish.id]!;
      final scale = original.base == null
          ? null
          : people * factor / original.base!;
      foodLeft -= scale == null || original.food == null
          ? _foodByCourse[role]! * tableScale * people / dishes.length
          : original.food! * scale;
      brothLeft -= scale == null || original.broth == null
          ? _brothPerDiner * people / dishes.length
          : original.broth! * scale;
      platesLeft--;
      result[dish.id] = factor;
    }
    if (platesLeft == 0) continue;
    final food = math.max(0.0, foodLeft) / platesLeft;
    final broth = math.max(0.0, brothLeft) / platesLeft;
    for (final dish in dishes) {
      if (result.containsKey(dish.id)) continue;
      final original = yields[dish.id]!;
      // Recipes with incomplete weight metadata share the category's portion
      // instead. A missing original serving count still disables scaling.
      var servings = math.min(
        people.toDouble(),
        food / _referenceFoodPerServing[role]!,
      );
      if (original.base != null &&
          (original.food != null || original.broth != null)) {
        final batch = math.min(
          original.food == null ? double.infinity : food / original.food!,
          original.broth == null ? double.infinity : broth / original.broth!,
        );
        servings = math.min(people.toDouble(), original.base! * batch);
      }
      result[dish.id] =
          math.max(0.1, (servings * 10 + 1e-9).floor() / 10) / people;
    }
  }
  return result;
}

String mealPortionLabel(
  Dish dish,
  int people,
  double factor,
  Map<String, int> portionBases,
) {
  final base = dish.portionBase(portionBases);
  if (base == null) return '需补原方人数';
  final servings = people * factor;
  final amounts = <String>[];
  for (final item in _mainIngredients(dish)) {
    final amount = item.scaled(servings, base);
    if (amount != null) amounts.add('${item.displayName} $amount');
    if (amounts.length == 2) break;
  }
  return amounts.isEmpty
      ? '备料约 ${recipeQuantity(servings / base, '份原方用量')}'
      : '本餐备料 ${amounts.join('、')}';
}

const recipeLiquidSeasonings = {
  'egg': (name: '食用油', ml: 12),
  'fish': (name: '蒸鱼豉油', ml: 20),
  'cucumber': (name: '香醋', ml: 16),
};

typedef ShoppingAmount = ({String name, String amount, List<String> dishes});

List<ShoppingAmount> shoppingAmounts(
  List<Dish> menu,
  int people, {
  Map<String, int> portionBases = const {},
  Map<String, double> portionFactors = const {},
}) {
  final quantities = <(String, String?), ({double low, double high})>{};
  final usedBy = <(String, String?), Set<String>>{};
  for (final dish in menu) {
    final base = dish.portionBase(portionBases);
    final servings = people * (portionFactors[dish.id] ?? 1);
    for (final ingredient in dish.amounts) {
      final unit = ingredient.quantity == null || base == null
          ? null
          : ingredient.unit;
      final key = (
        normalizeFood(
          unit == null ? ingredient.displayRaw : ingredient.displayName,
        ),
        unit,
      );
      usedBy.putIfAbsent(key, () => {}).add(dish.name);
      if (unit != null && base != null) {
        final amount = ingredient.quantity! * servings / base;
        final high =
            (ingredient.maximum ?? ingredient.quantity!) * servings / base;
        quantities.update(
          key,
          (value) => (low: value.low + amount, high: value.high + high),
          ifAbsent: () => (low: amount, high: high),
        );
      }
    }
  }
  return [
    for (final (name, unit) in usedBy.keys)
      (
        name: name,
        amount: unit == null
            ? '原谱用量'
            : recipeQuantity(
                quantities[(name, unit)]!.low,
                unit,
                maximum: quantities[(name, unit)]!.high,
              ),
        dishes: usedBy[(name, unit)]!.toList(),
      ),
  ];
}

class Dish {
  const Dish(
    this.id,
    this.name,
    this.kind,
    this.priceForFour,
    this.tags,
    this.ingredients,
    this.steps, {
    this.profile,
  });

  final String id;
  final String name;
  final String kind;
  final int priceForFour;
  final List<String> tags;
  final List<Ingredient> ingredients;
  final List<RecipeStep> steps;
  final RecipeProfile? profile;

  List<RecipeAmount> get amounts =>
      profile?.amounts ??
      [
        for (final item in ingredients)
          RecipeAmount(item.name, quantity: item.grams.toDouble(), unit: '克'),
        if (recipeLiquidSeasonings[id] case final seasoning?)
          RecipeAmount(
            seasoning.name,
            quantity: seasoning.ml.toDouble(),
            unit: 'mL',
            seasoning: true,
          ),
      ];
  Iterable<String> get ingredientNames =>
      profile?.amounts.map((item) => item.name) ??
      ingredients.map((item) => item.name);
  MealCourse get mealCourse {
    if (kind == '主食' || id == 'corn') return MealCourse.staple;
    if (kind == '汤') return MealCourse.soup;
    final main = amounts.where((item) => !item.seasoning).firstOrNull;
    final description = '$name ${main?.displayName ?? ''} ${main?.name ?? ''}';
    if (_proteinFood.hasMatch(description)) return MealCourse.protein;
    if (kind == '蔬菜' || _vegetableFood.hasMatch(description)) {
      return MealCourse.vegetable;
    }
    return MealCourse.other;
  }

  int? portionBase(Map<String, int> overrides) =>
      profile == null ? 4 : profile!.servings ?? overrides[id];

  bool get hasPrice => priceForFour > 0;
  int get estimatedMinutes =>
      steps.fold(0, (total, step) => total + step.minutes);

  String get family => switch (id) {
    'fish' || 'pan_fish' => 'bass',
    'broccoli' || 'steamed_broccoli' => 'broccoli',
    'tofu' || 'golden_tofu' || 'cold_tofu' => 'bean_curd',
    'chicken' || 'snow_chicken' => 'chicken',
    'rice' || 'vegetable_congee' => 'rice',
    _ => id,
  };

  int costCents(int people) => priceForFour * people * 25;
}

const _cook = ['cook'];
const _wok = ['cook', 'burner', 'wok'];
const _panWash = ['cook', 'wok'];
const _steam = ['cook', 'burner', 'steamer'];
const _prep = (title: '清洗、切配', minutes: 5, needs: _cook);
const _stir = (title: '炒制、装盘', minutes: 7, needs: _wok);
const _wash = (title: '清洗炒锅', minutes: 2, needs: _panWash);
const _cold = (title: '切配、拌匀装盘', minutes: 7, needs: _cook);
const _plainWok = [_prep, _stir, _wash];
const _stew = [_prep, (title: '焖煮、装盘', minutes: 16, needs: _wok), _wash];

List<Dish> _dishes = _legacyDishes;
List<Dish> get dishes => _dishes;

void installRecipeData(List<Dish> loaded) {
  final byId = {for (final dish in _legacyDishes) dish.id: dish};
  for (final dish in loaded) {
    if (byId.containsKey(dish.id)) {
      throw FormatException('Duplicate recipe ID: ${dish.id}');
    }
    byId[dish.id] = dish;
  }
  _dishes = List.unmodifiable(byId.values);
}

const _legacyDishes = [
  Dish('rice', '米饭', '主食', 5, ['家常', '正式招待'], [(name: '大米', grams: 320)], [
    (title: '淘米、启动电饭锅', minutes: 4, needs: ['cook', 'rice_cooker']),
    (title: '电饭锅运行', minutes: 28, needs: ['rice_cooker']),
    (title: '盛饭', minutes: 2, needs: ['cook', 'rice_cooker']),
  ]),
  Dish(
    'noodle',
    '葱油拌面',
    '主食',
    9,
    ['家常', '朋友小聚'],
    [(name: '面条', grams: 440), (name: '葱', grams: 40)],
    [
      (title: '备面和调料', minutes: 3, needs: _cook),
      (title: '煮面、拌面', minutes: 9, needs: _wok),
      _wash,
    ],
  ),
  Dish(
    'fish',
    '清蒸鲈鱼',
    '主菜',
    42,
    ['正式招待', '清淡', '鱼'],
    [(name: '鲈鱼', grams: 650), (name: '姜', grams: 25), (name: '葱', grams: 30)],
    [
      (title: '处理鲈鱼和配料', minutes: 9, needs: _cook),
      (title: '上锅准备', minutes: 3, needs: _steam),
      (title: '蒸锅占用', minutes: 12, needs: ['burner', 'steamer']),
      (title: '取出、装盘', minutes: 3, needs: _steam),
    ],
  ),
  Dish(
    'pan_fish',
    '姜香煎鲈鱼',
    '主菜',
    42,
    ['家常', '正式招待', '鱼'],
    [(name: '鲈鱼', grams: 650), (name: '姜', grams: 25)],
    [
      (title: '处理鲈鱼和姜', minutes: 9, needs: _cook),
      (title: '煎制、装盘', minutes: 13, needs: _wok),
      _wash,
    ],
  ),
  Dish(
    'chicken',
    '香菇焖鸡',
    '主菜',
    29,
    ['正式招待', '家常', '鸡肉'],
    [
      (name: '鸡腿肉', grams: 480),
      (name: '香菇', grams: 180),
      (name: '姜', grams: 15),
    ],
    _stew,
  ),
  Dish(
    'ribs',
    '糖醋排骨',
    '主菜',
    36,
    ['正式招待', '酸甜'],
    [(name: '排骨', grams: 500), (name: '姜', grams: 15)],
    _stew,
  ),
  Dish(
    'beef',
    '青椒炒牛肉',
    '主菜',
    38,
    ['朋友小聚', '下饭', '辣'],
    [
      (name: '牛肉', grams: 350),
      (name: '青椒', grams: 180),
      (name: '蒜', grams: 20),
    ],
    _plainWok,
  ),
  Dish(
    'egg',
    '番茄炒蛋',
    '热菜',
    12,
    ['家常', '酸甜'],
    [(name: '鸡蛋', grams: 240), (name: '番茄', grams: 420)],
    _plainWok,
  ),
  Dish(
    'tofu',
    '家常豆腐',
    '热菜',
    11,
    ['家常', '植物蛋白'],
    [(name: '豆腐', grams: 360), (name: '香菇', grams: 80), (name: '蒜', grams: 15)],
    _plainWok,
  ),
  Dish(
    'greens',
    '蒜蓉生菜',
    '蔬菜',
    9,
    ['家常', '正式招待', '清淡'],
    [(name: '生菜', grams: 380), (name: '蒜', grams: 25)],
    _plainWok,
  ),
  Dish(
    'broccoli',
    '清炒西兰花',
    '蔬菜',
    11,
    ['正式招待', '清淡'],
    [(name: '西兰花', grams: 380), (name: '姜', grams: 10)],
    _plainWok,
  ),
  Dish(
    'steamed_broccoli',
    '清蒸西兰花',
    '蔬菜',
    11,
    ['家常', '清淡'],
    [(name: '西兰花', grams: 380), (name: '姜', grams: 10)],
    [
      (title: '清洗、准备蒸锅', minutes: 5, needs: _steam),
      (title: '蒸锅占用', minutes: 7, needs: ['burner', 'steamer']),
      (title: '取出、调味装盘', minutes: 2, needs: _steam),
    ],
  ),
  Dish('corn', '蒸玉米', '蔬菜', 10, ['家常', '清淡'], [(name: '玉米', grams: 480)], [
    (title: '切段、入蒸锅', minutes: 5, needs: _steam),
    (title: '蒸锅占用', minutes: 15, needs: ['burner', 'steamer']),
    (title: '取出装盘', minutes: 2, needs: _steam),
  ]),
  Dish(
    'cucumber',
    '拍黄瓜',
    '凉菜',
    8,
    ['朋友小聚', '下酒', '清淡'],
    [(name: '黄瓜', grams: 400), (name: '蒜', grams: 15)],
    [_cold],
  ),
  Dish('peanut', '盐水花生', '凉菜', 10, ['朋友小聚', '下酒'], [(name: '花生', grams: 320)], [
    (title: '清洗、准备', minutes: 3, needs: _cook),
    (title: '煮制、沥干', minutes: 13, needs: _wok),
    _wash,
  ]),
  Dish(
    'cold_tofu',
    '小葱拌豆腐',
    '凉菜',
    9,
    ['朋友小聚', '下酒', '清淡'],
    [(name: '豆腐', grams: 360), (name: '葱', grams: 35)],
    [_cold],
  ),
  Dish(
    'shrimp',
    '蒜香虾',
    '主菜',
    35,
    ['朋友小聚', '正式招待'],
    [(name: '虾', grams: 440), (name: '蒜', grams: 45)],
    _plainWok,
  ),
  Dish(
    'soup',
    '番茄鸡蛋汤',
    '汤',
    13,
    ['正式招待', '家常', '清淡'],
    [(name: '番茄', grams: 260), (name: '鸡蛋', grams: 120)],
    [_prep, (title: '煮汤、盛出', minutes: 9, needs: _wok), _wash],
  ),
  Dish("steam_egg", "蒸水蛋", "热菜", 8, ["家常", "清淡"], [(name: "鸡蛋", grams: 250)], [
    (title: '调蛋液', minutes: 5, needs: _cook),
    (title: '上汽、隔水蒸', minutes: 14, needs: _steam),
  ]),
  Dish(
    "snow_chicken",
    "荷兰豆炒鸡片",
    "荤菜",
    24,
    ["家常", "清淡"],
    [
      (name: "鸡腿肉", grams: 320),
      (name: "荷兰豆", grams: 220),
      (name: "蒜", grams: 12),
    ],
    _plainWok,
  ),
  Dish(
    "eggplant",
    "蒜香茄子",
    "蔬菜",
    14,
    ["家常", "下饭"],
    [
      (name: "茄子", grams: 500),
      (name: "蒜", grams: 15),
      (name: "生抽", grams: 15),
      (name: "醋", grams: 10),
    ],
    [_prep, (title: '煎软茄子、调味', minutes: 12, needs: _wok), _wash],
  ),
  Dish(
    "veg_spinach",
    "蒜炒菠菜",
    "蔬菜",
    12,
    ["家常", "清淡"],
    [(name: "菠菜", grams: 400), (name: "蒜", grams: 12)],
    _plainWok,
  ),
  Dish(
    "golden_tofu",
    "香煎豆腐",
    "热菜",
    10,
    ["家常"],
    [(name: "豆腐", grams: 480), (name: "蒜", grams: 12)],
    [_prep, (title: '双面煎豆腐', minutes: 10, needs: _wok), _wash],
  ),
  Dish(
    "corn_soup",
    "鸡茸玉米蛋花汤",
    "汤",
    22,
    ["家常", "清淡"],
    [
      (name: "鸡腿肉", grams: 200),
      (name: "玉米粒", grams: 240),
      (name: "鸡蛋", grams: 100),
    ],
    [_prep, (title: '鸡肉玉米煮汤、淋蛋', minutes: 16, needs: _wok), _wash],
  ),
  Dish(
    "veg_cabbage",
    "醋香手撕包菜",
    "蔬菜",
    10,
    ["家常", "下饭"],
    [(name: "包菜", grams: 450), (name: "蒜", grams: 10), (name: "醋", grams: 12)],
    _plainWok,
  ),
  Dish(
    "carrot_potato",
    "胡萝卜炒土豆丝",
    "蔬菜",
    10,
    ["家常", "清淡"],
    [
      (name: "土豆", grams: 350),
      (name: "胡萝卜", grams: 180),
      (name: "蒜", grams: 10),
    ],
    [(title: '切土豆丝和胡萝卜丝', minutes: 9, needs: _cook), _stir, _wash],
  ),
  Dish(
    "vegetable_congee",
    "胡萝卜米粥",
    "主食",
    8,
    ["家常", "早餐", "清淡"],
    [(name: "大米", grams: 180), (name: "胡萝卜", grams: 160)],
    [
      (title: '淘米、切胡萝卜、启动煮粥', minutes: 6, needs: ['cook', 'rice_cooker']),
      (title: '电饭锅煮粥', minutes: 45, needs: ['rice_cooker']),
      (title: '检查软烂、盛粥', minutes: 2, needs: ['cook', 'rice_cooker']),
    ],
  ),
  Dish(
    "veg_mushroom",
    "蒜香杏鲍菇",
    "蔬菜",
    14,
    ["家常", "下饭"],
    [(name: "杏鲍菇", grams: 420), (name: "蒜", grams: 12)],
    [_prep, (title: '分批炒菇、调味', minutes: 10, needs: _wok), _wash],
  ),
];

typedef RecipeRequest = ({
  List<Dish> dishes,
  bool single,
  bool exact,
  bool unavailable,
});

RecipeRequest recipeRequest(String request) {
  final whitespace = RegExp(r'\s+');
  final text = request.replaceAll(whitespace, '');
  const aliases = {
    'egg': ['西红柿炒鸡蛋', '西红柿炒蛋', '番茄炒鸡蛋'],
    'greens': ['清炒青菜', '清炒生菜', '炒青菜'],
    'soup': ['西红柿鸡蛋汤', '番茄蛋汤'],
    'fish': ['蒸鲈鱼'],
    'steam_egg': ['蒸鸡蛋', '鸡蛋羹', '蒸蛋'],
    'veg_cabbage': ['手撕包菜'],
    'corn_soup': ['鸡肉玉米汤', '玉米蛋花汤'],
    'pan_fish': ['煎鲈鱼'],
    'broccoli': ['炒西兰花'],
    'steamed_broccoli': ['蒸西兰花'],
  };
  final hits = <({Dish dish, int start, int end})>[];
  for (final dish in dishes) {
    for (final phrase in {
      dish.name,
      if (dish.profile?.originalName case final String name) name,
      ...?aliases[dish.id],
    }) {
      for (final match in RegExp(
        RegExp.escape(phrase.replaceAll(whitespace, '')),
        caseSensitive: false,
      ).allMatches(text)) {
        final prefix = text
            .substring(0, match.start)
            .split(RegExp(r'[，,。；;、]'))
            .last;
        if (RegExp(r'(?:不想|不要|不吃|别做|已有|已经有|家里有|有剩)(?:吃|做)?$')
            .hasMatch(prefix)) {
          continue;
        }
        hits.add((dish: dish, start: match.start, end: match.end));
      }
    }
  }
  hits.sort(
    (a, b) => a.start == b.start
        ? b.end.compareTo(a.end)
        : a.start.compareTo(b.start),
  );
  final named = <Dish>[];
  var end = -1;
  for (final hit in hits) {
    if (hit.start < end) continue;
    end = hit.end;
    if (!named.contains(hit.dish)) named.add(hit.dish);
  }
  final instructions = RegExp(r'怎么(?:做|炒|煮|蒸|烧|煎)|做法|求菜谱|怎么下锅').hasMatch(text);
  final countMatch = RegExp(r'([二两三四五六七八九十2-9])道').firstMatch(text);
  final countText = countMatch?.group(1) ?? '';
  const chineseCounts = {
    '二': 2,
    '两': 2,
    '三': 3,
    '四': 4,
    '五': 5,
    '六': 6,
    '七': 7,
    '八': 8,
    '九': 9,
    '十': 10,
  };
  final requestedCount = int.tryParse(countText) ?? chineseCounts[countText];
  final wantsMore = RegExp(r'搭配|配什么|再推荐|还推荐|其他菜|其它菜').hasMatch(text);
  final addsDishes =
      requestedCount != null ||
      wantsMore ||
      RegExp(r'一桌|整桌|多道|几道').hasMatch(text);
  final asksForOne = RegExp(r'一道菜|1道菜|单道菜|(?:只|就|想|要|推荐|安排)做?[一1]道')
      .hasMatch(text);
  final cooking = RegExp(
    r'想(?:做|吃|学做)|要做|只做|就做|准备做|打算做|(?:今天|今晚|明天|明晚)做|(?:^|[，,。；;：:])做',
  ).hasMatch(text);
  final justNames =
      hits.isNotEmpty &&
      hits.first.start == 0 &&
      RegExp(r'^[？?。！!]?$').hasMatch(text.substring(end));
  final exact =
      named.isNotEmpty &&
      (instructions || cooking || justNames) &&
      (!addsDishes ||
          (!wantsMore && named.length > 1 && requestedCount == named.length));
  final single =
      !addsDishes &&
      named.length < 2 &&
      (asksForOne || (exact && named.length == 1));
  final unavailable =
      named.isEmpty &&
      instructions &&
      RegExp(
        r'^(?:我想(?:学)?做|我想吃|教我做)?[\p{Script=Han}]{2,12}(?:怎么做|怎么炒|怎么煮|怎么蒸|怎么烧|怎么煎|的做法)[？?。！]?$',
        unicode: true,
      ).hasMatch(text) &&
      !RegExp(r'这顿|这一餐|晚饭|午饭|早餐|一桌|几道|一道|1道|单道').hasMatch(text);
  return (
    dishes: named,
    single: single,
    exact: exact,
    unavailable: unavailable,
  );
}

typedef CookedDish = ({Dish dish, int meals});

List<CookedDish> cookingHistoryFor(
  String request,
  Iterable<Map<String, dynamic>> completedMeals,
) {
  final description = request.replaceAll(RegExp(r'\s+'), '');
  final needsIdeas = RegExp(
    r'(?:不知道|不确定|没想好|没决定|想不出|想不到|纠结)[^，。！？；,]{0,12}(?:吃|做|煮)(?:点)?(?:什么|啥|哪道菜|哪些菜)'
    r'|(?:吃|做)(?:点)?(?:什么|啥)(?:好|呢)?(?=$|[？?。！，,；;])'
    r'|没主意|菜单灵感|随便推荐(?:几个|几道)?菜',
  ).hasMatch(description);
  if (!needsIdeas) return const [];
  final known = {for (final dish in dishes) dish.id: dish};
  final counts = <String, int>{};
  for (final meal in completedMeals.take(10)) {
    final ids = meal['dish_ids'];
    if (ids is! List) continue;
    for (final id in ids.whereType<String>().toSet()) {
      if (known.containsKey(id)) {
        counts.update(id, (count) => count + 1, ifAbsent: () => 1);
      }
    }
  }
  final recentOrder = {
    for (final (index, id) in counts.keys.indexed) id: index,
  };
  final ranked = counts.entries.toList()
    ..sort((a, b) {
      final byMeals = b.value.compareTo(a.value);
      return byMeals == 0
          ? recentOrder[a.key]!.compareTo(recentOrder[b.key]!)
          : byMeals;
    });
  return [
    for (final entry in ranked.take(6))
      (dish: known[entry.key]!, meals: entry.value),
  ];
}

class MealBrief {
  MealBrief({
    required this.scene,
    required this.people,
    required this.count,
    required this.budgetCents,
    required this.serveAt,
    required this.request,
    required this.avoid,
    required this.cooks,
    required this.burners,
    required this.hasWok,
    required this.hasSteamer,
    required this.hasRiceCooker,
    this.hasOven = false,
    this.hasMicrowave = false,
    this.inventory = const {},
    this.locked = const {},
    this.favorites = const {},
    this.cookingHistory = const [],
    this.goal = '',
    this.skill = '',
    this.savedTaste = '',
  });

  final String scene;
  final int people;
  final int count;
  final int budgetCents;
  final DateTime serveAt;
  final String request;
  final String avoid;
  final int cooks;
  final int burners;
  final bool hasWok;
  final bool hasSteamer;
  final bool hasRiceCooker;
  final bool hasOven;
  final bool hasMicrowave;
  final Set<String> inventory;
  final Set<String> locked;
  final Set<String> favorites;
  final List<CookedDish> cookingHistory;
  final String goal;
  final String skill;
  final String savedTaste;

  MealBrief withPeople(int servings) => MealBrief(
    scene: scene,
    people: servings,
    count: count,
    budgetCents: budgetCents,
    serveAt: serveAt,
    request: request,
    avoid: avoid,
    cooks: cooks,
    burners: burners,
    hasWok: hasWok,
    hasSteamer: hasSteamer,
    hasRiceCooker: hasRiceCooker,
    hasOven: hasOven,
    hasMicrowave: hasMicrowave,
    inventory: inventory,
    locked: locked,
    favorites: favorites,
    cookingHistory: cookingHistory,
    goal: goal,
    skill: skill,
    savedTaste: savedTaste,
  );

  bool hasFood(String name) => inventory.contains(normalizeFood(name));

  late final resources = <String, List<String>>{
    'cook': [for (var i = 1; i <= cooks; i++) '备餐人 $i'],
    'burner': [for (var i = 1; i <= burners; i++) '灶口 $i'],
    'wok': [if (hasWok) '炒锅'],
    'steamer': [if (hasSteamer) '蒸锅'],
    'rice_cooker': [if (hasRiceCooker) '电饭锅'],
    'oven': [if (hasOven) '烤箱'],
    'microwave': [if (hasMicrowave) '微波炉'],
  };

  late final excluded = <String>{
    ...avoid.split(RegExp(r'[、，,；;\s]+')).where((term) => term.isNotEmpty),
    if (_avoidsSpicy.hasMatch(request) ||
        (!_asksForSpicy.hasMatch(request) && _avoidsSpicy.hasMatch(savedTaste)))
      '辣',
    for (final term in {
      '葱',
      '姜',
      '蒜',
      '花生',
      '牛奶',
      '鸡蛋',
      '虾',
      '鱼',
      '牛肉',
      '豆腐',
      '辣',
    })
      if (RegExp('(不吃|不放|不要|不能吃|忌)$term|$term(过敏|不能吃)')
          .hasMatch(request.replaceAll(' ', '')))
        term,
  };

  List<Dish> candidates({bool requirePrices = false}) => dishes.where((dish) {
    if (requirePrices && !dish.hasPrice) return false;
    if (dish.steps.any(
      (step) => step.needs.any((need) => resources[need]!.isEmpty),
    )) {
      return false;
    }
    if (dish.costCents(people) > budgetCents) return false;
    return allowsIngredients(dish);
  }).toList();

  bool allowsIngredients(Dish dish) => !excluded.any((term) {
    final translated = _excludedEnglish[term];
    return [
      dish.name,
      ...dish.tags,
      ...dish.ingredientNames,
      if (dish.profile != null)
        ...dish.profile!.amounts.map((item) => item.displayName),
    ].any((label) {
      final text = label.toLowerCase();
      if (term == '辣' && RegExp(r'不辣|甜椒|彩椒|无辣').hasMatch(text)) {
        return false;
      }
      return text.contains(term.toLowerCase()) ||
          (translated != null && translated.hasMatch(text));
    });
  });

  int tasteFit(Dish dish) {
    final wantsLight = _lightTaste.hasMatch(request);
    final wantsSpicy =
        _asksForSpicy.hasMatch(request) && !excluded.contains('辣');
    final light =
        wantsLight || (!wantsSpicy && _lightTaste.hasMatch(savedTaste));
    final spicy =
        !excluded.contains('辣') &&
        (wantsSpicy || (!wantsLight && _asksForSpicy.hasMatch(savedTaste)));
    final tags = [dish.name, ...dish.tags].join(' ');
    return (light && _lightDish.hasMatch(tags) ? 18 : 0) +
        (light && _heavyDish.hasMatch(tags) ? -24 : 0) +
        (spicy && _spicyDish.hasMatch(tags) ? 18 : 0) +
        (request.contains('酸甜') && tags.contains('酸甜') ? 12 : 0);
  }

  Map<String, Object> toJson({bool includeDishCount = true}) => {
    'occasion': scene,
    'people': people,
    if (includeDishCount) 'dish_count': count,
    'budget_cents': budgetCents,
    'serve_at': serveAt.toIso8601String(),
    'request_text': request,
    if (savedTaste.trim().isNotEmpty) 'saved_taste': savedTaste,
    'excluded': excluded.toList(),
    'resources': resources,
    'inventory': inventory.toList(),
    'locked_ids': locked.toList(),
    'favorites': favorites.toList(),
    if (cookingHistory.isNotEmpty)
      'cooking_history': [
        for (final entry in cookingHistory)
          {
            'id': entry.dish.id,
            'name': entry.dish.name,
            'kind': entry.dish.kind,
            'tags': entry.dish.tags,
            'meals': entry.meals,
          },
      ],
    'goal': goal,
    'skill': skill,
  };
}

final _lightTaste = RegExp(r'清淡|偏淡|少油|少盐|低油|低盐|口味淡');
final _avoidsSpicy = RegExp(r'不辣|不(?:想|爱|能|喜欢)?吃辣|不放辣|不要辣|忌辣|零辣');
final _asksForSpicy = RegExp(r'微辣|中辣|重辣|麻辣|口味偏辣|喜欢吃辣|想吃辣|爱吃辣');
final _lightDish = RegExp(r'清淡|清蒸|清炒|白灼|水煮青菜');
final _heavyDish = RegExp(r'麻辣|香辣|干锅|油炸|糖醋|红油|红烧|辣');
final _spicyDish = RegExp(r'麻辣|香辣|水煮牛肉|干锅|辣');

final _excludedEnglish = <String, RegExp>{
  '鸡蛋': RegExp(r'\begg(s| white| yolk)?\b'),
  '花生': RegExp(r'\b(peanut|groundnut)s?\b'),
  '牛奶': RegExp(r'\b(milk|butter|cream|cheese|yogurt)\b'),
  '虾': RegExp(r'\b(shrimp|prawn)s?\b'),
  '鱼': RegExp(r'\b(fish|tuna|salmon|cod|anchov\w+)\b'),
  '牛肉': RegExp(r'\b(beef|steak)\b'),
  '葱': RegExp(r'\b(scallion|spring onion|green onion|chive)s?\b'),
  '蒜': RegExp(r'\bgarlic\b'),
  '姜': RegExp(r'\bginger\b'),
  '辣': RegExp(r'\b(chil+l?i|cayenne|hot sauce)s?\b'),
};

List<Dish> shortlistRecipes(MealBrief brief, List<Dish> candidates, int limit) {
  if (candidates.length <= limit) return candidates;
  final query = brief.request.toLowerCase();
  final terms = <String>{
    for (final word in [
      '早餐',
      '川菜',
      '汤',
      '面',
      '西餐',
      '甜点',
      '牛肉',
      '鸡肉',
      '牛奶',
      '豆腐',
      '番茄',
      '虾',
      '鱼',
      '烤',
      '蒸',
      '清淡',
      '下酒',
      '素菜',
    ])
      if (query.contains(word)) word,
  };
  final ranked =
      candidates.map((dish) {
        final foods = [for (final item in dish.amounts) item.displayName];
        final text = [
          dish.name,
          dish.kind,
          ...dish.tags,
          ...dish.ingredientNames,
          ...foods,
        ].join(' ').toLowerCase();
        final score =
            (query.contains(dish.name.toLowerCase()) ? 38 : 0) +
            8 * terms.where(text.contains).length +
            brief.tasteFit(dish) +
            (dish.profile == null || dish.profile!.servings != null ? 3 : 0) +
            13 * dish.ingredientNames.where(brief.hasFood).length +
            (dish.tags.contains(brief.scene) ? 6 : 0) +
            (brief.favorites.contains(dish.id) ? 16 : 0) +
            _historyFit(dish, brief.cookingHistory) +
            (dish.hasPrice ? 2 : 0);
        return (dish: dish, score: score);
      }).toList()..sort((a, b) {
        final byScore = b.score.compareTo(a.score);
        return byScore != 0
            ? byScore
            : a.dish.estimatedMinutes.compareTo(b.dish.estimatedMinutes);
      });
  final chosen = <Dish>{
    ...candidates.where((dish) => brief.locked.contains(dish.id)),
  };
  for (final row in ranked.take(limit ~/ 2)) {
    chosen.add(row.dish);
  }
  final coveredCourses = chosen.map((dish) => dish.mealCourse).toSet();
  for (final row in ranked) {
    if (chosen.length == limit) break;
    final course = row.dish.mealCourse;
    if (mealCoreCourses.contains(course) && coveredCourses.add(course)) {
      chosen.add(row.dish);
    }
  }
  final coveredKinds = chosen.map((dish) => dish.kind).toSet();
  for (final row in ranked) {
    if (chosen.length == limit) break;
    if (coveredKinds.add(row.dish.kind)) chosen.add(row.dish);
  }
  for (final row in ranked) {
    if (chosen.length == limit) break;
    chosen.add(row.dish);
  }
  return chosen.toList();
}

String normalizeFood(String name) => switch (name.trim()) {
  '西红柿' => '番茄',
  '大蒜' => '蒜',
  '大葱' || '小葱' || '香葱' => '葱',
  '虾仁' => '虾',
  _ => name.trim(),
};

Set<String> ingredientNames(String text) => text
    .split(RegExp(r'[、，,；;\s]+'))
    .map(normalizeFood)
    .where((name) => name.isNotEmpty)
    .toSet();

class MealProblem implements Exception {
  const MealProblem(this.message);
  final String message;
}

List<Dish> chooseMenu(
  MealBrief brief,
  List<Dish> candidates, {
  List<String>? ranking,
}) {
  final missing = brief.locked.difference(
    candidates.map((dish) => dish.id).toSet(),
  );
  if (missing.isNotEmpty) {
    final names = dishes
        .where((dish) => missing.contains(dish.id))
        .map((dish) => dish.name);
    throw MealProblem('保留的${names.join('、')}与厨具、预算或忌口冲突，请核对条件。');
  }
  final reserved = candidates
      .where((dish) => brief.locked.contains(dish.id))
      .toList();
  if (reserved.map((dish) => dish.family).toSet().length < reserved.length) {
    throw const MealProblem('同一种主料保留了一道菜的两种做法，请选择其中一种。');
  }
  if (brief.locked.length > brief.count) {
    throw const MealProblem('保留菜品数超过计划菜数，请增加菜数或取消部分保留。');
  }
  if (candidates.length < brief.count) {
    throw MealProblem('现有厨具、预算和忌口下只有 ${candidates.length} 道候选。可以减少菜数或补充厨具。');
  }
  candidates = shortlistRecipes(brief, candidates, 18);
  final ranks = {
    for (final (index, id) in (ranking ?? <String>[]).indexed) id: index,
  };
  final historyFit = {
    for (final dish in candidates)
      dish.id: _historyFit(dish, brief.cookingHistory),
  };
  final courses = {for (final dish in candidates) dish.id: dish.mealCourse};
  final bonuses = {
    for (final dish in candidates)
      dish.id:
          (ranks.isEmpty ? 0 : math.max(0, 36 - (ranks[dish.id] ?? 36) * 2)) +
          (dish.tags.contains(brief.scene) ? 12 : 0) +
          historyFit[dish.id]! +
          (brief.request.contains(dish.name) ? 32 : 0) +
          (brief.favorites.contains(dish.id) ? 13 : 0) +
          (brief.inventory.isEmpty
              ? 0
              : dish.ingredientNames.where(brief.hasFood).length * 13 -
                    dish.ingredientNames
                            .where((food) => !brief.hasFood(food))
                            .length *
                        5) +
          (brief.goal.contains('减脂') && dish.tags.contains('清淡') ? 11 : 0) +
          (brief.skill == '轻松' && dish.steps.length < 3 ? 6 : 0) +
          brief.tasteFit(dish) +
          (brief.request.contains('下酒') && dish.tags.contains('下酒') ? 10 : 0),
  };
  var bestScore = -1000000;
  List<Dish>? best;
  final selected = <Dish>[];

  void search(int next, int cost, int points) {
    if (selected.length == brief.count) {
      if (!selected.map((dish) => dish.id).toSet().containsAll(brief.locked)) {
        return;
      }
      final kinds = selected.map((dish) => dish.kind).toSet();
      final familiarKinds = selected
          .where((dish) => historyFit[dish.id]! >= 8)
          .map((dish) => dish.kind)
          .toSet();
      final complementary = familiarKinds.isEmpty
          ? 0
          : kinds.difference(familiarKinds).length * 7;
      final covered = selected.map((dish) => courses[dish.id]!).toSet();
      final score =
          points +
          complementary +
          kinds.length * 8 +
          covered.intersection(mealCoreCourses).length * 24 -
          math.max(
                0,
                selected
                        .where((dish) => courses[dish.id] == MealCourse.staple)
                        .length -
                    1,
              ) *
              38 +
          (brief.scene == '正式招待' && selected.any((dish) => dish.id == 'fish')
              ? 12
              : 0);
      if (score > bestScore) {
        best = List.of(selected);
        bestScore = score;
      }
      return;
    }
    final lastIndex = candidates.length - (brief.count - selected.length);
    for (var i = next; i <= lastIndex; i++) {
      final dish = candidates[i];
      if (selected.any((item) => item.family == dish.family)) continue;
      final nextCost = cost + dish.costCents(brief.people);
      if (nextCost > brief.budgetCents) continue;
      selected.add(dish);
      search(i + 1, nextCost, points + bonuses[dish.id]!);
      selected.removeLast();
    }
  }

  search(0, 0, 0);
  final menu = best;
  if (menu == null) {
    throw const MealProblem('当前预算不足以搭配这么多道菜，请减少菜数或提高预算。');
  }
  const order = ['凉菜', '主菜', '热菜', '蔬菜', '汤', '主食'];
  menu.sort((a, b) => order.indexOf(a.kind).compareTo(order.indexOf(b.kind)));
  return menu;
}

List<Dish> improveMenuBalance(
  MealBrief brief,
  List<Dish> proposed,
  List<Dish> candidates, {
  required int availableMinutes,
}) {
  final customMix = RegExp(
    r'不(?:想|要|吃|做|放)(?:主食|米饭|蔬菜|素菜|荤菜)|低碳|生酮|只(?:吃|做|要)|全素',
  );
  if (customMix.hasMatch('${brief.request} ${brief.savedTaste}')) {
    return proposed;
  }

  final roles = <String, MealCourse>{
    for (final dish in {...proposed, ...candidates}) dish.id: dish.mealCourse,
  };
  int balance(List<Dish> menu) {
    final courses = menu.map((dish) => roles[dish.id]!).toList();
    final coverage = courses.toSet().intersection(mealCoreCourses).length;
    final staples = courses
        .where((course) => course == MealCourse.staple)
        .length;
    return 2 * coverage - math.max(0, staples - 1);
  }

  var menu = proposed;
  var score = balance(menu);
  if (score == 2 * mealCoreCourses.length) return menu;
  final options = shortlistRecipes(brief, candidates, 26);
  for (var pass = 0; pass < mealCoreCourses.length; pass++) {
    final cost = menu.fold(
      0,
      (sum, dish) => sum + dish.costCents(brief.people),
    );
    List<Dish>? best;
    var bestScore = score;
    var bestFit = -1000;
    // Try the latest choices first to keep as much of the proposed menu as possible.
    for (var index = menu.length - 1; index >= 0; index--) {
      final current = menu[index];
      if (brief.locked.contains(current.id)) continue;
      for (final candidate in options) {
        if (roles[candidate.id] == roles[current.id] ||
            cost +
                    candidate.costCents(brief.people) -
                    current.costCents(brief.people) >
                brief.budgetCents ||
            menu.any(
              (dish) => dish != current && dish.family == candidate.family,
            )) {
          continue;
        }
        final taste = brief.tasteFit(candidate) - brief.tasteFit(current);
        if (taste < 0 ||
            (candidate.estimatedMinutes > current.estimatedMinutes &&
                candidate.estimatedMinutes > availableMinutes)) {
          continue;
        }
        final trial = List<Dish>.of(menu)..[index] = candidate;
        final coverage = balance(trial);
        if (coverage <= score) continue;
        final fit = taste + (candidate.tags.contains(brief.scene) ? 2 : 0);
        if (coverage > bestScore || (coverage == bestScore && fit > bestFit)) {
          best = trial;
          bestScore = coverage;
          bestFit = fit;
        }
      }
    }
    if (best == null) break;
    menu = best;
    score = bestScore;
  }
  return menu;
}

int _historyFit(Dish dish, List<CookedDish> history) {
  const occasions = {'家常', '朋友小聚', '正式招待'};
  var score = 0;
  for (final entry in history) {
    final known = entry.dish;
    if (known.id == dish.id) return 12 + math.min(entry.meals, 3) * 2;
    if (known.family == dish.family) {
      score = math.max(score, 11);
    } else if (known.kind == dish.kind &&
        dish.tags.any(
          (tag) => !occasions.contains(tag) && known.tags.contains(tag),
        )) {
      score = math.max(score, 8);
    }
  }
  return score;
}

class ScheduledStep {
  const ScheduledStep({
    required this.id,
    required this.dish,
    required this.title,
    required this.start,
    required this.minutes,
    required this.resources,
    required this.dependencies,
  });

  final String id;
  final String dish;
  final String title;
  final int start;
  final int minutes;
  final List<String> resources;
  final Set<String> dependencies;
  int get end => start + minutes;
}

List<ScheduledStep> scheduleMeal(MealBrief brief, List<Dish> menu) {
  // Active tasks get a person. Passive steaming and rice cooking do not.
  // Start the staple first so its waiting period can overlap other dishes.
  final ordered = [
    ...menu.where((d) => d.id == 'rice'),
    ...menu.where((d) => d.id != 'rice'),
  ];
  final waiting =
      <({String id, String dish, RecipeStep step, String? previous})>[
        for (final dish in ordered)
          for (final (i, step) in dish.steps.indexed)
            (
              id: '${dish.id}-$i',
              dish: dish.name,
              step: step,
              previous: i == 0 ? null : '${dish.id}-${i - 1}',
            ),
      ];
  final busyUntil = <String, int>{};
  final lastOnLane = <String, String>{};
  final done = <String, ScheduledStep>{};
  while (waiting.isNotEmpty) {
    var bestIndex = -1;
    ScheduledStep? best;
    for (final (index, task) in waiting.indexed) {
      final prior = done[task.previous];
      if (task.previous != null && prior == null) continue;
      var start = prior?.end ?? 0;
      final lanes = <String>[];
      final dependencies = <String>{if (prior != null) prior.id};
      for (final type in task.step.needs) {
        final available = brief.resources[type]!;
        final lane = available.reduce(
          (a, b) => (busyUntil[a] ?? 0) <= (busyUntil[b] ?? 0) ? a : b,
        );
        lanes.add(lane);
        start = math.max(start, busyUntil[lane] ?? 0);
        final earlier = lastOnLane[lane];
        if (earlier != null) dependencies.add(earlier);
      }
      if (best == null || start < best.start) {
        bestIndex = index;
        best = ScheduledStep(
          id: task.id,
          dish: task.dish,
          title: task.step.title,
          start: start,
          minutes: task.step.minutes,
          resources: lanes,
          dependencies: dependencies,
        );
      }
    }
    if (best == null) throw StateError('Could not find an available task');
    done[best.id] = best;
    waiting.removeAt(bestIndex);
    for (final lane in best.resources) {
      busyUntil[lane] = best.end;
      lastOnLane[lane] = best.id;
    }
  }
  return done.values.toList();
}

Map<String, ({int start, int end})> forecastSteps(
  List<ScheduledStep> steps,
  Map<String, int> delays,
) {
  final windows = <String, ({int start, int end})>{};
  for (final step in steps) {
    var start = step.start;
    for (final prior in step.dependencies) {
      start = math.max(start, windows[prior]!.end);
    }
    windows[step.id] = (
      start: start,
      end: start + step.minutes + (delays[step.id] ?? 0),
    );
  }
  return windows;
}
