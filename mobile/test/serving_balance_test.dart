import 'package:flutter_test/flutter_test.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/serving_plan.dart';

Dish _taskDish(String id, List<RecipeStep> steps) => Dish(
  id,
  '菜$id',
  '热菜',
  8,
  const ['家常'],
  const [],
  steps,
);

MealBrief _brief(int cooks) => MealBrief(
  scene: '家常',
  people: 3,
  count: 3,
  budgetCents: 30000,
  serveAt: DateTime(2026, 12, 21, 19),
  request: '',
  avoid: '',
  cooks: cooks,
  burners: 2,
  hasWok: true,
  hasSteamer: true,
  hasRiceCooker: true,
);

Map<String, int> _cookMinutes(ServingPlan plan) {
  final loads = <String, int>{};
  for (final step in plan.steps) {
    for (final lane in step.resources.where(
      (lane) => lane.startsWith('备餐人 '),
    )) {
      loads[lane] = (loads[lane] ?? 0) + step.minutes;
    }
  }
  return loads;
}

void main() {
  test('Three cooks share parallel one-step dishes evenly', () {
    final menu = [
      for (final id in ['a', 'b', 'c'])
        _taskDish(id, const [(title: '备菜', minutes: 10, needs: ['cook'])]),
    ];
    final brief = _brief(3);
    final plan = planForServing(
      brief,
      menu,
      availableFrom: brief.serveAt.subtract(const Duration(hours: 1)),
    );
    final loads = _cookMinutes(plan);
    expect(loads.keys.toSet(), {'备餐人 1', '备餐人 2', '备餐人 3'});
    expect(loads.values.toSet(), {10});
  });

  test('Sequential dish steps stay distributed across three cooks', () {
    final menu = [
      for (final id in ['a', 'b', 'c'])
        _taskDish(id, const [
          (title: '备菜', minutes: 5, needs: ['cook']),
          (title: '装盘', minutes: 5, needs: ['cook']),
        ]),
    ];
    final brief = _brief(3);
    final plan = planForServing(
      brief,
      menu,
      availableFrom: brief.serveAt.subtract(const Duration(hours: 1)),
    );
    final loads = _cookMinutes(plan);
    expect(loads.keys.toSet(), {'备餐人 1', '备餐人 2', '备餐人 3'});
    expect(loads.values.toSet(), {10});
  });

  test('A single cook still keeps all cook tasks on one person', () {
    final menu = [
      for (final id in ['a', 'b', 'c'])
        _taskDish(id, const [(title: '备菜', minutes: 10, needs: ['cook'])]),
    ];
    final brief = _brief(1);
    final plan = planForServing(
      brief,
      menu,
      availableFrom: brief.serveAt.subtract(const Duration(hours: 1)),
    );
    expect(_cookMinutes(plan), {'备餐人 1': 30});
  });
}