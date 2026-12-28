import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zhiwei_kitchen/cooking_session.dart';
import 'package:zhiwei_kitchen/kitchen_store.dart';
import 'package:zhiwei_kitchen/main.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';
import 'package:zhiwei_kitchen/staple_recipes.dart';
import 'package:zhiwei_kitchen/table_cooking.dart';
import 'package:zhiwei_kitchen/wechef_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<Dish> catalog;
  late Map<String, Dish> byId;

  setUpAll(() {
    catalog = readRecipeData(
      File('assets/desktop/recipe_library.json').readAsStringSync(),
      localization: File(
        'assets/desktop/recipe_localizations.json',
      ).readAsStringSync(),
    );
    installRecipeData([], published: catalog);
    byId = {for (final d in catalog) d.id: d};
  });

  tearDownAll(() => installRecipeData(const []));

  group('主食分类与桌面角色统一', () {
    test('带主食标签但 kind 非主食的菜统一归主食角色与对应子类型', () {
      expect(byId['htc_8ad51751e8b63ae205']!.tableRole, TableRole.staple); // 小米粥
      expect(byId['htc_8ad51751e8b63ae205']!.stapleType, StapleType.congee);
      expect(byId['htc_853f4dcc16af4157d1']!.tableRole, TableRole.staple); // 水煮玉米
      expect(byId['htc_853f4dcc16af4157d1']!.stapleType, StapleType.coarse);
      expect(byId['htc_35820a0555d3e6826f']!.tableRole, TableRole.staple); // 蒸花卷
      expect(byId['htc_35820a0555d3e6826f']!.stapleType, StapleType.dough);
      expect(byId['htc_6bb8f801a8b8e8c2f2']!.tableRole, TableRole.staple); // 手抓饼
      expect(byId['htc_6bb8f801a8b8e8c2f2']!.stapleType, StapleType.dough);

      final nonStaple = catalog.firstWhere((d) => d.category == '荤菜');
      expect(nonStaple.stapleType, isNull);

      final catStaples = catalog.where((d) => d.category == '主食');
      expect(catStaples, hasLength(122));
      for (final d in catStaples) {
        expect(d.stapleType, isNotNull, reason: d.name);
        expect(d.stapleType, isNot(StapleType.none));
        expect(d.tableRole, TableRole.staple, reason: d.name);
      }
    });

    test('不要主食能拦住小米粥/手抓饼，手动保留菜仍尊重', () {
      final brief = MealBrief(
        scene: '家常', people: 2, count: 3, serveAt: DateTime(2026, 12, 28, 19),
        request: '两个人，不要主食', avoid: '',
        cooks: 1, burners: 1, hasWok: true, hasSteamer: true, hasRiceCooker: true,
      );
      expect(brief.skipStaple, isTrue);
      expect(brief.allowsIngredients(byId['htc_8ad51751e8b63ae205']!), isFalse);
      expect(brief.allowsIngredients(byId['htc_6bb8f801a8b8e8c2f2']!), isFalse);
      final menu = chooseMenu(brief, brief.candidates());
      expect(menu, hasLength(3));
      expect(menu.every((d) => d.tableRole != TableRole.staple), isTrue);

      final lockedBrief = brief.copyWith(
        stapleType: StapleType.none,
        locked: {'htc_8ad51751e8b63ae205'},
      );
      expect(
        lockedBrief.allowsIngredients(byId['htc_8ad51751e8b63ae205']!),
        isTrue,
      );
      final lockedMenu = chooseMenu(lockedBrief, lockedBrief.candidates());
      expect(
        lockedMenu.map((d) => d.id),
        contains('htc_8ad51751e8b63ae205'),
      );
    });

    test('复合主食识别区分纯主食与带肉菜主食', () {
      expect(byId['htc_cf3dabc066de2aa054']!.isCompositeStaple, isFalse); // 电饭煲蒸米饭
      expect(byId['htc_8ad51751e8b63ae205']!.isCompositeStaple, isFalse); // 小米粥
      expect(byId['htc_0e9866e5643e6ccd31']!.isCompositeStaple, isTrue); // 蛋炒饭
      expect(byId['htc_d916492c172d5d9ae5']!.isCompositeStaple, isTrue); // 炸酱面
      expect(byId['wk_16303117620f9519']!.isCompositeStaple, isTrue); // 酸菜猪肉饺子
    });
  });

  group('白名单与工序覆盖', () {
    test('5 类白名单非空，类型与标签一致，极端耗时菜不在白名单', () {
      for (final type in stapleFoodWireValues) {
        final st = StapleType.fromWire(type)!;
        final ids = autoStapleWhitelistIds[st]!;
        expect(ids.length, greaterThanOrEqualTo(2), reason: type);
        for (final id in ids) {
          final dish = recipeById(id);
          expect(dish, isNotNull, reason: '$id 不在可用目录中');
          expect(dish!.stapleType, st, reason: dish.name);
          expect(dish.isAutoStapleWhitelisted, isTrue, reason: dish.name);
          expect(dish.estimatedMinutes, lessThanOrEqualTo(60), reason: dish.name);
        }
      }
      // 披萨饼皮（819 分钟）不进入自动面点白名单
      expect(byId['htc_2eb4a45a2e3ddd82b2']!.isAutoStapleWhitelisted, isFalse);
      expect(byId['htc_2eb4a45a2e3ddd82b2']!.stapleType, StapleType.dough);
    });

    test('23 道覆盖工序全部通过接力与结构校验，煮面煮粥不占 wok', () {
      expect(curatedStapleOverrideIds, hasLength(23));
      for (final id in curatedStapleOverrideIds) {
        expect(validateCuratedStapleSpec(id), isEmpty, reason: id);
      }
      // 这些纯煮/蒸主食不应绑定炒锅 wok，避免无炒锅用户或单炒锅家庭被抢锅。
      for (final id in const [
        'htc_920d017802b3b131e2', // 汤面
        'wk_0253ad72e1f6cf6c', // 阳春面
        'htc_c638d9f85df8f09cf2', // 酱拌荞麦面
        'htc_196eab378a75e74f31', // 米粥
        'htc_8ad51751e8b63ae205', // 小米粥
        'htc_853f4dcc16af4157d1', // 水煮玉米
        'htc_35820a0555d3e6826f', // 蒸花卷（用蒸锅）
      ]) {
        final dish = byId[id]!;
        expect(
          dish.steps.any((s) => s.needs.contains('wok')),
          isFalse,
          reason: dish.name,
        );
      }

      // 无炒锅但有灶口和蒸锅时，上述煮蒸主食依然进入本地候选。
      final noWokBrief = MealBrief(
        scene: '家常', people: 2, count: 2, serveAt: DateTime(2026, 12, 28, 19),
        request: '', avoid: '',
        cooks: 1, burners: 1, hasWok: false, hasSteamer: true, hasRiceCooker: true,
      );
      final candidates = noWokBrief.candidates();
      expect(
        candidates.map((d) => d.id),
        containsAll([
          'htc_920d017802b3b131e2',
          'htc_8ad51751e8b63ae205',
          'htc_853f4dcc16af4157d1',
          'htc_35820a0555d3e6826f',
        ]),
      );
    });
  });

  group('独立主食配额与 chooseMenu', () {
    MealBrief makeBrief(StapleType? st, {int count = 2, Set<String> locked = const {}}) =>
        MealBrief(
          scene: '家常', people: 2, count: count, stapleType: st,
          serveAt: DateTime(2026, 12, 28, 19),
          request: '', avoid: '',
          cooks: 1, burners: 2, hasWok: true, hasSteamer: true, hasRiceCooker: true,
          locked: locked,
        );

    test('5 类主食各自独立配 1 份不占菜数，结果符合校验器', () {
      for (final st in StapleType.values.where((t) => t != StapleType.none)) {
        final brief = makeBrief(st, count: 3);
        final menu = chooseMenu(brief, brief.candidates());
        expect(menu, hasLength(4), reason: st.wire);
        expect(
          menu.where((d) => d.tableRole != TableRole.staple),
          hasLength(3),
        );
        final staples = menu.where((d) => d.tableRole == TableRole.staple).toList();
        expect(staples, hasLength(1));
        expect(staples.single.stapleType, st);
        expect(staples.single.isAutoStapleWhitelisted, isTrue);
        expect(isValidStaplePlanMenu(brief, menu, fixedNonStapleCount: 3), isTrue);

        // 换一桌排除当前非锁定菜后仍能给出同类型另一份主食
        final currentIds = menu.map((d) => d.id).toSet();
        final nextChoices = brief
            .candidates()
            .where((d) => !currentIds.contains(d.id))
            .toList();
        final nextMenu = chooseMenu(brief, nextChoices);
        expect(nextMenu, hasLength(4), reason: '${st.wire} reroll');
        expect(
          nextMenu.any(
            (d) => d.tableRole == TableRole.staple && d.stapleType == st,
          ),
          isTrue,
        );
      }
    });

    test('已手动锁定其他类型主食时尊重锁定且不额外强加米饭', () {
      // 锁定酸菜猪肉饺子，但主食选择器是米饭
      final brief = makeBrief(
        StapleType.rice,
        count: 2,
        locked: {'wk_16303117620f9519'},
      );
      final menu = chooseMenu(brief, brief.candidates());
      expect(menu.map((d) => d.id), contains('wk_16303117620f9519'));
      expect(menu.where((d) => d.tableRole != TableRole.staple), hasLength(2));
      expect(menu.where((d) => d.tableRole == TableRole.staple), hasLength(1));
      expect(isValidStaplePlanMenu(brief, menu, fixedNonStapleCount: 2), isTrue);
    });

    test('未指定 stapleType（null）保持旧版总菜数语义', () {
      final brief = makeBrief(null, count: 3);
      final menu = chooseMenu(brief, brief.candidates());
      expect(menu, hasLength(3));
    });

    test('buildMenuProposalBody 携带 staple_type 与独立菜数口径', () {
      final brief = makeBrief(StapleType.noodle, count: 3);
      final body = buildMenuProposalBody(
        brief,
        brief.candidates(),
        fixedCount: 3,
        now: DateTime(2026, 12, 28, 12),
      );
      final meal = body['meal']! as Map<String, Object>;
      expect(meal['staple_type'], 'noodle');
      expect(meal['dish_count'], 3);
      expect(meal['skip_staple'], isFalse);
      expect(body['mode'], 'catalog');
    });

    test('parseStapleTypeFromText 覆盖常见表达与否定表达', () {
      expect(parseStapleTypeFromText('今天想吃面'), StapleType.noodle);
      expect(parseStapleTypeFromText('今晚吃面条吧'), StapleType.noodle);
      expect(parseStapleTypeFromText('来碗小米粥'), StapleType.congee);
      expect(parseStapleTypeFromText('想吃饺子'), StapleType.dough);
      expect(parseStapleTypeFromText('吃点杂粮或蒸玉米'), StapleType.coarse);
      expect(parseStapleTypeFromText('不喝玉米排骨汤',), isNull);
      expect(parseStapleTypeFromText('不要主食'), StapleType.none);
      expect(parseStapleTypeFromText('不吃面，想吃米饭'), StapleType.rice);
      expect(parseStapleTypeFromText('不想吃面'), isNull);
      expect(parseStapleTypeFromText('三个人吃，清淡一点'), isNull);
    });
  });

  group('非米饭主食并行接力', () {
    test('小米粥、蒸花卷、水煮玉米图均有一键自动计时接力且不占双手', () {
      final now = DateTime(2026, 12, 28, 18, 0);
      for (final id in const [
        'htc_8ad51751e8b63ae205', // 小米粥
        'htc_35820a0555d3e6826f', // 蒸花卷
        'htc_853f4dcc16af4157d1', // 水煮玉米
        'htc_c638d9f85df8f09cf2', // 酱拌荞麦面
      ]) {
        final dish = byId[id]!;
        final brief = MealBrief(
          scene: '家常', people: 2, count: 1, stapleType: dish.stapleType,
          serveAt: now.add(const Duration(hours: 1)), request: '', avoid: '',
          cooks: 1, burners: 1, hasWok: true, hasSteamer: true, hasRiceCooker: true,
        );
        final graph = buildTableCooking(brief, [dish], const {});
        final handoffs = graph.timerAfter.keys
            .map((tid) => graph.tasks.firstWhere((t) => t.id == tid))
            .where((t) => canAutoHandoffOnStart(t, graph))
            .toList();
        expect(handoffs, isNotEmpty, reason: '${dish.name} 应存在可一键接力的启动步');
        final timer = graph.tasks.firstWhere(
          (t) => t.id == graph.timerAfter[handoffs.first.id],
        );
        expect(needsCook(timer.recipe), isFalse);
        expect(timer.recipe.needs, contains('burner'));
        expect(timer.recipe.needs, isNot(contains('wok')));

        final plan = planTableForServing(brief, [dish], availableFrom: now);
        expect(plan.steps, isNotEmpty);
      }
    });

    testWidgets('真实 CookingPage：小米粥启动后一键接力占用灶口、释放双手立即可做下一步', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var lastWrittenMeal = <String, dynamic>{};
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
      addTearDown(() => messenger.setMockMethodCallHandler(kitchenDevice, null));

      final porridge = byId['htc_8ad51751e8b63ae205']!; // 小米粥
      final noodle = byId['htc_49e4e1e85bbfe8f859']!; // 西红柿鸡蛋挂面
      final menu = [porridge, noodle];
      final now = DateTime(2026, 12, 28, 18, 30);
      final brief = MealBrief(
        scene: '家常', people: 2, count: 1, stapleType: StapleType.congee,
        serveAt: now.add(const Duration(minutes: 60)), request: '', avoid: '',
        cooks: 1, burners: 1, hasWok: true, hasSteamer: true, hasRiceCooker: true,
      );
      final graph = buildTableCooking(brief, menu, const {});
      final plan = planTableStartingNow(brief, menu, availableFrom: now);
      final data = <String, dynamic>{
        'id': 'congee-parallel-test',
        'scene': brief.scene, 'people': brief.people,
        'target': brief.serveAt.millisecondsSinceEpoch,
        'request': '', 'avoid': '',
        'cooks': 1, 'burners': 1, 'wok': true, 'steamer': true, 'rice_cooker': true,
        'dish_ids': menu.map((d) => d.id).toList(),
        'task_graph': graph.toJson(),
        'preview_windows': encodePreviewWindows(plan.begin, plan.steps),
        'facts': <String, dynamic>{},
        'events': <Object>[],
      };

      await tester.pumpWidget(MaterialApp(home: CookingPage(data: data, clock: () => now)));
      await tester.pumpAndSettle();

      Map facts() => lastWrittenMeal['facts'] as Map? ?? data['facts'] as Map;
      Finder actBtn() => find.byKey(const ValueKey('team-act-1'));
      FilledButton btn() => tester.widget<FilledButton>(actBtn());
      Future<void> tapMain() async {
        await tester.ensureVisible(actBtn());
        await tester.tap(actBtn());
        await tester.pumpAndSettle();
      }

      // 推进到出现小米粥的“开始并自动计时”按钮（期间可先做备菜步骤）
      var foundStartup = false;
      for (var i = 0; i < 12 && !foundStartup; i++) {
        final label = find.descendant(of: actBtn(), matching: find.text('开始并自动计时'));
        if (label.evaluate().isNotEmpty) {
          foundStartup = true;
          break;
        }
        if (btn().onPressed == null) break;
        await tapMain();
      }
      expect(foundStartup, isTrue, reason: '面板应推进到小米粥烧沸调小火一键接力步骤');

      await tapMain(); // 按一次：启动步完成，灶口煮粥计时开始

      // 找到正在运行的灶口计时（不含备餐人 1）
      final runningTimers = facts().entries
          .where((e) => e.value is Map && e.value['status'] == 'running')
          .map((e) => Map<String, dynamic>.from(e.value as Map))
          .toList();
      final burnerTimers = runningTimers.where(
        (f) => (f['lanes'] as List).contains('灶口 1'),
      ).toList();
      expect(burnerTimers, hasLength(1), reason: '灶口 1 应被后台煮粥计时占用');
      final timerLanes = (burnerTimers.single['lanes'] as List).cast<String>();
      expect(timerLanes, contains('灶口 1'));
      expect(timerLanes, isNot(contains('备餐人 1')), reason: '煮粥后台计时不应占双手');
      expect(find.byKey(const ValueKey('running-timer-strip-1')), findsOneWidget);

      // 双手已释放：面板主按钮立刻是可开始的下一步，且按下后能正常开始动手工序。
      expect(btn().onPressed, isNotNull);
      final beforeCount = facts().length;
      await tapMain();
      expect(facts().length, greaterThan(beforeCount), reason: '灶口煮粥期间应能立即开始下一步操作');
    });
  });

  group('主食选择器 UI 与手动优先级', () {
    testWidgets('默认米饭，未手动点过时跟随文本，手动点过后不被文本覆盖', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(kitchenDevice, (call) async {
        if (call.method == 'read') return '{}';
        if (call.method == 'write') return true;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(kitchenDevice, null));

      await tester.pumpWidget(MaterialApp(
        theme: buildWechefTheme(Brightness.light),
        home: MealRequestPage(clock: () => DateTime(2026, 12, 28, 12)),
      ));
      await tester.pumpAndSettle();

      ChoiceChip chip(String wire) => tester.widget<ChoiceChip>(
        find.byKey(ValueKey('staple-chip-$wire')),
      );

      expect(find.byKey(const ValueKey('meal-staple-selector')), findsOneWidget);
      expect(chip('rice').selected, isTrue, reason: '默认主食必须是米饭');

      await tester.enterText(
        find.byKey(const Key('meal-description')),
        '两个人，今天想吃面',
      );
      await tester.pumpAndSettle();
      expect(chip('noodle').selected, isTrue, reason: '未手动改过时应跟随文本切换到面条');
      expect(chip('rice').selected, isFalse);

      // 手动点击“不要主食”
      final noneFinder = find.byKey(const ValueKey('staple-chip-none'));
      await tester.ensureVisible(noneFinder);
      await tester.tap(noneFinder);
      await tester.pumpAndSettle();
      expect(chip('none').selected, isTrue);

      // 再修改文本为想吃饺子，手动选择仍然优先
      await tester.enterText(
        find.byKey(const Key('meal-description')),
        '想吃饺子',
      );
      await tester.pumpAndSettle();
      expect(chip('none').selected, isTrue, reason: '手动点过选择器后文本不应覆盖按钮选择');
      expect(chip('dough').selected, isFalse);
    });
  });
}
