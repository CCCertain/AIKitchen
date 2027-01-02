import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zhiwei_kitchen/cooking_session.dart';
import 'package:zhiwei_kitchen/kitchen_store.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';
import 'package:zhiwei_kitchen/table_cooking.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final catalog = readRecipeData(
      File('assets/desktop/recipe_library.json').readAsStringSync(),
      localization: File('assets/desktop/recipe_localizations.json')
          .readAsStringSync(),
    );
    installRecipeData([], published: catalog);
  });

  setUp(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(kitchenDevice, (call) async {
      return switch (call.method) {
        'write' || 'setAlarm' => true,
        _ => null,
      };
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(kitchenDevice, null);
  });

  var pumpCounter = 0;

  Future<void> pumpCooking(
    WidgetTester tester,
    Map<String, dynamic> data, {
    required DateTime now,
  }) async {
    tester.view.physicalSize = const Size(480, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: CookingPage(
          key: ValueKey('pump-${pumpCounter++}'),
          data: data,
          clock: () => now,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Map<String, dynamic> simpleData(int cooks, {Map<String, dynamic>? facts}) {
    final now = DateTime(2026, 12, 28, 11, 20);
    final menu = ['noodle', 'pan_fish'].map((id) => recipeById(id)!).toList();
    final brief = MealBrief(
      scene: '家常',
      people: 2,
      count: menu.length,
      serveAt: now.add(const Duration(hours: 1)),
      request: '',
      avoid: '',
      cooks: cooks,
      burners: 2,
      hasWok: true,
      hasSteamer: true,
      hasRiceCooker: true,
    );
    final graph = buildTableCooking(brief, menu, {});
    return <String, dynamic>{
      'id': 'parity-$cooks',
      'scene': '家常',
      'people': 2,
      'target': brief.serveAt.millisecondsSinceEpoch,
      'request': '',
      'avoid': '',
      'cooks': cooks,
      'burners': 2,
      'wok': true,
      'steamer': true,
      'rice_cooker': true,
      'dish_ids': menu.map((d) => d.id).toList(),
      'task_graph': graph.toJson(),
      'facts': facts ?? <String, dynamic>{},
      'events': <Object>[],
    };
  }

  testWidgets('单人做饭与多人一样显示工位面板、顶部入口与主操作按钮', (tester) async {
    await pumpCooking(
      tester,
      simpleData(1),
      now: DateTime(2026, 12, 28, 11, 20),
    );
    expect(find.byKey(const ValueKey('team-side-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('team-side-2')), findsNothing);
    expect(find.text('按时间看'), findsOneWidget);
    expect(find.text('菜单与本餐设置'), findsOneWidget);
    expect(find.byKey(const ValueKey('team-act-1')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await pumpCooking(
      tester,
      simpleData(2),
      now: DateTime(2026, 12, 28, 11, 20),
    );
    expect(find.byKey(const ValueKey('team-side-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('team-side-2')), findsOneWidget);
    expect(find.text('按时间看'), findsOneWidget);
    expect(find.byKey(const ValueKey('team-act-1')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('单人点击面板步骤进入与多人一致的详情页，返回工位不丢失', (tester) async {
    final now = DateTime(2026, 12, 28, 11, 20);
    await pumpCooking(tester, simpleData(1), now: now);

    final stepFinder = find.byWidgetPredicate(
      (w) =>
          w is InkWell &&
          w.key is ValueKey<String> &&
          (w.key as ValueKey<String>).value.startsWith('live-step-'),
    );
    final stepKey = tester.widget(stepFinder.first).key as ValueKey<String>;
    await tester.ensureVisible(stepFinder.first);
    await tester.pumpAndSettle();
    await tester.tap(stepFinder.first);
    await tester.pumpAndSettle();
    expect(find.text('本步做法与用量'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('team-side-1')), findsOneWidget);
    expect(find.byKey(ValueKey(stepKey.value)), findsOneWidget);
  });

  testWidgets('单人和多人的菜单设置页都不是空白页，可正常返回工位', (tester) async {
    final now = DateTime(2026, 12, 28, 11, 20);
    for (final cooks in [1, 2]) {
      await pumpCooking(tester, simpleData(cooks), now: now);
      await tester.tap(find.byKey(const ValueKey('meal-settings-tile')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('meal-settings-panel-card')),
        findsOneWidget,
      );
      expect(find.textContaining('厨师：'), findsOneWidget);
      expect(find.byKey(const ValueKey('team-side-1')), findsNothing);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('team-side-1')), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('单人和多人底部都有已处理折叠列表，展开显示已确认完成', (tester) async {
    final now = DateTime(2026, 12, 28, 11, 20);
    for (final cooks in [1, 2]) {
      await pumpCooking(
        tester,
        simpleData(
          cooks,
          facts: {
            'noodle-0': {
              'status': 'done',
              'start': now
                  .subtract(const Duration(minutes: 15))
                  .millisecondsSinceEpoch,
              'end': now
                  .subtract(const Duration(minutes: 10))
                  .millisecondsSinceEpoch,
              'lanes': const ['备餐人 1'],
            },
          },
        ),
        now: now,
      );
      expect(find.text('已处理 1 步'), findsOneWidget);
      await tester.tap(find.text('已处理 1 步'));
      await tester.pumpAndSettle();
      expect(find.text('已确认完成'), findsWidgets);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('单人炖煮空档里可并行的备菜在统一面板显示可并行标签', (tester) async {
    final start = DateTime(2026, 12, 28, 17);
    final brief = MealBrief(
      scene: '家常',
      people: 3,
      count: 3,
      serveAt: start.add(const Duration(hours: 2)),
      request: '',
      avoid: '',
      cooks: 1,
      burners: 2,
      hasWok: true,
      hasSteamer: true,
      hasRiceCooker: true,
    );
    // 选两道带不占人力的计时步骤的菜 + 一道短备菜荤菜，构造真实任务图与排程
    // Keep this UI case on short published dishes; catalog ordering can put
    // overnight chills before these timers.
    final timedDishes = [
      '肉饼炖蛋',
      '番茄牛肉蛋花汤',
    ].map((name) => dishes.singleWhere((d) => d.name == name)).toList();
    final quickDish = dishes.singleWhere((d) => d.name == '酸辣土豆丝');
    final menu = [...timedDishes, quickDish];
    final graph = buildTableCooking(brief, menu, {});
    final plan = planTableForServing(brief, menu, availableFrom: start);

    // 找到排程里某个正在运行的非占人计时步骤的时间窗口
    final timerStep = plan.steps.firstWhere(
      (s) => !needsCook(graph.tasks.singleWhere((t) => t.id == s.id).recipe),
    );
    final now = plan.begin.add(Duration(minutes: timerStep.start + 1));
    final facts = <String, dynamic>{
      for (final s in plan.steps)
        if (s.start < timerStep.start)
          s.id: {
            'status': 'done',
            'start': plan.begin
                .add(Duration(minutes: s.start))
                .millisecondsSinceEpoch,
            'end': plan.begin
                .add(
                  Duration(
                    minutes: s.end > timerStep.start ? timerStep.start : s.end,
                  ),
                )
                .millisecondsSinceEpoch,
            'lanes': s.resources,
          },
      timerStep.id: {
        'status': 'running',
        'start': plan.begin
            .add(Duration(minutes: timerStep.start))
            .millisecondsSinceEpoch,
        'deadline': plan.begin
            .add(Duration(minutes: timerStep.end))
            .millisecondsSinceEpoch,
        'lanes': timerStep.resources,
      },
    };

    final data = <String, dynamic>{
      'id': 'solo-parallel-badge',
      'scene': '家常',
      'people': 3,
      'target': brief.serveAt.millisecondsSinceEpoch,
      'request': '',
      'avoid': '',
      'cooks': 1,
      'burners': 2,
      'wok': true,
      'steamer': true,
      'rice_cooker': true,
      'dish_ids': menu.map((d) => d.id).toList(),
      'task_graph': graph.toJson(),
      'facts': facts,
      'events': <Object>[],
    };
    await pumpCooking(tester, data, now: now);
    expect(find.text('可并行'), findsWidgets);
    expect(find.byKey(const ValueKey('team-side-1')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
