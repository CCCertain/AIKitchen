import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zhiwei_kitchen/kitchen_store.dart';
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

  test('An early recipe reminder keeps the original equipment estimate', () {
    final menu = dishes.where((dish) => dish.id == 'fish').toList();
    final tasks = mealTasks(menu);
    final facts = <String, dynamic>{
      for (final id in ['fish-0', 'fish-1'])
        id: {'status': 'done', 'start': 0, 'end': 60000, 'lanes': <String>[]},
      'fish-2': {
        'status': 'running',
        'start': 60000,
        'deadline': 540000,
        'estimate_buffer': 240000,
        'lanes': ['灶口 1', '蒸锅'],
      },
    };
    final early = remainingMeal(
      tasks,
      brief().resources,
      facts,
      550000,
      960000,
    );
    expect(early.windows['fish-2']!.end, 780000);
    expect(early.windows['fish-3']!.start, greaterThanOrEqualTo(780000));

    final late = remainingMeal(tasks, brief().resources, facts, 800000, 960000);
    expect(late.windows['fish-3']!.start, greaterThanOrEqualTo(860000));
  });

  testWidgets('Meal timers stay independent and wait for completion', (
    tester,
  ) async {
    final messages = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(kitchenDevice, (call) async {
      messages.add(call);
      return switch (call.method) {
        'write' || 'setAlarm' => true,
        _ => null,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(kitchenDevice, null));
    tester.view.physicalSize = const Size(480, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var now = DateTime(2026, 12, 2, 18);
    final startedAt = now.millisecondsSinceEpoch;
    final data = <String, dynamic>{
      'id': 'meal-timer-demo',
      'scene': '家常',
      'people': 2,
      'budget': 10000,
      'target': startedAt + 50 * minuteMs,
      'request': '',
      'avoid': '',
      'cooks': 1,
      'burners': 1,
      'wok': true,
      'steamer': true,
      'rice_cooker': true,
      'dish_ids': ['fish', 'rice'],
      'facts': {
        for (final id in ['fish-0', 'fish-1', 'rice-0'])
          id: {
            'status': 'done',
            'start': startedAt - minuteMs,
            'end': startedAt,
            'lanes': <String>[],
          },
      },
      'events': <dynamic>[],
    };
    Widget page(Map<String, dynamic> saved) => MaterialApp(
      home: CookingPage(data: saved, clock: () => now),
    );
    Finder card(String text) =>
        find.ancestor(of: find.text(text), matching: find.byType(Card));
    Finder action(Finder parent, String text) =>
        find.descendant(of: parent, matching: find.text(text));
    Future<void> tap(Finder button) async {
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    Finder row(String id) => find.byKey(ValueKey('live-step-$id'));
    Future<void> open(String id) async {
      if (row(id).evaluate().isEmpty) await tap(find.textContaining('其余'));
      await tap(row(id));
    }

    Future<void> backToQueue() => tap(find.byType(BackButton));

    await tester.pumpWidget(page(data));
    final rail = find.byKey(const ValueKey('cookware-rail'));
    final riceStation = find.byKey(const ValueKey('cookware-电饭锅'));
    expect(rail, findsOneWidget);
    expect(riceStation, findsOneWidget);
    expect(
      tester.getRect(rail).right,
      lessThan(tester.getRect(row('rice-1')).left),
    );
    await tap(riceStation);
    expect(find.text('推荐时长 28 分钟'), findsOneWidget);
    await backToQueue();
    final fish = card('清蒸鲈鱼 · 蒸锅占用');
    final rice = card('米饭 · 电饭锅运行');
    final plating = card('清蒸鲈鱼 · 取出、装盘');
    await open('rice-1');
    expect(action(rice, '推荐时长 28 分钟'), findsOneWidget);
    await backToQueue();
    await open('fish-2');
    expect(action(fish, '推荐时长 12 分钟'), findsOneWidget);

    await tap(action(fish, '修改时长'));
    final dialog = find.byType(AlertDialog);
    final fields = find.descendant(
      of: dialog,
      matching: find.byType(TextFormField),
    );
    expect(tester.widget<TextFormField>(fields.first).controller!.text, '12');
    expect(tester.widget<TextFormField>(fields.last).controller!.text, '0');
    await tester.enterText(fields.first, '0');
    await tester.enterText(fields.last, '10');
    await tap(action(dialog, '保存时长'));
    expect(action(fish, '本次计时 00:10'), findsOneWidget);
    expect(messages.where((call) => call.method == 'setAlarm'), isEmpty);
    await tap(action(fish, '开始计时'));
    expect(action(fish, '剩余 00:10'), findsOneWidget);
    expect(action(fish, '本次计时 00:10'), findsOneWidget);

    await backToQueue();
    await open('rice-1');
    await tap(action(rice, '开始计时'));
    expect(action(rice, '剩余 28:00'), findsOneWidget);
    expect(
      [
        for (final call in messages.where((call) => call.method == 'setAlarm'))
          call.arguments['key'],
      ],
      ['meal-timer-demo:fish-2', 'meal-timer-demo:rice-1'],
    );

    now = now.add(const Duration(seconds: 11));
    await tester.pump(const Duration(seconds: 1));
    expect(action(rice, '剩余 27:49'), findsOneWidget);
    await backToQueue();
    expect(
      find.descendant(
        of: row('fish-2'),
        matching: find.textContaining('现在检查 · 到点'),
      ),
      findsOneWidget,
    );
    await open('fish-3');
    expect(action(plating, '等待前置步骤或厨具'), findsOneWidget);
    await backToQueue();
    await open('fish-2');
    expect(action(fish, '计时到，请检查状态，再延长或确认完成。'), findsOneWidget);

    await tap(action(fish, '延长 5 分钟'));
    expect(action(fish, '剩余 05:00'), findsOneWidget);
    expect(action(fish, '本次计时 05:10'), findsOneWidget);
    final extended = messages.lastWhere((call) => call.method == 'setAlarm');
    expect(extended.arguments['key'], 'meal-timer-demo:fish-2');
    expect(extended.arguments['when'], startedAt + 311000);

    await tap(action(fish, '修改剩余时间'));
    await tester.enterText(fields.first, '1');
    await tester.enterText(fields.last, '15');
    await tap(action(dialog, '保存时间'));
    expect(action(fish, '剩余 01:15'), findsOneWidget);
    await tap(action(fish, '暂停'));
    now = now.add(const Duration(seconds: 10));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(page(kitchen.object('active_meal')));
    await tester.pumpAndSettle();
    await open('rice-1');
    expect(action(rice, '剩余 27:39'), findsOneWidget);
    await backToQueue();
    await open('fish-2');
    expect(action(fish, '已暂停 · 剩余 01:15'), findsOneWidget);
    expect(action(fish, '本次计时 01:25'), findsOneWidget);
    await tap(action(fish, '继续'));
    expect(action(fish, '剩余 01:15'), findsOneWidget);
    await tap(action(fish, '确认完成'));
    expect(row('fish-2'), findsNothing);
    expect(
      find.descendant(of: row('fish-3'), matching: find.textContaining('接下来')),
      findsOneWidget,
    );
    await open('fish-3');
    expect(action(plating, '开始计时'), findsOneWidget);
    await backToQueue();
    await open('rice-1');
    expect(action(rice, '剩余 27:39'), findsOneWidget);
  });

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
