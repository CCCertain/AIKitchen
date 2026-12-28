import 'dart:convert';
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

  late List<Dish> catalog;
  setUpAll(() {
    catalog = readRecipeData(
      File('assets/desktop/recipe_library.json').readAsStringSync(),
      localization: File('assets/desktop/recipe_localizations.json').readAsStringSync(),
    );
    installRecipeData([], published: catalog);
  });

  var lastWrittenMeal = <String, dynamic>{};

  setUp(() {
    lastWrittenMeal = {};
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(kitchenDevice, (call) async {
      if (call.method == 'write') {
        final payload = jsonDecode((call.arguments as Map)['json'] as String) as Map<String, dynamic>;
        if (payload['active_meal'] is Map) {
          lastWrittenMeal = Map<String, dynamic>.from(payload['active_meal'] as Map);
        }
      }
      return switch (call.method) { 'write' || 'setAlarm' => true, _ => null };
    });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(kitchenDevice, null);
  });

  Map<String, dynamic> buildMealData(List<Dish> menu, MealBrief brief, DateTime now) {
    final graph = buildTableCooking(brief, menu, const {});
    final plan = planTableStartingNow(brief, menu, availableFrom: now);
    return <String, dynamic>{
      'id': 'rice-parallel-test',
      'scene': brief.scene,
      'people': brief.people,
      'target': brief.serveAt.millisecondsSinceEpoch,
      'request': brief.request,
      'avoid': brief.avoid,
      'cooks': brief.cooks,
      'burners': brief.burners,
      'wok': brief.hasWok,
      'steamer': brief.hasSteamer,
      'rice_cooker': brief.hasRiceCooker,
      'dish_ids': menu.map((d) => d.id).toList(),
      'task_graph': graph.toJson(),
      'preview_windows': encodePreviewWindows(plan.begin, plan.steps),
      'facts': <String, dynamic>{},
      'events': <Object>[],
    };
  }

  testWidgets('Solo rice startup releases hands immediately and next step starts right away', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ids = [
      'htc_cf3dabc066de2aa054', // 电饭煲蒸米饭
      'htc_2a19546cdca86a1a42', // 西红柿豆腐汤羹
      'htc_92f286f58f84ff0a18', // 蒜蓉西兰花
      'htc_9190d44233e7274588', // 酸辣土豆丝
    ];
    final menu = [for (final id in ids) catalog.firstWhere((d) => d.id == id)];
    final now = DateTime(2026, 12, 28, 12, 44);
    final brief = MealBrief(
      scene: '家常', people: 2, count: menu.length,
      serveAt: now.add(const Duration(minutes: 57)),
      request: '冰箱里有西红柿', avoid: '',
      cooks: 1, burners: 1, hasWok: true, hasSteamer: true, hasRiceCooker: true,
    );
    final data = buildMealData(menu, brief, now);

    await tester.pumpWidget(MaterialApp(home: CookingPage(data: data, clock: () => now)));
    await tester.pumpAndSettle();

    Map facts() => lastWrittenMeal['facts'] as Map? ?? data['facts'] as Map;

    // Portrait layout: image above text (not side-by-side)
    final imageRect = tester.getRect(find.byKey(const ValueKey('zoom-1')));
    final textRect = tester.getRect(find.byKey(ValueKey('live-step-${ids[0]}-0')));
    expect(imageRect.top, lessThan(textRect.top), reason: '图片应在文字上方');
    expect((imageRect.left - textRect.left).abs(), lessThan(20), reason: '图片与文字左对齐（上下布局而非左右）');
    expect(imageRect.width, greaterThan(textRect.width * 0.9), reason: '图片应占满卡片宽度而非左侧窄条');

    Finder actBtn() => find.byKey(const ValueKey('team-act-1'));
    FilledButton btn() => tester.widget<FilledButton>(actBtn());
    Future<void> tapMain() async {
      await tester.ensureVisible(actBtn());
      await tester.tap(actBtn());
      await tester.pumpAndSettle();
    }

    // Step 0: rice-0 wash rice
    expect(find.textContaining('现在做'), findsWidgets);
    await tapMain();
    expect(facts()['${ids[0]}-0']?['status'], 'running');
    // Confirm wash-rice completion (user finished washing)
    await tapMain();
    expect(facts()['${ids[0]}-0']?['status'], 'done');

    // Now panel should show rice-1 (加水并启动煮饭程序) with one-tap auto-handoff label
    final riceStartBtnText = find.descendant(of: actBtn(), matching: find.text('开始并自动计时'));
    expect(riceStartBtnText, findsOneWidget);

    // Press ONCE on rice-1: rice auto-cook timer must be running and cook lane freed
    await tapMain();

    expect(facts()['${ids[0]}-1']?['status'], 'done');
    final timerFact = facts()['${ids[0]}-2'] as Map?;
    expect(timerFact, isNotNull, reason: '按一次启动后应直接启动自动煮饭计时');
    expect(timerFact!['status'], 'running');
    final timerLanes = (timerFact['lanes'] as List).cast<String>();
    expect(timerLanes.contains('备餐人 1'), isFalse, reason: '自动煮饭计时不应占用双手');
    expect(timerLanes.contains('电饭锅'), isTrue);

    // Panel must NOT be stuck on rice timer confirm button; it should show a ready next task
    expect(btn().onPressed, isNotNull);
    final labelFinder = find.descendant(of: actBtn(), matching: find.byType(Text));
    final texts = labelFinder.evaluate().map((e) => (e.widget as Text).data ?? '').join(' ');
    expect(texts.startsWith('开始'), isTrue, reason: '主按钮应直接是下一步的开始按钮，实际为：$texts');

    // Background timer strip keeps rice countdown visible
    expect(find.byKey(const ValueKey('running-timer-strip-1')), findsOneWidget);

    // Tap main button -> next dish step actually starts without error snackbar
    await tapMain();
    final runningIds = [
      for (final e in facts().entries)
        if (e.value['status'] == 'running') e.key,
    ];
    expect(runningIds.length, greaterThanOrEqualTo(2), reason: '电饭煲计时的同时应已启动另一道工序');
    expect(runningIds.contains('${ids[0]}-2'), isTrue);

    expect(tester.takeException(), isNull);
  });
}
