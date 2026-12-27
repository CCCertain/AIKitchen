import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zhiwei_kitchen/cooking_session.dart';
import 'package:zhiwei_kitchen/crew_roster.dart';
import 'package:zhiwei_kitchen/kitchen_equipment.dart';
import 'package:zhiwei_kitchen/kitchen_hub.dart';
import 'package:zhiwei_kitchen/kitchen_store.dart';
import 'package:zhiwei_kitchen/main.dart';
import 'package:zhiwei_kitchen/meal_assistant.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/meal_timing_page.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';
import 'package:zhiwei_kitchen/serving_plan.dart';
import 'package:zhiwei_kitchen/table_cooking.dart';
import 'package:zhiwei_kitchen/wechef_atmosphere.dart';
import 'package:zhiwei_kitchen/wechef_auth.dart';
import 'package:zhiwei_kitchen/wechef_icons.dart';
import 'package:zhiwei_kitchen/wechef_profile.dart';
import 'package:zhiwei_kitchen/wechef_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<Dish> desktopCatalog;

  setUpAll(() {
    String read(String path) => File(path).readAsStringSync();
    final mobileCatalog = readRecipeData(
      read('assets/recipe_library.json'),
      localization: read('assets/recipe_localizations.json'),
    );
    desktopCatalog = readRecipeData(
      read('assets/desktop/recipe_library.json'),
      localization: read('assets/desktop/recipe_localizations.json'),
    );
    installRecipeData(mobileCatalog, published: desktopCatalog);
  });

  tearDownAll(() {
    installRecipeData(const []);
  });

  group('03｜取消旧餐与撤销并发边界验证', () {
    test('写入阻塞 → 新餐入队 → 取消旧餐：不得误清除新餐，也不得取消新餐闹钟', () async {
      resetCancelledMealsForTest();
      final now = DateTime(2026, 12, 27, 17, 40).millisecondsSinceEpoch;
      final oldMeal = <String, dynamic>{
        'id': 'meal_old_001',
        'scene': '家常',
        'people': 2,
        'target': now + 45 * minuteMs,
        'request': '旧餐',
        'avoid': '',
        'cooks': 1,
        'burners': 2,
        'wok': true,
        'steamer': true,
        'rice_cooker': true,
        'dish_ids': [dishes.first.id],
        'facts': {
          '${dishes.first.id}-0': {
            'status': 'running',
            'start': now - 60000,
            'deadline': now + 180000,
            'lanes': ['灶口 1', '炒锅', '备餐人 1'],
          },
        },
        'created': now - 60000,
        'events': const <Object>[],
      };
      final newMeal = <String, dynamic>{
        'id': 'meal_new_002',
        'scene': '家常',
        'people': 3,
        'target': now + 60 * minuteMs,
        'request': '新餐',
        'avoid': '',
        'cooks': 2,
        'burners': 2,
        'wok': true,
        'steamer': true,
        'rice_cooker': true,
        'dish_ids': [dishes.first.id],
        'facts': const <String, dynamic>{},
        'created': now,
        'events': const <Object>[],
      };

      var storedJson = jsonEncode({'active_meal': oldMeal});
      final firstWriteGate = Completer<void>();
      var blockNextWrite = false;
      final alarmCalls = <Map<String, dynamic>>[];

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(kitchenDevice, (call) async {
            switch (call.method) {
              case 'read':
                return storedJson;
              case 'write':
                if (blockNextWrite) {
                  blockNextWrite = false;
                  await firstWriteGate.future;
                }
                final args = call.arguments as Map;
                storedJson = args['json'] as String;
                return true;
              case 'cancelAlarm':
              case 'setAlarm':
                alarmCalls.add({
                  'method': call.method,
                  'args': Map<String, dynamic>.from(call.arguments as Map),
                });
                return true;
              default:
                return null;
            }
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(kitchenDevice, null),
      );

      await kitchen.reloadForTest();
      expect(kitchen.object('active_meal')['id'], 'meal_old_001');

      // 1. 触发一笔被阻塞的写入（模拟慢盘落库进行中）
      blockNextWrite = true;
      final blocker = kitchen.put('preferences', {'咸淡': '清淡'});

      // 2. 新餐排队写入（此时内存中仍是 oldMeal，写队列中已有 blocker -> newMeal）
      final enqueueNewMeal = kitchen.put('active_meal', newMeal);

      // 3. 并发调用取消旧餐（在队列外读到旧餐快照，但队列内执行时新餐已落库）
      final cancelOld = cancelActiveMeal(oldMeal);

      // 放行阻塞写入
      firstWriteGate.complete();
      await Future.wait([blocker, enqueueNewMeal]);
      final cancelToken = await cancelOld;

      // 取消旧餐必须检测到 ID 已变更而放弃清除，最终活动餐次仍是新餐
      expect(cancelToken, isNull);
      expect(kitchen.object('active_meal')['id'], 'meal_new_002');
      expect(alarmCalls, isEmpty);

      // 模拟重启重新读取，持久化也仍是新餐
      await kitchen.reloadForTest();
      expect(kitchen.object('active_meal')['id'], 'meal_new_002');
    });

    test('取消旧餐 → 创建新餐 → 点击撤销：撤销必须失效，不得覆盖新餐', () async {
      resetCancelledMealsForTest();
      final now = DateTime(2026, 12, 27, 17, 40).millisecondsSinceEpoch;
      final oldMeal = <String, dynamic>{
        'id': 'meal_old_undo_1',
        'scene': '家常',
        'people': 2,
        'target': now + 40 * minuteMs,
        'request': '旧餐',
        'avoid': '',
        'cooks': 1,
        'burners': 2,
        'wok': true,
        'steamer': true,
        'rice_cooker': true,
        'dish_ids': [dishes.first.id],
        'facts': const <String, dynamic>{},
        'created': now - 60000,
        'events': const <Object>[],
      };
      final newMeal = <String, dynamic>{
        ...oldMeal,
        'id': 'meal_new_undo_2',
        'request': '新餐',
      };

      var storedJson = jsonEncode({
        'active_meal': oldMeal,
        'favorites': [
          {'id': dishes.first.id, 'title': dishes.first.name, 'date': '2026-12-27'},
        ],
        'cooked': [
          {'id': 'hist_1', 'title': '历史完成一餐', 'date': '2026-12-26'},
        ],
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(kitchenDevice, (call) async {
            if (call.method == 'read') return storedJson;
            if (call.method == 'write') {
              storedJson = (call.arguments as Map)['json'] as String;
              return true;
            }
            return true;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(kitchenDevice, null),
      );

      await kitchen.reloadForTest();
      final token = await cancelActiveMeal(oldMeal);
      expect(token, isNotNull);
      expect(kitchen.object('active_meal'), isEmpty);

      // 此时启动新餐（使旧撤销令牌失效并写入新活动餐次）
      invalidatePendingMealUndo();
      await kitchen.put('active_meal', newMeal);
      expect(kitchen.object('active_meal')['id'], 'meal_new_undo_2');

      // 迟到的「撤销」点击不得恢复旧餐或覆盖新餐
      final restored = await restoreCancelledMeal(oldMeal, token: token);
      expect(restored, isFalse);
      expect(kitchen.object('active_meal')['id'], 'meal_new_undo_2');
      // 收藏与历史完成记录均完好无损
      expect(kitchen.rows('favorites'), hasLength(1));
      expect(kitchen.rows('cooked'), hasLength(1));
    });

    testWidgets('取消后旧跟做页的迟到计时/保存/完成回调不得恢复本餐、设闹钟或写完成记录', (
      tester,
    ) async {
      resetCancelledMealsForTest();
      final dish = dishes.firstWhere((d) => d.name == '宫保鸡丁');
      final now = DateTime(2026, 12, 27, 17, 40);
      final brief = MealBrief(
        scene: '家常',
        people: 2,
        count: 1,
        request: '',
        avoid: '',
        serveAt: now.add(const Duration(minutes: 45)),
        cooks: 1,
        burners: 2,
        hasWok: true,
        hasSteamer: true,
        hasRiceCooker: true,
      );
      final graph = buildTableCooking(brief, [dish], const {});
      final mealData = <String, dynamic>{
        'id': 'meal_late_cb_01',
        'scene': '家常',
        'people': 2,
        'target': brief.serveAt.millisecondsSinceEpoch,
        'request': '',
        'avoid': '',
        'cooks': 1,
        'burners': 2,
        'wok': true,
        'steamer': true,
        'rice_cooker': true,
        'dish_ids': [dish.id],
        'tool_quantities': const {'wok': 1, 'steamer': 1, 'rice_cooker': 1},
        'task_graph': graph.toJson(),
        'facts': {
          graph.tasks.first.id: {
            'status': 'running',
            'start': now.millisecondsSinceEpoch,
            'deadline': now.millisecondsSinceEpoch + 300000,
            'lanes': ['备餐人 1'],
          },
        },
        'created': now.millisecondsSinceEpoch,
        'events': const <Object>[],
      };

      var storedJson = jsonEncode({'active_meal': mealData, 'cooked': const []});
      final alarmCalls = <Map<String, dynamic>>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(kitchenDevice, (call) async {
            if (call.method == 'read') return storedJson;
            if (call.method == 'write') {
              storedJson = (call.arguments as Map)['json'] as String;
              return true;
            }
            if (call.method == 'setAlarm' || call.method == 'cancelAlarm') {
              alarmCalls.add({
                'method': call.method,
                'args': Map<String, dynamic>.from(call.arguments as Map),
              });
              return true;
            }
            return true;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(kitchenDevice, null),
      );

      await kitchen.reloadForTest();

      await tester.pumpWidget(
        MaterialApp(
          home: CookingPage(data: mealData, clock: () => now),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      alarmCalls.clear();

      // 在首页或后台取消了这一餐
      final token = await cancelActiveMeal(mealData);
      expect(token, isNotNull);
      expect(
        alarmCalls.any(
          (c) =>
              c['method'] == 'cancelAlarm' &&
              (c['args'] as Map)['key'] == 'meal_late_cb_01:${graph.tasks.first.id}',
        ),
        isTrue,
      );
      alarmCalls.clear();

      // 模拟旧页面 1 秒 tick 抵达 + 恢复前台 lifecycle + 迟到的条件写回/完成写回
      await tester.pump(const Duration(seconds: 2));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 200));

      final lateUpdate = await kitchen.updateActiveMealIfMatches(
        'meal_late_cb_01',
        mealData,
        guard: () => !isMealCancelled('meal_late_cb_01'),
      );
      final lateComplete = await kitchen.completeActiveMealIfMatches(
        'meal_late_cb_01',
        cookedRow: {'id': 'meal_late_cb_01', 'title': '不应写入'},
        guard: () => !isMealCancelled('meal_late_cb_01'),
      );

      expect(lateUpdate, isFalse);
      expect(lateComplete, isFalse);
      expect(alarmCalls.where((c) => c['method'] == 'setAlarm'), isEmpty);
      expect(kitchen.object('active_meal'), isEmpty);
      expect(kitchen.rows('cooked'), isEmpty);

      // 重启后仍保持已取消状态
      await kitchen.reloadForTest();
      expect(kitchen.object('active_meal'), isEmpty);
      expect(kitchen.rows('cooked'), isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('08｜「现在开始」即刻开工对齐与预约/变更回归', () {
    testWidgets('固定时钟 17:40 三人菜单：现在开始首步 17:40 立即可开工，时间线与跟做完全一致', (
      tester,
    ) async {
      resetCancelledMealsForTest();
      var storedJson = '{}';
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(kitchenDevice, (call) async {
            if (call.method == 'read') return storedJson;
            if (call.method == 'write') {
              storedJson = (call.arguments as Map)['json'] as String;
              return true;
            }
            return true;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(kitchenDevice, null),
      );
      await kitchen.reloadForTest();

      final clock1740 = DateTime(2026, 12, 27, 17, 40);
      final menu = [
        for (final name in ['宫保鸡丁', '清蒸鲈鱼', '紫菜蛋花汤'])
          dishes.firstWhere((d) => d.name == name),
      ];
      final crew = const [
        CookMember(
          id: 'self',
          name: '小陈',
          isSelf: true,
          colorIndex: 0,
          skillTiers: {'stir_fry': '擅长'},
        ),
        CookMember(
          id: 'c_mama',
          name: '妈妈',
          colorIndex: 2,
          skillTiers: {'prep': '擅长', 'stir_fry': '擅长'},
        ),
        CookMember(
          id: 'c_wang',
          name: '小王',
          colorIndex: 4,
          skillTiers: {'prep': '擅长'},
        ),
      ];
      const equipment = KitchenEquipment(cooks: 3, burners: 2, wokCount: 2);
      final brief = MealBrief(
        scene: '家常',
        people: 3,
        count: menu.length,
        request: '',
        avoid: '',
        serveAt: clock1740.add(const Duration(minutes: 60)),
        cooks: 3,
        burners: 2,
        hasWok: true,
        hasSteamer: true,
        hasRiceCooker: true,
        toolQuantities: equipment.toolQuantities,
        cookSkills: CrewRoster.laneSkills(crew),
      );

      // 1. 直接验证算法输出：begin == 17:40，首步 start == 0，且无资源冲突
      final plan = planTableStartingNow(
        brief,
        menu,
        availableFrom: clock1740,
      );
      expect(plan.begin, clock1740);
      expect(plan.steps, isNotEmpty);
      expect(plan.steps.first.start, 0);
      expect(plan.readyAt, clock1740.add(Duration(minutes: plan.minutes)));
      expect(plan.target, plan.readyAt);
      expect(plan.status, ServingStatus.feasible);
      // 验证厨具与人员互斥约束完好
      final occupied = <String, Set<int>>{};
      for (final step in plan.steps) {
        for (final lane in step.resources) {
          for (var m = step.start; m < step.end; m++) {
            expect(
              (occupied[lane] ??= <int>{}).add(m),
              isTrue,
              reason: '资源 $lane 在第 $m 分钟冲突',
            );
          }
        }
      }

      // 2. 验证时间确认页 -> 做菜顺序 -> 实际跟做共用同一份已确认排程（首步从 17:40 开始）
      ServingPlan? openedTimelinePlan;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: MealTimingPage(
            brief: brief,
            candidates: brief.candidates(),
            menu: menu,
            crew: crew,
            equipment: equipment,
            clock: () => clock1740,
            onOpenTimeline: (
              _, {
              required plan,
              required brief,
              required menu,
              required portionFactors,
              required prepared,
              required preparedAt,
              required cookNames,
              required cookMembers,
              initialStep,
            }) {
              openedTimelinePlan = plan;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 界面首步开工时刻必须是 17:40（不再把 17:48 排在最前面），且首张人物开工卡从 17:40 开始
      expect(find.textContaining('17:40–'), findsWidgets);
      final firstClockWidget = tester.widget<Text>(
        find.textContaining(RegExp(r'\d{2}:\d{2}–\d{2}:\d{2}')).first,
      );
      expect(firstClockWidget.data, startsWith('17:40–'));

      // 核对「查看做菜顺序」收到完全一致的排程
      await tester.tap(find.text('查看做菜顺序'));
      await tester.pumpAndSettle();
      expect(openedTimelinePlan, isNotNull);
      expect(openedTimelinePlan!.begin, clock1740);
      expect(openedTimelinePlan!.readyAt, plan.readyAt);

      // 进入实际跟做，核对写入的 preview_windows 首步就是 17:40 且立即可开始
      await tester.tap(find.byKey(const ValueKey('timing-start-cooking')));
      await tester.pumpAndSettle();
      expect(find.text('使用步骤列表'), findsNothing);
      await tester.pump(const Duration(milliseconds: 300));

      final savedMeal = kitchen.object('active_meal');
      final previewWindows = readPreviewWindows(savedMeal['preview_windows']);
      final earliestStart = previewWindows.values
          .map((slot) => slot.start)
          .reduce((a, b) => a < b ? a : b);
      expect(earliestStart, clock1740.millisecondsSinceEpoch);

      final firstTaskSlot = previewWindows[plan.steps.first.id]!;
      expect(firstTaskSlot.start, clock1740.millisecondsSinceEpoch);
      final graph = TableCooking.restore(savedMeal['task_graph'] as Map);
      final firstTask = graph.tasks.firstWhere(
        (t) => t.id == plan.steps.first.id,
      );
      expect(
        canSuggestNow(
          firstTask,
          firstTaskSlot,
          clock1740.millisecondsSinceEpoch,
          null,
          savedMeal['target'] as int,
        ),
        isTrue,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('停留跨分钟后点击开始会刷新最新时刻；临时少一位备餐人重算无误；过期预约阻止静默开工', (
      tester,
    ) async {
      resetCancelledMealsForTest();
      var storedJson = '{}';
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(kitchenDevice, (call) async {
            if (call.method == 'read') return storedJson;
            if (call.method == 'write') {
              storedJson = (call.arguments as Map)['json'] as String;
              return true;
            }
            return true;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(kitchenDevice, null),
      );
      await kitchen.reloadForTest();

      var fakeNow = DateTime(2026, 12, 27, 17, 40);
      final menu = [
        for (final name in ['宫保鸡丁', '清蒸鲈鱼', '紫菜蛋花汤'])
          dishes.firstWhere((d) => d.name == name),
      ];
      final crew = const [
        CookMember(id: 'self', name: '小陈', isSelf: true, colorIndex: 0),
        CookMember(id: 'c_mama', name: '妈妈', colorIndex: 2),
      ];
      await CrewRoster.saveRoster(crew);
      await CrewRoster.saveSelectedIds(['self', 'c_mama']);

      final brief = MealBrief(
        scene: '家常',
        people: 3,
        count: menu.length,
        request: '',
        avoid: '',
        serveAt: fakeNow.add(const Duration(minutes: 90)),
        cooks: 2,
        burners: 2,
        hasWok: true,
        hasSteamer: true,
        hasRiceCooker: true,
      );

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // 1. 临时减少 1 位备餐人（2 人 -> 1 人）触发重算且无崩溃
      await tester.pumpWidget(
        MaterialApp(
          home: MealTimingPage(
            brief: brief,
            candidates: brief.candidates(),
            menu: menu,
            crew: crew,
            equipment: const KitchenEquipment(cooks: 2, burners: 2),
            clock: () => fakeNow,
            onOpenTimeline: (
              _, {
              required plan,
              required brief,
              required menu,
              required portionFactors,
              required prepared,
              required preparedAt,
              required cookNames,
              required cookMembers,
              initialStep,
            }) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('双人协同'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('timing-edit-crew')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('crew-member-c_mama')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('crew-confirm-save')));
      await tester.pumpAndSettle();
      expect(find.text('单人多菜并行'), findsOneWidget);

      // 2. 停留跨越 3 分钟（17:40 -> 17:43）后点击开始，预览自动刷新到 17:43 再进入厨房
      fakeNow = DateTime(2026, 12, 27, 17, 43);
      await tester.tap(find.byKey(const ValueKey('timing-start-cooking')));
      await tester.pumpAndSettle();
      expect(find.text('使用步骤列表'), findsNothing);
      await tester.pump(const Duration(milliseconds: 300));

      final savedWindows = readPreviewWindows(
        kitchen.object('active_meal')['preview_windows'],
      );
      final earliest = savedWindows.values
          .map((s) => s.start)
          .reduce((a, b) => a < b ? a : b);
      expect(earliest, fakeNow.millisecondsSinceEpoch);

      // 3. 预约时间已过期（17:30 < 17:43）：点击开始提示已过期且不静默进入厨房
      await tester.pumpWidget(const SizedBox.shrink());
      await kitchen.put('active_meal', null);
      await tester.pumpWidget(
        MaterialApp(
          home: MealTimingPage(
            key: const ValueKey('expired-reserve'),
            brief: brief.copyWith(serveAt: DateTime(2026, 12, 27, 17, 30)),
            candidates: brief.candidates(),
            menu: menu,
            crew: const [CookMember(id: 'self', name: '小陈', isSelf: true)],
            equipment: const KitchenEquipment(cooks: 1, burners: 2),
            initialScheduled: true,
            detectedServeAt: DateTime(2026, 12, 27, 17, 30),
            clock: () => fakeNow,
            onOpenTimeline: (
              _, {
              required plan,
              required brief,
              required menu,
              required portionFactors,
              required prepared,
              required preparedAt,
              required cookNames,
              required cookMembers,
              initialStep,
            }) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('已过'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('timing-start-cooking')));
      await tester.pumpAndSettle();
      expect(kitchen.object('active_meal'), isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('02｜保留自然语言偏好，移除结构化费用', () {
    test('需求解析、推荐菜单与做饭助手的请求保留原话，模拟旧后端返回带预算意图也会被剥离', () {
      const userText = '三个人吃，不吃香菜，预算 50 元，家里有鸡蛋和西红柿，想吃清淡家常菜';

      // 1. 需求解析请求体
      final parseReq = buildRequirementParseBody(
        userText,
        people: 3,
        avoid: '香菜',
      );
      expect(parseReq['budget_mode'], 'soft');
      expect(parseReq['request'], userText);
      expect(parseReq['request'], contains('三个人吃'));
      expect(parseReq['request'], contains('不吃香菜'));
      expect(parseReq['request'], contains('鸡蛋和西红柿'));
      expect(jsonEncode(parseReq), isNot(contains('budget_cents')));

      // 2. 模拟旧后端返回含 budget_cents 与 evidence.budget_cents 的旧结构
      final legacyBackendResponse = <String, dynamic>{
        'source': 'deepseek',
        'intent': {
          'people': 3,
          'dish_count': 3,
          'budget_cents': 5000,
          'scene': '家常',
          'tastes': ['清淡'],
          'exclude_terms': ['香菜'],
          'include_ingredients': ['鸡蛋', '西红柿'],
          'evidence': {
            'people': '三个人吃',
            'budget_cents': '预算 50 元',
            'exclude_terms': '不吃香菜',
          },
        },
      };
      final cleanedIntent = parseRequirementResponse(legacyBackendResponse);
      expect(cleanedIntent.budgetCents, isNull);
      expect(cleanedIntent.evidence.containsKey('budget_cents'), isFalse);
      expect(cleanedIntent.people, 3);
      expect(cleanedIntent.excludeTerms, contains('香菜'));
      expect(cleanedIntent.includeIngredients, containsAll(['鸡蛋', '西红柿']));
      expect(cleanedIntent.tastes, contains('清淡'));

      // 3. 即便有人手动构造了带 budgetCents 的旧 RequirementIntent，推荐请求体不含结构化费用
      final dirtyIntent = RequirementIntent.fromJson(
        Map<String, dynamic>.from(legacyBackendResponse['intent'] as Map),
      );
      expect(dirtyIntent.budgetCents, 5000);
      final brief = MealBrief(
        scene: '家常',
        people: 3,
        count: 3,
        budgetCents: 5000,
        serveAt: DateTime(2026, 12, 27, 19, 0),
        request: userText,
        avoid: '香菜',
        cooks: 1,
        burners: 2,
        hasWok: true,
        hasSteamer: true,
        hasRiceCooker: true,
        inventory: const {'鸡蛋', '西红柿'},
        intent: dirtyIntent,
      );
      final proposalReq = buildMenuProposalBody(
        brief,
        brief.candidates(),
        fixedCount: 3,
        now: DateTime(2026, 12, 27, 17, 40),
      );
      final proposalJson = jsonEncode(proposalReq);
      expect(proposalJson, isNot(contains('budget_cents')));
      expect(proposalJson, isNot(contains('total_cents')));
      expect(proposalJson, isNot(contains('price')));
      expect((proposalReq['meal'] as Map)['request_text'], userText);
      expect((proposalReq['meal'] as Map)['budget_mode'], 'soft');
      expect(
        ((proposalReq['meal'] as Map)['intent'] as Map)['exclude_terms'],
        contains('香菜'),
      );

      // 4. 做饭助手上下文 snapshot() 不携带结构化费用
      final menu = chooseMenu(brief, brief.candidates());
      final workspace = MealWorkspace(
        brief: brief,
        menu: menu,
        availableFrom: DateTime(2026, 12, 27, 17, 40),
      );
      final assistantSnap = jsonEncode(workspace.snapshot());
      expect(assistantSnap, isNot(contains('budget_cents')));
      expect(assistantSnap, isNot(contains('cost_cents')));
      expect((workspace.snapshot()['brief'] as Map)['request'], userText);
      expect((workspace.snapshot()['brief'] as Map)['budget_mode'], 'soft');
      expect((workspace.snapshot()['brief'] as Map)['avoid'], '香菜');
    });

    test('有价、无价、极高价三类同条件菜品候选资格完全一致，同时忌口/厨具/时间约束继续生效', () {
      const steps = [
        (title: '切配', minutes: 5, needs: ['cook', 'board']),
        (title: '翻炒', minutes: 6, needs: ['cook', 'burner', 'wok']),
      ];
      const ovenSteps = [
        (title: '烤制', minutes: 20, needs: ['oven']),
      ];
      final priced = Dish(
        'syn_priced',
        '家常小炒一',
        '蔬菜',
        18,
        const ['家常', '清淡'],
        const [(name: '西兰花', grams: 250)],
        steps,
      );
      final unpriced = Dish(
        'syn_unpriced',
        '家常小炒二',
        '蔬菜',
        0,
        const ['家常', '清淡'],
        const [(name: '西兰花', grams: 250)],
        steps,
      );
      final luxury = Dish(
        'syn_luxury',
        '家常小炒三',
        '蔬菜',
        99999,
        const ['家常', '清淡'],
        const [(name: '西兰花', grams: 250)],
        steps,
      );
      final forbidden = Dish(
        'syn_coriander',
        '香菜拌菜',
        '蔬菜',
        10,
        const ['家常', '清淡'],
        const [(name: '香菜', grams: 120)],
        steps,
      );
      final needsOven = Dish(
        'syn_oven',
        '烤时蔬',
        '蔬菜',
        10,
        const ['家常', '清淡'],
        const [(name: '西兰花', grams: 250)],
        ovenSteps,
      );

      final brief = MealBrief(
        scene: '家常',
        people: 2,
        count: 3,
        budgetCents: 100, // 极低旧预算字段，必须完全被忽略
        serveAt: DateTime(2026, 12, 27, 19, 0),
        request: '两人吃，预算 1 元，不吃香菜，清淡家常',
        avoid: '香菜',
        cooks: 1,
        burners: 1,
        hasWok: true,
        hasSteamer: false,
        hasRiceCooker: false,
        hasOven: false,
      );

      final all = [priced, unpriced, luxury, forbidden, needsOven];
      final eligible = all
          .where(
            (d) =>
                brief.allowsIngredients(d) &&
                d.steps.every(
                  (s) => s.needs.every(
                    (n) => (brief.resources[n]?.isNotEmpty ?? false),
                  ),
                ),
          )
          .toList();
      expect(
        eligible.map((d) => d.id),
        containsAll(['syn_priced', 'syn_unpriced', 'syn_luxury']),
      );
      expect(eligible.map((d) => d.id), isNot(contains('syn_coriander')));
      expect(eligible.map((d) => d.id), isNot(contains('syn_oven')));

      // 三类不同价格菜品的推荐匹配分完全一致
      expect(brief.discoveryFit(priced), brief.discoveryFit(unpriced));
      expect(brief.discoveryFit(priced), brief.discoveryFit(luxury));
      expect(brief.tasteFit(priced), brief.tasteFit(unpriced));
      expect(brief.tasteFit(priced), brief.tasteFit(luxury));

      // 均能正常被选中并排程
      final chosen = chooseMenu(brief, eligible);
      expect(
        chosen.map((d) => d.id).toSet(),
        {'syn_priced', 'syn_unpriced', 'syn_luxury'},
      );
      // 时间约束仍严格生效：给 5 分钟窗口必须判定 infeasible
      final tightPlan = planTableForServing(
        brief.copyWith(serveAt: DateTime(2026, 12, 27, 17, 45)),
        chosen,
        availableFrom: DateTime(2026, 12, 27, 17, 40),
      );
      expect(tightPlan.status, ServingStatus.infeasible);
    });
  });

  group('外观设置｜固定微光、移除「显示与动效」、首页昼夜切换持久化', () {
    testWidgets('旧数据含非微光偏好启动仍锁定微光；设置页无显示与动效；首页切换昼夜重启后保留', (
      tester,
    ) async {
      wechefMood.resetForTest();
      addTearDown(wechefMood.resetForTest);

      var storedJson = jsonEncode({
        'appearance': {
          'theme_mode': 'night',
          'glass_style': 'crystal',
          'glass_gloss': 0.92,
          'reduce_motion': true,
        },
        'user_profile': {
          'nickname': '老用户',
          'signed_in': true,
          'account_id': 'u1@wechef.app',
          'account_label': 'u1@wechef.app',
        },
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(kitchenDevice, (call) async {
            if (call.method == 'read') return storedJson;
            if (call.method == 'write') {
              storedJson = (call.arguments as Map)['json'] as String;
              return true;
            }
            return true;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(kitchenDevice, null),
      );

      await kitchen.reloadForTest();
      wechefMood.hydrateFromStore();

      // 1. 升级兼容：即便旧数据是 crystal/0.92/reduce_motion=true，生效值始终为「微光」
      expect(wechefMood.mode, WechefMoodMode.night);
      expect(wechefMood.glassStyle, WechefGlassStyle.subtle);
      expect(wechefMood.glassGloss, WechefGlassStyle.subtle.defaultGloss);
      expect(wechefMood.reduceMotion, isFalse);

      // 尝试调用旧 setter 也不得改变微光档位
      wechefMood.setGlassStyle(WechefGlassStyle.crystal);
      wechefMood.setGlassGloss(0.95);
      wechefMood.setReduceMotion(true);
      expect(wechefMood.glassStyle, WechefGlassStyle.subtle);
      expect(wechefMood.glassGloss, 0.35);
      expect(wechefMood.reduceMotion, isFalse);

      // 切换账号 / 退出登录后玻璃反光仍保持「微光」
      await WechefProfile.signOut();
      expect(wechefMood.glassStyle, WechefGlassStyle.subtle);
      expect(wechefMood.glassGloss, 0.35);

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fixedNow = DateTime(2026, 12, 27, 10, 0);
      await tester.pumpWidget(
        ListenableBuilder(
          listenable: wechefMood,
          builder: (context, _) => MaterialApp(
            theme: buildWechefTheme(Brightness.light),
            darkTheme: buildWechefTheme(Brightness.dark),
            themeMode: wechefMood.themeModeFor(fixedNow),
            home: KitchenHub(
              clock: () => fixedNow,
              onDesign: (_, _) {},
              onArrange: (_, _, _, {day, people}) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 2. 首页右上角有唯一昼夜切换控件，连续切换夜间 -> 日间 -> 夜间
      expect(find.byKey(const ValueKey('wechef-mood-toggle')), findsOneWidget);
      expect(find.text('夜间'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('wechef-mood-toggle')));
      await tester.pumpAndSettle();
      expect(wechefMood.mode, WechefMoodMode.day);
      expect(find.text('日间'), findsOneWidget);
      expect(wechefMood.glassStyle, WechefGlassStyle.subtle);

      await tester.tap(find.byKey(const ValueKey('wechef-mood-toggle')));
      await tester.pumpAndSettle();
      expect(wechefMood.mode, WechefMoodMode.night);
      expect(find.text('夜间'), findsOneWidget);
      expect(wechefMood.glassStyle, WechefGlassStyle.subtle);

      // 3. 进入「我的」设置页：整项「显示与动效」及反光/昼夜切换控件均已移除
      await tester.tap(find.text('我的'));
      await tester.pumpAndSettle();
      expect(find.text('显示与动效'), findsNothing);
      expect(find.text('液态玻璃反光'), findsNothing);
      expect(find.text('折射光泽'), findsNothing);
      expect(find.text('减少动态与模糊效果'), findsNothing);
      expect(find.byKey(const ValueKey('wechef-mood-toggle')), findsNothing);
      expect(find.byKey(const ValueKey('profile-glass-style-segmented')), findsNothing);

      // 4. 模拟应用冷重启：清空内存态并重新读取持久化，夜间选择保留且玻璃继续使用微光
      wechefMood.resetForTest();
      expect(wechefMood.mode, WechefMoodMode.auto);
      await kitchen.reloadForTest();
      wechefMood.hydrateFromStore();
      expect(wechefMood.mode, WechefMoodMode.night);
      expect(wechefMood.glassStyle, WechefGlassStyle.subtle);
      expect(wechefMood.glassGloss, 0.35);
    });

    testWidgets('欢迎页与登录表单无昼夜切换入口，且正常跟随当前主题渲染', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final brightness in [Brightness.light, Brightness.dark]) {
        final theme = buildWechefTheme(brightness);
        // 1. 欢迎页无昼夜切换入口
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: WechefAuthPage(
              key: ValueKey('welcome-$brightness'),
              clock: () => DateTime(2026, 12, 27, 17, 40),
              onEntered: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('日间'), findsNothing);
        expect(find.text('夜间'), findsNothing);
        expect(find.bySemanticsLabel(RegExp('切换为.*模式')), findsNothing);
        expect(find.text('开始备餐'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 2. 登录/注册表单页无昼夜切换入口
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: WechefAuthPage(
              key: ValueKey('auth-form-$brightness'),
              clock: () => DateTime(2026, 12, 27, 17, 40),
              initialShowAuthForm: true,
              onEntered: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('日间'), findsNothing);
        expect(find.text('夜间'), findsNothing);
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is WechefIcon &&
                (w.kind == WechefIconKind.day ||
                    w.kind == WechefIconKind.night),
          ),
          findsNothing,
        );
        expect(find.text('先逛逛，稍后再登录'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('收尾专项回归｜消费偏好传递、逐菜摘要统一、恢复跨秒/跨分钟防漂移', () {
    test('原话保留金额和用量，旧响应不恢复硬预算', () {
      const input = '预算五十元，三人不吃辣，一共 20 块鸡肉';
      final parseReq = buildRequirementParseBody(
        input,
        people: 3,
        avoid: '辣',
      );
      expect(parseReq['budget_mode'], 'soft');
      final sent = parseReq['request'] as String;
      expect(sent, contains('三人不吃辣'));
      expect(sent, contains('一共 20 块鸡肉'));
      expect(sent, input);
      expect(jsonEncode(parseReq), isNot(contains('budget_cents')));

      final cleanedIntent = parseRequirementResponse({
        'source': 'deepseek',
        'intent': {
          'people': 3,
          'budget_cents': 5000,
          'spice_level': 'none',
          'exclude_terms': ['辣'],
          'include_ingredients': ['鸡肉'],
          'evidence': {'budget_cents': '预算五十元', 'people': '三人'},
        },
      });
      expect(cleanedIntent.budgetCents, isNull);
      expect(cleanedIntent.toJson().containsKey('budget_cents'), isFalse);
      expect(cleanedIntent.evidence.containsKey('budget_cents'), isFalse);
      expect(cleanedIntent.excludeTerms, contains('辣'));

    });

    test('逐菜摘要与实际时间线完全一致：两人三菜（凉拌黄瓜/蒜泥茄子/电饭煲蒸米饭）与三人三菜逐道核对', () {
      final clock1740 = DateTime(2026, 12, 27, 17, 40);

      void verifyPlanConsistency(
        String label,
        MealBrief brief,
        List<Dish> menu,
        ServingPlan plan, {
        Set<String> prepared = const {},
      }) {
        final graph = buildTableCooking(
          brief.copyWith(serveAt: plan.readyAt),
          menu,
          prepared,
        );
        final stepById = {for (final s in plan.steps) s.id: s};
        final beginMs = plan.begin.millisecondsSinceEpoch;

        // 1. 厨具/人员零冲突
        final occupied = <String, Set<int>>{};
        for (final step in plan.steps) {
          for (final lane in step.resources) {
            for (var m = step.start; m < step.end; m++) {
              expect(
                (occupied[lane] ??= <int>{}).add(m),
                isTrue,
                reason: '$label 资源 $lane 在第 $m 分钟重叠',
              );
            }
          }
        }
        // 2. 计时交接连续性完好（timerAfter 启动步与等待步无缝衔接且保留设备）
        for (final entry in graph.timerAfter.entries) {
          final startStep = stepById[entry.key];
          final timerStep = stepById[entry.value];
          if (startStep == null || timerStep == null) continue;
          expect(timerStep.start, startStep.end, reason: '$label 交接断点');
          expect(
            timerStep.resources.every(startStep.resources.contains),
            isTrue,
            reason: '$label 交接设备不一致',
          );
        }
        // 3. 逐道核对 DishServing 摘要开工与出菜时刻 === 实际任务（含共享备菜）
        for (final dish in menu) {
          final summary = plan.dishes.singleWhere((d) => d.dish == dish.name);
          final dishTasks = graph.tasks.where(
            (t) =>
                (graph.dishes[t.id] ?? [taskDishId(t.id)]).contains(dish.id),
          );
          final pendingSteps = [
            for (final t in dishTasks) ?stepById[t.id],
          ];
          expect(pendingSteps, isNotEmpty, reason: '$label ${dish.name} 无步骤');
          final actualFirstStart = pendingSteps
              .map((s) => beginMs + s.start * minuteMs)
              .reduce((a, b) => a < b ? a : b);
          final plated = dishTasks.singleWhere((t) => t.servingWindow != null);
          final actualServed = beginMs + stepById[plated.id]!.end * minuteMs;
          expect(
            summary.start.millisecondsSinceEpoch,
            actualFirstStart,
            reason: '$label ${dish.name} 摘要开工时间与实际任务不一致',
          );
          expect(
            summary.served.millisecondsSinceEpoch,
            actualServed,
            reason: '$label ${dish.name} 摘要出菜时间与实际任务不一致',
          );
        }
      }

      // 场景 1：两人菜单（凉拌黄瓜 + 蒜泥茄子 + 电饭煲蒸米饭）现在开始
      final twoMenu = [
        for (final name in ['凉拌黄瓜', '蒜泥茄子', '电饭煲蒸米饭'])
          dishes.firstWhere((d) => d.name == name),
      ];
      final twoBrief = MealBrief(
        scene: '家常',
        people: 2,
        count: 3,
        request: '',
        avoid: '',
        serveAt: clock1740.add(const Duration(minutes: 60)),
        cooks: 2,
        burners: 2,
        hasWok: true,
        hasSteamer: true,
        hasRiceCooker: true,
        toolQuantities: const {'wok': 1, 'steamer': 1, 'rice_cooker': 1},
      );
      final twoNowPlan = planTableStartingNow(
        twoBrief,
        twoMenu,
        availableFrom: clock1740,
      );
      expect(twoNowPlan.begin, clock1740);
      verifyPlanConsistency('两人三菜-现在开始', twoBrief, twoMenu, twoNowPlan);

      // 含已完成提前备菜（prepared）的复测
      final twoGraph = buildTableCooking(twoBrief, twoMenu, const {});
      final prepIds = {
        for (final t in twoGraph.tasks)
          if (t.advancePrep) t.id,
      };
      if (prepIds.isNotEmpty) {
        final withPrepared = planTableStartingNow(
          twoBrief,
          twoMenu,
          availableFrom: clock1740,
          prepared: {prepIds.first},
        );
        verifyPlanConsistency(
          '两人三菜-含已完成备菜',
          twoBrief,
          twoMenu,
          withPrepared,
          prepared: {prepIds.first},
        );
      }

      // 预约模式复测
      final twoReserved = planTableForServing(
        twoBrief.copyWith(serveAt: DateTime(2026, 12, 27, 19, 0)),
        twoMenu,
        availableFrom: clock1740,
      );
      verifyPlanConsistency('两人三菜-预约19:00', twoBrief, twoMenu, twoReserved);

      // 场景 2：原三人菜单（宫保鸡丁 + 清蒸鲈鱼 + 紫菜蛋花汤）现在开始
      final threeMenu = [
        for (final name in ['宫保鸡丁', '清蒸鲈鱼', '紫菜蛋花汤'])
          dishes.firstWhere((d) => d.name == name),
      ];
      final threeBrief = MealBrief(
        scene: '家常',
        people: 3,
        count: 3,
        request: '',
        avoid: '',
        serveAt: clock1740.add(const Duration(minutes: 60)),
        cooks: 3,
        burners: 2,
        hasWok: true,
        hasSteamer: true,
        hasRiceCooker: true,
        toolQuantities: const {'wok': 2, 'steamer': 1, 'rice_cooker': 1},
      );
      final threeNowPlan = planTableStartingNow(
        threeBrief,
        threeMenu,
        availableFrom: clock1740,
      );
      expect(threeNowPlan.begin, clock1740);
      verifyPlanConsistency('三人三菜-现在开始', threeBrief, threeMenu, threeNowPlan);
    });

    test('跟做恢复跨秒不漂移（+1.079s 仍复用已确认窗口），跨分钟过期后按实际时间重排', () {
      // 精准复现：15:10:59.500 生成预览（向上取整到 15:11:00.000），
      // 1.579 秒后于 15:11:01.079 进入跟做恢复：同分钟内不得发生 +1.079s 漂移！
      final previewClock = DateTime(2026, 12, 27, 15, 10, 59, 500);
      final enterSameMinute = DateTime(2026, 12, 27, 15, 11, 1, 79);
      final enterNextMinute = DateTime(2026, 12, 27, 15, 12, 0, 0);

      final menu = [
        for (final name in ['宫保鸡丁', '酸辣土豆丝', '炒青菜', '紫菜蛋花汤', '电饭煲蒸米饭'])
          dishes.firstWhere((d) => d.name == name),
      ];
      final brief = MealBrief(
        scene: '家常',
        people: 5,
        count: 5,
        request: '',
        avoid: '',
        serveAt: DateTime(2026, 12, 27, 17, 0),
        cooks: 3,
        burners: 2,
        hasWok: true,
        hasSteamer: true,
        hasRiceCooker: true,
        toolQuantities: const {'wok': 2, 'steamer': 1, 'rice_cooker': 1},
      );

      final plan = planTableStartingNow(
        brief,
        menu,
        availableFrom: previewClock,
      );
      final confirmedBrief = brief.copyWith(serveAt: plan.readyAt);
      expect(plan.begin, DateTime(2026, 12, 27, 15, 11, 0, 0));

      final graph = buildTableCooking(confirmedBrief, menu, const {});
      final approved = readPreviewWindows(
        encodePreviewWindows(plan.begin, plan.steps),
      );

      // 1. 跨秒但在同一分钟内（15:11:01.079）：完全保留已确认窗口与资源分配，零毫秒漂移
      final sameMinResult = remainingMeal(
        graph.tasks,
        tableResources(confirmedBrief),
        const <String, dynamic>{},
        enterSameMinute.millisecondsSinceEpoch,
        confirmedBrief.serveAt.millisecondsSinceEpoch,
        dependencies: graph.dependencies,
        confirmed: approved,
      );
      for (final entry in sameMinResult.windows.entries) {
        expect(entry.value.start, approved[entry.key]!.start);
        expect(entry.value.end, approved[entry.key]!.end);
        expect(entry.value.lanes, approved[entry.key]!.lanes);
      }

      // 2. 真正跨越分钟边界过期（15:12:00.000）：触发重排，所有步骤从 >= 15:12:00 起且无资源冲突
      final expiredResult = remainingMeal(
        graph.tasks,
        tableResources(confirmedBrief),
        const <String, dynamic>{},
        enterNextMinute.millisecondsSinceEpoch,
        confirmedBrief.serveAt.millisecondsSinceEpoch,
        dependencies: graph.dependencies,
        confirmed: approved,
      );
      for (final slot in expiredResult.windows.values) {
        expect(
          slot.start,
          greaterThanOrEqualTo(enterNextMinute.millisecondsSinceEpoch),
        );
      }
      // 校验重排后厨具/人员仍严格互斥
      final byLane = <String, List<ActualWindow>>{};
      for (final slot in expiredResult.windows.values) {
        for (final lane in slot.lanes) {
          final existing = byLane.putIfAbsent(lane, () => []);
          for (final other in existing) {
            expect(
              slot.start < other.end && other.start < slot.end,
              isFalse,
              reason: '过期重排后资源 $lane 冲突',
            );
          }
          existing.add(slot);
        }
      }
    });
  });
}
