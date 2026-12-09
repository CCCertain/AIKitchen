import 'package:flutter_test/flutter_test.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';

MealBrief brief(
  String scene, {
  int budget = 16000,
  String avoid = '',
  String request = '',
  bool steamer = true,
  int count = 8,
  List<CookedDish> history = const [],
}) => MealBrief(
  scene: scene,
  people: 4,
  count: count,
  cookingHistory: history,
  budgetCents: budget,
  serveAt: DateTime(2026, 12, 1, 19),
  request: request,
  avoid: avoid,
  cooks: 1,
  burners: 1,
  hasWok: true,
  hasSteamer: steamer,
  hasRiceCooker: true,
);

void main() {
  test('Three diners share a staple, protein, vegetable and soup', () {
    final menu = [
      for (final id in ['rice', 'egg', 'broccoli', 'soup'])
        dishes.firstWhere((dish) => dish.id == id),
    ];
    expect(menu.map((dish) => dish.mealCourse), [
      MealCourse.staple,
      MealCourse.protein,
      MealCourse.vegetable,
      MealCourse.soup,
    ]);
    final portions = mealPortionFactors(menu, 3);
    expect(portions['rice']! * 3, closeTo(1.9, .001));
    expect(portions['egg']! * 3, closeTo(1.6, .001));
    expect(portions['broccoli']! * 3, closeTo(2.4, .001));
    expect(portions['soup']! * 3, closeTo(1.3, .001));
    final shopping = shoppingAmounts(menu, 3, portionFactors: portions);
    expect(shopping.firstWhere((item) => item.name == '大米').amount, '152 克');
    expect(shopping.firstWhere((item) => item.name == '西兰花').amount, '228 克');
    expect(shopping.firstWhere((item) => item.name == '食用油').amount, '4.8 mL');
    expect(mealPortionFactors([menu[1]], 3), isEmpty);
    expect(
      mealPortionFactors(menu.take(3).toList(), 3)['rice'],
      greaterThan(portions['rice']!),
    );
  });

  test(
    'Two diners get smaller individual plates when two dishes become five',
    () {
      Dish dish(String id) => dishes.firstWhere((value) => value.id == id);
      final two = [dish('egg'), dish('broccoli')];
      final five = [...two, dish('soup'), dish('rice'), dish('chicken')];
      final first = mealPortionFactors(two, 2);
      final expanded = mealPortionFactors(five, 2);
      for (final dish in two) {
        expect(expanded[dish.id]!, lessThan(first[dish.id]!));
      }
      final sameCourses = [
        ...two,
        dish('chicken'),
        dish('tofu'),
        dish('greens'),
      ];
      final shared = mealPortionFactors(sameCourses, 2);
      for (final dish in two) {
        expect(shared[dish.id]!, lessThan(first[dish.id]!));
      }
      expect(recipeRequest('两人吃两道菜').requestedCount, 2);
      expect(recipeRequest('两人吃五道菜').requestedCount, 5);
    },
  );

  test('Taste clues count separate meals and exclude browse history', () {
    final mild = cookingTasteClues([
      {
        'dish_ids': ['greens', 'broccoli', 'broccoli'],
      },
      {
        'dish_ids': ['steamed_broccoli'],
      },
      {
        'dish_ids': ['ribs'],
      },
    ]);
    expect(mild, {'清淡': 2});
  });

  test('Four two-serving recipes share one three-person meal', () {
    Dish twoServingRecipe(
      String id,
      String kind,
      String ingredient,
      int grams,
    ) => Dish(
      id,
      id,
      kind,
      0,
      [],
      [],
      [],
      profile: RecipeProfile(
        'example',
        Uri.parse('https://example.com'),
        'fixture',
        2,
        [RecipeAmount(ingredient, quantity: grams.toDouble(), unit: '克')],
        [],
      ),
    );
    final meal = [
      twoServingRecipe('rice', '主食', '大米', 150),
      twoServingRecipe('chicken', '主菜', '鸡胸肉', 250),
      twoServingRecipe('shrimp', '主菜', '虾', 200),
      twoServingRecipe('broccoli', '蔬菜', '西兰花', 300),
    ];
    final portions = mealPortionFactors(meal, 3);
    expect(portions.values, everyElement(lessThan(1)));
    final amounts = shoppingAmounts(meal, 3, portionFactors: portions);
    expect(amounts.map((item) => item.amount), [
      '150 克',
      '187.5 克',
      '190 克',
      '240 克',
    ]);
    expect(portions['chicken'], isNot(portions['shrimp']));
    final lighterMeal = meal.where((dish) => dish.id != 'shrimp').toList();
    expect(
      mealPortionFactors(lighterMeal, 3)['chicken'],
      greaterThan(portions['chicken']!),
    );
    expect(
      mealPortionFactors(meal, 3, fixedFactors: {'chicken': .3})['chicken'],
      .3,
    );
  });

  test(
    'Menu repair adds a missing course while preserving the rest of the meal',
    () {
      Dish dish(String id) => dishes.firstWhere((dish) => dish.id == id);
      final proposed = [
        dish('rice'),
        dish('noodle'),
        dish('egg'),
        dish('soup'),
      ];
      final meal = brief('家常', request: '清淡，三个人吃', count: 4);
      final options = [...proposed, dish('broccoli'), dish('cucumber')];
      final repaired = improveMenuBalance(
        meal,
        proposed,
        options,
        availableMinutes: 60,
      );
      expect(repaired, containsAll([dish('rice'), dish('egg'), dish('soup')]));
      expect(
        repaired.map((dish) => dish.mealCourse).toSet(),
        containsAll(mealCoreCourses),
      );
      expect(
        repaired.where((dish) => dish.mealCourse == MealCourse.staple),
        hasLength(1),
      );
      expect(
        improveMenuBalance(meal, proposed, proposed, availableMinutes: 60),
        same(proposed),
      );
    },
  );

  test('Light and non-spicy preferences affect the actual menu', () {
    final meal = brief('家常', request: '一家三口，今天想吃清淡的，不想吃辣', count: 3);
    final candidates = meal.candidates();
    expect(candidates.any((dish) => dish.id == 'beef'), isFalse);
    final menu = chooseMenu(meal, candidates);
    expect(menu.map((dish) => dish.mealCourse).toSet(), mealCoreCourses);
    final ribs = dishes.firstWhere((dish) => dish.id == 'ribs');
    final fish = dishes.firstWhere((dish) => dish.id == 'fish');
    expect(meal.tasteFit(fish), greaterThan(meal.tasteFit(ribs)));
  });

  test(
    'A small table keeps a meat dish and a vegetable despite ranked repeats',
    () {
      final meal = brief('家常', request: '两人晚饭，想吃些家常菜', count: 2);
      final menu = chooseMenu(
        meal,
        meal.candidates(),
        ranking: ['chicken', 'ribs', 'fish'],
      );
      expect(menu.map((dish) => dish.tableRole).toSet(), {
        TableRole.meat,
        TableRole.vegetable,
      });
    },
  );

  test('Meatless and vegan requests filter food before ranking', () {
    Dish named(String id) => dishes.firstWhere((dish) => dish.id == id);
    final meatless = brief('家常', request: '今天不想吃肉，三个人吃', count: 4);
    expect(meatless.meatless, isTrue);
    expect(meatless.allowsIngredients(named('fish')), isFalse);
    expect(meatless.allowsIngredients(named('egg')), isTrue);
    final menu = chooseMenu(
      meatless,
      meatless.candidates(),
      ranking: ['fish', 'chicken'],
    );
    expect(
      menu.any((dish) => dish.containsAnimalFlesh || dish.usesUnverifiedStock),
      isFalse,
    );
    expect(menu.map((dish) => dish.tableRole), contains(TableRole.vegetable));
    expect(
      menu.map((dish) => dish.tableRole),
      contains(TableRole.meatlessProtein),
    );
    final vegan = brief('家常', request: '今天吃全素', count: 3);
    expect(vegan.allowsIngredients(named('egg')), isFalse);
    expect(vegan.allowsIngredients(named('cucumber')), isTrue);
    final fishFlavored = Dish('fish_flavor', '鱼香茄子', '蔬菜', 6, const [], const [
      (name: '茄子', grams: 250),
    ], named('tofu').steps);
    expect(vegan.allowsIngredients(fishFlavored), isTrue);
  });

  test(
    'Eight-dish menu respects ingredients, budget and available equipment',
    () {
      final meal = brief(
        '正式招待',
        avoid: '花生',
        request: '不放葱，口味清淡',
        steamer: false,
      );
      final candidates = meal.candidates();
      expect(
        candidates.map((dish) => dish.id),
        isNot(containsAll(['fish', 'peanut'])),
      );
      expect(
        candidates.any(
          (dish) =>
              dish.ingredients.any((item) => ['葱', '花生'].contains(item.name)),
        ),
        isFalse,
      );
      expect(
        candidates.any(
          (dish) => dish.steps.any((step) => step.needs.contains('steamer')),
        ),
        isFalse,
      );
      final menu = chooseMenu(meal, candidates);
      expect(menu.length, 8);
      expect(
        menu.fold(0, (sum, dish) => sum + dish.costCents(meal.people)),
        lessThanOrEqualTo(16000),
      );
      expect(
        () => chooseMenu(brief('正式招待', budget: 1500), candidates),
        throwsA(isA<MealProblem>()),
      );
    },
  );

  test('Different occasions produce different menus; delayed single-stove plan has no overlaps', () {
    final formal = brief('正式招待');
    final friends = brief('朋友小聚');
    final formalMenu = chooseMenu(formal, formal.candidates());
    final friendsMenu = chooseMenu(friends, friends.candidates());
    expect(formalMenu.any((dish) => dish.id == 'fish'), isTrue);
    final family = brief('家常');
    final familyMenu = chooseMenu(family, family.candidates());
    expect(familyMenu.where((dish) => dish.kind == '主食'), hasLength(1));
    expect(friendsMenu.any((dish) => dish.id == 'cucumber'), isTrue);
    expect(
      formalMenu.map((dish) => dish.id).toSet(),
      isNot(friendsMenu.map((dish) => dish.id).toSet()),
    );

    final steps = scheduleMeal(formal, formalMenu);
    final original = forecastSteps(steps, {});
    final delayed = forecastSteps(steps, {steps.first.id: 5, steps.last.id: 7});
    final seen = <String, int>{};
    for (final step in steps) {
      for (final id in step.dependencies) {
        expect(delayed[step.id]!.start, greaterThanOrEqualTo(delayed[id]!.end));
      }
      for (final lane in step.resources) {
        expect(delayed[step.id]!.start, greaterThanOrEqualTo(seen[lane] ?? 0));
        seen[lane] = delayed[step.id]!.end;
      }
    }
    expect(delayed[steps.first.id]!.start, original[steps.first.id]!.start);
    expect(
      delayed[steps.last.id]!.end,
      greaterThan(original[steps.last.id]!.end),
    );
  });

  test('Cooking history is used only for undecided requests', () {
    final completed = <Map<String, dynamic>>[
      {
        'dish_ids': ['ribs', 'ribs', 'old_recipe'],
        'note': 'my private note',
      },
      {
        'dish_ids': ['ribs', 'egg'],
      },
    ];
    expect(cookingHistoryFor('就做番茄炒蛋，怎么做？', completed), isEmpty);
    expect(cookingHistoryFor('不放葱，做清淡的两人晚饭', completed), isEmpty);
    expect(cookingHistoryFor('我不知道吃什么', const []), isEmpty);
    final familiar = cookingHistoryFor('今晚吃啥，要求不辣', completed);
    expect(familiar.map((value) => (value.dish.id, value.meals)), [
      ('ribs', 2),
      ('egg', 1),
    ]);
    expect(brief('家常').toJson().containsKey('cooking_history'), isFalse);
    final payload = brief('家常', history: familiar).toJson()['cooking_history'];
    expect(payload.toString(), contains('糖醋排骨'));
    expect(payload.toString(), isNot(contains('my private note')));
  });

  test(
    'An undecided offline menu pairs a familiar main with a different course',
    () {
      final history = cookingHistoryFor('我没想好晚饭做什么', [
        {
          'dish_ids': ['ribs'],
        },
        {
          'dish_ids': ['ribs'],
        },
      ]);
      final request = brief('家常', count: 2, history: history);
      final options = request
          .candidates()
          .where(
            (dish) => {'ribs', 'rice', 'pan_fish', 'greens'}.contains(dish.id),
          )
          .toList();
      final selected = chooseMenu(request, options);
      expect(selected.map((dish) => dish.id), contains('ribs'));
      expect(selected.map((dish) => dish.kind).toSet(), hasLength(2));
    },
  );
}
