import 'dart:math' as math;

import 'recipe_portions.dart';
import 'preference_ranker.dart';
import 'requirement_intent.dart';
import 'staple_types.dart';

export 'recipe_portions.dart' show RecipeAmount, recipeQuantity;
export 'requirement_intent.dart' show RequirementIntent;
export 'staple_types.dart';

typedef Ingredient = ({String name, int grams});
typedef RecipeStep = ({String title, int minutes, List<String> needs});

enum Attendance { active, handsFree, light }

bool needsCook(RecipeStep step) => step.needs.any(
  (n) => n == 'cook' || n.startsWith('owner_'),
);

Attendance defaultAttendance(RecipeStep step) {
  if (needsCook(step)) return Attendance.active;
  if (step.needs.contains('wok') || step.needs.contains('stockpot')) {
    return Attendance.light;
  }
  return Attendance.handsFree;
}

const kitchenResourceNames = {
  'cook': '下厨人手',
  'burner': '灶口',
  'wok': '炒锅',
  'steamer': '蒸锅',
  'rice_cooker': '电饭锅',
  'oven': '烤箱',
  'microwave': '微波炉',
  'board': '菜板',
  'sink': '水槽',
  'prep_bowl': '备料碗',
  'frying_pan': '平底锅',
  'stockpot': '汤锅',
  'air_fryer': '空气炸锅',
  'pressure_cooker': '电压力锅',
  'blender': '料理机',
  'kettle': '电水壶',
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
    this.waitSteps = const {},
    this.attendance = const {},
    this.finishDetails = const {},
    this.parents = const {},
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

  /// Timer index in Dish.steps -> number of independent prep steps following
  /// it. These timers do not consume an extra picture or recipe direction.
  final Map<int, int> waitSteps;

  // Expanded task indices, independent of source direction/frame indices.
  final Map<int, Attendance> attendance;
  final Map<int, String> finishDetails;
  final Map<int, List<int>> parents;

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

enum TableRole {
  meat('荤菜'),
  vegetable('素菜'),
  meatlessProtein('蛋豆类'),
  staple('主食'),
  soup('汤'),
  other('其他');

  const TableRole(this.label);
  final String label;
}

final _animalIngredient = RegExp(
  r'午餐肉|肉丝|肉片|肉糜|猪肉|猪排|猪肘|猪蹄|牛肉|牛腩|牛排|羊肉|羊排|五花|排骨|肉末|肉馅|瘦肉|碎肉|培根|火腿|香肠|腊肉|叉烧|里脊|猪油|鸡(?:肉|胸|腿|翅|爪|汤|油|胗|肝)|鸭(?:肉|腿|胸|血)|鹅肉|鸡精|鸡粉|^鸡$|^鸭$|鱼(?!香|腥草|豉油)|虾(?!米椒)|蟹(?!味菇)|蛤蜊|花蛤|扇贝|瑶柱|贝柱|牡蛎|生蚝|蚝油|鱿鱼|章鱼|墨鱼|鱼露|骨汤|骨头汤|鲍鱼|海参|肉松|明胶|\b(?:meat|beef|veal|pork|lard|lamb|mutton|bacon|ham|sausage|anchov(?:y|ies)|gelatin|gelatine|chicken|duck|turkey|fish|salmon|tuna|cod|shrimp|prawns?|crab|scallops?|oyster|clams?|mussels?|squid|octopus)\b',
  caseSensitive: false,
);
final _eggDairy = RegExp(
  r'鸡蛋|鸭蛋|鹌鹑蛋|蛋黄|蛋清|蛋白液|牛奶|奶粉|乳酪|奶酪|芝士|黄油|酸奶|奶油|炼乳|\b(?:eggs?|milk|butter|cheese|yogurt|yoghurt|whey|cream|ghee)\b',
  caseSensitive: false,
);
final _plantVariant = RegExp(
  r'^(?:素鸡|素鸭|素火腿|素蚝油|素肉|植物肉|植物黄油|燕麦奶|豆奶|椰奶|椰浆|纯素|vegan\b|vegetarian\b|plant[- ]based\b|oyster mushrooms?\b|(?:coconut|oat|soy|almond) milk\b|coconut cream\b|peanut butter\b|almond butter\b)',
  caseSensitive: false,
);
bool _containsIngredient(RecipeAmount amount, RegExp pattern) => [
  amount.displayName,
  amount.name,
].any((text) => !_plantVariant.hasMatch(text.trim()) && pattern.hasMatch(text));

final _meatContent =
    Expando<({bool animal, bool eggDairy, bool meatMain, bool savoryStock})>();
({bool animal, bool eggDairy, bool meatMain, bool savoryStock})
_tableIngredients(Dish dish) => _meatContent[dish] ??= (
  animal: dish.amounts.any(
    (amount) => _containsIngredient(amount, _animalIngredient),
  ),
  eggDairy: dish.amounts.any(
    (amount) => _containsIngredient(amount, _eggDairy),
  ),
  meatMain: _mainIngredients(dish)
      .any((amount) => _containsIngredient(amount, _animalIngredient)),
  savoryStock: dish.amounts.any(
    (amount) =>
        _brothIngredient(amount) &&
        !RegExp(
          r'蔬菜|菌菇|素高汤|vegetable|mushroom|vegan',
          caseSensitive: false,
        ).hasMatch('${amount.name} ${amount.displayName}') &&
        !RegExp(
          r'^\s*(?:温水|热水|凉水|清水|水|water)\s*$',
          caseSensitive: false,
        ).hasMatch(amount.name),
  ),
);

final _tableRoles = Expando<TableRole>();
final _stapleTypes = Expando<StapleType>();
final _stapleTypeComputed = Expando<bool>();
final _compositeStaples = Expando<bool>();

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
    (sum, role) => sum + _foodByCourse[role]! * math.sqrt(groups[role]!.length),
  );
  final tableScale = _tableFoodPerDiner / totalTargets;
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
    final foodBudget =
        _foodByCourse[role]! * math.sqrt(dishes.length) * tableScale * people;
    final brothBudget = _brothPerDiner * people * math.min(1.0, tableScale);
    var foodLeft = foodBudget;
    var brothLeft = brothBudget;
    var platesLeft = dishes.length;
    for (final dish in dishes) {
      final factor = fixedFactors[dish.id];
      if (factor == null) continue;
      final original = yields[dish.id]!;
      final scale = original.base == null
          ? null
          : people * factor / original.base!;
      foodLeft -= scale == null || original.food == null
          ? foodBudget / dishes.length
          : original.food! * scale;
      brothLeft -= scale == null || original.broth == null
          ? brothBudget / dishes.length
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

const _categories = {'荤菜', '素菜', '主食', '甜点', '汤', '饮品'};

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
    this.caloriesKcal,
  });

  final String id;
  final String name;
  final String kind;
  final int priceForFour;
  final List<String> tags;
  final List<Ingredient> ingredients;
  final List<RecipeStep> steps;
  final RecipeProfile? profile;

  /// Estimated kcal per serving. Kept separate from searchable labels.
  final int? caloriesKcal;

  /// The catalog category can differ from the original scheduling kind.
  String get category => tags.where(_categories.contains).firstOrNull ?? kind;
  List<String> get recommendationTags =>
      tags.where((tag) => tag != category && tag != profile?.collection).toList();

  /// Null means ordinary free text. Exact filters take precedence over a
  /// substring in another tag, a dish name, or an ingredient.
  bool? matchesCatalogFilter(String term) => switch (term.trim()) {
    '减脂' || '减脂餐' => tags.contains('减脂餐') ||
        (!tags.contains('非减脂餐') && name.contains('减脂') && !name.contains('非减脂')),
    '非减脂' || '非减脂餐' => tags.contains('非减脂餐'),
    '低卡' || '低热量' => _calorieBucket(caloriesKcal) == '低卡',
    '素食' || '素食餐' => !containsAnimalFlesh && !usesUnverifiedStock,
    '素菜' => !containsAnimalFlesh &&
        !usesUnverifiedStock &&
        (category == '素菜' || category == '蔬菜'),
    _ => null,
  };

  bool matchesCatalogTag(String query) =>
      matchesCatalogFilter(query) ??
      tags.any((tag) => tag.toLowerCase().contains(_cuisineAliases[query] ?? query));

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
    if (kind == '主食' ||
        category == '主食' ||
        tags.contains('主食') ||
        id == 'corn') {
      return MealCourse.staple;
    }
    if (kind == '汤') return MealCourse.soup;
    final main = amounts.where((item) => !item.seasoning).firstOrNull;
    final description = '$name ${main?.displayName ?? ''} ${main?.name ?? ''}';
    if (_proteinFood.hasMatch(description)) return MealCourse.protein;
    if (kind == '蔬菜' || _vegetableFood.hasMatch(description)) {
      return MealCourse.vegetable;
    }
    return MealCourse.other;
  }

  /// 主食子类型（rice/noodle/dough/congee/coarse），非主食菜为 `null`。
  StapleType? get stapleType {
    if (_stapleTypeComputed[this] == true) return _stapleTypes[this];
    final computed = classifyStapleType(
      id: id,
      name: name,
      kind: kind,
      category: category,
      tags: tags,
    );
    if (computed != null) _stapleTypes[this] = computed;
    _stapleTypeComputed[this] = true;
    return computed;
  }

  /// 是否属于自带明显肉菜的复合主食。
  bool get isCompositeStaple =>
      _compositeStaples[this] ??
      (_compositeStaples[this] = computeIsCompositeStaple(
        id: id,
        name: name,
        type: stapleType,
      ));

  /// 是否属于所选类型对应的自动推荐主食白名单。
  bool get isAutoStapleWhitelisted =>
      isWhitelistedAutoStapleId(id, stapleType);

  bool get containsAnimalFlesh => category == '荤菜' || _tableIngredients(this).animal;
  bool get containsEggOrDairy => _tableIngredients(this).eggDairy;
  bool get usesUnverifiedStock => _tableIngredients(this).savoryStock;

  TableRole get tableRole => _tableRoles[this] ??= switch (mealCourse) {
    MealCourse.staple => TableRole.staple,
    MealCourse.soup => TableRole.soup,
    _ when category == '荤菜' || _tableIngredients(this).meatMain => TableRole.meat,
    MealCourse.vegetable => TableRole.vegetable,
    MealCourse.protein when !containsAnimalFlesh => TableRole.meatlessProtein,
    _ => TableRole.other,
  };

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
const _stew = [
  _prep,
  (title: '炒香并加水烧开', minutes: 3, needs: _wok),
  (title: '小火焖煮，留意水量', minutes: 11, needs: ['burner', 'wok']),
  (title: '检查、收汁装盘', minutes: 2, needs: _wok),
  _wash,
];

