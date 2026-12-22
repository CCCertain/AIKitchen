import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';

final _spicyDishText = RegExp(r'麻辣|香辣|水煮牛肉|干锅|辣');

bool _isSpicyDish(Dish dish) =>
    _spicyDishText.hasMatch([dish.name, ...dish.tags].join(' '));

MealBrief _brief({String request = '', String savedTaste = ''}) => MealBrief(
  scene: '家常',
  people: 3,
  count: 4,
  budgetCents: 30000,
  serveAt: DateTime(2026, 12, 21, 19),
  request: request,
  savedTaste: savedTaste,
  avoid: '',
  cooks: 1,
  burners: 1,
  hasWok: true,
  hasSteamer: true,
  hasRiceCooker: true,
);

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

  test('Common ways of asking for spicy food all produce a spicy dish', () {
    const phrases = [
      '要吃辣',
      '要辣一点',
      '辣一点',
      '来点辣菜',
      '想吃辣',
      '喜欢吃辣',
      '口味偏辣',
      '较辣',
      '微辣',
      '中辣',
      '重辣',
      '麻辣',
      '无辣不欢',
    ];
    for (final phrase in phrases) {
      final brief = _brief(request: phrase);
      final menu = chooseMenu(brief, brief.candidates());
      expect(
        menu.any(_isSpicyDish),
        isTrue,
        reason: '“$phrase” 应该选出至少一道辣菜：${menu.map((d) => d.name).toList()}',
      );
    }
  });

  test('Saved “较辣” taste works while “不辣” still excludes spicy dishes', () {
    final spicy = catalog.firstWhere(
      (dish) => _isSpicyDish(dish) && dish.profile?.servings != null,
    );
    final mild = catalog.firstWhere(
      (dish) =>
          !_isSpicyDish(dish) &&
          dish.profile?.servings != null &&
          !RegExp(r'辣').hasMatch([dish.name, ...dish.tags].join(' ')),
    );
    final savedSpicy = _brief(savedTaste: '较辣');
    expect(savedSpicy.tasteFit(spicy), greaterThan(savedSpicy.tasteFit(mild)));
    final noSpicy = _brief(request: '不想吃辣');
    final menu = chooseMenu(noSpicy, noSpicy.candidates());
    expect(menu.any(_isSpicyDish), isFalse);
  });

  test('Negated spicy requests never select spicy dishes', () {
    const phrases = [
      '不要麻辣',
      '不吃麻辣',
      '不能吃麻辣',
      '忌麻辣',
      '不要香辣',
      '不要酸辣',
      '别放辣味',
      '不想吃辣',
      '不能吃辣',
      '不要太辣',
    ];
    for (final phrase in phrases) {
      final brief = _brief(request: phrase);
      final menu = chooseMenu(brief, brief.candidates());
      expect(
        menu.any(_isSpicyDish),
        isFalse,
        reason: '“$phrase” 不应该选出辣菜：${menu.map((d) => d.name).toList()}',
      );
    }
  });
}
