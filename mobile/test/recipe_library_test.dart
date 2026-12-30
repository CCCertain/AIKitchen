import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';
import 'package:zhiwei_kitchen/recipe_cover.dart';
import 'package:zhiwei_kitchen/serving_plan.dart';

void main() {
  late List<Dish> catalog;
  late MealBrief brief;

  setUpAll(() {
    catalog = readRecipeData(
      File(recipeDataAsset).readAsStringSync(),
      localization: File(recipeLocalizationAsset).readAsStringSync(),
    );
    installRecipeCovers(File(recipeCoverAsset).readAsStringSync());
    brief = MealBrief(
      scene: '家常',
      people: 2,
      count: 3,
      budgetCents: 20000,
      serveAt: DateTime(2026, 11, 29, 19),
      request: '一桌家常菜',
      avoid: '',
      cooks: 1,
      burners: 1,
      hasWok: true,
      hasSteamer: true,
      hasRiceCooker: true,
      hasOven: true,
      hasMicrowave: true,
    );
    installRecipeData(catalog);
  });

  tearDownAll(() {
    installRecipeData(const []);
    installRecipeCovers('{}');
  });

  test('International recipes show Chinese titles, keep originals and use verified covers', () {
    final adobo = catalog.firstWhere((dish) => dish.id == 'wb_47816');
    expect(adobo.name, '菲律宾醋炖鸡');
    expect(adobo.profile!.originLabel, '菲律宾');
    expect(adobo.profile!.originalName, 'Adobo Chicken (Philippine)');
    expect(
      recipeRequest('ADObo Chicken (Philippine)').dishes.first.id,
      adobo.id,
    );
    final cover = recipeCover(adobo);
    expect(cover.source, startsWith('https://commons.wikimedia.org/'));
    expect(cover.author, isNotEmpty);
    for (final dish in dishes) {
      final dishCover = recipeCover(dish);
      if (dishCover.asset.isNotEmpty) {
        expect(
          File(dishCover.asset).existsSync(),
          isTrue,
          reason: dish.id,
        );
      }
      if (dish.profile?.originalName != null) {
        expect(dish.name, matches(RegExp(r'[\u3400-\u9fff]')), reason: dish.id);
        expect(dish.profile!.originLabel, isNotEmpty, reason: dish.id);
      }
    }
    final cake = catalog.firstWhere((dish) => dish.id == 'wb_4696');
    expect(cake.profile!.translatedSteps.first, contains('175 摄氏度'));
    expect(cake.profile!.translatedSteps.first, isNot(matches(RegExp(r'[A-Za-z°]'))));
    expect(cake.profile!.directions.first.detail, contains('Preheat'));
  });

  test('Searches the full library for regional requests and rotates past recent dishes', () {
    final first = shortlistRecipes(brief, brief.candidates(), 26);
    final varied = MealBrief(
      scene: '家常',
      people: 2,
      count: 5,
      budgetCents: 20000,
      serveAt: brief.serveAt,
      request: '我们想吃菲律宾风味',
      avoid: '',
      cooks: 1,
      burners: 1,
      hasWok: true,
      hasSteamer: true,
      hasRiceCooker: true,
      hasOven: true,
      hasMicrowave: true,
      recentSuggestions: first.map((dish) => dish.id).toSet(),
    );
    final next = shortlistRecipes(varied, varied.candidates(), 26);
    expect(
      next.where((dish) => dish.profile?.origins.contains('菲律宾') ?? false),
      isNotEmpty,
    );
    expect(next.where((dish) => dish.profile != null).length, greaterThan(5));
    expect(
      next
          .map((dish) => dish.id)
          .toSet()
          .difference(varied.recentSuggestions)
          .length,
      greaterThan(8),
    );
    expect(chooseMenu(varied, varied.candidates()).length, 5);
  });

  test('Every packaged recipe exposes its directions and compatible schedulable tasks', () {
    expect(catalog.length, greaterThan(1000));
    expect(dishes.length, catalog.length + 28);
    for (final dish in catalog) {
      expect(
        dish.profile!.directions.length,
        greaterThanOrEqualTo(2),
        reason: dish.id,
      );
      final steps = scheduleMeal(brief, [dish]);
      expect(steps.length, dish.steps.length, reason: dish.id);
      for (final (index, step) in steps.indexed) {
        expect(step.minutes, greaterThan(0), reason: dish.id);
        if (index > 0) {
          expect(
            step.start,
            greaterThanOrEqualTo(steps[index - 1].end),
            reason: dish.id,
          );
        }
      }
    }
  });

  test(
    'Chinese and international recipes share a single burner without overlap',
    () {
      final chinese = catalog.firstWhere((dish) => dish.id == 'kung_pao');
      final international = catalog.firstWhere(
        (dish) =>
            dish.profile!.collection == '国际菜谱' &&
            dish.steps.any((step) => step.needs.contains('wok')) &&
            dish.estimatedMinutes < 70,
      );
      final menu = [
        chinese,
        international,
        dishes.firstWhere((dish) => dish.id == 'rice'),
      ];
      final plan = planForServing(
        brief,
        menu,
        availableFrom: brief.serveAt.subtract(const Duration(hours: 2)),
      );
      expect(
        plan.steps.length,
        menu.fold<int>(0, (count, dish) => count + dish.steps.length),
      );
      final shared =
          plan.steps.where((step) => step.resources.contains('灶口 1')).toList()
            ..sort((a, b) => a.start.compareTo(b.start));
      expect(
        shared.map((step) => step.dish).toSet(),
        containsAll([chinese.name, international.name]),
      );
      for (var i = 1; i < shared.length; i++) {
        expect(shared[i].start, greaterThanOrEqualTo(shared[i - 1].end));
      }
    },
  );

  test('Known portions scale while original amounts with unknown portions stay intact', () {
    final kungPao = catalog.firstWhere((dish) => dish.id == 'kung_pao');
    expect(
      shoppingAmounts([
        kungPao,
      ], 4).firstWhere((item) => item.name == '去骨鸡腿肉').amount,
      '600 克',
    );
    final unscaled = catalog.firstWhere(
      (dish) =>
          dish.profile!.servings == null &&
          dish.amounts.any((item) => item.quantity != null),
    );
    expect(
      shoppingAmounts([unscaled], 2).map((item) => (item.name, item.amount)),
      shoppingAmounts([unscaled], 8).map((item) => (item.name, item.amount)),
    );
  });
}
