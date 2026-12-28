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
    Future<void> backToQueue() async {
      if (find.byKey(const ValueKey('team-side-1')).evaluate().isEmpty) {
        await tap(find.byType(BackButton));
      }
    }

    Future<void> selectInPanel(String id) async {
      await backToQueue();
      if (row(id).evaluate().isNotEmpty) return;
      await tap(find.byKey(const ValueKey('team-choose-1')));
      final item = find.byKey(ValueKey('choose-step-$id'));
      final scrollable = find
          .descendant(
            of: find.byType(BottomSheet),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(item, 120, scrollable: scrollable);
      await tester.pumpAndSettle();
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    Future<void> open(String id) async {
      await selectInPanel(id);
      await tap(row(id).first);
    }

    await tester.pumpWidget(page(data));
    await tester.pumpAndSettle();
    final rail = find.byKey(const ValueKey('cookware-rail'));
    final riceStation = find.byKey(const ValueKey('cookware-电饭锅'));
    expect(rail, findsOneWidget);
    expect(riceStation, findsOneWidget);
    expect(
      tester.getRect(rail).top,
      greaterThanOrEqualTo(
        tester.getRect(find.byKey(const ValueKey('team-side-1'))).bottom,
      ),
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
    await selectInPanel('fish-2');
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('team-side-1')),
        matching: find.textContaining('到点检查'),
      ),
      findsWidgets,
    );
    await open('fish-3');
    expect(action(plating, '等待前置步骤或厨具'), findsOneWidget);
    await backToQueue();
    await open('fish-2');
    expect(action(fish, '计时到，请检查状态，再延长或确认完成。'), findsOneWidget);

    await tap(action(fish, '延长 5 分钟'));
    expect(action(fish, '剩余 05:00'), findsOneWidget);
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
    await tap(action(fish, '继续'));
    expect(action(fish, '剩余 01:15'), findsOneWidget);
    await tap(action(fish, '确认完成'));
    await backToQueue();
    await tester.tap(find.byKey(const ValueKey('team-choose-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('choose-step-fish-2')), findsNothing);
    final nextStep = find.byKey(const ValueKey('choose-step-fish-3'));
    await tester.scrollUntilVisible(
      nextStep,
      120,
      scrollable: find
          .descendant(
            of: find.byType(BottomSheet),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(nextStep, findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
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

  testWidgets(
    '4-dish 2-second busy-cook scenario, double-due non-hijacking focus, extend 5m and non-mutating delay simulation',
    (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(kitchenDevice, (call) async {
        return switch (call.method) {
          'write' || 'setAlarm' || 'cancelAlarm' => true,
          _ => null,
        };
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(kitchenDevice, null),
      );
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var now = DateTime(2026, 12, 25, 18, 30);
      final t0 = now.millisecondsSinceEpoch;
      // 4-dish busy-cook scenario:
      // 1) Rice: 12m left hands-free (电饭锅)
      // 2) Fish: 2m left watched-heat / soonest check (灶口 1 + 蒸锅)
      // 3) Greens (broccoli-0): ready to wash/prep in parallel
      // 4) Stir-fry (egg-1): waiting for Fish's burner (灶口 1)
      final data = <String, dynamic>{
        'id': 'four-dish-busy-cook',
        'scene': '家常',
        'people': 3,
        'budget': 12000,
        'target': t0 + 30 * minuteMs,
        'request': '',
        'avoid': '',
        'cooks': 1,
        'burners': 1,
        'wok': true,
        'steamer': true,
        'rice_cooker': true,
        'dish_ids': ['rice', 'fish', 'broccoli', 'egg'],
        'facts': {
          'rice-0': {
            'status': 'done',
            'start': t0 - 4 * minuteMs,
            'end': t0 - 2 * minuteMs,
            'lanes': ['备餐人 1', '电饭锅'],
          },
          'rice-1': {
            'status': 'running',
            'start': t0 - 16 * minuteMs,
            'deadline': t0 + 12 * minuteMs,
            'lanes': ['电饭锅'],
          },
          'fish-0': {
            'status': 'done',
            'start': t0 - 14 * minuteMs,
            'end': t0 - 11 * minuteMs,
            'lanes': ['备餐人 1'],
          },
          'fish-1': {
            'status': 'done',
            'start': t0 - 11 * minuteMs,
            'end': t0 - 10 * minuteMs,
            'lanes': ['备餐人 1', '蒸锅'],
          },
          'fish-2': {
            'status': 'running',
            'start': t0 - 10 * minuteMs,
            'deadline': t0 + 2 * minuteMs,
            'lanes': ['灶口 1', '蒸锅'],
          },
          'egg-0': {
            'status': 'done',
            'start': t0 - 8 * minuteMs,
            'end': t0 - 5 * minuteMs,
            'lanes': ['备餐人 1'],
          },
        },
        'events': <dynamic>[],
      };

      // 和实际开餐一致，先绑定本条测试的餐次，不得接管上一餐。
      await kitchen.put('active_meal', data);
      await tester.pumpWidget(
        MaterialApp(
          home: CookingPage(data: data, clock: () => now),
        ),
      );
      await tester.pumpAndSettle();

      // 统一工位面板：通过工序选择器确认 4 道菜的待做工序全部可达（无 take 截断）。
      expect(find.byKey(const ValueKey('team-side-1')), findsOneWidget);
      Finder panelChoose() => find.byKey(const ValueKey('team-choose-1'));
      await tester.tap(panelChoose());
      await tester.pumpAndSettle();
      for (final id in [
        'fish-2',
        'rice-1',
        'broccoli-0',
        'egg-1',
      ]) {
        await tester.scrollUntilVisible(
          find.byKey(ValueKey('choose-step-$id')),
          120,
          scrollable: find
              .descendant(
                of: find.byType(BottomSheet),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect(find.byKey(ValueKey('choose-step-$id')), findsOneWidget);
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      Future<void> backToPanel() async {
        if (find.byKey(const ValueKey('team-side-1')).evaluate().isEmpty) {
          await tester.tap(find.byType(BackButton));
          await tester.pumpAndSettle();
        }
      }

      Future<void> selectPanelTask(String id) async {
        await backToPanel();
        final stepRow = find.byKey(ValueKey('live-step-$id'));
        if (stepRow.evaluate().isNotEmpty) return;
        await tester.tap(panelChoose());
        await tester.pumpAndSettle();
        final item = find.byKey(ValueKey('choose-step-$id'));
        await tester.scrollUntilVisible(
          item,
          120,
          scrollable: find
              .descendant(
                of: find.byType(BottomSheet),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.tap(item);
        await tester.pumpAndSettle();
      }

      Future<void> openDetail(String id) async {
        await selectPanelTask(id);
        await tester.tap(find.byKey(ValueKey('live-step-$id')).first);
        await tester.pumpAndSettle();
      }

      // On-demand delay simulation NEVER mutates real timer deadline!
      await openDetail('fish-2');
      expect(find.byKey(const ValueKey('flowing-glass-surface')), findsOneWidget);
      final fishBeforeSim =
          ((kitchen.object('active_meal')['facts'] as Map?)?['fish-2']
              as Map?)?['deadline'] ??
          (data['facts'] as Map)['fish-2']['deadline'];
      final simTrigger = find.byKey(const ValueKey('delay-sim-trigger-fish-2'));
      expect(simTrigger, findsOneWidget);
      expect(find.byKey(const ValueKey('delay-sim-panel-fish-2')), findsNothing);
      await tester.ensureVisible(simTrigger);
      await tester.tap(simTrigger);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('delay-sim-panel-fish-2')),
        findsOneWidget,
      );
      final fishAfterSim =
          ((kitchen.object('active_meal')['facts'] as Map?)?['fish-2']
              as Map?)?['deadline'] ??
          (data['facts'] as Map)['fish-2']['deadline'];
      expect(fishAfterSim, fishBeforeSim);

      // Focus broccoli-0 (user interacting with another dish), then let BOTH fish-2 & rice-1 expire!
      await openDetail('broccoli-0');

      // Advance 13 minutes -> both fish-2 and rice-1 expire simultaneously (Double-Due)
      now = now.add(const Duration(minutes: 13));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      // Non-hijacking due banner alerts WITHOUT stealing focus from broccoli-0!
      expect(find.byKey(const ValueKey('cooking-team-notice')), findsOneWidget);
      expect(find.text('开始计时'), findsOneWidget);

      // Inspect fish-2 detail to test 延长 5 分钟 (real independent action)
      await openDetail('fish-2');
      expect(find.text('计时到，请检查状态，再延长或确认完成。'), findsOneWidget);

      final extendBtn = find.text('延长 5 分钟');
      await tester.ensureVisible(extendBtn);
      await tester.tap(extendBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('05:00'), findsWidgets);

      // Advance another 6m so fish-2 is due again (both fish-2 & rice-1 due!)
      now = now.add(const Duration(minutes: 6));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      // Confirm 1st due task (fish-2) -> 2nd due task (rice-1) remains actionable!
      final confirmBtn = find.text('确认完成');
      await tester.ensureVisible(confirmBtn);
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();
      await backToPanel();
      await tester.tap(panelChoose());
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('choose-step-fish-2')), findsNothing);
      final ricePending = find.byKey(const ValueKey('choose-step-rice-1'));
      await tester.scrollUntilVisible(
        ricePending,
        120,
        scrollable: find
            .descendant(
              of: find.byType(BottomSheet),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(ricePending);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('live-step-rice-1')).first);
      await tester.pumpAndSettle();
      expect(find.text('计时到，请检查状态，再延长或确认完成。'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
