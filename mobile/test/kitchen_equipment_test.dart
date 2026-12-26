import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zhiwei_kitchen/kitchen_equipment.dart';
import 'package:zhiwei_kitchen/kitchen_store.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('厨具数量会生成多条可用工位并传入排程资源', () {
    const equipment = KitchenEquipment(
      wok: true,
      wokCount: 2,
      steamer: false,
      steamerCount: 3,
    );
    expect(equipment.appliances['wok'], ['炒锅', '炒锅 2']);
    expect(equipment.appliances['steamer'], isEmpty);
    expect(equipment.toolQuantities['wok'], 2);

    final brief = MealBrief(
      scene: '家常',
      people: 2,
      count: 2,
      budgetCents: 8000,
      serveAt: DateTime(2026, 12, 21, 19),
      request: '',
      avoid: '',
      cooks: 1,
      burners: 2,
      hasWok: true,
      hasSteamer: false,
      hasRiceCooker: true,
      toolQuantities: equipment.toolQuantities,
    );
    expect(brief.resources['wok'], ['炒锅', '炒锅 2']);
    expect(brief.resources['steamer'], isEmpty);
  });

  test('厨具数量随设备配置持久化并兼容旧配置', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      kitchenDevice,
      (call) async => call.method == 'write' ? true : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(kitchenDevice, null));

    await kitchen.load();
    await kitchen.put(
      'equipment',
      const KitchenEquipment(
        cooks: 2,
        burners: 3,
        wokCount: 3,
        steamerCount: 2,
        oven: true,
        ovenCount: 2,
      ).toJson(),
    );
    final restored = KitchenEquipment.saved();
    expect(restored.cooks, 2);
    expect(restored.burners, 3);
    expect(restored.wokCount, 3);
    expect(restored.steamerCount, 2);
    expect(restored.oven, isTrue);
    expect(restored.ovenCount, 2);
    expect(restored.appliances['wok'], hasLength(3));
  });

  testWidgets('厨房设置可以调整炒锅数量并触发更新', (tester) async {
    KitchenEquipment? changed;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KitchenEquipmentFields(
            value: const KitchenEquipment(),
            onChange: (value) => changed = value,
          ),
        ),
      ),
    );
    expect(find.text('炒锅数量'), findsOneWidget);
    await tester.tap(find.byTooltip('增加炒锅数量'));
    await tester.pump();
    expect(changed?.wokCount, 2);
  });

  test('档位会转成技能系数并随配置持久化', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      kitchenDevice,
      (call) async => call.method == 'write' ? true : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(kitchenDevice, null));

    const equipment = KitchenEquipment(cooks: 2);
    expect(equipment.cookSkills, isEmpty);
    final skilled = equipment
        .withTier('备餐人 1', 'stir', '擅长')
        .withTier('备餐人 2', 'prep', '生疏');
    expect(skilled.cookSkills, {
      '备餐人 1': {'stir': 0.75},
      '备餐人 2': {'prep': 1.25},
    });
    // 改回「一般」等于没设置，系数表随之清空。
    expect(skilled.withTier('备餐人 1', 'stir', '一般').cookSkills, {
      '备餐人 2': {'prep': 1.25},
    });

    await kitchen.load();
    await kitchen.put('equipment', skilled.toJson());
    final restored = KitchenEquipment.saved();
    expect(restored.cookTiers['备餐人 1'], {'stir': '擅长'});
    expect(restored.cookSkills, skilled.cookSkills);
  });

  testWidgets('专长设置只在多人下厨时出现并可点选', (tester) async {
    KitchenEquipment? changed;
    Future<void> pump(KitchenEquipment value) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: KitchenEquipmentFields(
                value: value,
                onChange: (next) => changed = next,
              ),
            ),
          ),
        ),
      );
    }

    await pump(const KitchenEquipment(cooks: 1));
    expect(find.text('备餐人专长'), findsNothing);

    await pump(const KitchenEquipment(cooks: 2));
    expect(find.text('备餐人专长'), findsOneWidget);
    await tester.tap(find.text('备餐人专长'));
    await tester.pumpAndSettle();
    expect(find.text('备菜切配'), findsWidgets);

    final skilled = find.text('擅长').first;
    await tester.ensureVisible(skilled);
    await tester.pumpAndSettle();
    await tester.tap(skilled);
    await tester.pump();
    expect(changed?.cookTiers, isNotEmpty);
    expect(changed!.cookSkills, isNotEmpty);
  });

  test(
    'Burner coupling 0->1->2->3->1 auto-adds wok, retracts safely, respects manual disable and never duplicates independent appliances',
    () {
      // Start with 0 burners, wok enabled(1), steamer disabled, 1 rice cooker, 1 oven enabled
      const base = KitchenEquipment(
        burners: 0,
        wok: true,
        wokCount: 1,
        steamer: false,
        steamerCount: 1,
        riceCooker: true,
        riceCookerCount: 1,
        oven: true,
        ovenCount: 1,
        microwave: true,
        microwaveCount: 1,
      );
      var draft = const KitchenEquipmentDraft(base);

      // 0 -> 1 burner: existing 1 wok covers it -> no auto-added wok
      draft = draft.apply(draft.equipment.copyWith(burners: 1));
      expect(draft.equipment.burners, 1);
      expect(draft.equipment.wokCount, 1);
      expect(draft.autoAddedWoks, 0);

      // 1 -> 2 burners: shortfall 1 -> auto-adds 1 wok (wokCount=2)
      draft = draft.apply(draft.equipment.copyWith(burners: 2));
      expect(draft.equipment.burners, 2);
      expect(draft.equipment.wokCount, 2);
      expect(draft.autoAddedWoks, 1);
      expect(draft.canUndoAutoAddedWok, isTrue);

      // 2 -> 3 burners: shortfall 1 -> auto-adds 1 more wok (wokCount=3)
      draft = draft.apply(draft.equipment.copyWith(burners: 3));
      expect(draft.equipment.burners, 3);
      expect(draft.equipment.wokCount, 3);
      expect(draft.autoAddedWoks, 2);
      // Independent appliances NEVER duplicated!
      expect(draft.equipment.riceCookerCount, 1);
      expect(draft.equipment.ovenCount, 1);
      expect(draft.equipment.microwaveCount, 1);

      // 3 -> 1 burner: retracts 2 auto-added woks, user-owned wokCount=1 preserved!
      draft = draft.apply(draft.equipment.copyWith(burners: 1));
      expect(draft.equipment.burners, 1);
      expect(draft.equipment.wokCount, 1);
      expect(draft.equipment.wok, isTrue);
      expect(draft.autoAddedWoks, 0);

      // 1 -> 0 burners: user-owned wok is NEVER deleted!
      draft = draft.apply(draft.equipment.copyWith(burners: 0));
      expect(draft.equipment.burners, 0);
      expect(draft.equipment.wok, isTrue);
      expect(draft.equipment.wokCount, 1);
      expect(draft.equipment.appliances['burner'], isEmpty);

      // Manual disable of wok is respected when burners increase
      var manualDraft = const KitchenEquipmentDraft(
        KitchenEquipment(burners: 1, wok: true, steamer: false),
      );
      manualDraft = manualDraft.apply(
        manualDraft.equipment.copyWith(wok: false),
      );
      expect(manualDraft.manualCookwareTouched, isTrue);
      manualDraft = manualDraft.apply(
        manualDraft.equipment.copyWith(burners: 3),
      );
      expect(manualDraft.equipment.burners, 3);
      expect(manualDraft.equipment.wok, isFalse);
      expect(manualDraft.autoAddedWoks, 0);

      // Undo auto-added wok reverts cleanly and marks manual override
      var undoDraft = const KitchenEquipmentDraft(
        KitchenEquipment(burners: 1, wok: true, wokCount: 1, steamer: false),
      );
      undoDraft = undoDraft.apply(undoDraft.equipment.copyWith(burners: 3));
      expect(undoDraft.equipment.wokCount, 3);
      undoDraft = undoDraft.undoAutoAddedWoks();
      expect(undoDraft.equipment.wokCount, 1);
      expect(undoDraft.autoAddedWoks, 0);
      expect(undoDraft.manualCookwareTouched, isTrue);
    },
  );
}
