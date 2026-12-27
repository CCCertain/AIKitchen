import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';

MealBrief _brief(
  String request, {
  String avoid = '',
  RequirementIntent? intent,
  List<CookedDish> history = const [],
}) => MealBrief(
  scene: '家常',
  people: 2,
  count: 1,
  budgetCents: 12000,
  serveAt: DateTime(2026, 1, 1, 18),
  request: request,
  avoid: avoid,
  cooks: 1,
  burners: 2,
  hasWok: true,
  hasSteamer: true,
  hasRiceCooker: true,
  cookingHistory: history,
  intent: intent,
);

void main() {
  const lean = Dish(
    'z',
    '菜甲',
    '蔬菜',
    5,
    ['素菜', '减脂餐'],
    [],
    [],
    caloriesKcal: 260,
  );
  const other = Dish(
    'a',
    '菜乙',
    '蔬菜',
    5,
    ['素菜', '非减脂餐'],
    [],
    [],
    caloriesKcal: 180,
  );
  const pair = [other, lean];

  test('Diet tags, opposing keywords and exclusions use exact classes', () {
    for (final (query, match, opposite) in [
      ('减脂', lean, other),
      ('非减脂餐', other, lean),
      ('低卡', other, lean),
    ]) {
      final meal = _brief(query, intent: RequirementIntent(keywords: [query]));
      expect(match.matchesCatalogTag(query), isTrue);
      expect(opposite.matchesCatalogTag(query), isFalse);
      expect(
        meal.discoveryFit(match),
        greaterThan(meal.discoveryFit(opposite)),
      );
      expect(meal.tasteFit(match), greaterThan(meal.tasteFit(opposite)));
      expect(shortlistRecipes(meal, pair, 1).single.id, match.id);
      final exclusion = _brief('', avoid: query);
      expect(exclusion.allowsIngredients(match), isFalse);
      expect(exclusion.allowsIngredients(opposite), isTrue);
    }
  });

  test('A refusal cancels positive model hints, including calorie hints', () {
    for (final text in ['不想减脂', '不要低卡餐', '不需要减脂餐']) {
      final meal = _brief(
        text,
        intent: const RequirementIntent(goal: '减脂', keywords: ['减脂', '低卡']),
      );
      for (final dish in pair) {
        expect(meal.discoveryFit(dish), 0);
        expect(meal.tasteFit(dish), 0);
      }
    }
  });

  test('Per-serving kcal never enters searchable labels or history', () {
    final data = jsonDecode(
      File('assets/desktop/recipe_library.json').readAsStringSync(),
    );
    final row = data['recipes'].first;
    row['tags'] = ['中文家常菜', '荤菜', '川菜', '非减脂餐', '偏辣', '约250大卡', '偏辣'];
    row['collection'] = '中文家常菜';
    row['caloriesKcal'] = 250;
    data['recipes'] = [row];
    final dish = readRecipeData(jsonEncode(data)).single;
    expect(dish.caloriesKcal, 250);
    expect(dish.matchesCatalogTag('大卡'), isFalse);
    expect(recipeTastes(dish), contains('香辣'));
    expect(_brief('不要辣').allowsIngredients(dish), isFalse);
    final history = _brief('', history: [(dish: dish, meals: 1)]).toJson();
    final info = (history['cooking_history'] as List).single;
    expect(info['kind'], '荤菜');
    expect(info['tags'], ['川菜', '非减脂餐', '偏辣']);
  });

  test('Published labels override dish names across all 501 dishes', () {
    final dishes = readRecipeData(
      File('assets/desktop/recipe_library.json').readAsStringSync(),
    );
    expect(dishes, hasLength(501));
    for (final dish in dishes) {
      expect(dish.matchesCatalogTag('减脂'), dish.tags.contains('减脂餐'));
      expect(dish.matchesCatalogTag('非减脂'), !dish.matchesCatalogTag('减脂'));
      expect(dish.caloriesKcal, greaterThan(0));
      expect(dish.matchesCatalogTag('大卡'), isFalse);
    }
    final noodles = dishes.singleWhere((d) => d.name == '麻辣减脂荞麦面');
    expect(noodles.matchesCatalogTag('减脂'), isFalse);
  });

  test('A vegetable base does not make a meat dish vegetarian', () {
    final meal = _brief('只吃素', intent: const RequirementIntent());
    for (final item in ['五花肉', '虾皮', '肉末', '火腿肠', '午餐肉']) {
      final dish = Dish(
        'test',
        '炒青菜',
        '蔬菜',
        5,
        ['素菜'],
        [(name: '青菜', grams: 200), (name: item, grams: 10)],
        [],
      );
      expect(meal.allowsIngredients(dish), isFalse);
      expect(dish.matchesCatalogTag('素菜'), isFalse);
    }
    const meat = Dish('m', '炒青菜', '蔬菜', 5, ['荤菜'], [], []);
    expect(meat.tableRole, TableRole.meat);
    expect(meal.allowsIngredients(meat), isFalse);
    expect(meal.allowsIngredients(lean), isTrue);
  });
}
