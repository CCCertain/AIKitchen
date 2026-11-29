import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zhiwei_kitchen/kitchen_notes.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';
import 'package:zhiwei_kitchen/recipe_portions.dart'
    show parseRecipeAmount, scaleRecipeInstruction;
import 'package:zhiwei_kitchen/recipe_step_visual.dart';

void main() {
  late List<Dish> catalogue;
  setUpAll(
    () => catalogue = readRecipeData(File(recipeDataAsset).readAsStringSync()),
  );

  test('Ranges, English fractions and decimal amounts keep their units', () {
    expect(
      parseRecipeAmount(const RecipeAmount('蒜', raw: '蒜 2–3 瓣')).scaled(4, 2),
      '4–6 瓣',
    );
    expect(
      parseRecipeAmount(const RecipeAmount('flour', raw: '1½ cups flour'))
          .scaled(1, 2),
      '0.75 杯',
    );
    expect(
      parseRecipeAmount(const RecipeAmount('salt', raw: '½ tsp salt'))
          .scaled(2, 2),
      '0.5 茶匙',
    );
    expect(
      parseRecipeAmount(const RecipeAmount('salt', raw: 'salt to taste'))
          .scaled(8, 2),
      isNull,
    );
  });

  test(
    'Only tagged ingredient quantities change inside a recipe instruction',
    () {
      expect(
        scaleRecipeInstruction('加 {{5:mL}} 油，切成 1.5 厘米，腌 10 分钟。', 4, 2),
        '加 10 mL 油，切成 1.5 厘米，腌 10 分钟。',
      );
      expect(
        scaleRecipeInstruction('加 {{5:克}} 盐，加热至 74°C。', 3, 2),
        '加 7.5 克 盐，加热至 74°C。',
      );
    },
  );

  test('For an unlabelled recipe a saved source portion enables purchasing quantities', () {
    final dish = catalogue.firstWhere(
      (dish) =>
          dish.profile!.servings == null &&
          dish.amounts.any((item) => item.quantity != null),
    );
    expect(
      shoppingAmounts([dish], 4).every((item) => item.amount == '原谱用量'),
      isTrue,
    );
    final doubled = shoppingAmounts([dish], 4, portionBases: {dish.id: 2});
    final ingredient = dish.amounts.firstWhere((item) => item.quantity != null);
    expect(
      doubled.any((item) => item.amount == ingredient.scaled(4, 2)),
      isTrue,
    );
  });

  test('Every imported direction resolves to an available visual asset', () {
    for (final dish in catalogue) {
      for (final step in dish.profile!.directions) {
        final asset = step.image == null
            ? 'assets/recipe_actions/${recipeAction(step.title, step.detail, step.needs).asset}.jpg'
            : 'assets/recipe_steps/${dish.id}-${step.image}.jpg';
        expect(File(asset).existsSync(), isTrue, reason: dish.id);
      }
    }
  });

  testWidgets('Increasing servings updates the recipe and its plan action', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(520, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final dish = catalogue.firstWhere((dish) => dish.id == 'kung_pao');
    int? scheduledPeople;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => openRecipe(
                context,
                dish,
                2,
                onPlan: (_, people) => scheduledPeople = people,
              ),
              child: const Text('打开菜谱'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开菜谱'));
    await tester.pumpAndSettle();
    expect(find.text('300 克'), findsOneWidget);
    await tester.tap(find.byTooltip('增加份量'));
    await tester.pumpAndSettle();
    expect(find.text('450 克'), findsOneWidget);
    expect(find.text('150 克'), findsOneWidget);
    await tester.tap(find.text('查看这道菜的安排'));
    expect(scheduledPeople, 3);
    await tester.tap(find.byTooltip('减少份量'));
    await tester.pumpAndSettle();
    expect(find.text('300 克'), findsOneWidget);
  });
}
