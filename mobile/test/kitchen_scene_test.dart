import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zhiwei_kitchen/cooking_session.dart';
import 'package:zhiwei_kitchen/kitchen_equipment.dart';
import 'package:zhiwei_kitchen/kitchen_hub.dart';
import 'package:zhiwei_kitchen/kitchen_scene.dart';
import 'package:zhiwei_kitchen/kitchen_store.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';

void main() {
  testWidgets(
    '3D kitchen preferences, view choice and cooking use the same session',
    (tester) async {
      final dinner = DateTime(2026, 12, 8, 18);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        kitchenDevice,
        (call) async => switch (call.method) {
          'write' || 'setAlarm' => true,
          _ => null,
        },
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(kitchenDevice, null),
      );
      tester.view.physicalSize = const Size(480, 1500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: KitchenHub(onDesign: (_, _) {}, onArrange: (_, _, _, {day, people}) {}),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('个性化厨房'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('kitchen-3d-canvas')), findsOneWidget);
      await tester.tap(find.text('青瓷'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('skin-walnutNight')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('电磁灶'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('增加灶口数量'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('station-灶口 2')), findsOneWidget);
      await tester.ensureVisible(find.text('保存厨房配置'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存厨房配置'));
      await tester.pumpAndSettle();
      expect(find.text('厨房配置已保存'), findsOneWidget);
      final saved = KitchenEquipment.saved();
      expect(saved.burners, 2);
      expect(saved.stove, KitchenStove.induction);
      expect(saved.tableware, KitchenTableware.celadon);
      expect(saved.skin, KitchenSkin.walnutNight);
      expect(tester.takeException(), isNull);

      final menu = dishes
          .where((dish) => {'egg', 'rice'}.contains(dish.id))
          .toList();
      final brief = MealBrief(
        scene: '家常',
        people: 2,
        count: 2,
        budgetCents: 9000,
        serveAt: DateTime.now().add(const Duration(hours: 3)),
        request: '',
        avoid: '',
        cooks: 2,
        burners: 1,
        hasWok: true,
        hasSteamer: false,
        hasRiceCooker: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => FilledButton(
                onPressed: () => openCooking(context, brief: brief, menu: menu),
                child: const Text('执行测试菜单'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('执行测试菜单'));
      await tester.pumpAndSettle();
      expect(find.text('使用步骤列表'), findsNothing);
      expect(find.text('进入 3D 厨房'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('cooking-kitchen-view-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('kitchen-3d-canvas')), findsOneWidget);
      expect(find.textContaining('再下一步'), findsOneWidget);
      for (final label in ['向左转', '向右转', '放大', '缩小', '重置视角']) {
        expect(
          find.widgetWithText(OutlinedButton, label).hitTestable(),
          findsOneWidget,
        );
      }
      await tester.tap(find.text('展开工序'));
      await tester.pumpAndSettle();
      expect(find.text('整桌工序列表'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());

      var now = dinner;
      final started = now.millisecondsSinceEpoch;
      final data = <String, dynamic>{
        'id': '3d-cooking-test',
        'scene': '家常',
        'people': 2,
        'budget': 9000,
        'target': dinner.add(const Duration(hours: 2)).millisecondsSinceEpoch,
        'request': '',
        'avoid': '',
        'cooks': 1,
        'burners': 1,
        'wok': true,
        'steamer': false,
        'rice_cooker': true,
        'dish_ids': ['rice', 'egg'],
        'facts': {
          'rice-0': {
            'status': 'done',
            'start': started - 120000,
            'end': started,
            'lanes': ['备餐人 1', '电饭锅'],
          },
          'rice-1': {
            'status': 'running',
            'start': started,
            'deadline': started + 6000,
            'lanes': ['电饭锅'],
          },
        },
        'events': <Object>[],
      };
      // 和实际开餐一致，先绑定本条测试的餐次，不得接管上一餐。
      await kitchen.put('active_meal', data);
      await tester.pumpWidget(
        MaterialApp(
          home: CookingPage(
            data: data,
            clock: () => now,
            initialKitchenView: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('电饭锅 · 使用中'), findsOneWidget);
      final canvas = tester.getRect(find.byKey(const Key('kitchen-3d-canvas')));
      expect(canvas.width, 480);
      expect(canvas.height, greaterThan(1200));
      expect(find.text('整桌工序列表'), findsNothing);
      const yaw = -.18, pitch = .46, x = 2.96, y = 2.53, z = -2.12;
      final across = x * math.cos(yaw) - z * math.sin(yaw);
      final toward = x * math.sin(yaw) + z * math.cos(yaw);
      final depth = toward * math.cos(pitch) + y * math.sin(pitch);
      final scale =
          math.min(canvas.width / 7.6, canvas.height / 5.55) *
          .92 *
          17 /
          (17 - depth);
      await tester.tapAt(
        Offset(
          canvas.center.dx + across * scale,
          canvas.top +
              canvas.height * .39 +
              (toward * math.sin(pitch) - y * math.cos(pitch)) * scale,
        ),
      );
      await tester.pumpAndSettle();
      final panel = find.byKey(const Key('kitchen-3d-step'));
      expect(
        find.descendant(of: panel, matching: find.textContaining('电饭锅运行')),
        findsOneWidget,
      );
      final pause = find.descendant(of: panel, matching: find.text('暂停'));
      await tester.ensureVisible(pause);
      await tester.tap(pause);
      await tester.pumpAndSettle();
      expect(find.text('电饭锅 · 暂停占用'), findsOneWidget);
      await tester.tap(find.descendant(of: panel, matching: find.text('继续')));
      await tester.pumpAndSettle();
      now = now.add(const Duration(seconds: 7));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('电饭锅 · 到点待确认'), findsOneWidget);
      final finish = find.descendant(of: panel, matching: find.text('确认完成'));
      await tester.ensureVisible(finish);
      await tester.tap(finish);
      await tester.pumpAndSettle();
      expect(find.text('电饭锅 · 到点待确认'), findsNothing);
      expect(find.text('电饭锅 · 刚完成'), findsOneWidget);
      final facts = kitchen.object('active_meal')['facts'] as Map;
      expect(facts['rice-1']['status'], 'done');
      final plating = find.byKey(const ValueKey('station-出餐台'));
      await tester.ensureVisible(plating);
      await tester.tap(plating);
      await tester.pumpAndSettle();
      final start = find.descendant(of: panel, matching: find.text('开始计时'));
      await tester.ensureVisible(start);
      await tester.tap(start);
      await tester.pumpAndSettle();
      expect(
        (kitchen.object('active_meal')['facts'] as Map)['rice-2']['status'],
        'running',
      );
      await tester.tap(find.text('返回跟做'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('kitchen-3d-canvas')), findsNothing);
      final finished = find.textContaining('已处理');
      await tester.ensureVisible(finished);
      await tester.tap(finished);
      await tester.pumpAndSettle();
      expect(find.text('已确认完成'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Multi-instance burners 0->1->2->3->1, woks 1->2->3->1 and rice cookers 1->2->3->1 expose unique stations and independent selection',
    (tester) async {
      tester.view.physicalSize = const Size(480, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      List<KitchenStation> stationsFor(KitchenEquipment eq) => [
        const KitchenStation(preparationStation, 'prep', StationUse.idle),
        for (final entry in eq.appliances.entries)
          for (final lane in entry.value)
            KitchenStation(lane, entry.key, StationUse.idle),
        const KitchenStation(platingStation, 'plate', StationUse.idle),
      ];

      Future<void> pumpEquipment(
        KitchenEquipment eq, {
        ValueChanged<String>? onSelect,
      }) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: KitchenScene(
                  equipment: eq,
                  stations: stationsFor(eq),
                  stationDetails: (station) {
                    onSelect?.call(station.id);
                    return Text('SELECTED:${station.id}');
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      // 1. Burners 0 -> 1 -> 2 -> 3 -> 1
      for (final b in [0, 1, 2, 3, 1]) {
        final eq = KitchenEquipment(
          burners: b,
          wok: true,
          wokCount: 1,
          steamer: false,
          riceCooker: true,
          riceCookerCount: 1,
        );
        await pumpEquipment(eq);
        for (var i = 1; i <= 3; i++) {
          final finder = find.byKey(ValueKey('station-灶口 $i'));
          expect(
            finder,
            i <= b ? findsOneWidget : findsNothing,
            reason: 'burners=$b expected 灶口 $i presence=${i <= b}',
          );
        }
        expect(find.byKey(const ValueKey('station-炒锅')), findsOneWidget);
        expect(tester.takeException(), isNull);
      }

      // 2. Woks 1 -> 2 -> 3 -> 1 with independent selection hits
      String? picked;
      for (final w in [1, 2, 3, 1]) {
        final eq = KitchenEquipment(
          burners: 2,
          wok: true,
          wokCount: w,
          steamer: false,
          riceCooker: true,
          riceCookerCount: 1,
        );
        await pumpEquipment(eq, onSelect: (id) => picked = id);
        expect(find.byKey(const ValueKey('station-炒锅')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('station-炒锅 2')),
          w >= 2 ? findsOneWidget : findsNothing,
        );
        expect(
          find.byKey(const ValueKey('station-炒锅 3')),
          w >= 3 ? findsOneWidget : findsNothing,
        );
        if (w == 3) {
          for (final id in ['炒锅', '炒锅 2', '炒锅 3']) {
            final chip = find.byKey(ValueKey('station-$id'));
            await tester.ensureVisible(chip);
            await tester.tap(chip);
            await tester.pump();
            expect(picked, id);
          }
        }
      }

      // 3. Rice cookers 1 -> 2 -> 3 -> 1 with independent selection hits
      for (final r in [1, 2, 3, 1]) {
        final eq = KitchenEquipment(
          burners: 1,
          wok: true,
          wokCount: 1,
          steamer: false,
          riceCooker: true,
          riceCookerCount: r,
        );
        await pumpEquipment(eq, onSelect: (id) => picked = id);
        expect(find.byKey(const ValueKey('station-电饭锅')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('station-电饭锅 2')),
          r >= 2 ? findsOneWidget : findsNothing,
        );
        expect(
          find.byKey(const ValueKey('station-电饭锅 3')),
          r >= 3 ? findsOneWidget : findsNothing,
        );
        if (r == 3) {
          for (final id in ['电饭锅 2', '电饭锅 3']) {
            final chip = find.byKey(ValueKey('station-$id'));
            await tester.ensureVisible(chip);
            await tester.tap(chip);
            await tester.pump();
            expect(picked, id);
          }
        }
      }
      expect(tester.takeException(), isNull);
    },
  );
}
