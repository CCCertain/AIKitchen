import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zhiwei_kitchen/cooking_session.dart';
import 'package:zhiwei_kitchen/kitchen_hub.dart';
import 'package:zhiwei_kitchen/kitchen_store.dart';
import 'package:zhiwei_kitchen/kitchen_topics.dart';
import 'package:zhiwei_kitchen/main.dart';
import 'package:zhiwei_kitchen/meal_calendar.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/meal_presets.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';
import 'package:zhiwei_kitchen/table_cooking.dart';
import 'package:zhiwei_kitchen/wechef_theme.dart';

import 'wait_for_menu.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final start = DateTime(2026, 12, 27, 17, 40);
  final catalog = readRecipeData(
    File('assets/desktop/recipe_library.json').readAsStringSync(),
    localization: File('assets/desktop/recipe_localizations.json')
        .readAsStringSync(),
  );
  setUpAll(() => installRecipeData(const [], published: catalog));
  tearDownAll(() => installRecipeData(const []));
  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          kitchenDevice,
          (call) async => call.method == 'read'
              ? '{}'
              : call.method == 'write'
              ? true
              : null,
        );
    await kitchen.reloadForTest();
  });
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(kitchenDevice, null),
  );

  for (final slot in MealSlot.values) {
    test('${slot.label}四套套餐来自发布库，每套一至三人可生成包含全部菜品的开工方案', () {
      expect(catalog, hasLength(501));
      final presets = availablePresets(slot);
      expect(presets, hasLength(4));
      expect(presets.map((s) => s.ids.join(',')).toSet(), hasLength(4));
      for (final preset in presets) {
        expect(
          preset.ids.every(isPublishedRecipe),
          isTrue,
          reason: preset.title,
        );
        expect(preset.ids.toSet(), hasLength(preset.ids.length));
        final menu = preset.ids.map((id) => recipeById(id)!).toList();
        expect(presetFlavor(menu), isNotEmpty);
        if (slot == MealSlot.breakfast) {
          expect(menu.any((dish) => dish.tags.contains('早餐')), isTrue);
        }
        for (var cooks = 1; cooks <= 3; cooks++) {
          final brief = MealBrief(
            scene: '家常',
            people: preset.people,
            cooks: cooks,
            count: menu.length,
            request: '',
            avoid: '',
            locked: preset.ids.toSet(),
            serveAt: start.add(const Duration(hours: 3)),
            burners: 2,
            hasWok: true,
            hasRiceCooker: true,
            hasSteamer: true,
          );
          final graph = buildTableCooking(brief, menu, {});
          final plan = planTableStartingNow(brief, menu, availableFrom: start);
          expect(
            plan.steps.map((s) => s.id),
            unorderedEquals(graph.tasks.map((t) => t.id)),
            reason: preset.scene,
          );
          expect(plan.begin, start);
          expect(
            graph.tasks.expand(graph.dishIds).toSet(),
            preset.ids.toSet(),
            reason: preset.title,
          );
        }
      }
    });
  }

  Finder key(String value) => find.byKey(ValueKey(value));
  Future<void> tap(WidgetTester tester, Finder button) async {
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  Future<void> show(WidgetTester tester, {double scale = 1}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildWechefTheme(Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: KitchenHub(
          clock: () => start,
          onDesign: (_, _) {},
          onArrange: (page, ids, slot, {day, people}) => Navigator.push<void>(
            page,
            MaterialPageRoute(
              builder: (_) => MealRequestPage(
                forArrangement: true,
                initialDishes: ids,
                initialPeople: people,
                slot: slot,
                day: day,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('选取四菜一汤后用餐人数和六道菜贯穿定制、开饭安排和实际跟做', (tester) async {
    await show(tester);
    await tap(tester, find.text('搭配'));
    await tap(tester, find.text('晚餐'));
    await tap(tester, key('pairing-set-dinner-3'));
    await tap(tester, key('pairing-load-set'));
    final request = tester.widget<MealRequestPage>(
      find.byType(MealRequestPage),
    );
    final banquet = tablePresets[MealSlot.dinner]!.last;
    expect(request.initialPeople, 6);
    expect(request.slot, MealSlot.dinner);
    expect(request.initialDishes, banquet.ids);
    await tap(tester, key('meal-generate-plan-btn'));
    await waitForMenu(tester);
    await tap(tester, key('menu-confirm-timing-btn'));
    await tap(tester, key('timing-start-cooking'));
    expect(find.byType(CookingPage), findsOneWidget);
    final data = kitchen.object('active_meal');
    expect(data['people'], 6);
    expect(data['dish_ids'], unorderedEquals(banquet.ids));
    expect(data['cooks'], 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('大字下编辑和恢复只影响该套餐，空餐不能提交，入口能打开动态', (tester) async {
    await show(tester, scale: 1.4);
    await tap(tester, find.text('我的'));
    expect(tester.getSize(key('wechef-topics-btn')).width, greaterThan(280));
    await tap(tester, key('wechef-topics-btn'));
    expect(find.byType(KitchenTopicsPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(tester, find.text('搭配'));
    await tap(tester, find.text('早餐'));
    await tap(tester, key('pairing-set-breakfast-1'));
    await tap(tester, find.byTooltip('移出鸡蛋三明治'));
    expect(find.text('恢复默认'), findsOneWidget);
    await tap(tester, key('pairing-set-breakfast-0'));
    expect(find.text('恢复默认'), findsNothing);
    await tap(tester, key('pairing-set-breakfast-1'));
    expect(find.byTooltip('移出鸡蛋三明治'), findsNothing);
    await tap(tester, find.byTooltip('移出凉拌黄瓜'));
    expect(key('pairing-load-set'), findsNothing);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '安排这餐'))
          .onPressed,
      isNull,
    );
    await tap(tester, find.text('恢复默认'));
    expect(find.byTooltip('移出鸡蛋三明治'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
