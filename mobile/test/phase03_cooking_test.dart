import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zhiwei_kitchen/cooking_session.dart';
import 'package:zhiwei_kitchen/kitchen_store.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/serving_plan.dart';
import 'package:zhiwei_kitchen/wechef_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 12, 27, 18);
  final time = now.millisecondsSinceEpoch;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  String disk = '{}';
  final alarms = <String>[];
  int commits = 0;
  bool fail = false;
  Completer<void>? gate;

  Map<String, dynamic> meal({
    int cooks = 2,
    bool terminal = false,
    bool cancelled = false,
  }) {
    final tasks = mealTasks([recipeById('rice')!]);
    return {
      'id': 'supper',
      'people': 3,
      'cooks': cooks,
      'target': time + minuteMs,
      'cook_names': {
        '1': '小陈',
        if (cooks > 1) '2': '阿林',
        if (cooks > 2) '3': '周周',
      },
      'cook_members': [
        {'id': 'guest-1', 'name': '小陈'},
      ],
      'dish_ids': ['rice'],
      'oven': true,
      'microwave': true,
      'burners': 2,
      'tool_quantities': {'wok': 2},
      'facts': {
        for (final (i, task) in tasks.indexed)
          task.id: {
            'status': cancelled
                ? 'cancelled'
                : i < 2 || terminal
                ? 'done'
                : 'running',
            'start': time - (3 - i) * minuteMs,
            if (i < 2 || terminal || cancelled)
              'end': time - (2 - i) * minuteMs
            else
              'deadline': time,
            'lanes': [if (i != 1) '备餐人 1', '电饭锅'],
          },
      },
      'events': <Object>[],
    };
  }

  Future<void> install(Map<String, dynamic> data) async {
    disk = jsonEncode({'active_meal': data});
    await kitchen.reloadForTest();
  }

  setUp(() async {
    resetCancelledMealsForTest();
    gate = null;
    alarms.clear();
    commits = 0;
    fail = false;
    messenger.setMockMethodCallHandler(kitchenDevice, (call) async {
      if (call.method == 'read') return disk;
      if (call.method == 'write') {
        if (fail) throw PlatformException(code: 'DISK');
        if (gate != null) await gate!.future;
        disk = call.arguments['json'] as String;
        commits++;
      }
      if (call.method == 'cancelAlarm') {
        alarms.add(call.arguments['key'] as String);
      }
      return true;
    });
    await install(meal());
  });
  tearDown(() => messenger.setMockMethodCallHandler(kitchenDevice, null));

  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double scale = 1,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildWechefTheme(brightness),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => CookingPage(
                    data: kitchen.object('active_meal'),
                    clock: () => now,
                  ),
                ),
              ),
              child: const Text('从餐桌进入'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('从餐桌进入'));
    await tester.pumpAndSettle();
  }

  Finder key(String value) => find.byKey(ValueKey(value));

  testWidgets('智能分工到点仍占锅，双击最后一步只落一次历史，清理本餐闹钟并可一键回首页', (tester) async {
    await show(tester);
    expect(find.byType(SharedCooking), findsOneWidget);
    expect(key('cookware-alert-电饭锅'), findsOneWidget);
    for (final lane in [
      '灶口 1',
      '灶口 2',
      '炒锅',
      '炒锅 2',
      '蒸锅',
      '电饭锅',
      '烤箱',
      '微波炉',
    ]) {
      expect(key('cookware-$lane'), findsOneWidget);
    }
    expect(key('cookware-备餐人 1'), findsNothing);
    expect(find.text('小陈 · 米饭'), findsOneWidget);
    expect(kitchen.rows('cooked'), isEmpty);
    await tester.tap(key('cookware-电饭锅'));
    await tester.pumpAndSettle();
    expect(find.text('确认完成'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final button = tester.widget<FilledButton>(key('team-act-1'));
    button.onPressed!();
    button.onPressed!();
    await tester.pumpAndSettle();
    expect(find.text('开饭啦'), findsOneWidget);
    expect(find.byType(MealFeedbackPage), findsNothing);
    expect(commits, 1);
    expect(
      alarms,
      unorderedEquals(['supper:rice-0', 'supper:rice-1', 'supper:rice-2']),
    );
    await kitchen.reloadForTest();
    expect(kitchen.object('active_meal'), isEmpty);
    final history = kitchen.rows('cooked').single;
    expect(history['note'], contains('小陈、阿林'));
    expect(history['cook_members'], meal()['cook_members']);
    expect(history['dish_ids'], ['rice']);
    expect((history['events'] as List).single['task'], 'rice-2');
    await tester.tap(find.text('写餐后反馈'));
    await tester.pumpAndSettle();
    expect(find.byType(MealFeedbackPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final revision = returnToTable.value;
    await tester.tap(find.text('返回首页'));
    await tester.pumpAndSettle();
    expect(returnToTable.value, revision + 1);
    expect(find.text('从餐桌进入'), findsOneWidget);
  });

  testWidgets('单人最后确认后存储失败保留原进度，可重试一次完成', (tester) async {
    await install(meal(cooks: 1));
    await show(tester);
    fail = true;
    final confirm = find.byKey(const ValueKey('team-act-1'));
    await tester.ensureVisible(confirm);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(find.text('重新保存'), findsOneWidget);
    expect(kitchen.rows('cooked'), isEmpty);
    expect(
      kitchen.object('active_meal')['facts']['rice-2']['status'],
      'running',
    );
    expect(alarms, isEmpty);
    fail = false;
    await tester.tap(find.text('重新保存'));
    await tester.pumpAndSettle();
    expect(kitchen.rows('cooked'), hasLength(1));
    expect(kitchen.object('active_meal'), isEmpty);
    expect(commits, 1);
  });

  for (final cancelled in [false, true]) {
    testWidgets('恢复旧餐自动收尾，全桌取消不写记录 cancelled=$cancelled', (tester) async {
      await install(meal(terminal: true, cancelled: cancelled));
      await show(tester);
      expect(kitchen.object('active_meal'), isEmpty);
      expect(kitchen.rows('cooked'), hasLength(cancelled ? 0 : 1));
      expect(find.text('返回首页'), findsOneWidget);
      expect(find.text('写餐后反馈'), cancelled ? findsNothing : findsOneWidget);
      expect(commits, 1);
    });
  }

  testWidgets('新餐已排队写入时旧餐末次确认不得误清新餐，也不得写历史或清闹钟', (tester) async {
    await show(tester);
    gate = Completer<void>();
    final next = kitchen.put('active_meal', {'id': 'new'});
    await tester.tap(key('team-act-1'));
    await tester.pump();
    gate!.complete();
    await tester.pumpAndSettle();
    await next;
    expect(kitchen.object('active_meal')['id'], 'new');
    expect(kitchen.rows('cooked'), isEmpty);
    expect(alarms, isEmpty);
    expect(find.text('本餐已取消或切换'), findsOneWidget);
  });

  test('未绑定旧页面也不得用首次接管覆盖另一餐', () async {
    expect(
      await kitchen.updateActiveMealIfMatches('late', {
        'id': 'late',
      }, allowAdopt: true),
      isFalse,
    );
    expect(
      await kitchen.completeActiveMealIfMatches(
        'late',
        cookedRow: {'id': 'late'},
        allowAdopt: true,
      ),
      isFalse,
    );
    expect(kitchen.object('active_meal')['id'], 'supper');
    expect(kitchen.rows('cooked'), isEmpty);
  });

  testWidgets('三人日夜及大字体在三档竖屏与双栏横屏都有可操作跟做及厨具栏', (tester) async {
    await install(meal(cooks: 3));
    for (final brightness in Brightness.values) {
      for (final size in const [
        Size(360, 800),
        Size(390, 844),
        Size(412, 915),
        Size(800, 360),
      ]) {
        await show(tester, size: size, scale: 1.45, brightness: brightness);
        expect(key('team-side-3'), findsOneWidget);
        expect(key('team-act-1').hitTestable(), findsOneWidget);
        expect(key('cookware-电饭锅').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    }
  });
}
