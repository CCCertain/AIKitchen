import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:zhiwei_kitchen/cooking_session.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/menu_adjustments.dart';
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
    final plan = planForServing(
      request,
      menu,
      availableFrom: request.serveAt.subtract(const Duration(hours: 3)),
    );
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
    expect(plan.readyAt, request.serveAt);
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
      final results = remainingMeal(
        tasks,
        request.resources,
        facts,
        now,
        3600000,
      ).windows;
      expect(results['rice-1']!.start, 100000);
      expect(results['rice-2']!.start, greaterThanOrEqualTo(2000000));
      expect(results['egg-0']!.start, 120000);
      expect(results['egg-1']!.start, greaterThanOrEqualTo(now + 240000));
      expect(results['egg-0']!.lanes, ['备餐人 1']);
      expect(results['cucumber-0']!.start, greaterThanOrEqualTo(now));
    },
  );

  test('The same single-stove menu gets different feasibility results for different deadlines', () {
    final request = brief();
    final menu = dishes
        .where((dish) => {'rice', 'broccoli', 'egg'}.contains(dish.id))
        .toList();
    final enough = planForServing(
      request,
      menu,
      availableFrom: request.serveAt.subtract(const Duration(minutes: 60)),
    );
    expect(enough.status, ServingStatus.feasible);
    expect(enough.freshness, isEmpty);
    final serving = mealTasks(menu).where((task) => task.servingWindow != null);
    for (final task in serving) {
      final step = enough.steps.singleWhere((step) => step.id == task.id);
      final finish = enough.begin.add(Duration(minutes: step.end));
      expect(finish.isAfter(request.serveAt), isFalse);
      expect(
        request.serveAt.difference(finish).inMinutes,
        lessThanOrEqualTo(task.servingWindow!),
      );
    }
    final late = planForServing(
      request,
      menu,
      availableFrom: request.serveAt.subtract(const Duration(minutes: 10)),
    );
    expect(late.status, ServingStatus.infeasible);
    expect(late.bottleneck, contains('米饭'));
    expect(late.lateMinutes, greaterThan(0));
  });

  test(
    'A confirmed vegetable prep step is excluded from the remaining work',
    () {
      final request = brief();
      final menu = dishes.where((dish) => dish.id == 'broccoli').toList();
      final from = request.serveAt.subtract(const Duration(minutes: 8));
      final original = planForServing(request, menu, availableFrom: from);
      final options = calculateAdjustments((
        brief: request,
        menu: menu,
        candidates: request.candidates(),
        availableFrom: from,
        prepared: <String>{},
        baseline: original,
      ));
      final prep = options.singleWhere(
        (option) => option.kind == AdjustmentKind.preparation,
      );
      expect(original.status, ServingStatus.infeasible);
      expect(prep.plan.status, ServingStatus.feasible);
      expect(prep.prepared, {'broccoli-0'});
      expect(prep.plan.steps.any((step) => step.id == 'broccoli-0'), isFalse);
      expect(
        prep.plan.steps.any((step) => step.dependencies.contains('broccoli-0')),
        isFalse,
      );
    },
  );

  test(
    'Live scheduling targets the original serving time and holds a running wok',
    () {
      final request = brief();
      final tasks = mealTasks(
        dishes.where((dish) => {'egg', 'broccoli'}.contains(dish.id)).toList(),
      );
      final target = request.serveAt.millisecondsSinceEpoch;
      final now = target - 20 * minuteMs;
      final replacement = remainingMeal(
        tasks,
        request.resources,
        {
          'egg-0': {
            'status': 'done',
            'start': now - 6 * minuteMs,
            'end': now - minuteMs,
            'lanes': ['备餐人 1'],
          },
          'egg-1': {
            'status': 'running',
            'start': now - minuteMs,
            'deadline': target + minuteMs,
            'lanes': ['炒锅', '灶口 1', '备餐人 1'],
          },
        },
        now,
        target,
      );
      expect(replacement.windows['egg-0']!.end, now - minuteMs);
      expect(replacement.windows['egg-1']!.start, now - minuteMs);
      expect(
        replacement.windows['broccoli-1']!.start,
        greaterThanOrEqualTo(target + minuteMs),
      );
      expect(replacement.ready, greaterThan(target));
    },
  );

  test(
    'Menu adjustments distinguish a same-food method from replacing the dish',
    () {
      final request = brief();
      final menu = [dishes.singleWhere((dish) => dish.id == 'fish')];
      final from = request.serveAt.subtract(const Duration(minutes: 24));
      final original = planForServing(request, menu, availableFrom: from);
      final options = calculateAdjustments((
        brief: request,
        menu: menu,
        candidates: request.candidates(),
        availableFrom: from,
        prepared: <String>{},
        baseline: original,
      ));
      final recipe = options.singleWhere(
        (option) => option.kind == AdjustmentKind.method,
      );
      final swap = options.singleWhere(
        (option) => option.kind == AdjustmentKind.swap,
      );
      expect(original.status, ServingStatus.infeasible);
      expect(recipe.menu.single.id, 'pan_fish');
      expect(recipe.plan.status, ServingStatus.feasible);
      expect(swap.menu.single.family, isNot(menu.single.family));
      expect(swap.plan.status, ServingStatus.feasible);
    },
  );

  test('Seeded menus preserve resource and dependency constraints and never claim invalid serving windows', () {
    final random = Random(18);
    final target = DateTime(2026, 12, 1, 19);
    var feasible = 0;
    for (var trial = 0; trial < 72; trial++) {
      final request = MealBrief(
        scene: '正式招待',
        people: 4,
        count: 8,
        budgetCents: 99900,
        serveAt: target,
        request: '',
        avoid: '',
        cooks: 1 + random.nextInt(3),
        burners: 1 + random.nextInt(2),
        hasWok: true,
        hasSteamer: true,
        hasRiceCooker: true,
      );
      final pool = List<Dish>.of(dishes)..shuffle(random);
      final families = <String>{};
      final menu = pool
          .where((dish) => families.add(dish.family))
          .take(3 + random.nextInt(6))
          .toList();
      final available = target.subtract(
        Duration(minutes: 12 + random.nextInt(145)),
      );
      final plan = planForServing(request, menu, availableFrom: available);
      final completed = <String, int>{};
      final lanes = <String, int>{};
      if (plan.begin.isBefore(available)) {
        throw StateError('starts before user is available');
      }
      for (final step in plan.steps) {
        for (final id in step.dependencies) {
          if (completed[id]! > step.start) {
            throw StateError('task dependency violation');
          }
        }
        for (final lane in step.resources) {
          if ((lanes[lane] ?? 0) > step.start) {
            throw StateError('resource overlap');
          }
          lanes[lane] = step.end;
        }
        completed[step.id] = step.end;
      }
      if (plan.status == ServingStatus.feasible) {
        feasible++;
        if (plan.readyAt.isAfter(target) ||
            plan.freshness.isNotEmpty ||
            plan.dishes.any(
              (dish) =>
                  dish.served.isBefore(dish.windowStart) ||
                  dish.served.isAfter(dish.windowEnd),
            )) {
          throw StateError('feasibility result disagrees with serving windows');
        }
      }
    }
    expect(feasible, greaterThan(0));
  });
}
