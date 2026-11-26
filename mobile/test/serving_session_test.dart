import 'package:flutter_test/flutter_test.dart';
import 'package:zhiwei_kitchen/cooking_session.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/serving_plan.dart';

MealBrief brief({
  int helpers = 1,
  Set<String> locked = const {},
  Set<String> inventory = const {},
}) => MealBrief(
  scene: '家常',
  people: 4,
  count: 8,
  budgetCents: 16000,
  serveAt: DateTime(2026, 12, 1, 19),
  request: '清淡',
  avoid: '花生',
  cooks: helpers,
  burners: 1,
  hasWok: true,
  hasSteamer: true,
  hasRiceCooker: true,
  locked: locked,
  inventory: inventory,
);

void main() {
  test('Backward schedule preserves menu locks and all single-stove lanes', () {
    final request = brief(
      locked: {'egg'},
      inventory: ingredientNames('西红柿、鸡蛋、大米'),
    );
    expect(request.hasFood('番茄'), isTrue);
    final menu = chooseMenu(request, request.candidates());
    expect(menu.any((dish) => dish.id == 'egg'), isTrue);
    final plan = planForServing(request, menu);
    final byId = {for (final step in plan.steps) step.id: step};
    final laneEnd = <String, int>{};
    for (final step in plan.steps) {
      for (final before in step.dependencies) {
        expect(step.start, greaterThanOrEqualTo(byId[before]!.end));
      }
      for (final resource in step.resources) {
        expect(step.start, greaterThanOrEqualTo(laneEnd[resource] ?? 0));
        laneEnd[resource] = step.end;
      }
    }
    expect(
      plan.latestStart(request.serveAt).add(Duration(minutes: plan.minutes)),
      request.serveAt,
    );
  });

  test(
    'Adding a helper leaves a running timer and its reservations intact',
    () {
      final request = brief(helpers: 2);
      final dishesToCook = dishes
          .where((dish) => ['egg', 'rice', 'cucumber'].contains(dish.id))
          .toList();
      final tasks = mealTasks(dishesToCook);
      const now = 180000;
      final facts = {
        'rice-0': {
          'status': 'done',
          'start': 0,
          'end': 100000,
          'lanes': ['备餐人 1', '电饭锅'],
        },
        'rice-1': {
          'status': 'running',
          'start': 100000,
          'deadline': 2000000,
          'lanes': ['电饭锅'],
        },
        'egg-0': {
          'status': 'paused',
          'start': 120000,
          'remaining': 240000,
          'lanes': ['备餐人 1'],
        },
      };
      final results = remainingWindows(tasks, request.resources, facts, now);
      expect(results['rice-1']!.start, 100000);
      expect(results['rice-2']!.start, greaterThanOrEqualTo(2000000));
      expect(results['egg-0']!.start, 120000);
      expect(results['egg-1']!.start, greaterThanOrEqualTo(now + 240000));
      expect(results['cucumber-0']!.lanes, ['备餐人 2']);
      expect(results['cucumber-0']!.start, now);
    },
  );
}
