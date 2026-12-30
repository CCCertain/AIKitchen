import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zhiwei_kitchen/cooking_session.dart';
import 'package:zhiwei_kitchen/crew_roster.dart';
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
      localization: File(
        'assets/desktop/recipe_localizations.json',
      ).readAsStringSync(),
    );
    installRecipeData([], published: catalog);
  });

  setUp(() async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(kitchenDevice, (call) async {
      return switch (call.method) {
        'write' || 'setAlarm' => true,
        _ => null,
      };
    });
    await kitchen.reloadForTest();
    resetCancelledMealsForTest();
    await CrewRoster.saveRoster(const [
      CookMember(id: 'self', name: '我', isSelf: true),
      CookMember(id: 'cook_chen', name: '小陈', colorIndex: 1),
      CookMember(id: 'cook_mom', name: '妈妈', colorIndex: 2),
    ]);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(kitchenDevice, null);
  });

  final now = DateTime(2026, 12, 30, 11, 20);

  Future<void> pumpCooking(WidgetTester tester, Map<String, dynamic> data) async {
    tester.view.physicalSize = const Size(480, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: CookingPage(data: data, clock: () => now),
      ),
    );
    await tester.pumpAndSettle();
  }

  Map<String, dynamic> crewData(
    int cooks, {
    Map<String, dynamic>? facts,
    bool manualSplit = false,
  }) {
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
      dishOwners: manualSplit ? {'noodle': 1, 'pan_fish': 2} : const {},
    );
    final graph = buildTableCooking(brief, menu, {});
    return <String, dynamic>{
      'id': 'crew-${manualSplit ? 'manual' : 'auto'}-$cooks',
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
      if (manualSplit) 'dish_owners': {'noodle': 1, 'pan_fish': 2},
      'dish_ids': menu.map((d) => d.id).toList(),
      'task_graph': graph.toJson(),
      'cook_names': {
        '1': '我',
        if (cooks >= 2) '2': '小陈',
      },
      'cook_members': [
        {'lane': 1, 'id': 'self', 'name': '我', 'color': 0, 'is_self': true},
        if (cooks >= 2)
          {
            'lane': 2,
            'id': 'cook_chen',
            'name': '小陈',
            'color': 1,
            'is_self': false,
          },
      ],
      'facts': facts ?? <String, dynamic>{},
      'events': <Object>[],
    };
  }

  Future<void> openSettings(WidgetTester tester) async {
    await tester.tap(find.text('菜单与本餐设置'));
    await tester.pumpAndSettle();
  }

  Future<void> openCrewPage(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('cooking-crew-manage')));
    await tester.pumpAndSettle();
  }

  Future<void> confirmCrew(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('crew-confirm-save')));
    await tester.pumpAndSettle();
  }

  testWidgets('顶栏入口带文字，不再有重复的设置图标钮', (tester) async {
    await pumpCooking(tester, crewData(1));
    expect(find.byKey(const ValueKey('cooking-assistant-button')), findsOneWidget);
    expect(find.text('AI 助手'), findsOneWidget);
    expect(find.text('3D 厨房'), findsOneWidget);
    expect(find.byIcon(Icons.tune_rounded), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('做饭中从设置面板勾选常用备餐人加帮手，数据与工位同步', (tester) async {
    await pumpCooking(tester, crewData(1));
    await openSettings(tester);
    expect(find.text('下厨人员 · 1 人'), findsOneWidget);
    expect(find.text('厨师：我'), findsOneWidget);

    await openCrewPage(tester);
    // 与开始前完全相同的备餐人员页。
    expect(find.text('下厨人员'), findsWidgets);
    expect(find.text('添加备餐人'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('crew-member-cook_chen')));
    await tester.pumpAndSettle();
    await confirmCrew(tester);

    expect(find.text('下厨人员 · 2 人'), findsOneWidget);
    expect(find.text('厨师：我、小陈'), findsOneWidget);
    final saved = kitchen.object('active_meal');
    expect(saved['cooks'], 2);
    expect(saved['cook_names'], {'1': '我', '2': '小陈'});
    expect(
      (saved['cook_members'] as List).map((m) => m['id']).toList(),
      ['self', 'cook_chen'],
    );
    // 不覆盖下次默认勾选人员。
    expect(CrewRoster.hasSavedSelection, isFalse);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('team-side-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('team-side-2')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('做饭中在选人页改名，设置面板与快照同步', (tester) async {
    await pumpCooking(tester, crewData(1));
    await openSettings(tester);
    await openCrewPage(tester);
    await tester.tap(find.byKey(const ValueKey('crew-edit-self')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('crew-editor-name')),
      '老王',
    );
    await tester.tap(find.byKey(const ValueKey('crew-editor-save')));
    await tester.pumpAndSettle();
    await confirmCrew(tester);

    expect(find.text('厨师：老王'), findsOneWidget);
    final saved = kitchen.object('active_meal');
    expect(saved['cook_names'], {'1': '老王'});
    expect((saved['cook_members'] as List).first['name'], '老王');
    expect(CrewRoster.savedRoster().first.name, '老王');
    expect(tester.takeException(), isNull);
  });

  testWidgets('名下有进行中工序的人不能被移除', (tester) async {
    final data = crewData(2);
    final graph = TableCooking.restore(data['task_graph'] as Map);
    final active = graph.tasks.firstWhere((t) => needsCook(t.recipe));
    data['facts'] = {
      active.id: {
        'status': 'running',
        'start': now.millisecondsSinceEpoch - 5 * minuteMs,
        'deadline': now.millisecondsSinceEpoch + 10 * minuteMs,
        'lanes': ['备餐人 2'],
      },
    };
    await pumpCooking(tester, data);
    await openSettings(tester);
    await openCrewPage(tester);
    await tester.tap(find.byKey(const ValueKey('crew-member-cook_chen')));
    await tester.pumpAndSettle();
    await confirmCrew(tester);

    expect(find.textContaining('还有正在进行的工序'), findsOneWidget);
    expect(kitchen.object('active_meal')['cooks'], isNot(1));
    await openCrewPage(tester);
    await tester.tap(find.byKey(const ValueKey('crew-member-cook_chen')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('crew-member-cook_mom')));
    await tester.pumpAndSettle();
    await confirmCrew(tester);
    // 进行中的工序仍挂在小陈（备餐人 2）名下，不允许换人。
    expect(find.textContaining('还有正在进行的工序'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('固定分工下可以末尾加人但不能减人', (tester) async {
    await pumpCooking(tester, crewData(2, manualSplit: true));
    await openSettings(tester);
    await openCrewPage(tester);
    await tester.tap(find.byKey(const ValueKey('crew-member-cook_chen')));
    await tester.pumpAndSettle();
    await confirmCrew(tester);
    expect(find.textContaining('固定每道菜的负责人'), findsOneWidget);

    await openCrewPage(tester);
    await tester.tap(find.byKey(const ValueKey('crew-member-cook_mom')));
    await tester.pumpAndSettle();
    await confirmCrew(tester);
    expect(find.text('下厨人员 · 3 人'), findsOneWidget);
    final saved = kitchen.object('active_meal');
    expect(saved['cooks'], 3);
    expect(saved['cook_names'], {'1': '我', '2': '小陈', '3': '妈妈'});
    expect(saved['dish_owners'], {'noodle': 1, 'pan_fish': 2});
    expect(tester.takeException(), isNull);
  });
}
