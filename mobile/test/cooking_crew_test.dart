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
    List<String>? menuIds,
    Map<String, int>? owners,
  }) {
    final ids = menuIds ?? const ['noodle', 'pan_fish'];
    final menu = ids.map((id) => recipeById(id)!).toList();
    final fixedOwners = owners ?? const {'noodle': 1, 'pan_fish': 2};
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
      dishOwners: manualSplit ? fixedOwners : const {},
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
      if (manualSplit) 'dish_owners': fixedOwners,
      'dish_ids': menu.map((d) => d.id).toList(),
      'task_graph': graph.toJson(),
      'cook_names': {
        '1': '我',
        if (cooks >= 2) '2': '小陈',
        if (cooks >= 3) '3': '妈妈',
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
        if (cooks >= 3)
          {
            'lane': 3,
            'id': 'cook_mom',
            'name': '妈妈',
            'color': 2,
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

  testWidgets('固定分工下末尾加人保留原有分工', (tester) async {
    await pumpCooking(tester, crewData(2, manualSplit: true));
    await openSettings(tester);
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

  testWidgets('固定分工减少中间成员：离手未开始菜转给负载最轻的剩余成员并同步 owner_N', (
    tester,
  ) async {
    final nowMs = now.millisecondsSinceEpoch;
    final base = crewData(
      3,
      manualSplit: true,
      menuIds: const ['noodle', 'pan_fish', 'kung_pao'],
      owners: const {'noodle': 1, 'pan_fish': 3, 'kung_pao': 2},
    );
    final baseGraph = TableCooking.restore(base['task_graph'] as Map);

    // 妈妈（通道 3）名下 pan_fish 全部完成 -> 其当前负载为 0，且离开的小陈（通道 2）
    // 只有一条已完成工序（不拦减人，但完成后不应改挂到新人通道 2 名下）。
    // 通道 1 我 有一个剩余 15 分钟的进行中工序 -> 负载 > 0，因此 kung_pao 必转给妈妈。
    final noodleTasks = baseGraph.tasks
        .where((t) => baseGraph.dishIds(t).contains('noodle'))
        .toList();
    final panFishTasks = baseGraph.tasks
        .where((t) => baseGraph.dishIds(t).contains('pan_fish'))
        .toList();
    expect(noodleTasks.length, greaterThan(1));

    final facts = <String, dynamic>{
      noodleTasks.first.id: {
        'status': 'done',
        'start': nowMs - 20 * minuteMs,
        'end': nowMs - 15 * minuteMs,
        'lanes': ['备餐人 2'],
      },
      noodleTasks[1].id: {
        'status': 'running',
        'start': nowMs - 5 * minuteMs,
        'deadline': nowMs + 15 * minuteMs,
        'lanes': ['备餐人 1'],
      },
      for (final (i, t) in panFishTasks.indexed)
        t.id: {
          'status': 'done',
          'start': nowMs - (60 - i) * minuteMs,
          'end': nowMs - (55 - i) * minuteMs,
          'lanes': ['备餐人 3'],
        },
    };

    final data = crewData(
      3,
      manualSplit: true,
      menuIds: const ['noodle', 'pan_fish', 'kung_pao'],
      owners: const {'noodle': 1, 'pan_fish': 3, 'kung_pao': 2},
      facts: facts,
    );
    await pumpCooking(tester, data);
    await openSettings(tester);
    await openCrewPage(tester);
    await tester.tap(find.byKey(const ValueKey('crew-member-cook_chen')));
    await tester.pumpAndSettle();
    await confirmCrew(tester);

    // 接管提示写明菜名与接管人。
    expect(find.textContaining('接管未开始菜'), findsOneWidget);
    expect(find.textContaining('宫保鸡丁→妈妈'), findsOneWidget);

    final saved = kitchen.object('active_meal');
    expect(saved['cooks'], 2);
    expect(saved['cook_names'], {'1': '我', '2': '妈妈'});
    // 妈妈旧通道 3 -> 新通道 2；kung_pao 原属小陈，接管给妈妈（通道 2）。
    expect(saved['dish_owners'], {
      'noodle': 1,
      'pan_fish': 2,
      'kung_pao': 2,
    });

    // 已开始/已完成工序的实际通道映射：留下的妈妈通道 3->2，小陈已完成工序不带入新通道 2。
    final savedFacts = (saved['facts'] as Map).cast<String, dynamic>();
    expect((savedFacts[noodleTasks.first.id]['lanes'] as List), isEmpty);
    expect(savedFacts[noodleTasks.first.id]['status'], 'done');
    expect(savedFacts[noodleTasks[1].id]['lanes'], contains('备餐人 1'));
    expect(savedFacts[noodleTasks[1].id]['status'], 'running');
    expect(savedFacts[noodleTasks[1].id]['deadline'], nowMs + 15 * minuteMs);
    for (final t in panFishTasks) {
      expect(savedFacts[t.id]['lanes'], ['备餐人 2']);
      expect(savedFacts[t.id]['status'], 'done');
    }

    // 持久化的任务图内不允许残留失效的 owner_3，且每道菜的 owner_ 与 dish_owners 一致。
    final savedGraph = TableCooking.restore(saved['task_graph'] as Map);
    final owners = (saved['dish_owners'] as Map).map(
      (k, v) => MapEntry('$k', v as int),
    );
    for (final task in savedGraph.tasks) {
      final ownerTokens = task.recipe.needs
          .where((n) => n.startsWith('owner_'))
          .toSet();
      if (ownerTokens.isEmpty) continue;
      expect(ownerTokens, hasLength(1));
      final dishId = savedGraph.dishIds(task).single;
      expect(ownerTokens.single, 'owner_${owners[dishId]}');
      expect(ownerTokens.single, isNot('owner_3'));
    }

    // 回到工位面板：剩余排程与 canStartForSide 都按新分工工作，接管菜可由 side 2 真正开工。
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    final panel = tester.widget<SharedCooking>(find.byType(SharedCooking));
    expect(panel.cooks, 2);
    expect(panel.cookNames, {1: '我', 2: '妈妈'});

    final readyKungPao = panel.tasks
        .where(
          (t) =>
              panel.graph.dishIds(t).contains('kung_pao') &&
              !panel.facts.containsKey(t.id) &&
              panel.canStartForSide(t, 2),
        )
        .toList();
    expect(readyKungPao, isNotEmpty);
    for (final t in readyKungPao) {
      expect(panel.assignee(t), 2);
      expect(panel.canStartForSide(t, 1), isFalse);
    }

    // 真正通过面板回调开工一道接管来的菜，确认落到「备餐人 2」（妈妈）且持久化。
    final target = readyKungPao.first;
    panel.act(target, 'start', 2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    final afterStart = kitchen.object('active_meal');
    final startedFact = (afterStart['facts'] as Map)[target.id] as Map?;
    expect(startedFact, isNotNull);
    expect(startedFact!['status'], 'running');
    expect((startedFact['lanes'] as List).contains('备餐人 2'), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('固定分工减到单人后全部未开始菜归通道 1 且任务图无残留 owner_2', (tester) async {
    await pumpCooking(tester, crewData(2, manualSplit: true));
    await openSettings(tester);
    await openCrewPage(tester);
    await tester.tap(find.byKey(const ValueKey('crew-member-cook_chen')));
    await tester.pumpAndSettle();
    await confirmCrew(tester);

    expect(find.textContaining('接管未开始菜'), findsOneWidget);
    final saved = kitchen.object('active_meal');
    expect(saved['cooks'], 1);
    expect(saved['dish_owners'], {'noodle': 1, 'pan_fish': 1});
    final graph = TableCooking.restore(saved['task_graph'] as Map);
    for (final task in graph.tasks) {
      for (final need in task.recipe.needs.where((n) => n.startsWith('owner_'))) {
        expect(need, 'owner_1');
      }
    }

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    final panel = tester.widget<SharedCooking>(find.byType(SharedCooking));
    expect(panel.cooks, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('固定分工下名下有进行中工序的人仍不能被移除', (tester) async {
    final data = crewData(2, manualSplit: true);
    final graph = TableCooking.restore(data['task_graph'] as Map);
    final active = graph.tasks.firstWhere(
      (t) => graph.dishIds(t).contains('pan_fish') && needsCook(t.recipe),
    );
    data['facts'] = {
      active.id: {
        'status': 'running',
        'start': now.millisecondsSinceEpoch - 2 * minuteMs,
        'deadline': now.millisecondsSinceEpoch + 8 * minuteMs,
        'lanes': ['备餐人 2'],
      },
    };
    // 预置活动餐快照，确保拦截时不写库能被真实断言到（mock 原生存储默认为空）。
    await kitchen.restoreActiveMealIfEmpty(data);
    await pumpCooking(tester, data);
    await openSettings(tester);
    await openCrewPage(tester);
    await tester.tap(find.byKey(const ValueKey('crew-member-cook_chen')));
    await tester.pumpAndSettle();
    await confirmCrew(tester);

    expect(find.textContaining('还有正在进行的工序'), findsOneWidget);
    final saved = kitchen.object('active_meal');
    expect(saved['cooks'], 2);
    expect(saved['dish_owners'], {'noodle': 1, 'pan_fish': 2});
    expect(tester.takeException(), isNull);
  });
}
