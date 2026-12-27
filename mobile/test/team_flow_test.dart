import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zhiwei_kitchen/main.dart';
import 'package:zhiwei_kitchen/kitchen_store.dart';
import 'package:zhiwei_kitchen/cooking_session.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';
import 'package:zhiwei_kitchen/table_cooking.dart';
import 'package:zhiwei_kitchen/serving_plan.dart';

void main() {
  final library = readRecipeData(
    File('assets/desktop/recipe_library.json').readAsStringSync(),
    localization: File('assets/desktop/recipe_localizations.json')
        .readAsStringSync(),
  );
  final menu = [
    for (final name in ['酸豆角炒肉末', '剁椒蒸芋头', '酸辣藕丁', '电饭煲蒸米饭'])
      library.singleWhere((d) => d.name == name),
  ];
  final owners = {for (final (i, d) in menu.indexed) d.id: i % 2 + 1};
  setUpAll(() => installRecipeData(const [], published: library));
  tearDownAll(() => installRecipeData(const []));
  test(
    'Assigned cooks and equipment survive schedule, snapshot and early starts',
    () {
      final now = DateTime(2026, 12, 25, 23, 30);
      final b = MealBrief(
        scene: '家常',
        people: 3,
        count: 4,
        budgetCents: 12000,
        request: '',
        avoid: '',
        cooks: 2,
        burners: 2,
        hasWok: true,
        hasSteamer: true,
        hasRiceCooker: true,
        serveAt: now.add(const Duration(minutes: 117)),
        dishOwners: owners,
      );
      final graph = TableCooking.restore(
        jsonDecode(jsonEncode(buildTableCooking(b, menu, {}).toJson())),
      );
      final plan = planTableForServing(b, menu, availableFrom: now);
      final occupied = <String, Set<int>>{};
      for (final step in plan.steps) {
        final t = graph.tasks.singleWhere((t) => t.id == step.id);
        final lane = '备餐人 ${owners[graph.dishIds(t).single]}';
        if (t.recipe.needs.any((n) => n.startsWith('owner_'))) {
          expect(step.resources, contains(lane));
          expect(
            freeTaskLanes(t, tableResources(b), {lane}, step.resources),
            isNull,
          );
        }
        for (final resource in step.resources) {
          for (int i = step.start; i < step.start + step.minutes; i++) {
            expect(
              (occupied[resource] ??= <int>{}).add(i),
              isTrue,
              reason: '$resource $i',
            );
          }
        }
      }
      expect(occupied.keys, containsAll(['备餐人 1', '备餐人 2']));
    },
  );
  testWidgets(
    'Four real dishes through menu, allocation, touch, rotation and resume',
    (tester) async {
      tester.view.physicalSize = const Size(400, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            kitchenDevice,
            (c) async => c.method == 'read' ? '{}' : true,
          );
      await tester.pumpWidget(
        MaterialApp(
          home: MealRequestPage(
            forArrangement: true,
            initialDishes: menu.map((d) => d.id).toList(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // 通过统一的「备餐人员」页面添加第二位备餐人（小陈），自动进入双人协同
      await tester.ensureVisible(find.byKey(const ValueKey('config-crew-row')));
      await tester.tap(find.byKey(const ValueKey('config-crew-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('crew-add-member')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('crew-editor-name')),
        '小陈',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('crew-editor-save')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('crew-confirm-save')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('meal-generate-plan-btn')));
      await tester.pumpAndSettle();
      expect(find.text('这桌菜单'), findsOneWidget);
      // 切换到「自主分工」并将第一道属于 1 号备餐人的菜改派给小陈
      await tester.ensureVisible(find.text('自主分工'));
      await tester.tap(find.text('自主分工'));
      await tester.pumpAndSettle();
      final mine = find.text('交给小陈').evaluate().length;
      if (mine > 0) {
        await tester.ensureVisible(find.text('交给小陈').first);
        await tester.tap(find.text('交给小陈').first);
        await tester.pumpAndSettle();
      } else {
        // 使用人员选择芯片把第一道菜派给小陈
        final targetChip = find.byKey(
          ValueKey('assign-${menu.first.id}-2'),
        );
        await tester.ensureVisible(targetChip);
        await tester.tap(targetChip);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const ValueKey('menu-confirm-timing-btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('timing-start-cooking')));
      await tester.pumpAndSettle();
      if (find.text('使用步骤列表').evaluate().isNotEmpty) {
        await tester.tap(find.text('使用步骤列表'));
        await tester.pumpAndSettle();
      }
      expect(find.byType(SharedCooking), findsOneWidget);
      final saved = kitchen.object('active_meal');
      expect(saved['dish_ids'], menu.map((d) => d.id).toList());
      expect((saved['dish_owners'] as Map).isNotEmpty, isTrue);
      expect((saved['cook_names'] as Map)['2'], '小陈');
      tester.view.physicalSize = const Size(800, 360);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final left=find.byKey(const ValueKey('team-1-1'));
      final right=find.byKey(const ValueKey('team-2-1'));
      await tester.tap(left);
      await tester.pump();
      await tester.tap(right);
      await tester.pump();
      expect(kitchen.object('active_meal')['facts'],isEmpty);
      for(final side in [1,2]){
        final back=find.byKey(ValueKey('team-$side--1'));
        expect(tester.widget<IconButton>(back).onPressed,isNotNull);
        await tester.tap(back);
      }
      await tester.pump();
      for (final side in [1, 2]) {
        await tester.tap(find.byKey(ValueKey('zoom-$side')));
      }
      await tester.pump();
      final buttons = [
        for (final side in [1, 2]) find.byKey(ValueKey('team-act-$side')),
      ];
      final a = await tester.startGesture(
        tester.getCenter(buttons.first),
        pointer: 1,
      );
      final b = await tester.startGesture(
        tester.getCenter(buttons.last),
        pointer: 2,
      );
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
      final state = kitchen.object('active_meal');
      final facts = state['facts'] as Map;
      expect(facts.isNotEmpty, isTrue);
      final beforeRestore=Set.of(facts.keys);
      for(final id in beforeRestore){
        final lanes=(facts[id]['lanes'] as List);
        final dish=taskDishId(id as String);
        if(lanes.any((l)=>l.startsWith('备餐人 '))){
          expect(lanes,contains('备餐人 ${saved["dish_owners"][dish]}'));
        }
      }
      final lanes = [for (final fact in facts.values) ...fact['lanes'] as List];
      expect(lanes.toSet().length, lanes.length);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          home: CookingPage(
            data: state,
            clock: () => DateTime.now().add(const Duration(hours: 3)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('到点检查'), findsWidgets);
      expect(find.byType(SharedCooking), findsOneWidget);
      expect(
        (kitchen.object('active_meal')['facts'] as Map).values.every(
          (f) => f['status'] == 'running',
        ),
        isTrue,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
}