List<Dish> _dishes = _legacyDishes;
List<Dish> get dishes => _dishes;
Map<String, Dish> _recipesById = {
  for (final dish in _legacyDishes) dish.id: dish,
};
Set<String> _publishedRecipeIds = const {};
Dish? recipeById(String id) => _recipesById[id];
bool isPublishedRecipe(String id) => _publishedRecipeIds.contains(id);
Map<String, Set<String>>? _cachedPreferenceFeatures;
Map<String, Set<String>> get _catalogPreferenceFeatures =>
    _cachedPreferenceFeatures ??= {
      for (final dish in dishes)
        dish.id: {
          'course:${dish.category}',
          for (final origin in dish.profile?.origins ?? const [])
            'origin:$origin',
          for (final taste in recipeTastes(dish)) 'taste:$taste',
          if (dish.tags.contains('早餐')) 'meal:早餐',
          if (dish.tags.contains('正餐')) 'meal:正餐',
          if (dish.tags.contains('减脂餐'))
            'diet:减脂餐'
          else if (dish.tags.contains('非减脂餐'))
            'diet:非减脂餐',
          if (_calorieBucket(dish.caloriesKcal) case final bucket?) 'kcal:$bucket',
          for (final tag in dish.tags)
            if (_catalogFlavors.contains(tag)) 'taste:$tag',
          for (final item
              in dish.amounts.where((item) => !item.seasoning).take(5))
            'ingredient:${normalizeFood(item.displayName).toLowerCase()}',
          for (final method in RegExp(
            r'清蒸|蒸|烤|炸|煎|炒|炖|焖|煮|凉拌',
          ).allMatches([dish.name, ...dish.tags].join(' ')))
            'method:${method.group(0)}',
        },
    };

const _catalogFlavors = {
  '偏辣', '咸鲜', '甜口', '清淡', '酱香', '酸甜口', '奶香', '麻辣',
  '五香', '酸辣', '蒜香', '咖喱', '葱香', '孜然', '椒盐', '黑椒',
};

String? _calorieBucket(int? kcal) => switch (kcal) {
  null || <= 0 => null,
  < 200 => '低卡',
  < 400 => '中卡',
  _ => '高卡',
};

void installRecipeData(List<Dish> loaded, {List<Dish>? published}) {
  final byId = {for (final dish in _legacyDishes) dish.id: dish};
  for (final dish in loaded) {
    if (byId.containsKey(dish.id)) {
      throw FormatException('Duplicate recipe ID: ${dish.id}');
    }
    byId[dish.id] = dish;
  }
  _publishedRecipeIds = published?.map((dish) => dish.id).toSet() ?? const {};
  _recipesById = {
    ...byId,
    if (published != null)
      for (final dish in published) dish.id: dish,
  };
  _dishes = List.unmodifiable(published ?? byId.values);
  _cachedPreferenceFeatures = null;
}

Map<String, int> completedRecipeCounts(Iterable<Map<String, dynamic>> meals) {
  final counts = <String, int>{};
  for (final meal in meals.take(24)) {
    if (meal['dish_ids'] case final List ids) {
      for (final id in ids.whereType<String>().toSet()) {
        counts.update(id, (value) => value + 1, ifAbsent: () => 1);
      }
    }
  }
  return counts;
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
    (title: '加水煮开', minutes: 2, needs: _wok),
    (title: '小火慢煮，留意水量', minutes: 10, needs: ['burner', 'wok']),
    (title: '检查并沥干', minutes: 1, needs: _wok),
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
    (title: '上汽后放入蛋液', minutes: 2, needs: _steam),
    (title: '隔水蒸蛋', minutes: 11, needs: ['burner', 'steamer']),
    (title: '检查并出锅', minutes: 1, needs: _steam),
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
  int? requestedCount,
});

