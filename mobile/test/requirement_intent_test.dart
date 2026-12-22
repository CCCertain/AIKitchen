import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';

MealBrief _brief({
  String request = '',
  int count = 4,
  int budgetCents = 30000,
  RequirementIntent? intent,
}) => MealBrief(
  scene: '家常',
  people: 3,
  count: count,
  budgetCents: budgetCents,
  serveAt: DateTime(2026, 12, 22, 19),
  request: request,
  avoid: '',
  cooks: 1,
  burners: 1,
  hasWok: true,
  hasSteamer: true,
  hasRiceCooker: true,
  intent: intent,
);

String _dishText(Dish dish) => [
  dish.name,
  ...dish.tags,
  ...dish.ingredientNames,
  if (dish.profile != null)
    ...dish.profile!.amounts.map((item) => item.displayName),
].join(' ');

bool _isSpicy(Dish dish) =>
    RegExp(r'麻辣|香辣|水煮牛肉|干锅|辣').hasMatch(_dishText(dish));

void main() {
  late List<Dish> catalog;

  setUpAll(() {
    catalog = readRecipeData(
      File(recipeDataAsset).readAsStringSync(),
      localization: File(recipeLocalizationAsset).readAsStringSync(),
    );
    installRecipeData(catalog);
  });

  tearDownAll(() {
    installRecipeData(const []);
  });

  test('parses and validates structured requirement intent JSON', () {
    final intent = RequirementIntent.fromJson({
      'people': 4,
      'dish_count': 4,
      'budget_cents': 12000,
      'scene': '朋友小聚',
      'spice_level': 'mild',
      'tastes': ['酸甜', '酸辣', '未知'],
      'exclude_terms': ['虾', '蟹', '贝', '鱼', '葱', '姜', '蒜'],
      'include_ingredients': ['鱼'],
      'keywords': ['糖醋', '红烧'],
      'must_have_courses': ['soup', 'staple', 'bad'],
      'min_vegetables': 2,
      'max_minutes': 30,
      'serve_in_minutes': 45,
      'quick': false,
      'goal': '清淡',
      'skill': '轻松',
      'meatless': false,
      'vegan': false,
      'skip_staple': false,
      'skip_vegetable': false,
      'meal_ideas': false,
      'evidence': {'people': '一家四口', 'spice_level': '微辣但不要太辣'},
      'needs_clarification': ['是否需要把汤也算菜？'],
    });
    expect(intent.people, 4);
    expect(intent.tastes, ['酸甜', '酸辣']);
    expect(intent.mustHaveCourses, ['soup', 'staple']);
    expect(intent.quick, isTrue);
    expect(intent.maxMinutes, 30);
    expect(intent.evidence['people'], '一家四口');
    expect(intent.toJson()['spice_level'], 'mild');
    expect(intent.toJson()['exclude_terms'], contains('鱼'));
    expect(intent.toJson()['must_have_courses'], ['soup', 'staple']);

    final invalid = RequirementIntent.fromJson({
      'people': 99,
      'dish_count': 0,
      'spice_level': 'volcanic',
      'scene': '路边摊',
      'min_vegetables': 12,
      'max_minutes': 1,
      'must_have_courses': 'soup',
    });
    expect(invalid.people, isNull);
    expect(invalid.dishCount, isNull);
    expect(invalid.spiceLevel, isNull);
    expect(invalid.scene, isNull);
    expect(invalid.minVegetables, isNull);
    expect(invalid.maxMinutes, isNull);
    expect(invalid.mustHaveCourses, isEmpty);

    final directed = intent.applyDirection('想吃酸甜口');
    expect(directed.tastes, contains('酸甜'));
    expect(intent.applyDirection('搭一点主食').mustHaveCourses, contains('staple'));
    expect(intent.applyDirection('清爽家常').goal, '清淡');
    expect(intent.applyDirection('做法尽量简单省时').skill, '轻松');
  });

  test('model mild-spicy intent keeps spicy dishes despite legacy wording', () {
    final brief = _brief(
      request: '微辣但不要太辣',
      intent: const RequirementIntent(spiceLevel: 'mild'),
    );
    expect(brief.excluded, isNot(contains('辣')));
    final spicy = catalog.firstWhere(
      (dish) => _isSpicy(dish) && dish.profile?.servings != null,
    );
    final mild = catalog.firstWhere(
      (dish) =>
          !_isSpicy(dish) &&
          dish.profile?.servings != null &&
          dish.steps.length > 1,
    );
    expect(brief.tasteFit(spicy), greaterThan(brief.tasteFit(mild)));
  });

  test('model exclusion terms are hard filters with food aliases', () {
    final seafood = _brief(
      intent: const RequirementIntent(excludeTerms: ['虾', '蟹', '贝', '鱼']),
    );
    final fishDish = catalog.firstWhere(
      (dish) => RegExp(r'鱼(?!香|腥草|露)').hasMatch(_dishText(dish)),
    );
    expect(seafood.allowsIngredients(fishDish), isFalse);

    final noChicken = _brief(
      intent: const RequirementIntent(excludeTerms: ['鸡肉']),
    );
    final chickenDish = catalog.firstWhere(
      (dish) => RegExp(r'鸡(?!蛋|精|粉)').hasMatch(_dishText(dish)),
    );
    expect(noChicken.allowsIngredients(chickenDish), isFalse);
    final eggDish = catalog.firstWhere(
      (dish) =>
          _dishText(dish).contains('蛋') &&
          !RegExp(r'鸡(?!蛋|精|粉)').hasMatch(_dishText(dish)),
    );
    expect(noChicken.allowsIngredients(eggDish), isTrue);

    final noPork = _brief(
      intent: const RequirementIntent(excludeTerms: ['猪肉']),
    );
    final porkDish = catalog.firstWhere(
      (dish) => RegExp(r'五花肉|排骨|里脊|回锅肉|红烧肉|肉末').hasMatch(_dishText(dish)),
    );
    expect(noPork.allowsIngredients(porkDish), isFalse);

    final noSpice = _brief(
      request: '不要麻辣',
      intent: const RequirementIntent(spiceLevel: 'none', excludeTerms: ['辣']),
    );
    final spicy = catalog.firstWhere(_isSpicy);
    expect(noSpice.allowsIngredients(spicy), isFalse);
  });

  test('structured taste and wanted ingredients rank matching dishes', () {
    final brief = _brief(
      request: '想吃糖醋鱼',
      intent: const RequirementIntent(
        tastes: ['酸甜'],
        includeIngredients: ['鱼'],
        keywords: ['糖醋'],
      ),
    );
    final candidates = brief.candidates();
    final fishDish = candidates.firstWhere(
      (dish) => RegExp(r'鱼(?!香|腥草|露)').hasMatch(_dishText(dish)),
    );
    final plain = candidates.firstWhere(
      (dish) =>
          dish.name.contains('番茄') &&
          !RegExp(r'鱼(?!香|腥草|露)').hasMatch(_dishText(dish)),
      orElse: () => candidates.firstWhere(
        (dish) => !RegExp(r'鱼(?!香|腥草|露)').hasMatch(_dishText(dish)),
      ),
    );
    expect(candidates.contains(plain), isTrue);
    expect(
      brief.discoveryFit(fishDish) + brief.tasteFit(fishDish),
      greaterThan(brief.discoveryFit(plain) + brief.tasteFit(plain)),
    );
    final menu = chooseMenu(brief, candidates);
    expect(
      menu.any((dish) => RegExp(r'鱼(?!香|腥草|露)').hasMatch(_dishText(dish))),
      isTrue,
    );
  });

  test('structured count, soup and vegetable constraints shape the menu', () {
    final brief = _brief(
      count: 4,
      budgetCents: 50000,
      intent: const RequirementIntent(
        dishCount: 4,
        mustHaveCourses: ['soup', 'vegetable'],
        minVegetables: 2,
      ),
    );
    final menu = chooseMenu(brief, brief.candidates());
    expect(menu.length, 4);
    expect(menu.any((dish) => dish.mealCourse == MealCourse.soup), isTrue);
    expect(
      menu.where((dish) => dish.tableRole == TableRole.vegetable).length,
      greaterThanOrEqualTo(2),
    );
    final payload = brief.toJson();
    final encoded = payload['intent']! as Map<String, Object>;
    expect(encoded['must_have_courses'], ['soup', 'vegetable']);
    expect(encoded['min_vegetables'], 2);
  });

  test('structured vegan and staple flags feed deterministic filtering', () {
    final brief = _brief(
      intent: const RequirementIntent(
        vegan: true,
        meatless: true,
        skipStaple: true,
      ),
    );
    final candidates = brief.candidates();
    expect(candidates, isNotEmpty);
    for (final dish in candidates) {
      expect(dish.containsAnimalFlesh || dish.usesUnverifiedStock, isFalse);
      expect(dish.containsEggOrDairy, isFalse);
      expect(dish.tableRole, isNot(TableRole.staple));
    }
  });
}
