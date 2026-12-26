import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zhiwei_kitchen/cooking_session.dart';
import 'package:zhiwei_kitchen/kitchen_store.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';
import 'package:zhiwei_kitchen/serving_plan.dart';
import 'package:zhiwei_kitchen/table_cooking.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final catalog = readRecipeData(
      File('assets/desktop/recipe_library.json').readAsStringSync(),
    );
    installRecipeData([], published: catalog);
  });
  testWidgets(
    'Three cooks can inspect a recipe, start a named alarm and filter the timeline',
    (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final alarms = <String>[];
      messenger.setMockMethodCallHandler(kitchenDevice, (call) async {
        if (call.method == 'setAlarm') {
          alarms.add(call.arguments['title'] as String);
        }
        return switch (call.method) {
          'write' || 'setAlarm' => true,
          _ => null,
        };
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(kitchenDevice, null);
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      tester.view.physicalSize = const Size(412, 900);
      tester.view.devicePixelRatio = 1;
      final start = DateTime(2026, 12, 23, 17);
      final b = MealBrief(
        scene: '家常',
        people: 5,
        count: 5,
        budgetCents: 30000,
        serveAt: start.add(const Duration(hours: 2)),
        request: '',
        avoid: '',
        cooks: 3,
        burners: 2,
        hasWok: true,
        hasSteamer: true,
        hasRiceCooker: true,
        toolQuantities: const {'wok': 2},
      );
      final menu = [
        '孜然牛肉',
        '小炒藕丁',
        '凉拌黄瓜',
        '番茄牛肉蛋花汤',
        '电饭煲蒸米饭',
      ].map((n) => dishes.singleWhere((d) => d.name == n)).toList();
      final graph = buildTableCooking(b, menu, {});
      final plan = planTableForServing(b, menu, availableFrom: start);
      final at = plan.steps.singleWhere((s) => s.dish == '小炒藕丁' &&
          s.resources.contains('炒锅')).start;
      final now = plan.begin.add(Duration(minutes: at));
      final data = <String, dynamic>{
        'id': 'team-test',
        'scene': '家常',
        'people': 5,
        'budget': 30000,
        'target': b.serveAt.millisecondsSinceEpoch,
        'request': '',
        'avoid': '',
        'cooks': 3,
        'burners': 2,
        'wok': true,
        'steamer': true,
        'rice_cooker': true,
        'tool_quantities': {'wok': 2},
        'dish_ids': menu.map((d) => d.id).toList(),
        'task_graph': graph.toJson(),
        'cook_names': {'1': '小林', '2': '阿杰', '3': '小周'},
        'facts': <String, dynamic>{
          for (final s in plan.steps.where((s) => s.start < at))
            s.id: {
              'status': s.end <= at ? 'done' : 'running',
              'start': plan.begin.millisecondsSinceEpoch + s.start * minuteMs,
              if (s.end <= at)
                'end': plan.begin.millisecondsSinceEpoch + s.end * minuteMs
              else
                'deadline':
                    plan.begin.millisecondsSinceEpoch + s.end * minuteMs,
              'lanes': s.resources,
            },
        },
        'events': <Object>[],
      };
      final id = plan.steps
          .singleWhere((s) => s.dish == '小炒藕丁' && s.resources.contains('炒锅'))
          .id;
      await tester.pumpWidget(
        MaterialApp(
          home: CookingPage(data: data, clock: () => now),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('按时间看'), findsOneWidget);
      expect(find.byKey(ValueKey('live-step-$id')), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('live-step-$id')));
      await tester.pumpAndSettle();
      expect(find.text('本步做法与用量'), findsOneWidget);
      expect(find.text('下一条做法'), findsOneWidget);
      alarms.clear();
      await tester.ensureVisible(find.text('下一条做法'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('下一条做法'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('开始计时'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('开始计时'));
      await tester.pumpAndSettle();
      expect(
        alarms.any(
          (s) => s.contains('小炒藕丁') && ['小林', '小周', '阿杰'].any(s.contains),
        ),
        isTrue,
      );
      expect(find.text('开始计时'), findsNothing);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('按时间看'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('schedule-filter-备餐人 2')));
      await tester.pumpAndSettle();
      expect(find.text('按人看'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
