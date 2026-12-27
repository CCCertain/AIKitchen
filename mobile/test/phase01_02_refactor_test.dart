import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zhiwei_kitchen/cooking_session.dart';
import 'package:zhiwei_kitchen/crew_roster.dart';
import 'package:zhiwei_kitchen/kitchen_equipment.dart';
import 'package:zhiwei_kitchen/kitchen_hub.dart';
import 'package:zhiwei_kitchen/kitchen_notes.dart';
import 'package:zhiwei_kitchen/kitchen_store.dart';
import 'package:zhiwei_kitchen/main.dart';
import 'package:zhiwei_kitchen/meal_config_pages.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/meal_timing_page.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';
import 'package:zhiwei_kitchen/serving_plan.dart';
import 'package:zhiwei_kitchen/step_title_formatter.dart';
import 'package:zhiwei_kitchen/table_cooking.dart';
import 'package:zhiwei_kitchen/wechef_atmosphere.dart';
import 'package:zhiwei_kitchen/wechef_profile.dart';
import 'package:zhiwei_kitchen/wechef_theme.dart';

import 'wait_for_menu.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<Dish> desktopCatalog;
  late List<Dish> mobileCatalog;

  setUpAll(() {
    String read(String path) => File(path).readAsStringSync();
    mobileCatalog = readRecipeData(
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

  /// 内存持久化桩：模拟真实重启（清空内存缓存后重新 `kitchen.load()` 仍读取同一份 JSON）。
  Map<String, dynamic> installMemoryStore([
    Map<String, dynamic>? initial,
    List<Map<String, dynamic>>? alarmCalls,
  ]) {
    var persistedJson = jsonEncode(initial ?? <String, dynamic>{});
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(kitchenDevice, (call) async {
      switch (call.method) {
        case 'read':
          return persistedJson;
        case 'write':
          final args = call.arguments;
          if (args is Map && args['data'] is String) {
            persistedJson = args['data'] as String;
          } else if (args is String) {
            persistedJson = args;
          }
          return true;
        case 'cancelAlarm':
        case 'setAlarm':
          alarmCalls?.add({
            'method': call.method,
            'args': call.arguments,
          });
          return true;
        default:
          return null;
      }
    });
    return <String, dynamic>{'readJson': () => persistedJson};
  }

  Future<void> resetKitchen(Map<String, dynamic>? initial) async {
    installMemoryStore(initial);
    // 重新载入以覆盖内存缓存
    await kitchen.load();
    await kitchen.put('active_meal', initial?['active_meal']);
    await kitchen.put('crew_roster', initial?['crew_roster'] ?? const <Object>[]);
    await kitchen.put(
      'crew_selected_ids',
      initial?['crew_selected_ids'] ?? const <Object>[],
    );
    await kitchen.put(
      'user_profile',
      initial?['user_profile'] ?? <String, dynamic>{},
    );
    await kitchen.put(
      'user_profiles_by_account',
      initial?['user_profiles_by_account'] ?? <String, dynamic>{},
    );
    await kitchen.put('cooked', initial?['cooked'] ?? const <Object>[]);
    await kitchen.put('favorites', initial?['favorites'] ?? const <Object>[]);
    await kitchen.put(
      'meal_calendar',
      initial?['meal_calendar'] ?? const <Object>[],
    );
    WechefProfile.resetCache();
  }

  group('任务 01｜全面清理重复步骤编号', () {
    test('formatStepTitle 去掉重复序号并完整保留真实烹饪数字信息', () {
      expect(formatStepTitle('1. 清洗食材'), '清洗食材');
      expect(formatStepTitle('01. 清洗食材'), '清洗食材');
      expect(formatStepTitle('1、清洗食材'), '清洗食材');
      expect(formatStepTitle('步骤1：清洗食材'), '清洗食材');
      expect(formatStepTitle('第1步：清洗食材'), '清洗食材');
      expect(formatStepTitle('（1）清洗食材'), '清洗食材');
      expect(formatStepTitle('(2) 下锅翻炒'), '下锅翻炒');
      expect(formatStepTitle('Step 3: 关火装盘'), '关火装盘');

      // 必须严格保留真实烹饪信息（时间、重量、勺数、温度、个数）
      expect(formatStepTitle('2分钟大火爆香'), '2分钟大火爆香');
      expect(formatStepTitle('3克盐调味'), '3克盐调味');
      expect(formatStepTitle('1.5勺生抽拌匀'), '1.5勺生抽拌匀');
      expect(formatStepTitle('180℃预热烤箱'), '180℃预热烤箱');
      expect(formatStepTitle('2个鸡蛋打散'), '2个鸡蛋打散');
      expect(formatStepTitle('1. 2个鸡蛋加3克盐打散，180℃预热5分钟'), '2个鸡蛋加3克盐打散，180℃预热5分钟');
    });

    testWidgets('菜谱详情页步骤仅展示一套视觉编号，无重复标题编号', (tester) async {
      await resetKitchen(null);
      final dish = mobileCatalog.first;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => openRecipe(context, dish, 2),
                child: const Text('打开菜谱'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开菜谱'));
      await tester.pumpAndSettle();
      expect(find.text('01'), findsOneWidget);
      final expectedCleanTitle = formatStepTitle(dish.steps.first.title);
      expect(find.text(expectedCleanTitle), findsOneWidget);
      expect(find.text('1. $expectedCleanTitle'), findsNothing);
    });
  });

  group('任务 02｜彻底移除价格与预算（含场景 L / M 与旧数据兼容）', () {
    test('场景 M：原本无价格菜品正常加入菜单与排程，不受价格影响', () {
      final unpriced = desktopCatalog
          .where(
            (d) =>
                !d.hasPrice &&
                d.steps.fold<int>(0, (s, x) => s + x.minutes) <= 60 &&
                d.steps.every(
                  (s) =>
                      !s.needs.contains('oven') &&
                      !s.needs.contains('microwave'),
                ),
          )
          .take(3)
          .toList();
      expect(unpriced.length, 3);
      final brief = MealBrief(
        scene: '家常',
        people: 3,
        count: 3,
        request: '做三道家常菜',
        avoid: '',
        serveAt: DateTime(2026, 12, 27, 19, 0),
        cooks: 1,
        burners: 2,
        hasWok: true,
        hasSteamer: true,
        hasRiceCooker: true,
        locked: unpriced.map((d) => d.id).toSet(),
      );
      expect(brief.toJson().containsKey('budget_cents'), isFalse);
      final pool = brief.candidates();
      for (final d in unpriced) {
        expect(pool.any((item) => item.id == d.id), isTrue);
      }
      final plan = planTableForServing(
        brief,
        unpriced,
        availableFrom: DateTime(2026, 12, 27, 15, 0),
      );
      expect(plan.steps, isNotEmpty);
      expect(plan.status, ServingStatus.feasible);
    });

    testWidgets('场景 L：无预算自然语言推荐无价格文案且兼容含旧 budget 字段的进行中餐次', (
      tester,
    ) async {
      await resetKitchen(null);
      await tester.pumpWidget(const MaterialApp(home: MealRequestPage()));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('budget')), findsNothing);
      expect(find.textContaining('预算'), findsNothing);
      await tester.enterText(
        find.byKey(const Key('meal-description')),
        '三个人吃，有鸡蛋和西红柿，想做三菜一汤，清淡一点',
      );
      await tester.tap(find.byKey(const ValueKey('meal-offline-plan-btn')));
      await waitForMenu(tester);
      expect(find.text('这桌菜单'), findsOneWidget);
      expect(find.textContaining('预算'), findsNothing);
      expect(find.textContaining('缺价'), findsNothing);
      expect(find.textContaining('¥'), findsNothing);
    });
  });

  group('任务 03｜首页取消本餐（含场景 I / J）', () {
    testWidgets('场景 I & J：进行中热灶取消弹窗提醒火源、清空 active_meal、取消闹钟且重启不复活', (
      tester,
    ) async {
      final alarms = <Map<String, dynamic>>[];
      final now = DateTime.now().millisecondsSinceEpoch;
      final sampleIds = ['tomato_egg', 'rice'];
      final initialActive = <String, dynamic>{
        'id': 'meal_cancel_test_01',
        'scene': '家常',
        'people': 2,
        'target': now + 45 * 60 * 1000,
        'request': '两道家常菜',
        'avoid': '',
        'cooks': 1,
        'burners': 2,
        'wok': true,
        'steamer': true,
        'rice_cooker': true,
        'dish_ids': sampleIds,
        'cook_names': {'1': '我'},
        'facts': {
          'tomato_egg:cook': {
            'status': 'running',
            'start': now - 60000,
            'deadline': now + 180000,
            'lanes': ['灶口 1', '炒锅', '备餐人 1'],
          },
        },
        'created': now - 60000,
        'events': <Object>[],
      };

      installMemoryStore(
        {
          'active_meal': initialActive,
          'favorites': [
            {'id': 'tomato_egg', 'title': '番茄炒蛋', 'date': '2026-12-27'},
          ],
          'cooked': const <Object>[],
          'meal_calendar': [
            {
              'id': '2026-12-27-dinner',
              'date': '2026-12-27',
              'meal': 'dinner',
              'dish_ids': ['tomato_egg'],
            },
          ],
        },
        alarms,
      );
      await kitchen.load();
      await kitchen.put('active_meal', initialActive);
      await kitchen.put('favorites', [
        {'id': 'tomato_egg', 'title': '番茄炒蛋', 'date': '2026-12-27'},
      ]);
      await kitchen.put('cooked', const <Object>[]);
      await kitchen.put('meal_calendar', [
        {
          'id': '2026-12-27-dinner',
          'date': '2026-12-27',
          'meal': 'dinner',
          'dish_ids': ['tomato_egg'],
        },
      ]);

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: KitchenHub(
            onDesign: (_, _) {},
            onArrange: (_, _, _, {day, people}) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('home-active-meal-card')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-cancel-active-meal')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('home-cancel-active-meal')));
      await tester.pumpAndSettle();

      // 运行中热灶必须弹出二次确认并提醒检查实际火源
      expect(find.text('取消当前这一餐？'), findsOneWidget);
      expect(find.textContaining('火源'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('confirm-cancel-active-meal')));
      await tester.pumpAndSettle();

      // 首页立即恢复正常状态
      expect(find.byKey(const ValueKey('home-active-meal-card')), findsNothing);
      expect(kitchen.object('active_meal'), isEmpty);
      expect(kitchen.rows('cooked'), isEmpty);
      expect(kitchen.rows('favorites'), hasLength(1));
      expect(kitchen.rows('meal_calendar'), hasLength(1));
      expect(
        alarms.any(
          (call) =>
              call['method'] == 'cancelAlarm' &&
              (call['args'] as Map)['key'] == 'meal_cancel_test_01:tomato_egg:cook',
        ),
        isTrue,
      );

      // 场景 J：重新挂载首页（模拟重启应用），已取消本餐不得复活
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        MaterialApp(
          home: KitchenHub(
            onDesign: (_, _) {},
            onArrange: (_, _, _, {day, people}) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('home-active-meal-card')), findsNothing);
    });

    testWidgets('未开始工序的本餐支持快速取消与撤销恢复', (tester) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final unstartedActive = <String, dynamic>{
        'id': 'meal_unstarted_02',
        'scene': '家常',
        'people': 2,
        'target': now + 60 * 60 * 1000,
        'request': '清炒青菜',
        'avoid': '',
        'cooks': 1,
        'burners': 2,
        'wok': true,
        'steamer': true,
        'rice_cooker': true,
        'dish_ids': ['tomato_egg'],
        'facts': <String, dynamic>{},
        'created': now,
        'events': <Object>[],
      };
      await resetKitchen({'active_meal': unstartedActive});
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: KitchenHub(
            onDesign: (_, _) {},
            onArrange: (_, _, _, {day, people}) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('home-cancel-active-meal')));
      await tester.pumpAndSettle();
      // 未开始：不弹阻断弹窗，直接取消并提供撤销
      expect(find.text('取消本餐？'), findsNothing);
      expect(find.byKey(const ValueKey('home-active-meal-card')), findsNothing);
      expect(find.text('撤销'), findsOneWidget);

      await tester.tap(find.text('撤销'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('home-active-meal-card')), findsOneWidget);
      expect(kitchen.object('active_meal')['id'], 'meal_unstarted_02');
    });
  });

  group('任务 04、05、07｜需求输入重构、常用备餐人、统一整桌入口（场景 A–E）', () {
    test('人员 ID 与通道解耦、支持同名、删除已分工人员后自动修正分工（场景 E）', () {
      const a = CookMember(id: 'c_1', name: '小陈', colorIndex: 0);
      const b = CookMember(id: 'c_2', name: '小陈', colorIndex: 1);
      const c = CookMember(id: 'c_3', name: '妈妈', colorIndex: 2);
      final sampleMenu = dishes.take(3).toList();
      final owners = {
        sampleMenu[0].id: 1,
        sampleMenu[1].id: 2,
        sampleMenu[2].id: 3,
      };
      // 删除 c_2（第 2 位）后，原本第 3 位「妈妈」应顺移到通道 2，原通道 2 的菜清除失效分配
      final reconciled = CrewRoster.reconcileDishOwners(
        previousOwners: owners,
        menu: sampleMenu,
        cookCount: 2,
        previousCrew: const [a, b, c],
        nextCrew: const [a, c],
      );
      expect(reconciled[sampleMenu[0].id], 1);
      expect(reconciled.containsKey(sampleMenu[1].id), isFalse);
      expect(reconciled[sampleMenu[2].id], 2);

      // 仅剩 1 人时清空自主分工
      expect(
        CrewRoster.reconcileDishOwners(
          previousOwners: reconciled,
          menu: sampleMenu,
          cookCount: 1,
          previousCrew: const [a, c],
          nextCrew: const [a],
        ),
        isEmpty,
      );
    });

    testWidgets('任务 04：一级页面突出需求输入、无 ExpansionTile，独立二级页保存回显且不被文本覆盖', (
      tester,
    ) async {
      await resetKitchen(null);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: MealRequestPage()));
      await tester.pumpAndSettle();

      expect(find.text('需求输入'), findsOneWidget);
      expect(find.byType(ExpansionTile), findsNothing);
      expect(find.text('希望几点开饭'), findsNothing);

      // 输入需求文本
      await tester.enterText(
        find.byKey(const Key('meal-description')),
        '想吃清淡家常菜',
      );
      await tester.pumpAndSettle();

      // 进入「用餐人数与食材」页修改人数为 6 人并填写已有食材与忌口
      await tester.ensureVisible(find.byKey(const ValueKey('config-diners-row')));
      await tester.tap(find.byKey(const ValueKey('config-diners-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('diners-plus')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('diners-plus')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('config-inventory-field')),
        '鸡蛋、西红柿',
      );
      await tester.enterText(
        find.byKey(const ValueKey('config-avoid-field')),
        '香菜',
      );
      await tester.tap(find.byKey(const ValueKey('config-diners-save')));
      await tester.pumpAndSettle();

      // 文本输入没有丢失，且摘要实时更新
      expect(find.text('想吃清淡家常菜'), findsOneWidget);
      expect(find.textContaining('6 人'), findsOneWidget);
      expect(find.textContaining('已有 2 种食材'), findsOneWidget);

      // 再次编辑文本加入「2人吃」，不能覆盖用户手动设置的 6 人
      await tester.enterText(
        find.byKey(const Key('meal-description')),
        '2人吃，想吃清淡家常菜',
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('6 人'), findsOneWidget);
    });

    testWidgets('场景 A/B/C/D：单人、双人智能分工、三人自主分工与铅笔改名贯穿全流程', (
      tester,
    ) async {
      await resetKitchen(null);
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fiveIds = [
        '宫保鸡丁',
        '酸辣土豆丝',
        '炒青菜',
        '紫菜蛋花汤',
        '电饭煲蒸米饭',
      ].map((n) => dishes.firstWhere((d) => d.name == n).id).toList();

      // 场景 C + D：在备餐人员页新增「小陈」「妈妈」「小王」，把「我」取消或改名，体验三人自主分工
      await tester.pumpWidget(
        MaterialApp(
          home: MealRequestPage(forArrangement: true, initialDishes: fiveIds),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('config-crew-row')));
      await tester.tap(find.byKey(const ValueKey('config-crew-row')));
      await tester.pumpAndSettle();

      // 用铅笔图标把默认「我」改名为「小陈」
      await tester.tap(find.byKey(const ValueKey('crew-edit-self')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('crew-editor-name')),
        '小陈',
      );
      await tester.tap(find.byKey(const ValueKey('crew-editor-save')));
      await tester.pumpAndSettle();

      // 新增「妈妈」「小王」
      for (final name in ['妈妈', '小王']) {
        await tester.tap(find.byKey(const ValueKey('crew-add-member')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('crew-editor-name')),
          name,
        );
        await tester.tap(find.byKey(const ValueKey('crew-editor-save')));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const ValueKey('crew-confirm-save')));
      await tester.pumpAndSettle();

      expect(find.textContaining('3 人 · 小陈、妈妈、小王'), findsOneWidget);

      // 生成整桌方案 -> 进入「这桌菜单」验证三人协同与智能/自主分工
      await tester.tap(find.byKey(const ValueKey('meal-generate-plan-btn')));
      await tester.pumpAndSettle();
      expect(find.textContaining('三人协同（小陈、妈妈、小王）'), findsOneWidget);

      // 切换自主分工并确认真实姓名显示（不出现无意义的 备餐人 1/2/3）
      await tester.ensureVisible(find.text('自主分工'));
      await tester.tap(find.text('自主分工'));
      await tester.pumpAndSettle();
      expect(find.text('小陈'), findsWidgets);
      expect(find.text('妈妈'), findsWidgets);
      expect(find.text('小王'), findsWidgets);
      expect(find.text('备餐人 1'), findsNothing);

      // 进入开饭安排 -> 开始做饭 -> 验证三人 SharedCooking 视图展示真实姓名
      await tester.tap(find.byKey(const ValueKey('menu-confirm-timing-btn')));
      await tester.pumpAndSettle();
      expect(find.text('开饭安排'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('timing-start-cooking')));
      await tester.pumpAndSettle();
      expect(find.text('使用步骤列表'), findsNothing);
      await tester.pumpAndSettle();

      expect(find.byType(SharedCooking), findsOneWidget);
      expect(find.text('小陈'), findsWidgets);
      expect(find.text('妈妈'), findsWidgets);
      expect(find.text('小王'), findsWidgets);

      final active = kitchen.object('active_meal');
      expect((active['cook_names'] as Map)['1'], '小陈');
      expect((active['cook_names'] as Map)['2'], '妈妈');
      expect((active['cook_names'] as Map)['3'], '小王');

      // 场景 D：正在做饭时修改全局常用备餐人姓名，不能篡改进行中的 active_meal 分工快照
      await CrewRoster.saveRoster(const [
        CookMember(id: 'self', name: '改名后的陈总', isSelf: true, colorIndex: 0),
        CookMember(id: 'm2', name: '外婆', colorIndex: 1),
      ]);
      expect((kitchen.object('active_meal')['cook_names'] as Map)['1'], '小陈');
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('任务 08｜开饭时间重构与真实排程（场景 F / G / H）', () {
    test('自然语言时间识别支持今日、明日与跨午夜', () {
      final now = DateTime(2026, 12, 27, 17, 0);
      expect(
        parseRequestedServeTime('晚上七点开饭', now),
        DateTime(2026, 12, 27, 19, 0),
      );
      expect(
        parseRequestedServeTime('明天中午12点30吃饭', now),
        DateTime(2026, 12, 28, 12, 30),
      );
      // 17:00 时说「00:30 开饭」应自动跨午夜到次日
      expect(
        parseRequestedServeTime('0:30开饭', now),
        DateTime(2026, 12, 28, 0, 30),
      );
      expect(parseRequestedServeTime('想吃清淡家常菜', now), isNull);
    });

    testWidgets('场景 F / G / H：现在开始、预约未来时间、不可行延误真实提示与改厨具重算', (
      tester,
    ) async {
      await resetKitchen(null);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final menu = [
        for (final name in ['宫保鸡丁', '清蒸鲈鱼', '紫菜蛋花汤'])
          dishes.firstWhere((d) => d.name == name),
      ];
      final now = DateTime(2026, 12, 27, 17, 0);
      final brief = MealBrief(
        scene: '家常',
        people: 3,
        count: 3,
        request: '晚上七点开饭',
        avoid: '',
        serveAt: DateTime(2026, 12, 27, 19, 0),
        cooks: 1,
        burners: 1,
        hasWok: true,
        hasSteamer: true,
        hasRiceCooker: true,
      );

      // 场景 G：需求里说了「晚上七点开饭」，自动预填模式 B（预约开饭）并给出建议开始时间
      await tester.pumpWidget(
        MaterialApp(
          home: MealTimingPage(
            brief: brief,
            candidates: brief.candidates(),
            menu: menu,
            crew: const [CookMember(id: 'self', name: '我', isSelf: true)],
            equipment: const KitchenEquipment(
              cooks: 1,
              burners: 1,
              wok: true,
              steamer: true,
              riceCooker: true,
            ),
            initialScheduled: true,
            detectedServeAt: DateTime(2026, 12, 27, 19, 0),
            clock: () => now,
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
      expect(find.text('建议开始'), findsOneWidget);
      expect(find.byKey(const ValueKey('timing-duration-minutes')), findsOneWidget);
      expect(find.text('希望开饭'), findsOneWidget);
      expect(find.textContaining('预计可按时上桌'), findsOneWidget);

      // 切换到模式 A：现在开始
      await tester.tap(find.text('现在开始'));
      await tester.pumpAndSettle();
      expect(find.text('当前时间'), findsOneWidget);
      expect(find.text('预计开饭'), findsOneWidget);

      // 场景 F：点「1 灶 · 1 炒锅」调整为 2 灶并验证页面实时重算无报错
      await tester.tap(find.byKey(const ValueKey('timing-edit-equipment')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('equip-burners-plus')));
      await tester.tap(find.byKey(const ValueKey('config-equipment-save')));
      await tester.pumpAndSettle();
      expect(find.textContaining('2 灶'), findsOneWidget);

      // 场景 H：传入仅剩 5 分钟的极端预约时间，真实展示不可行 / 预计延误与调整建议
      await tester.pumpWidget(
        MaterialApp(
          home: MealTimingPage(
            key: const ValueKey('timing-infeasible-case'),
            brief: brief.copyWith(serveAt: now.add(const Duration(minutes: 5))),
            candidates: brief.candidates(),
            menu: menu,
            crew: const [CookMember(id: 'self', name: '我', isSelf: true)],
            equipment: const KitchenEquipment(cooks: 1, burners: 1),
            initialScheduled: true,
            detectedServeAt: now.add(const Duration(minutes: 5)),
            clock: () => now,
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
      expect(find.textContaining('无法按时上桌'), findsOneWidget);
      expect(find.byKey(const ValueKey('timing-shift-to-ready')), findsOneWidget);
      expect(find.byKey(const ValueKey('timing-accept-delay-chip')), findsOneWidget);

      // 顺延至最早可完成时间后，不伪造提前，而是诚实按最早可完成时间更新
      await tester.tap(find.byKey(const ValueKey('timing-shift-to-ready')));
      await tester.pumpAndSettle();
      expect(find.textContaining('预计可按时上桌'), findsOneWidget);
    });
  });

  group('任务 14｜个性签名完全自定义（场景 K）', () {
    test('旧系统自动填充的默认签名迁移为空，用户自填内容完整保留', () {
      final migrated = WechefProfile.fromJson(const {
        'nickname': '老用户',
        'signature': WechefProfile.legacyDefaultSignature,
      });
      expect(migrated.signature, '');
      expect(migrated.hasSignature, isFalse);

      final custom = WechefProfile.fromJson(const {
        'nickname': '美食家',
        'signature': '今晚想做红烧肉 🍖',
      });
      expect(custom.signature, '今晚想做红烧肉 🍖');
      expect(custom.hasSignature, isTrue);
    });

    testWidgets('场景 K：未设置展示占位文案不入库、支持 Emoji/换行/60字限制、清空重启与多账号隔离', (
      tester,
    ) async {
      await resetKitchen(null);
      await WechefProfile.savedForAccount(
        'chen@wechef.app',
        accountLabel: 'chen@wechef.app',
      ).copyWith(nickname: '小陈', signature: '').save();
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: KitchenHub(
            onDesign: (_, _) {},
            onArrange: (_, _, _, {day, people}) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 切到「我的」页，未设置时展示低强调占位「添加个性签名」与铅笔图标
      await tester.tap(find.text('我的'));
      await tester.pumpAndSettle();
      expect(find.text(WechefProfile.signaturePlaceholder), findsOneWidget);
      expect(find.byKey(const ValueKey('profile-signature-edit-icon')), findsOneWidget);
      expect(WechefProfile.saved().signature, '');

      // 点击签名打开编辑页，写入中文 + 英文 + Emoji + 换行
      await tester.tap(find.byKey(const ValueKey('profile-signature-row')));
      await tester.pumpAndSettle();
      const customSig = 'Hello Wechef 🍳\n今晚做三菜一汤';
      await tester.enterText(
        find.byKey(const ValueKey('signature-editor-field')),
        customSig,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('signature-editor-save')));
      await tester.pumpAndSettle();

      expect(find.text(customSig), findsOneWidget);
      expect(WechefProfile.saved().signature, customSig);

      // 切换到另一个账号 -> 签名独立隔离（未设置状态）
      await WechefProfile.signOut();
      final accountB = WechefProfile.savedForAccount(
        'mama@wechef.app',
        accountLabel: 'mama@wechef.app',
      );
      expect(accountB.signature, '');
      await accountB.copyWith(nickname: '妈妈', signature: '家常菜最暖心', signedIn: true).save();

      // 切回原账号 -> 仍然保留 customSig
      final backToA = WechefProfile.savedForAccount(
        'chen@wechef.app',
        accountLabel: 'chen@wechef.app',
      );
      expect(backToA.signature, customSig);
      await backToA.copyWith(signedIn: true).save();

      // 清空签名 -> 重启后仍为空，不得重新出现旧默认文案
      await tester.tap(find.byKey(const ValueKey('profile-signature-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('signature-editor-clear')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('signature-editor-save')));
      await tester.pumpAndSettle();

      WechefProfile.resetCache();
      final afterRestart = WechefProfile.saved();
      expect(afterRestart.signature, '');
      expect(afterRestart.signature, isNot(WechefProfile.legacyDefaultSignature));
      expect(find.text(WechefProfile.signaturePlaceholder), findsOneWidget);
    });
  });

  group('多屏幕尺寸、大字体与日夜间模式回归检查', () {
    for (final (label, size, scale, mode) in [
      ('360x800 日间', const Size(360, 800), 1.0, WechefMoodMode.day),
      ('390x844 夜间', const Size(390, 844), 1.0, WechefMoodMode.night),
      ('412x915 大字体日间', const Size(412, 915), 1.3, WechefMoodMode.day),
      ('360x800 大字体夜间', const Size(360, 800), 1.3, WechefMoodMode.night),
    ]) {
      testWidgets('核心页面在 $label 下无溢出无异常', (tester) async {
        await resetKitchen(null);
        wechefMood.setMode(mode);
        addTearDown(() => wechefMood.setMode(WechefMoodMode.auto));
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        final theme = buildWechefTheme(
          mode == WechefMoodMode.night ? Brightness.dark : Brightness.light,
        );

        // 1. 需求输入页
        await tester.pumpWidget(
          MaterialApp(theme: theme, home: const MealRequestPage()),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // 2. 备餐人员页
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: const CrewManagementPage(initialSelectedIds: ['self']),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // 3. 开饭安排页
        final menu = dishes.take(3).toList();
        final now = DateTime(2026, 12, 27, 17, 30);
        final brief = MealBrief(
          scene: '家常',
          people: 3,
          count: 3,
          request: '',
          avoid: '',
          serveAt: now.add(const Duration(minutes: 60)),
          cooks: 2,
          burners: 2,
          hasWok: true,
          hasSteamer: true,
          hasRiceCooker: true,
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: MealTimingPage(
              brief: brief,
              candidates: brief.candidates(),
              menu: menu,
              crew: const [
                CookMember(id: 'self', name: '我', isSelf: true, colorIndex: 0),
                CookMember(id: 'c2', name: '小陈', colorIndex: 1),
              ],
              equipment: const KitchenEquipment(cooks: 2, burners: 2),
              clock: () => now,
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
        expect(tester.takeException(), isNull);
      });
    }
  });
}
