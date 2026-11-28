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