RecipeRequest recipeRequest(String request) {
  final whitespace = RegExp(r'\s+');
  final text = request.replaceAll(whitespace, '').toLowerCase();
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
      final needle = phrase.replaceAll(whitespace, '').toLowerCase();
      if (needle.isEmpty) continue;
      for (
        var start = text.indexOf(needle);
        start != -1;
        start = text.indexOf(needle, start + needle.length)
      ) {
        final prefix = text.substring(0, start).split(RegExp(r'[，,。；;、]')).last;
        if (RegExp(r'(?:不想|不要|不吃|别做|已有|已经有|家里有|有剩)(?:吃|做)?$')
            .hasMatch(prefix)) {
          continue;
        }
        hits.add((dish: dish, start: start, end: start + needle.length));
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
  final countMatch = RegExp(r'(?<![0-9])([一二两三四五六七八九十]|[0-9]{1,2})道(?:菜)?')
      .firstMatch(text);
  final countText = countMatch?.group(1) ?? '';
  const chineseCounts = {
    '一': 1,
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
      (!addsDishes || (!wantsMore && requestedCount == named.length));
  final single =
      (!addsDishes || requestedCount == 1) &&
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
    requestedCount: requestedCount ?? (asksForOne ? 1 : null),
  );
}

typedef CookedDish = ({Dish dish, int meals});

bool needsMealIdeas(String request) {
  final description = request.replaceAll(RegExp(r'\s+'), '');
  return RegExp(
    r'(?:不知道|不确定|没想好|没决定|想不出|想不到|纠结)[^，。！？；,]{0,12}(?:吃|做|煮)(?:点)?(?:什么|啥|哪道菜|哪些菜)'
    r'|(?:吃|做)(?:点)?(?:什么|啥)(?:好|呢)?(?=$|[？?。！，,；;])'
    r'|没主意|菜单灵感|随便推荐(?:几个|几道)?菜',
  ).hasMatch(description);
}

List<CookedDish> cookingHistoryFor(
  String request,
  Iterable<Map<String, dynamic>> completedMeals,
) {
  if (!needsMealIdeas(request)) return const [];
  final known = _recipesById;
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

final _tastePatterns = <String, RegExp>{
  '清淡': RegExp(r'清淡|清蒸|清炒|白灼|白切|清汤'),
  '香辣': RegExp(
    r'麻辣|香辣|辣椒|辣酱|干锅|水煮牛肉|泡椒|'
    r'微辣|中辣|重辣|超辣|特辣|较辣|偏辣|口味偏辣|'
    r'吃辣|要辣|来点辣|辣一点|辣一些|辣些|辣菜|辣味|无辣不欢|'
    r'\b(chilli|chili|cayenne)\b',
  ),
  '酸甜': RegExp(r'酸甜|糖醋|咕噜|sweet and sour'),
  '酸辣': RegExp(r'酸辣|hot and sour'),
  '酱香': RegExp(r'酱香|红烧|香菇焖|卤味|照烧|teriyaki'),
  '蒜香': RegExp(r'蒜香|蒜蓉|蒜泥'),
  '咖喱': RegExp(r'咖喱|curry'),
};
final _recipeTastes = Expando<Set<String>>();
Set<String> recipeTastes(Dish dish) =>
    _recipeTastes[dish] ??= _inferTastes(dish);

Set<String> _inferTastes(Dish dish) {
  final text = [
    dish.name,
    ...dish.tags,
    ...dish.ingredientNames,
    ...dish.amounts.map((item) => item.displayName),
  ].join(' ').toLowerCase();
  return {
    for (final entry in _tastePatterns.entries)
      if (entry.value.hasMatch(text)) entry.key,
  };
}

Map<String, int> cookingTasteClues(Iterable<Map<String, dynamic>> completed) {
  final byId = _recipesById;
  final counts = <String, int>{};
  for (final meal in completed.take(10)) {
    if (meal['dish_ids'] is! List) continue;
    final tastes = {
      for (final id in (meal['dish_ids'] as List).whereType<String>())
        if (byId[id] case final dish?) ...recipeTastes(dish),
    };
    for (final taste in tastes) {
      counts.update(taste, (value) => value + 1, ifAbsent: () => 1);
    }
  }
  return Map.fromEntries(counts.entries.where((entry) => entry.value >= 2));
}

Map<String, List<String>> kitchenAppliances({
  required int burners,
  required bool wok,
  required bool steamer,
  required bool riceCooker,
  required bool oven,
  required bool microwave,
  Map<String, int> quantities = const {},
}) => {
  'burner': [for (var i = 1; i <= burners; i++) '灶口 $i'],
  'wok': kitchenSlots('wok', wok ? quantities['wok'] ?? 1 : 0),
  'steamer': kitchenSlots('steamer', steamer ? quantities['steamer'] ?? 1 : 0),
  'rice_cooker': kitchenSlots(
    'rice_cooker',
    riceCooker ? quantities['rice_cooker'] ?? 1 : 0,
  ),
  'oven': kitchenSlots('oven', oven ? quantities['oven'] ?? 1 : 0),
  'microwave': kitchenSlots(
    'microwave',
    microwave ? quantities['microwave'] ?? 1 : 0,
  ),
};

List<String> kitchenSlots(String kind, int quantity) {
  final name = kitchenResourceNames[kind]!;
  return [for (var i = 0; i < quantity; i++) i == 0 ? name : '$name ${i + 1}'];
}

class MealBrief {
  MealBrief({
    required this.scene,
    required this.people,
    required this.count,
    this.budgetCents = 0,
    this.usesDefaultBudget = true,
    this.dishOwners = const {},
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
    this.toolQuantities = const {},
    this.cookSkills = const {},
    this.inventory = const {},
    this.locked = const {},
    this.favorites = const {},
    this.lessLiked = const {},
    this.cookingHistory = const [],
    this.completedRecipeCounts = const {},
    this.goal = '',
    this.skill = '',
    this.savedTaste = '',
    this.historyTastes = const {},
    this.recentSuggestions = const {},
    this.intent,
    this.stapleType,
  });

  final String scene;
  final int people;
  final int count;
  final int budgetCents;
  final bool usesDefaultBudget;
  final Map<String,int> dishOwners;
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
  final Map<String, int> toolQuantities;
  final Map<String, Map<String, double>> cookSkills;
  final Set<String> inventory;
  final Set<String> locked;
  final Set<String> favorites;
  final Set<String> lessLiked;
  final List<CookedDish> cookingHistory;
  final Map<String, int> completedRecipeCounts;
  final String goal;
  final String skill;
  final String savedTaste;
  final Map<String, int> historyTastes;
  final Set<String> recentSuggestions;
  final RequirementIntent? intent;

  /// 本餐主食类型约束：`null` 表示未指定（兼容旧逻辑），5 种食材类型为独立主食配额，
  /// `StapleType.none` 表示不要主食。
  final StapleType? stapleType;

  /// 是否启用“额外配 1 份主食、主食不占 count”的独立主食槽。
  bool get wantsIndependentStaple =>
      stapleType != null && stapleType != StapleType.none;

  MealBrief copyWith({
    Map<String,int>? dishOwners,
    String? scene,
    int? people,
    int? count,
    int? budgetCents,
    DateTime? serveAt,
    String? request,
    String? avoid,
    int? cooks,
    int? burners,
    bool? hasWok,
    bool? hasSteamer,
    bool? hasRiceCooker,
    bool? hasOven,
    bool? hasMicrowave,
    Map<String, int>? toolQuantities,
    Set<String>? inventory,
    Set<String>? locked,
    Set<String>? favorites,
    Set<String>? lessLiked,
    List<CookedDish>? cookingHistory,
    Map<String, int>? completedRecipeCounts,
    String? goal,
    String? skill,
    String? savedTaste,
    Map<String, int>? historyTastes,
    Set<String>? recentSuggestions,
    RequirementIntent? intent,
    StapleType? stapleType,
    bool clearStapleType = false,
  }) => MealBrief(
    scene: scene ?? this.scene,
    dishOwners: dishOwners ?? this.dishOwners,
    people: people ?? this.people,
    count: count ?? this.count,
    budgetCents: budgetCents ?? this.budgetCents,
    usesDefaultBudget: budgetCents == null && usesDefaultBudget,
    serveAt: serveAt ?? this.serveAt,
    request: request ?? this.request,
    avoid: avoid ?? this.avoid,
    cooks: cooks ?? this.cooks,
    burners: burners ?? this.burners,
    hasWok: hasWok ?? this.hasWok,
    hasSteamer: hasSteamer ?? this.hasSteamer,
    hasRiceCooker: hasRiceCooker ?? this.hasRiceCooker,
    hasOven: hasOven ?? this.hasOven,
    hasMicrowave: hasMicrowave ?? this.hasMicrowave,
    toolQuantities: toolQuantities ?? this.toolQuantities,
    cookSkills: cookSkills,
    inventory: inventory ?? this.inventory,
    locked: locked ?? this.locked,
    favorites: favorites ?? this.favorites,
    lessLiked: lessLiked ?? this.lessLiked,
    cookingHistory: cookingHistory ?? this.cookingHistory,
    completedRecipeCounts: completedRecipeCounts ?? this.completedRecipeCounts,
    goal: goal ?? this.goal,
    skill: skill ?? this.skill,
    savedTaste: savedTaste ?? this.savedTaste,
    historyTastes: historyTastes ?? this.historyTastes,
    recentSuggestions: recentSuggestions ?? this.recentSuggestions,
    intent: intent ?? this.intent,
    stapleType: clearStapleType ? null : (stapleType ?? this.stapleType),
  );

  MealBrief withPeople(int servings) => copyWith(people: servings);

  bool hasFood(String name) => inventory.contains(normalizeFood(name));

  late final preferenceRanker = PreferenceRanker(
    _catalogPreferenceFeatures,
    favorites: favorites,
    lessLiked: lessLiked,
    cooked: completedRecipeCounts,
  );

  late final resources = <String, List<String>>{
    'cook': [for (var i = 1; i <= cooks; i++) '备餐人 $i'],
    ...kitchenAppliances(
      burners: burners,
      wok: hasWok,
      steamer: hasSteamer,
      riceCooker: hasRiceCooker,
      oven: hasOven,
      microwave: hasMicrowave,
      quantities: toolQuantities,
    ),
    // Candidate filtering and table scheduling must see the same tools.
    'board': kitchenSlots('board', toolQuantities['board'] ?? 1),
    for (final kind in const [
      'sink',
      'prep_bowl',
      'frying_pan',
      'stockpot',
      'air_fryer',
      'pressure_cooker',
      'blender',
      'kettle',
    ])
      kind: kitchenSlots(kind, toolQuantities[kind] ?? 0),
  };

  late final excluded = <String>{
    ..._termsFromAvoidText(avoid),
    ...?intent?.excludeTerms,
    if (intent?.spiceLevel == 'none' ||
        intent?.excludeTerms.contains('辣') == true)
      '辣',
    if (intent == null && _avoidsSpicy.hasMatch(request)) '辣',
    if (intent == null &&
        !_asksForSpicy.hasMatch(_positiveRequest) &&
        _avoidsSpicy.hasMatch(savedTaste))
      '辣',
    ..._legacyRestrictedTerms(request),
  };

  late final _dietText = '$request $avoid'.replaceAll(RegExp(r'\s+'), '');
  late final vegan =
      intent?.vegan == true || RegExp(r'全素|纯素|严格素食|纯植物|不吃任何动物').hasMatch(_dietText);
  late final meatless =
      intent?.meatless == true ||
      vegan ||
      request.trim() == '素食' ||
          RegExp(
            r'(?:不(?:想|能|爱|喜欢)?吃|不要|不做|不放|忌)(?:任何|一点)?(?:肉类|肉(?!丸|末|馅|松)|荤菜|荤腥|荤食|荤)|只(?:想)?吃素|吃素食|素食餐|素食者|素食主义|只做素菜',
          ).hasMatch(_dietText) ||
          avoid.trim() == '肉' ||
          avoid.trim() == '荤';
  late final skipStaple = stapleType != null
      ? stapleType == StapleType.none
      : (intent?.skipStaple ??
          RegExp(r'不(?:想|能)?吃主食|不要主食|不做主食|低碳|生酮').hasMatch(_dietText));
  late final skipVegetable =
      intent?.skipVegetable ??
      RegExp(r'不(?:想|能)?吃(?:蔬菜|素菜)|不要(?:蔬菜|素菜)|只(?:想)?吃肉').hasMatch(_dietText);

  List<Dish> candidates({bool requirePrices = false}) => dishes.where((dish) {
    if (dish.steps.any(
      (step) => step.needs.any((need) => resources[need]?.isNotEmpty != true),
    )) {
      return false;
    }
    return allowsIngredients(dish);
  }).toList();

  bool allowsIngredients(Dish dish) =>
      (!meatless || !(dish.containsAnimalFlesh || dish.usesUnverifiedStock)) &&
      (!vegan || !dish.containsEggOrDairy) &&
      (!skipStaple ||
          dish.tableRole != TableRole.staple ||
          locked.contains(dish.id)) &&
      (!skipVegetable || dish.tableRole != TableRole.vegetable) &&
      !_matchesExclusion(dish);

  bool _matchesExclusion(Dish dish) =>
      excluded.any((term) => _matchesDishTerm(dish, term));

  late final _positiveRequest = request.toLowerCase().replaceAll(
    RegExp('$_spicyNegation(?:太|很|那么|这么|一点|任何)?[^，。；！？,;\\s]{0,16}'),
    ' ',
  );

  // An explicit refusal in the current request overrides stale defaults
  // and model keywords. “非减脂餐” is a positive request for its own class.
  late final _declinesDiet = RegExp(
    r'(?:不(?:想|要|用|需要|打算|追求|考虑|吃)?|别|拒绝|无需)(?:再|吃|做|选|推荐)?(?:减脂|低卡|低热量)',
  ).hasMatch(request.replaceAll(RegExp(r'\s+'), ''));
  late final _nonDiet = _positiveRequest.contains('非减脂') ||
      (intent?.keywords.any((word) => word.startsWith('非减脂')) ?? false);
  late final _discoveryKeywords = <String>{
    for (final word in intent?.keywords ?? const <String>[])
      if (word.trim().isNotEmpty &&
          !(_declinesDiet && _dietTerms.contains(word.trim())) &&
          !(_nonDiet && {'减脂', '减脂餐'}.contains(word.trim())))
        _cuisineAliases[word.trim()] ?? word.trim(),
  };

  late final _queryTopics = <String>{
    for (final entry in _mealTopics.entries)
      if (entry.value.hasMatch(_positiveRequest) ||
          _discoveryKeywords.any(entry.value.hasMatch))
        entry.key,
  };

  int discoveryFit(Dish dish) {
    final entry = _searchRecipe(dish);
    final keywords = _discoveryKeywords;
    final includes = intent?.includeIngredients ?? const <String>[];
    // 库存食材（如“冰箱里有西红柿”）不等于点了一道同名菜，不给 +64 菜名加分；其他想吃食材保持原权重。
    final wantedIncludes = [
      for (final term in includes)
        if (!inventory.contains(normalizeFood(term).toLowerCase()) &&
            !inventory.contains(term.toLowerCase()))
          term,
    ];
    final named =
        _positiveRequest.contains(entry.name) ||
        keywords.any((term) => !_dietTerms.contains(term) && entry.name.contains(term.toLowerCase())) ||
        wantedIncludes.any((term) => entry.name.contains(term.toLowerCase()));
    final ingredientMatches = intent != null
        ? includes.where((term) => _matchesDishTerm(dish, term)).length
        : entry.foods
              .where(
                (name) =>
                    name.length > 1 &&
                    (_positiveRequest.contains(name) ||
                        inventory.contains(name)),
              )
              .length;
    final inventoryMatches = intent == null
        ? 0
        : entry.foods
              .where((name) => name.length > 1 && inventory.contains(name))
              .length;
    final keywordMatches = intent == null
        ? 0
        : keywords.where((term) => _matchesDishTerm(dish, term)).length;
    final topics = entry.topics.intersection(_queryTopics).length;
    final originMatch =
        dish.profile?.origins.any(
          (origin) =>
              origin.length > 1 &&
              (_positiveRequest.contains(origin.toLowerCase()) ||
                  keywords.any(
                    (term) => origin.toLowerCase().contains(term.toLowerCase()),
                  )),
        ) ??
        false;
    final repeat = recentSuggestions.contains(dish.id) && !named;
    var timeFit = 0;
    if (intent != null) {
      if (intent!.quick) {
        timeFit += math.max(-15, 23 - dish.estimatedMinutes);
      }
      if (intent!.maxMinutes != null) {
        final limit = intent!.maxMinutes!;
        timeFit += dish.estimatedMinutes <= limit
            ? 22
            : -math.min(30, (dish.estimatedMinutes - limit) * 2);
      }
    } else {
      final quick =
          _positiveRequest.contains('省时') || _positiveRequest.contains('快手');
      timeFit += quick ? math.max(-15, 23 - dish.estimatedMinutes) : 0;
    }
    var courseFit = 0;
    if (intent != null) {
      if (intent!.mustHaveCourses.contains('soup') &&
          dish.tableRole == TableRole.soup) {
        courseFit += 30;
      }
      if (intent!.mustHaveCourses.contains('staple') &&
          dish.tableRole == TableRole.staple) {
        courseFit += 16;
      }
      if (intent!.mustHaveCourses.contains('protein') &&
          dish.mealCourse == MealCourse.protein &&
          dish.tableRole != TableRole.staple) {
        courseFit += 8;
      }
      if ((intent!.minVegetables ?? 0) > 0 &&
          dish.tableRole == TableRole.vegetable) {
        courseFit += 16;
      }
    }
    return timeFit +
        courseFit +
        (named ? 64 : 0) +
        math.min(ingredientMatches, 3) * 16 +
        math.min(inventoryMatches, 2) * 12 +
        math.min(keywordMatches, 3) * 14 +
        topics * 14 +
        (originMatch ? 32 : 0) +
        (repeat ? -26 : 0) -
        (lessLiked.contains(dish.id) && !named ? 90 : 0);
  }

  int tasteFit(Dish dish) {
    final wantsLight = intent != null
        ? intent!.goal == '清淡' ||
              intent!.goal == '控糖' ||
              intent!.tastes.contains('清淡')
        : _lightTaste.hasMatch(request);
    final wantsSpicy =
        (intent != null
            ? intent!.spiceLevel != null && intent!.spiceLevel != 'none'
            : _asksForSpicy.hasMatch(_positiveRequest)) &&
        !excluded.contains('辣');
    final light =
        wantsLight || (!wantsSpicy && _lightTaste.hasMatch(savedTaste));
    final spicy =
        !excluded.contains('辣') &&
        (wantsSpicy || (!wantsLight && _asksForSpicy.hasMatch(savedTaste)));
    final tags = [dish.name, ...dish.tags].join(' ');
    final tastes = recipeTastes(dish);
    final requestedFlavors = intent != null
        ? intent!.tastes.where(_tastePatterns.containsKey).toSet()
        : _tastePatterns.keys.where(_positiveRequest.contains).toSet();
    final history =
        wantsLight ||
            wantsSpicy ||
            requestedFlavors.isNotEmpty ||
            savedTaste.trim().isNotEmpty
        ? 0
        : tastes.fold(
            0,
            (score, tag) =>
                math.max(score, math.min(historyTastes[tag] ?? 0, 4) * 2),
          );
    final wantsLowCal = !_declinesDiet &&
        (_positiveRequest.contains('低卡') || _positiveRequest.contains('低热量'));
    final wantsFatLoss = !_declinesDiet && !_nonDiet &&
        (_positiveRequest.contains('减脂') ||
            (!wantsLowCal && (intent?.goal == '减脂' || goal == '减脂')));
    final wantsSweet =
        _positiveRequest.contains('甜口') ||
        _positiveRequest.contains('偏甜') ||
        savedTaste.contains('甜口');
    final fatLossScore = !wantsFatLoss && !_nonDiet
        ? 0
        : dish.tags.contains(_nonDiet ? '非减脂餐' : '减脂餐')
        ? 22
        : dish.tags.contains(_nonDiet ? '减脂餐' : '非减脂餐')
        ? -24
        : 0;
    return history +
        fatLossScore +
        (wantsLowCal && dish.matchesCatalogFilter('低卡') == true ? 22 : 0) +
        20 * requestedFlavors.where(tastes.contains).length +
        (light && _lightDish.hasMatch(tags) ? 18 : 0) +
        (light && _heavyDish.hasMatch(tags) ? -24 : 0) +
        (spicy && _spicyDish.hasMatch(tags) ? 18 : 0) +
        (wantsSweet && dish.tags.contains('甜口') ? 16 : 0) +
        (requestedFlavors.contains('酸甜') && tags.contains('酸甜') ? 12 : 0);
  }

  Map<String, Object> toJson({
    bool includeDishCount = true,
    bool includeFeedback = true,
  }) => {
    'occasion': scene,
    'people': people,
    if (includeDishCount) 'dish_count': count,
    'budget_mode': 'soft',
    'serve_at': serveAt.toIso8601String(),
    'request_text': request,
    if (savedTaste.trim().isNotEmpty) 'saved_taste': savedTaste,
    if (includeFeedback && historyTastes.isNotEmpty)
      'history_tastes': historyTastes,
    if (includeFeedback && recentSuggestions.isNotEmpty)
      'recent_suggestions': recentSuggestions.toList(),
    'excluded': excluded.toList(),
    if (meatless) 'meatless': true,
    if (vegan) 'vegan': true,
    'resources': resources,
    'inventory': inventory.toList(),
    'locked_ids': locked.toList(),
    if (includeFeedback) 'favorites': favorites.toList(),
    if (includeFeedback && cookingHistory.isNotEmpty)
      'cooking_history': [
        for (final entry in cookingHistory)
          {
            'id': entry.dish.id,
            'name': entry.dish.name,
            'kind': entry.dish.category,
            'tags': entry.dish.recommendationTags,
            'meals': entry.meals,
          },
      ],
    'goal': goal,
    'skill': skill,
    if (stapleType != null) 'staple_type': stapleType!.wire,
    if (stapleType != null) 'skip_staple': skipStaple,
    if (intent != null) 'intent': intent!.toJson(includeBudget: false),
  };
}

final _lightTaste = RegExp(r'清淡|清爽|偏淡|少油|少盐|低油|低盐|口味淡');
const _spicyNegation =
    r'(?:不太能吃|不能吃|不想吃|不爱吃|不喜欢吃|不喜欢|不吃|不放|不用|不加|不要|别放|别加|别用|别吃|别太|忌口|忌|去掉|拒绝)';
const _spicyTerms = r'(?:麻辣|香辣|酸辣|甜辣|微辣|中辣|重辣|超辣|特辣|辣味|辣菜|辣椒|辣的|辣)';
final _avoidsSpicy = RegExp(
  '不辣|零辣|无辣(?!不欢)|$_spicyNegation(?:太|很|那么|这么|一点|任何)?$_spicyTerms',
);
final _asksForSpicy = RegExp(
  r'微辣|中辣|重辣|超辣|特辣|较辣|麻辣|香辣|酸辣|'
  r'口味偏辣|偏辣|喜欢吃辣|想吃辣|爱吃辣|要吃辣|要辣|'
  r'来点辣|辣一点|辣一些|辣些|辣菜|辣味|无辣不欢',
);
final _lightDish = RegExp(r'清淡|清蒸|清炒|白灼|水煮青菜');
final _heavyDish = RegExp(r'麻辣|香辣|干锅|油炸|糖醋|红油|红烧|辣');
final _spicyDish = RegExp(r'麻辣|香辣|水煮牛肉|干锅|辣');
const _dietTerms = {'低卡', '低热量', '减脂', '减脂餐', '非减脂', '非减脂餐'};

final _excludedEnglish = <String, RegExp>{
  '鸡蛋': RegExp(r'\begg(s| white| yolk)?\b'),
  '花生': RegExp(r'\b(peanut|groundnut)s?\b'),
  '牛奶': RegExp(r'\b(milk|butter|cream|cheese|yogurt)\b'),
  '虾': RegExp(r'\b(shrimp|prawn)s?\b'),
  '蟹': RegExp(r'\b(crab)s?\b'),
  '贝': RegExp(r'\b(scallop|oyster|clam|mussel)s?\b'),
  '鱼': RegExp(r'\b(fish|tuna|salmon|cod|anchov\w+)\b'),
  '牛肉': RegExp(r'\b(beef|steak)\b'),
  '猪肉': RegExp(r'\b(pork|bacon|ham|sausage)s?\b'),
  '鸡肉': RegExp(r'\b(chicken|turkey)\b'),
  '鸭肉': RegExp(r'\bduck\b'),
  '羊肉': RegExp(r'\b(lamb|mutton)\b'),
  '葱': RegExp(r'\b(scallion|spring onion|green onion|chive)s?\b'),
  '蒜': RegExp(r'\bgarlic\b'),
  '姜': RegExp(r'\bginger\b'),
  '辣': RegExp(r'\b(chil+l?i|cayenne|hot sauce)s?\b'),
};

final _foodTermPatterns = <String, RegExp>{
  '鸡肉': RegExp(r'鸡(?!蛋|精|粉|毛菜|腿菇)', caseSensitive: false),
  '鸭肉': RegExp(r'鸭(?!蛋)', caseSensitive: false),
  '猪肉': RegExp(
    r'猪|五花肉|排骨|里脊|肉末|肉馅|瘦肉|肉松|培根|火腿|香肠|腊肉|叉烧|红烧肉|回锅肉|锅包肉|东坡肉|鱼香肉丝|咕噜肉|荔枝肉|梅菜扣肉',
    caseSensitive: false,
  ),
  '牛肉': RegExp(r'牛(?!奶|油果|蒡)', caseSensitive: false),
  '羊肉': RegExp(r'羊(?!角蜜|肚菌)', caseSensitive: false),
  '鱼': RegExp(r'鱼(?!香|腥草|露)', caseSensitive: false),
  '贝': RegExp(r'贝(?!贝南瓜|果)', caseSensitive: false),
  '牛奶': RegExp(
    r'牛奶|奶油|黄油|芝士|奶酪|乳酪|酸奶|炼乳|奶粉|\b(milk|butter|cream|cheese|yogurt)\b',
    caseSensitive: false,
  ),
  '鸡蛋': RegExp(
    r'鸡蛋|鸭蛋|鹌鹑蛋|蛋黄|蛋清|蛋白(?!质)|\begg(s| white| yolk)?\b',
    caseSensitive: false,
  ),
};

const _knownExcludedTerms = [
  '辣',
  '葱',
  '姜',
  '蒜',
  '香菜',
  '芹菜',
  '洋葱',
  '花生',
  '芝麻',
  '牛奶',
  '鸡蛋',
  '虾',
  '蟹',
  '贝',
  '鱼',
  '牛肉',
  '猪肉',
  '鸡肉',
  '鸭肉',
  '羊肉',
  '豆腐',
  '茄子',
  '菌菇',
  '木耳',
];

Set<String> _termsFromAvoidText(String avoid) {
  final out = <String>{};
  final text = avoid.trim();
  if (text.isEmpty) return out;
  for (final match in RegExp(r'非?减脂餐?|低卡|低热量').allMatches(text)) {
    out.add(match.group(0)!);
  }
  const categories = {
    '海鲜': ['虾', '蟹', '贝', '鱼'],
    '水产': ['虾', '蟹', '贝', '鱼'],
    '坚果': ['花生', '芝麻'],
    '牛羊肉': ['牛肉', '羊肉'],
    '葱姜蒜': ['葱', '姜', '蒜'],
    '乳制品': ['牛奶'],
    '奶制品': ['牛奶'],
    '蛋类': ['鸡蛋'],
  };
  for (final entry in categories.entries) {
    if (text.contains(entry.key)) out.addAll(entry.value);
  }
  for (final term in _knownExcludedTerms) {
    if (text.contains(term)) out.add(term);
  }
  return out;
}

Set<String> _legacyRestrictedTerms(String request) {
  final text = request.replaceAll(RegExp(r'\s+'), '');
  final out = <String>{};
  final clauses = text.split(RegExp(r'[，。；！？,;!?]|但是|但|不过|可是|然而'));
  final negation = RegExp(r'不吃|不想吃|不能吃|不要|不放|不用|不加|别放|别加|别吃|忌口|忌|吃不了|不碰|拒绝|过敏');
  for (final clause in clauses) {
    if (clause.isEmpty || !negation.hasMatch(clause)) continue;
    for (final term in _knownExcludedTerms) {
      // Spicy wording is interpreted by the model when an intent exists; the
      // legacy regex only handles it in the offline fallback path.
      if (term == '辣') continue;
      final hit = term == '鱼'
          ? RegExp(r'鱼(?!香|腥草|露)').hasMatch(clause)
          : clause.contains(term);
      if (hit) out.add(term);
    }
    if (clause.contains('海鲜') || clause.contains('水产')) {
      out.addAll(['虾', '蟹', '贝', '鱼']);
    }
    if (clause.contains('坚果')) out.addAll(['花生', '芝麻']);
    if (clause.contains('牛羊肉')) out.addAll(['牛肉', '羊肉']);
    if (clause.contains('葱姜蒜')) out.addAll(['葱', '姜', '蒜']);
    if (clause.contains('乳制品') ||
        clause.contains('奶制品') ||
        clause.contains('奶')) {
      out.add('牛奶');
    }
    if (clause.contains('蛋类')) out.add('鸡蛋');
  }
  return out;
}

final _dishTextCache = Expando<String>();
String _dishSearchText(Dish dish) => _dishTextCache[dish] ??= [
  dish.name,
  dish.category,
  ...dish.tags,
  ...?dish.profile?.origins,
  dish.profile?.originalName ?? '',
  ...dish.ingredientNames,
  ...dish.amounts.map((item) => item.displayName),
].join(' ').toLowerCase();

bool _matchesDishTerm(Dish dish, String term) {
  final match = dish.matchesCatalogFilter(term);
  if (match != null) return match;
  final text = _dishSearchText(dish);
  if (term == '辣') {
    if (RegExp(r'不辣|甜椒|彩椒|无辣').hasMatch(text)) return false;
    final translated = _excludedEnglish['辣'];
    if (text.contains('辣') || (translated?.hasMatch(text) ?? false)) {
      return true;
    }
    return recipeTastes(dish).any((tag) => tag == '香辣' || tag == '酸辣');
  }
  final pattern = _foodTermPatterns[term];
  if (pattern != null && pattern.hasMatch(text)) return true;
  if (pattern == null && text.contains(term.toLowerCase())) return true;
  final translated = _excludedEnglish[term];
  return translated?.hasMatch(text) ?? false;
}

// Resolve exact cuisine keywords once. Keep aliases out of dish.tags so they
// do not inflate the model payload or multiply preference scores.
const _cuisineAliases = <String, String>{
  '湖南': '湘菜',
  '湖南菜': '湘菜',
  '湘味': '湘菜',
  '湘式': '湘菜',
  '湖南家常菜': '湘菜',
  '湖南风味': '湘菜',
  '湘菜家常菜': '湘菜',
  '四川': '川菜',
  '四川菜': '川菜',
  '川味': '川菜',
  '四川家常菜': '川菜',
  '广东': '粤菜',
  '广东菜': '粤菜',
  '粤式': '粤菜',
  '广式': '粤菜',
  '广东家常菜': '粤菜',
  '山东': '鲁菜',
  '山东菜': '鲁菜',
  '鲁味': '鲁菜',
  '江苏': '苏菜',
  '江苏菜': '苏菜',
  '浙江': '浙菜',
  '浙江菜': '浙菜',
  '安徽': '徽菜',
  '安徽菜': '徽菜',
  '徽派': '徽菜',
  '福建': '闽菜',
  '福建菜': '闽菜',
  '闽味': '闽菜',
  '江西': '赣菜',
  '江西菜': '赣菜',
  '赣味': '赣菜',
  '广西': '桂菜',
  '广西菜': '桂菜',
  '陕西': '陕菜',
  '陕西菜': '陕菜',
  '秦菜': '陕菜',
  '河南': '豫菜',
  '河南菜': '豫菜',
  '山西': '晋菜',
  '山西菜': '晋菜',
  '湖北': '鄂菜',
  '湖北菜': '鄂菜',
  '云南': '滇菜',
  '云南菜': '滇菜',
  '贵州': '黔菜',
  '贵州菜': '黔菜',
  '黔味': '黔菜',
  '东北': '东北菜',
  '东北家常菜': '东北菜',
  '北京': '北京菜',
  '京菜': '北京菜',
  '京味': '北京菜',
  '天津': '天津菜',
  '津菜': '天津菜',
  '上海': '本帮菜',
  '上海菜': '本帮菜',
  '沪菜': '本帮菜',
  '新疆': '新疆菜',
  '新疆风味': '新疆菜',
  '台湾': '台式',
  '台湾菜': '台式',
  '台菜': '台式',
  '香港': '港式',
  '香港菜': '港式',
  '澳门': '澳门风味',
  '澳门菜': '澳门风味',
  '日本': '日本料理',
  '日式': '日本料理',
  '日料': '日本料理',
  '日本菜': '日本料理',
  '韩国': '韩国料理',
  '韩式': '韩国料理',
  '韩餐': '韩国料理',
  '韩国菜': '韩国料理',
  '法国': '法国菜',
  '法式': '法国菜',
  '法餐': '法国菜',
  '意大利': '意大利菜',
  '意式': '意大利菜',
  '意餐': '意大利菜',
  '印度': '印度菜',
  '印式': '印度菜',
  '泰国': '泰国菜',
  '泰式': '泰国菜',
  '泰餐': '泰国菜',
  '越南': '越南菜',
  '越式': '越南菜',
  '美国': '美国菜',
  '美式': '美国菜',
  '英国': '英国菜',
  '英式': '英国菜',
  '西班牙': '西班牙菜',
  '西班牙风味': '西班牙菜',
  '墨西哥': '墨西哥菜',
  '墨西哥风味': '墨西哥菜',
  '巴基斯坦': '巴基斯坦菜',
};

final _mealTopics = <String, RegExp>{
  '湘菜': RegExp(r'湘菜|湘味|湘式|湖南'),
  '早餐': RegExp(r'早餐|早饭|粥|燕麦|oatmeal'),
  '汤': RegExp(r'汤|羹|soup'),
  '川味': RegExp(r'川菜|川味|四川|麻辣|回锅|宫保'),
  '粤味': RegExp(r'粤菜|广东|广式|广东菜'),
  '日式': RegExp(r'日本|日式|味噌|寿司|teriyaki'),
  '韩式': RegExp(r'韩国|韩式|泡菜|韩餐|kimchi'),
  '意式': RegExp(r'意大利|意式|意面|披萨|risotto|pasta'),
  '西式': RegExp(r'西餐|西式|牛排|三明治|披萨|焗|沙拉|西班牙|意大利|法国|美式'),
  '主食': RegExp(r'主食|米饭|拌饭|炒饭|粥|面条|拌面|盖饭'),
  '菜': RegExp(r'炒菜|家常菜|热菜|蔬菜|主菜|蛋白质菜'),
  '清爽': RegExp(r'清爽|清淡|清炒|清蒸|白灼|沙拉|凉拌'),
  '下饭': RegExp(r'下饭|香辣|红烧|酱香|糖醋|咖喱|干锅'),
  '素菜': RegExp(r'素菜|蔬菜|豆腐|豆类|菌菇|菌类'),
};
typedef _SearchRecipe = ({String name, Set<String> foods, Set<String> topics});
final _searchRecipes = Expando<_SearchRecipe>();
_SearchRecipe _searchRecipe(Dish dish) => _searchRecipes[dish] ??= (
  name: dish.name.toLowerCase(),
  foods: {
    for (final item in dish.amounts)
      if (!item.seasoning) normalizeFood(item.displayName).toLowerCase(),
  },
  topics: {
    for (final entry in _mealTopics.entries)
      if ((entry.key != '素菜' || !dish.containsAnimalFlesh) && entry.value.hasMatch(
        [
          dish.name,
          dish.category,
          ...dish.tags,
          ...?dish.profile?.origins,
          dish.profile?.originalName ?? '',
        ].join(' ').toLowerCase(),
      ))
        entry.key,
  },
);

List<Dish> shortlistRecipes(MealBrief brief, List<Dish> candidates, int limit) {
  final ranked =
      candidates.map((dish) {
        final score =
            brief.discoveryFit(dish) +
            brief.tasteFit(dish) +
            (dish.profile == null || dish.profile!.servings != null ? 3 : 0) +
            (dish.tags.contains(brief.scene) ? 6 : 0) +
            brief.preferenceRanker.score(dish.id) * 2 -
            (brief.recentSuggestions.contains(dish.id) &&
                    !brief.locked.contains(dish.id)
                ? 10
                : 0) +
            (brief.favorites.contains(dish.id) ? 14 : 0) +
            _historyFit(dish, brief.cookingHistory);
        return (dish: dish, score: score);
      }).toList()..sort((left, right) {
        final score = right.score.compareTo(left.score);
        return score != 0
            ? score
            : left.dish.estimatedMinutes != right.dish.estimatedMinutes
            ? left.dish.estimatedMinutes.compareTo(right.dish.estimatedMinutes)
            : left.dish.id.compareTo(right.dish.id);
      });
  final chosen = <Dish>{
    ...candidates.where((dish) => brief.locked.contains(dish.id)),
  };
  for (final role in TableRole.values) {
    final options = ranked
        .where((row) => row.dish.tableRole == role)
        .map((row) => row.dish)
        .toList();
    if (options.isEmpty || role == TableRole.other) continue;
    for (final option in options.take(2)) {
      if (chosen.length >= limit) break;
      chosen.add(option);
    }
  }
  final catalogCount =
      (limit ~/ 4) - chosen.where((dish) => dish.profile != null).length;
  if (catalogCount > 0) {
    chosen.addAll(
      ranked
          .where(
            (row) => row.dish.profile != null && !chosen.contains(row.dish),
          )
          .take(math.min(catalogCount, math.max(0, limit - chosen.length)))
          .map((row) => row.dish),
    );
  }
  for (final row in ranked) {
    if (chosen.length >= limit) break;
    chosen.add(row.dish);
  }
  return [
    ...chosen.where((dish) => brief.locked.contains(dish.id)),
    for (final row in ranked)
      if (chosen.contains(row.dish) && !brief.locked.contains(row.dish.id))
        row.dish,
  ];
}

String normalizeFood(String name) => switch (name.trim()) {
  '西红柿' => '番茄',
  '大蒜' => '蒜',
  '大葱' || '小葱' || '香葱' => '葱',
  '虾仁' => '虾',
  _ => name.trim(),
};

final _pureMainFoodWater = RegExp(
  r'^(?:清水|水|凉水|冷水|温水|热水|开水|饮用水|矿泉水|纯净水|凉白开|沸水)$',
);

final _nonMainFoodCore = RegExp(
  r'^(?:油|食用油|植物油|菜油|菜籽油|花生油|大豆油|玉米油|调和油|葵花籽油|色拉油|橄榄油|香油|麻油|芝麻油|猪油|熟猪油|牛油|鸡油|葱油|花椒油|藤椒油|辣椒油|红油|酥油|'
  r'葱|小葱|大葱|香葱|葱花|葱丝|葱头|葱白|葱结|青葱|红葱头?|葱姜蒜|葱姜|姜蒜|姜|老姜|生姜|姜片|姜丝|姜末|沙姜末|姜粉|'
  r'蒜|蒜末|蒜蓉|蒜瓣|蒜泥|蒜片|蒜头|蒜粉|山奈|沙姜|白蔻|白豆蔻|豆蔻|肉豆蔻|砂仁|白芷|高良姜|香茅|草蔻|红蔻|陈皮|'
  r'香叶|八角|大料|桂皮|肉桂|花椒|青花椒|麻椒|藤椒|干辣椒|干红辣椒|胡椒|白胡椒|黑胡椒|白胡椒粒|胡椒粉|花椒粉|孜然|孜然粉|小茴香|茴香|丁香|草果|肉蔻|月桂叶|小米辣|小米椒|红线椒|'
  r'迷迭香|百里香|罗勒|牛至|欧芹|姜黄|姜黄粉|红椒粉|甜椒粉|烟熏红椒粉|十三香|五香粉|香料|卤料|卤料包|炖肉料|卤肉包|'
  r'盐|食盐|海盐|糖|白糖|砂糖|细砂糖|冰糖|红糖|绵白糖|味精|味素|鸡精|鸡粉|'
  r'生抽|老抽|酱油|豉油|蒸鱼豉油|鱼露|醋|香醋|陈醋|白醋|米醋|料酒|黄酒|啤酒|白酒|米酒|红酒|白葡萄酒|红葡萄酒|朗姆酒|'
  r'豆豉|剁椒|泡椒|老干妈|番茄酱|芥末|豆瓣酱|郫县豆瓣|'
  r'芝麻|白芝麻|黑芝麻|熟芝麻|芝麻粒|芝麻粉|芝麻酱|熟白芝麻|'
  r'淀粉|生粉|水淀粉|土豆淀粉|玉米淀粉|澄粉|澄面粉|木薯粉|红薯淀粉|泡打粉|小苏打|食用碱|碱面|酵母|酵母粉|'
  r'一般|原则|单人|小锅|圆碟子|微波炉|面类材料|菜类|主料|辅料|配料)$',
  caseSensitive: false,
);

final _nonMainFoodSuffix = RegExp(
  r'(?:豆瓣|腐乳|啤酒|底料|咖喱块|咖喱粉|咖喱膏|辣椒面|辣椒粉|香料粉|醋)$',
);

final _pureBrothCore = RegExp(
  r'^(?:高汤|上汤|鸡汤|骨头汤|骨汤|猪骨汤|牛骨汤|清汤|汤底)$|高汤|骨汤',
);

bool _isNonMainFoodCore(String core) {
  if (core.isEmpty || core.contains('量') || core.length > 12) return true;
  if (core.startsWith('如果')) return true;
  if (_pureMainFoodWater.hasMatch(core)) return true;
  if (_nonMainFoodCore.hasMatch(core) || _nonMainFoodSuffix.hasMatch(core)) {
    return true;
  }
  return _pureBrothCore.hasMatch(core);
}

/// 从配料名称提取干净的食物核心名（去数量单位、括号说明、「的用量为」与比例式「…量 每…」尾缀）。
String cleanMainFoodName(String raw) {
  var name = raw
      .trim()
      .replaceFirst(RegExp(r'^(?:主料|辅料|配料|调料|香料包)\s*[:：]\s*'), '')
      .replaceAll('：', ':');
  name = name.split(RegExp(r'或|[，,。；;]')).first.trim();
  // 「10 克的干紫菜」「500 毫升水」「一个鸡蛋」等数量在前写法。
  final leading = RegExp(
    r'^(?:\d+(?:\.\d+)?|[一二三四五六七八九十两半]+)\s*(?:[-~至到]\s*(?:\d+(?:\.\d+)?|[一二三四五六七八九十两半]+)\s*)?(?:克|斤|两|千克|公斤|毫升|升|个|只|颗|根|片|块|勺|汤匙|茶匙|碗|把|瓣|段|滴|撮|头|粒|朵|条|包)\s*(?:的)?\s*(.+)$',
  ).firstMatch(name);
  if (leading != null) name = leading.group(1)!;
  name = name.replaceFirst(RegExp(r'[(（【\[].*$'), '').trim();
  name = name.replaceAll(RegExp(r'的?用量(为)?.*$|的数.*$'), ' ');
  if (name.contains(' ')) {
    final head = name.split(RegExp(r'\s+')).first;
    if (head.endsWith('量') && head.length >= 2) name = head;
  }
  name = name.replaceFirst(RegExp(r'(总)?量$'), '').trim();
  name = name
      .split(
        RegExp(
          r'[:：每几]|\d|建议|[一二三四五六七八九十两半]+(?:\s*[-~至到]\s*[一二三四五六七八九十两\d]+)?\s*(?:个|只|颗|把|根|片|块|勺|碗|克|斤|瓣|段|滴|撮|头|粒|朵|条|包)|半\s*(?:只|个|颗|根|块|片)',
        ),
      )
      .first
      .trim();
  name = name.replaceFirst(RegExp(r'(?:大概|大约|约|适量|少许|若干).*$'), '').trim();
  name = name
      .replaceAll(RegExp(r'的+$'), '')
      .replaceAll(RegExp(r'各$|共$'), '')
      .replaceAll(RegExp(r'\s+'), '');
  name = name.replaceFirst(RegExp(r'^的'), '').replaceFirst(RegExp(r'^水?淹过'), '');
  if (name.contains('、') || name.contains('/')) {
    final parts = name.split(RegExp(r'[、/]')).where((s) => s.isNotEmpty).toList();
    if (parts.isNotEmpty) name = parts.first;
  }
  name = name.replaceAll('（', '').replaceAll('）', '');
  name = name.replaceFirst(RegExp(r'^(?:小)?香葱$|^小葱$|^大葱$'), '葱');
  return normalizeFood(name);
}

double? _mainFoodMassGrams(RecipeAmount item) {
  final quantity = item.quantity;
  final unit = item.unit;
  if (quantity == null || unit == null) return null;
  return switch (unit) {
    '克' || 'g' => quantity,
    '千克' || 'kg' => quantity * 1000,
    '斤' => quantity * 500,
    '两' => quantity * 50,
    _ => null,
  };
}

String _mainFoodRoot(String name) {
  var root = name.startsWith('干') && name.length >= 3 ? name.substring(1) : name;
  for (final suffix in const ['卷', '块', '片', '丁', '丝', '粒', '末', '条', '段']) {
    if (root.length >= 3 && root.endsWith(suffix)) {
      root = root.substring(0, root.length - 1);
      break;
    }
  }
  return root;
}

const _fallbackFoodNouns = [
  '五花肉', '猪肘', '肘子', '猪蹄', '猪皮', '排骨', '猪肉', '牛肉', '羊肉', '鸡肉', '鸭肉', '兔肉',
  '鸡腿', '鸡翅', '鸡胸', '肉末', '肉馅', '肉丸', '火腿', '腊肉', '腊肠', '培根',
  '鲈鱼', '桂鱼', '草鱼', '鲫鱼', '鲤鱼', '鱼头', '带鱼', '三文鱼', '鳕鱼', '黄鱼', '鳝鱼',
  '虾仁', '大虾', '螃蟹', '生蚝', '扇贝', '鱿鱼', '章鱼', '蛤蜊', '蛏子', '鲍鱼', '龙虾',
  '鸡蛋', '鸭蛋', '皮蛋', '鹌鹑蛋', '豆腐', '香干', '腐竹', '豆皮', '千张',
  '土豆', '西红柿', '番茄', '茄子', '黄瓜', '冬瓜', '南瓜', '苦瓜', '丝瓜', '西葫芦', '莲藕', '山药', '芋头', '红薯', '紫薯', '玉米',
  '白菜', '娃娃菜', '菠菜', '生菜', '油麦菜', '空心菜', '韭菜', '芹菜', '西兰花', '花菜', '包菜', '圆白菜', '菜心', '芥蓝', '苋菜',
  '青椒', '红椒', '尖椒', '柿子椒', '豆角', '四季豆', '荷兰豆', '毛豆', '蚕豆', '豌豆', '洋葱', '萝卜', '胡萝卜', '白萝卜',
  '香菇', '金针菇', '口蘑', '平菇', '杏鲍菇', '木耳', '银耳', '蘑菇', '菌菇', '海带', '紫菜', '裙带菜',
  '大米', '糯米', '小米', '黑米', '糙米', '燕麦', '面条', '挂面', '米线', '米粉', '河粉', '粉丝', '粉条', '面粉', '面包', '披萨',
  '红豆', '绿豆', '黄豆', '黑豆', '鹰嘴豆', '腰豆', '花生', '核桃', '板栗', '莲子', '百合',
];

/// 配料表只写比例调料或缺失主料行时的兜底：从比例分母「每 500 克兔肉用」与菜名提取主料。
List<String> _fallbackMainFoods(Dish dish) {
  final result = <String>[];
  final seen = <String>{};
  void add(String value) {
    final name = normalizeFood(value.trim());
    if (name.isNotEmpty && seen.add(name) && result.length < 2) result.add(name);
  }

  for (final item in dish.amounts) {
    final raw = item.raw ?? item.name;
    for (final match in RegExp(
      r'每\s*[\d.一二三四五六七八九十]+\s*(?:克|斤|千克|公斤)\s*([\u4e00-\u9fa5]{1,5})\s*用',
    ).allMatches(raw)) {
      add(match.group(1)!);
    }
  }
  final nouns = [..._fallbackFoodNouns]
    ..sort((a, b) => b.length.compareTo(a.length));
  for (final noun in nouns) {
    if (dish.name.contains(noun)) add(noun);
  }
  if (result.isEmpty && dish.name.contains('兔')) add('兔肉');
  return result;
}

/// 菜品主要食材（剔除调料、水、油、香料与汤底后取前两项，用于整桌主料去重）。
/// 优先菜名点名的主料词根，其次取有明确克数的食材；配料表缺失主料时按比例分母与菜名兜底。
/// 不影响 `_mainIngredients` 的份量缩放与桌餐角色口径。
List<String> mainIngredientsOf(Dish dish) {
  // 菜名可能写「西红柿」而配料归一成「番茄」，匹配菜名时统一用词。
  final dishName = dish.name.replaceAll('西红柿', '番茄');
  final candidates = <({String name, int tier, double mass, int order})>[];
  for (final (index, item) in dish.amounts.indexed) {
    if (item.seasoning) continue;
    final name = cleanMainFoodName(item.displayName);
    if (_isNonMainFoodCore(name)) continue;
    final root = _mainFoodRoot(name);
    final namedInDish = (root.length >= 2 && dishName.contains(root)) ||
        (root.length == 1 && name.length <= 2 && dishName.contains(root)) ||
        (name.length >= 2 && dishName.contains(name));
    final mass = _mainFoodMassGrams(item);
    candidates.add((
      name: name,
      tier: namedInDish ? 0 : (mass != null ? 1 : 2),
      mass: mass ?? 0,
      order: index,
    ));
  }
  candidates.sort((a, b) {
    final byTier = a.tier.compareTo(b.tier);
    if (byTier != 0) return byTier;
    if (a.tier == 1) {
      final byMass = b.mass.compareTo(a.mass);
      if (byMass != 0) return byMass;
    }
    return a.order.compareTo(b.order);
  });
  final result = <String>[];
  final seen = <String>{};
  for (final candidate in candidates) {
    if (seen.add(candidate.name)) {
      result.add(candidate.name);
      if (result.length == 2) break;
    }
  }
  return result.isEmpty ? _fallbackMainFoods(dish) : result;
}

/// 单道菜的第一主料；没有可识别主料时返回空串。
String primaryIngredientOf(Dish dish) =>
    mainIngredientsOf(dish).firstOrNull ?? '';

/// 从自由描述中抽取“冰箱里有…/家里有…”提到的现成食材（归一化后的小写名称）。
Set<String> parseInventoryFromText(String text) {
  final found = <String>{};
  final pattern = RegExp(
    r'(?:冰箱(?:里|内|里面)?|冷藏室|家里|家中|手头)(?:还剩|剩下|剩有|还有|存了|有)\s*([^。！？!?；;\n]{1,36})',
  );
  final stop = RegExp(r'想|推荐|做什么|做点|怎么做|能做|不知道|帮忙|帮我|我们|今天|今晚|明天|中午|晚上|带饭');
  for (final match in pattern.allMatches(text)) {
    var clause = match.group(1) ?? '';
    final cut = stop.firstMatch(clause);
    if (cut != null) clause = clause.substring(0, cut.start);
    for (final rawPart in clause.split(RegExp(r'以及|还有|[、，,和跟与及\s]+'))) {
      var part = rawPart.trim();
      part = part.replaceFirst(RegExp(r'^(?:一点|一些|少许|几个|几块)'), '').trim();
      part = part.replaceFirst(RegExp(r'(?:等等|等)$'), '').trim();
      if (part.length < 2 || part.length > 8) continue;
      if (RegExp(r'[的了着过呢吗吧啊呀]').hasMatch(part)) continue;
      final normalized = normalizeFood(part).toLowerCase();
      if (normalized.length >= 2) found.add(normalized);
    }
  }
  return found;
}

Set<String> ingredientNames(String text) => text
    .split(RegExp(r'[、，,；;\s]+'))
    .map(normalizeFood)
    .where((name) => name.isNotEmpty)
    .toSet();

class MealProblem implements Exception {
  const MealProblem(this.message);
  final String message;
}

// Count actual dish roles, independent of the separate portions/ingredient weights.
int _mixPenalty(
  MealBrief brief,
  List<int> roles,
  int count,
  int remaining, {
  bool separateStaple = false,
}) {
  if (count < 2) return 0;
  int have(TableRole role) => roles[role.index];
  int lacks(TableRole role, int expected) =>
      math.max(0, expected - have(role) - remaining);
  int excess(TableRole role, int maximum) => math.max(0, have(role) - maximum);
  final courses = brief.intent?.mustHaveCourses ?? const <String>[];
  final minVegetables = brief.skipVegetable
      ? 0
      : brief.intent?.minVegetables ?? 0;
  return (brief.meatless ? 0 : lacks(TableRole.meat, count >= 7 ? 2 : 1) * 12) +
      (brief.skipVegetable
          ? 0
          : lacks(
                  TableRole.vegetable,
                  math.max(count >= 6 ? 2 : 1, minVegetables),
                ) *
                12) +
      (!brief.skipStaple && !separateStaple && courses.contains('staple')
          ? lacks(TableRole.staple, 1) * 14
          : 0) +
      (courses.contains('soup') ? lacks(TableRole.soup, 1) * 24 : 0) +
      (brief.skipStaple || separateStaple || count < 3
          ? 0
          : lacks(TableRole.staple, 1) * 5) +
      (brief.meatless && count >= 3
          ? lacks(TableRole.meatlessProtein, 1) * 7
          : 0) +
      (count >= 6 ? lacks(TableRole.soup, 1) * 2 : 0) +
      excess(
            TableRole.meat,
            count >= 6
                ? 3
                : count >= 4
                ? 2
                : 1,
          ) *
          5 +
      excess(TableRole.staple, 1) * 9 +
      excess(TableRole.soup, 1) * 6;
}

int menuMixPenalty(MealBrief brief, List<Dish> menu) {
  final counts = List.filled(TableRole.values.length, 0);
  for (final dish in menu) {
    counts[dish.tableRole.index]++;
  }
  return _mixPenalty(brief, counts, menu.length, 0);
}

/// 校验一份菜单是否满足 `brief.stapleType` 对应的独立主食配额规则。
/// `fixedNonStapleCount` 非空时同时要求非主食的菜/汤恰好为该道数。
bool isValidStaplePlanMenu(
  MealBrief brief,
  List<Dish> menu, {
  int? fixedNonStapleCount,
}) {
  final nonStaples =
      menu.where((d) => d.tableRole != TableRole.staple).toList();
  final staples = menu.where((d) => d.tableRole == TableRole.staple).toList();
  final lockedStaples =
      staples.where((d) => brief.locked.contains(d.id)).toList();
  final extraStaples =
      staples.where((d) => !brief.locked.contains(d.id)).toList();
  if (brief.stapleType == null) {
    return fixedNonStapleCount == null || menu.length == fixedNonStapleCount;
  }
  if (brief.stapleType == StapleType.none) {
    return extraStaples.isEmpty &&
        (fixedNonStapleCount == null || nonStaples.length == fixedNonStapleCount);
  }
  if (extraStaples.any((d) => d.stapleType != brief.stapleType)) return false;
  final expectedExtra = lockedStaples.isEmpty ? 1 : 0;
  if (extraStaples.length != expectedExtra) return false;
  if (fixedNonStapleCount != null && nonStaples.length != fixedNonStapleCount) {
    return false;
  }
  return menu.length <= 9;
}

const _stapleDirtyFoodTokens = {'一般', '工具', '冷水', '清水', '水', '开水', '热水'};

Set<String> _stapleOverlapKeysOf(Dish dish) => {
  for (final raw in [...mainIngredientsOf(dish), primaryIngredientOf(dish)])
    if (raw.isNotEmpty &&
        raw.length <= 6 &&
        !raw.contains('：') &&
        !raw.contains(':') &&
        !raw.contains('（') &&
        !_stapleDirtyFoodTokens.contains(raw))
      normalizeFood(raw).toLowerCase(),
};

Dish _pickIndependentStaple(
  MealBrief brief,
  List<Dish> nonStapleMenu,
  List<Dish> pool,
) {
  final usedIds = nonStapleMenu.map((d) => d.id).toSet();
  final usedFamilies = nonStapleMenu.map((d) => d.family).toSet();
  final nonStapleKeys = <String>{
    for (final d in nonStapleMenu) ..._stapleOverlapKeysOf(d),
  };
  bool matches(Dish d, Set<String> excludedIds) =>
      d.tableRole == TableRole.staple &&
      d.stapleType == brief.stapleType &&
      d.isAutoStapleWhitelisted &&
      !excludedIds.contains(d.id) &&
      !usedIds.contains(d.id) &&
      !usedFamilies.contains(d.family);

  var options = pool
      .where((d) => matches(d, const <String>{}))
      .toList();
  if (options.isEmpty) {
    // “换一桌”等调用方缩小了候选范围时，回退到完整本餐候选池里仍未入选的同类型白名单主食。
    options = brief
        .candidates()
        .where((d) => matches(d, const <String>{}))
        .toList();
  }
  if (options.isEmpty) {
    throw MealProblem(
      '当前厨具和忌口下没有符合条件的${brief.stapleType!.label}主食，请更换主食类型或调整条件。',
    );
  }
  num score(Dish d) {
    final overlap = _stapleOverlapKeysOf(d).intersection(nonStapleKeys).length;
    final compositePenalty = d.isCompositeStaple ? (brief.count >= 3 ? 12 : 4) : 0;
    return (brief.discoveryFit(d) + brief.tasteFit(d)) +
        brief.preferenceRanker.score(d.id) * 2 +
        _historyFit(d, brief.cookingHistory) +
        (brief.favorites.contains(d.id) ? 13 : 0) +
        (brief.recentSuggestions.contains(d.id) ? -16 : 0) -
        overlap * 45 -
        compositePenalty;
  }

  options.sort((a, b) {
    final diff = score(b).compareTo(score(a));
    if (diff != 0) return diff;
    if (a.estimatedMinutes != b.estimatedMinutes) {
      return a.estimatedMinutes.compareTo(b.estimatedMinutes);
    }
    return a.id.compareTo(b.id);
  });
  return options.first;
}

List<Dish> chooseMenu(
  MealBrief brief,
  List<Dish> candidates, {
  List<String>? ranking,
}) {
  if (brief.wantsIndependentStaple) {
    final coreCandidates = candidates
        .where((d) => d.tableRole != TableRole.staple || brief.locked.contains(d.id))
        .toList();
    final coreMenu = _chooseMenuCore(
      brief,
      coreCandidates,
      ranking: ranking,
      separateStaple: true,
    );
    final hasLockedStaple = coreMenu.any((d) => d.tableRole == TableRole.staple);
    if (hasLockedStaple) return coreMenu;
    final staple = _pickIndependentStaple(brief, coreMenu, candidates);
    return [...coreMenu, staple];
  }
  if (brief.stapleType == StapleType.none) {
    final filtered = candidates
        .where((d) => d.tableRole != TableRole.staple || brief.locked.contains(d.id))
        .toList();
    return _chooseMenuCore(brief, filtered, ranking: ranking);
  }
  return _chooseMenuCore(brief, candidates, ranking: ranking);
}

List<Dish> _chooseMenuCore(
  MealBrief brief,
  List<Dish> candidates, {
  List<String>? ranking,
  bool separateStaple = false,
}) {
  final missing = brief.locked.difference(
    candidates.map((dish) => dish.id).toSet(),
  );
  if (missing.isNotEmpty) {
    final names = dishes
        .where((dish) => missing.contains(dish.id))
        .map((dish) => dish.name);
    throw MealProblem('保留的${names.join('、')}与厨具或忌口冲突，请核对条件。');
  }
  final reserved = candidates
      .where((dish) => brief.locked.contains(dish.id))
      .toList();
  if (reserved.map((dish) => dish.family).toSet().length < reserved.length) {
    throw const MealProblem('同一种主料保留了一道菜的两种做法，请选择其中一种。');
  }
  final reservedNonStapleCount =
      reserved.where((dish) => dish.tableRole != TableRole.staple).length;
  final availableNonStapleCount = candidates
      .where((dish) => dish.tableRole != TableRole.staple)
      .length +
      reservedNonStapleCount;
  if (separateStaple
      ? reservedNonStapleCount > brief.count
      : brief.locked.length > brief.count) {
    throw const MealProblem('保留菜品数超过计划菜数，请增加菜数或取消部分保留。');
  }
  if (separateStaple
      ? availableNonStapleCount < brief.count
      : candidates.length < brief.count) {
    final available = separateStaple ? availableNonStapleCount : candidates.length;
    throw MealProblem('现有厨具和忌口下只有 $available 道候选。可以减少菜数或补充厨具。');
  }
  final rankedDishes = {for (final dish in candidates) dish.id: dish};
  candidates = {
    ...shortlistRecipes(brief, candidates, 18),
    for (final id in ranking ?? const <String>[]) ?rankedDishes[id],
  }.toList();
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
          (ranks.containsKey(dish.id) ? 85 - ranks[dish.id]! * 2 : 0) +
          (dish.tags.contains(brief.scene) ? 12 : 0) +
          historyFit[dish.id]! +
          brief.discoveryFit(dish) +
          brief.preferenceRanker.score(dish.id) * 2 -
          (brief.recentSuggestions.contains(dish.id) &&
                  !brief.locked.contains(dish.id)
              ? 10
              : 0) +
          (brief.favorites.contains(dish.id) ? 13 : 0) +
          (brief.skill == '轻松' && dish.steps.length < 3 ? 6 : 0) +
          brief.tasteFit(dish) +
          (brief.request.contains('下酒') && dish.tags.contains('下酒') ? 10 : 0),
  };
  var bestPenalty = 1 << 30;
  var bestScore = -1000000;
  List<Dish>? best;
  final selected = [...reserved];
  final families = reserved.map((dish) => dish.family).toSet();
  final roleCounts = List.filled(TableRole.values.length, 0);
  for (final dish in reserved) {
    roleCounts[dish.tableRole.index]++;
  }
  final options = candidates
      .where((dish) => !families.contains(dish.family))
      .toList();

  var nonStapleChosen = reservedNonStapleCount;

  void search(int next, int points) {
    final left = separateStaple
        ? brief.count - nonStapleChosen
        : brief.count - selected.length;
    if (left < 0) return;
    final penalty = _mixPenalty(
      brief,
      roleCounts,
      brief.count,
      left,
      separateStaple: separateStaple,
    );
    if (penalty > bestPenalty) return;
    if (left == 0) {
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
          _overlappingIngredients(brief, selected) * 28 -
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
      if (penalty < bestPenalty || score > bestScore) {
        best = List.of(selected);
        bestPenalty = penalty;
        bestScore = score;
      }
      return;
    }
    final lastIndex = options.length - left;
    for (var i = next; i <= lastIndex; i++) {
      final dish = options[i];
      if (!families.add(dish.family)) continue;
      final role = dish.tableRole.index;
      roleCounts[role]++;
      selected.add(dish);
      if (dish.tableRole != TableRole.staple) nonStapleChosen++;
      search(i + 1, points + bonuses[dish.id]!);
      if (dish.tableRole != TableRole.staple) nonStapleChosen--;
      selected.removeLast();
      roleCounts[role]--;
      families.remove(dish.family);
    }
  }

  search(
    0,
    reserved.fold(0, (score, dish) => score + bonuses[dish.id]!),
  );
  final menu = best;
  if (menu == null) {
    throw const MealProblem('当前厨具和忌口条件下无法搭配这么多道菜，请减少菜数或调整条件。');
  }
  const order = ['凉菜', '主菜', '热菜', '蔬菜', '汤', '主食'];
  menu.sort((a, b) => order.indexOf(a.kind).compareTo(order.indexOf(b.kind)));
  return menu;
}

final _mainFoods = Expando<Set<String>>();
int _overlappingIngredients(MealBrief brief, List<Dish> menu) {
  final seen = <String>{};
  var repeats = 0;
  for (final dish in menu) {
    final foods = _mainFoods[dish] ??= mainIngredientsOf(dish)
        .map((food) => food.toLowerCase())
        .toSet();
    for (final food in foods) {
      // 用户提到某食材（例如“冰箱里有西红柿”）只代表可以用它，不代表整桌主料可以重复。
      if (food.length > 1 && !seen.add(food)) {
        repeats++;
      }
    }
  }
  return repeats;
}

/// 在不改变菜数的前提下，替换掉非保留菜中第一主料重复的菜，保持整桌荤素/角色结构。
List<Dish> enforceMainIngredientVariety(
  MealBrief brief,
  List<Dish> menu,
  List<Dish> candidates,
) {
  if (menu.length < 2) return menu;
  final result = List<Dish>.of(menu);
  final usedIds = result.map((dish) => dish.id).toSet();
  final usedFamilies = result.map((dish) => dish.family).toSet();
  final usedMains = <String>{
    for (final dish in result)
      if (brief.locked.contains(dish.id) &&
          !(brief.stapleType != null && dish.tableRole == TableRole.staple))
        ...mainIngredientsOf(dish),
  };
  final processed = <bool>[for (final dish in menu) brief.locked.contains(dish.id)];
  for (var i = 0; i < menu.length; i++) {
    if (processed[i]) continue;
    final current = result[i];
    if (brief.stapleType != null && current.tableRole == TableRole.staple) {
      processed[i] = true;
      continue;
    }
    final currentMains = mainIngredientsOf(current).toSet();
    if (currentMains.intersection(usedMains).isEmpty) {
      usedMains.addAll(currentMains);
      processed[i] = true;
      continue;
    }
    List<Dish> optionsFor(bool requireSameRole, bool allowClash) =>
        candidates
            .where(
              (dish) =>
                  !usedIds.contains(dish.id) &&
                  !usedFamilies.contains(dish.family) &&
                  (brief.stapleType == null || dish.tableRole != TableRole.staple) &&
                  (!requireSameRole || dish.tableRole == current.tableRole) &&
                  (allowClash ||
                      mainIngredientsOf(dish).toSet().intersection(usedMains).isEmpty),
            )
            .toList()
          ..sort(
            (a, b) => (brief.discoveryFit(b) + brief.tasteFit(b)).compareTo(
              brief.discoveryFit(a) + brief.tasteFit(a),
            ),
          );

    var options = optionsFor(true, false);
    if (options.isEmpty) options = optionsFor(false, false);
    if (options.isEmpty) options = optionsFor(true, true);

    if (options.isNotEmpty) {
      final replacement = options.first;
      result[i] = replacement;
      usedIds.add(replacement.id);
      usedFamilies.add(replacement.family);
      usedMains.addAll(mainIngredientsOf(replacement));
    } else {
      usedMains.addAll(currentMains);
    }
    processed[i] = true;
  }
  return result;
}

List<Dish> improveMenuBalance(
  MealBrief brief,
  List<Dish> proposed,
  List<Dish> candidates, {
  required int availableMinutes,
}) {
  final mix = menuMixPenalty(brief, proposed);
  final repeats = _overlappingIngredients(brief, proposed);
  if (proposed.length < 2 || (mix == 0 && repeats < 2)) {
    return proposed;
  }
  final chosen = proposed.toSet();
  final options = candidates
      .where(
        (dish) =>
            chosen.contains(dish) ||
            (availableMinutes > 0 && dish.estimatedMinutes <= availableMinutes),
      )
      .toList();
  try {
    final alternative = chooseMenu(
      brief,
      options,
      ranking: proposed.map((dish) => dish.id).toList(),
    );
    final alternativeMix = menuMixPenalty(brief, alternative);
    if (alternativeMix < mix ||
        (alternativeMix == mix &&
            _overlappingIngredients(brief, alternative) < repeats)) {
      return alternative;
    }
  } on MealProblem {
    // Keep the valid proposal if there is no better mix under the same constraints.
  }
  return proposed;
}

int _historyFit(Dish dish, List<CookedDish> history) {
  const broadTags = {'家常', '朋友小聚', '正式招待', '早餐', '正餐', '减脂餐', '非减脂餐', '家常风味'};
  var score = 0;
  for (final entry in history) {
    final known = entry.dish;
    if (known.id == dish.id) return 12 + math.min(entry.meals, 3) * 2;
    if (known.family == dish.family) {
      score = math.max(score, 11);
    } else if (known.category == dish.category &&
        dish.tags.any(
          (tag) => !broadTags.contains(tag) && !_categories.contains(tag) && known.tags.contains(tag),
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
