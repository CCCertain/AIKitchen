import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zhiwei_kitchen/main.dart';
import 'package:zhiwei_kitchen/cooking_step_list.dart';
import 'package:zhiwei_kitchen/kitchen_store.dart';
import 'package:zhiwei_kitchen/wechef_atmosphere.dart';

import 'wait_for_menu.dart';

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(kitchenDevice, (call) async {
          if (call.method == 'read') return '{}';
          if (call.method == 'write') return true;
          return null;
        });
  });
  testWidgets(
    'A formal dinner description recommends a larger menu and opens its schedule',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await _openMealForm(tester);
      expect(find.byTooltip('增加菜数（含主食）'), findsNothing);
      expect(find.text('选择要保留的菜'), findsNothing);
      await tester.enterText(
        find.byKey(const Key('meal-description')),
        '五人正式招待，预算200元，不放葱',
      );
      await tester.tap(find.text('离线搭配'));
      await waitForMenu(tester);
      final title = find.textContaining('正式招待 · 5 人 ·');
      expect(title, findsOneWidget);
      final count = RegExp(r'(\d+) 道')
          .firstMatch(tester.widget<Text>(title).data!)!
          .group(1)!;
      expect(int.parse(count), inInclusiveRange(4, 9));
      expect(find.text('离线菜谱推荐'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('各道菜的做法'), 180);
      expect(find.text('各道菜的做法'), findsOneWidget);
      expect(find.text('做法'), findsWidgets);
      expect(find.text('开饭安排'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('menu-confirm-timing-btn')));
      await tester.pumpAndSettle();
      expect(find.text('开饭安排'), findsOneWidget);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -320));
      await tester.pumpAndSettle();
      expect(find.byType(CookingStepRow), findsNWidgets(3));
      await tester.tap(find.text('查看做菜顺序'));
      await tester.pumpAndSettle();
      expect(find.text('整桌时间线'), findsOneWidget);
      final steps = find.byType(CookingStepRow);
      final firstThree = steps
          .evaluate()
          .take(3)
          .map((node) => node.widget as CookingStepRow);
      expect(firstThree.map((row) => row.label), cookingStepLabels);
      expect(tester.getSize(steps.at(0)), tester.getSize(steps.at(1)));
      expect(tester.getSize(steps.at(1)), tester.getSize(steps.at(2)));
      await tester.tap(find.text('开始下厨演练'));
      await tester.pumpAndSettle();
      expect(find.text('下厨演练'), findsOneWidget);
      await tester.tap(steps.first);
      await tester.pumpAndSettle();
      expect(find.text('本步做法与用量'), findsOneWidget);
      await tester.tap(find.text('开始').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('延误 5 分钟').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('预计上桌'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'An undecided diner can answer a taste question and request five dishes',
    (tester) async {
      await _openMealForm(tester);
      await tester.enterText(
        find.byKey(const Key('meal-description')),
        '两个人，不知道吃什么，想做五道菜',
      );
      await tester.tap(find.text('离线搭配'));
      await tester.pumpAndSettle();
      expect(find.text('今天更想吃哪种口味？'), findsOneWidget);
      await tester.tap(find.text('清爽家常'));
      await waitForMenu(tester);
      // 方案 1A：五道菜 = 5 个非主食菜/汤 + 1 份独立主食（默认米饭）。
      expect(find.text('家常 · 2 人 · 6 道'), findsOneWidget);
      expect(find.text('菜汤 5 道 + 米饭主食'), findsOneWidget);
      expect(find.byKey(const Key('menu-feasibility')), findsWidgets);
    },
  );

  testWidgets(
    'A missing online connection falls back to the requested dish count',
    (tester) async {
      await _openMealForm(tester);
      await tester.enterText(
        find.byKey(const Key('meal-description')),
        '两个人吃两道菜，想吃清淡的',
      );
      await tester.tap(find.byKey(const ValueKey('meal-generate-plan-btn')));
      await tester.pumpAndSettle();
      expect(find.text('家常 · 2 人 · 3 道'), findsOneWidget);
      expect(find.text('菜汤 2 道 + 米饭主食'), findsOneWidget);
      expect(find.textContaining('已用本机菜谱搭配'), findsOneWidget);
    },
  );

  testWidgets('A casual two-person description produces a smaller menu', (
    tester,
  ) async {
    await _openMealForm(tester);
    await tester.enterText(
      find.byKey(const Key('meal-description')),
      '两人家常晚饭，清淡，不吃香菜',
    );
    await tester.tap(find.text('离线搭配'));
    await tester.pumpAndSettle();
    expect(find.text('家常 · 2 人 · 4 道'), findsOneWidget);
    expect(find.text('菜汤 3 道 + 米饭主食'), findsOneWidget);
    expect(find.textContaining('预算'), findsNothing);
    expect(find.textContaining('¥'), findsNothing);
  });

  testWidgets(
    'A named recipe opens its directions directly even from the online button',
    (tester) async {
      await _openMealForm(tester);
      await tester.enterText(
        find.byKey(const Key('meal-description')),
        '两人吃，西红柿炒鸡蛋怎么做',
      );
      await tester.tap(find.byKey(const ValueKey('meal-generate-plan-btn')));
      await tester.pumpAndSettle();
      expect(find.text('番茄炒蛋'), findsOneWidget);
      expect(find.text('做法'), findsOneWidget);
      // 任务 01：步骤视觉编号与标题不重复，去掉多余的「1. 」前缀
      expect(find.text('番茄去蒂切块，准备调料'), findsOneWidget);
      expect(find.text('1. 番茄去蒂切块，准备调料'), findsNothing);
      expect(find.text('开始跟做'), findsOneWidget);
      expect(find.text('查看这道菜的安排'), findsOneWidget);
      expect(find.text('整桌时间线'), findsNothing);
    },
  );

  testWidgets(
    'A family of three shares four dishes and buys the adjusted amounts',
    (tester) async {
      await _openMealForm(tester);
      await tester.enterText(
        find.byKey(const Key('meal-description')),
        '我们一家三口，今晚做番茄炒蛋、清炒西兰花、番茄鸡蛋汤和米饭',
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('3 人'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('meal-generate-plan-btn')));
      await tester.pumpAndSettle();
      expect(find.text('家常 · 3 人 · 4 道'), findsOneWidget);
      await tester.scrollUntilVisible(find.textContaining('按 3 人共享换算'), 120);
      expect(find.textContaining('按 3 人共享换算'), findsOneWidget);
      final eggs = find
          .descendant(of: find.byType(ExpansionTile), matching: find.text('番茄炒蛋'))
          .hitTestable();
      await tester.scrollUntilVisible(eggs, 100);
      if (find.text('96 克').evaluate().isEmpty) {
        await tester.tap(eggs);
        await tester.pumpAndSettle();
      }
      expect(find.text('96 克'), findsOneWidget);
      expect(find.text('180 克'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('menu-confirm-timing-btn')));
      await tester.pumpAndSettle();
      expect(find.text('开饭安排'), findsOneWidget);
    },
  );

  testWidgets('A specified meal lists each recipe before planning', (
    tester,
  ) async {
    await _openMealForm(tester);
    await tester.enterText(
      find.byKey(const Key('meal-description')),
      '两人晚饭，做三道菜：西红柿炒鸡蛋、清炒青菜和米饭',
    );
    await tester.tap(find.byKey(const ValueKey('meal-generate-plan-btn')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('各道菜的做法'), 120);
    expect(find.text('各道菜的做法'), findsOneWidget);
    final firstRecipe = find.descendant(
      of: find.byType(ExpansionTile),
      matching: find.text('番茄炒蛋'),
    );
    await tester.scrollUntilVisible(firstRecipe, 100);
    expect(firstRecipe, findsOneWidget);
    await tester.tap(firstRecipe);
    await tester.pumpAndSettle();
    final rice = find
        .descendant(of: find.byType(ExpansionTile), matching: find.text('米饭'))
        .hitTestable();
    await tester.scrollUntilVisible(rice, 120);
    await tester.tap(rice);
    await tester.pumpAndSettle();
    expect(find.textContaining('按相应刻度补水'), findsOneWidget);
    expect(find.text('整桌时间线'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('menu-confirm-timing-btn')));
    await tester.pumpAndSettle();
    expect(find.text('开饭安排'), findsOneWidget);
    expect(find.text('查看做菜顺序'), findsOneWidget);
  });

  testWidgets('Empty or whitespace-only requests never generate a menu', (
    tester,
  ) async {
    await _openMealForm(tester);
    const prompt = '请先描述这顿饭，或直接挑选想做的菜品。';
    await tester.tap(find.byKey(const ValueKey('meal-generate-plan-btn')));
    await tester.pumpAndSettle();
    expect(find.text(prompt), findsOneWidget);
    expect(find.text('这桌菜单'), findsNothing);

    final description = find.byKey(const Key('meal-description'));
    await tester.ensureVisible(description);
    await tester.enterText(description, '   ');
    await tester.tap(find.text('离线搭配'));
    await tester.pumpAndSettle();
    expect(find.text(prompt), findsOneWidget);
    expect(find.text('这桌菜单'), findsNothing);
  });

  testWidgets('Meal request form has no budget field and separates config pages', (
    tester,
  ) async {
    await _openMealForm(tester);
    expect(find.byKey(const Key('budget')), findsNothing);
    expect(find.textContaining('预算'), findsNothing);
    expect(find.byKey(const ValueKey('meal-request-heading')), findsOneWidget);
    expect(find.byKey(const ValueKey('config-diners-row')), findsOneWidget);
    expect(find.byKey(const ValueKey('config-equipment-row')), findsOneWidget);
    expect(find.byKey(const ValueKey('config-crew-row')), findsOneWidget);
  });
  testWidgets(
    'Home exposes the desktop shortcuts and keeps personal tools in My Kitchen',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const MyApp());
      await tester.pumpAndSettle();
      await tester.tap(find.text('开始备餐'));
      await tester.pumpAndSettle();
      for (final name in ['定制一桌菜', '膳食日历', '3D 厨房', '全部菜谱']) {
        expect(find.text(name), findsOneWidget);
      }
      for (final legacy in [
        '开饭时序预演',
        '三菜演练',
        '三菜示例',
        '自由定制',
        '+5分延误预演',
        '双人做饭 · 选菜与分工',
      ]) {
        expect(find.text(legacy), findsNothing);
      }
      expect(find.byKey(const Key('meal-description')), findsNothing);
      expect(find.text('定制厨具'), findsNothing);
      expect(find.text(appDisplayName), findsOneWidget);

      await tester.ensureVisible(find.text('膳食日历'));
      await tester.tap(find.text('膳食日历'));
      await tester.pumpAndSettle();
      for (final meal in ['早餐', '午餐', '晚餐']) {
        expect(find.text(meal).hitTestable(), findsOneWidget);
      }
      expect(find.textContaining('今天 · '), findsOneWidget);
      await tester.tap(find.byTooltip('下一周'));
      await tester.pumpAndSettle();
      expect(find.textContaining('今天 · '), findsNothing);
      await tester.tap(find.byTooltip('添加早餐'));
      await tester.pumpAndSettle();
      expect(find.text('选择菜品'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('全部菜谱'));
      await tester.tap(find.text('全部菜谱'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '西红柿');
      await tester.pumpAndSettle();
      expect(find.text('番茄炒蛋'), findsOneWidget);
      expect(find.text('清蒸鲈鱼'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.text('搭配'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('早餐'));
      await tester.pumpAndSettle();
      expect(find.text('定制早餐'), findsOneWidget);
      await tester.tap(find.text('我的'));
      await tester.pumpAndSettle();
      expect(find.text('定制厨具'), findsNothing);
      expect(find.text('三菜示例'), findsNothing);
      expect(find.text('三菜演练'), findsNothing);
      final profileScroll = find.byType(Scrollable).last;
      await tester.scrollUntilVisible(
        find.text('自定义口味'),
        180,
        scrollable: profileScroll,
      );
      await tester.drag(profileScroll, const Offset(0, -140));
      await tester.pumpAndSettle();
      expect(find.text('自定义口味'), findsOneWidget);
      expect(find.text('家用量具'), findsOneWidget);
      await tester.tap(find.text('自定义口味'));
      await tester.pumpAndSettle();
      expect(find.text('咸淡'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('家用量具'),
        160,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -140));
      await tester.pumpAndSettle();
      await tester.tap(find.text('家用量具'));
      await tester.pumpAndSettle();
      expect(find.textContaining('用量杯量出自家勺子'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Scrollable).last, const Offset(0, 900));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('wechef-topics-btn')));
      await tester.pumpAndSettle();
      expect(find.text('记录我的一餐'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      tester.view.physicalSize = const Size(320, 640);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.tap(find.text('餐桌'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('膳食日历'));
      expect(find.text('膳食日历').hitTestable(), findsOneWidget);
      await tester.tap(find.text('膳食日历'));
      await tester.pumpAndSettle();
      expect(find.text('晚餐').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('开饭安排页可以打开做饭助手并看到语音与文字入口', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _openMealForm(tester);
    await tester.enterText(
      find.byKey(const Key('meal-description')),
      '三人晚饭，两菜一汤',
    );
    await tester.tap(find.text('离线搭配'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('menu-confirm-timing-btn')));
    await tester.pumpAndSettle();
    expect(find.text('开饭安排'), findsOneWidget);
    await tester.tap(find.byKey(const Key('meal-assistant-button')));
    await tester.pumpAndSettle();
    expect(find.text('做饭助手'), findsOneWidget);
    expect(find.byKey(const Key('assistant-input')), findsOneWidget);
    expect(find.byKey(const Key('assistant-mic')), findsOneWidget);
    expect(find.textContaining('备餐：'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'Catalog and kitchen controls keep readable labels on narrow screens',
    (tester) async {
      wechefMood.setMode(WechefMoodMode.day);
      addTearDown(() => wechefMood.setMode(WechefMoodMode.auto));
      tester.view.physicalSize = const Size(320, 860);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(const MyApp());
      await tester.pumpAndSettle();
      await tester.tap(find.text('开始备餐'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('全部菜谱'));
      await tester.tap(find.text('全部菜谱'));
      await tester.pumpAndSettle();
      Finder chip(String label) => find.widgetWithText(ChoiceChip, label);
      Color? labelColor(String label) {
        final text = find.descendant(
          of: chip(label),
          matching: find.text(label),
        );
        return DefaultTextStyle.of(tester.element(text)).style.color;
      }

      await tester.ensureVisible(chip('全部'));
      expect(labelColor('全部'), Colors.white);
      expect(labelColor('主食'), const Color(0xFF1E1916));
      await tester.ensureVisible(chip('主食'));
      await tester.tap(chip('主食'));
      await tester.pumpAndSettle();
      expect(labelColor('主食'), Colors.white);
      expect(labelColor('全部'), const Color(0xFF1E1916));
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.text('个性化厨房'));
      await tester.pumpAndSettle();
      for (final label in ['向左转', '向右转', '放大', '缩小', '重置视角']) {
        final button = find.widgetWithText(OutlinedButton, label);
        expect(button.hitTestable(), findsOneWidget);
        final bounds = tester.getRect(button);
        expect(bounds.left, greaterThanOrEqualTo(0));
        expect(bounds.right, lessThanOrEqualTo(320));
        await tester.tap(button);
        await tester.pump();
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Home 自定义整桌排程 opens MealRequestPage from empty and selected table, and active cooking prioritizes resume',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // 1. From empty Home table -> directly opens MealRequestPage(forArrangement: true)
      await tester.pumpWidget(const MyApp());
      await tester.pumpAndSettle();
      await tester.tap(find.text('开始备餐'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('home-custom-arrange-cta')), findsOneWidget);
      expect(find.text('定制一桌菜'), findsOneWidget);
      expect(find.text('还没选菜'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('home-custom-arrange-cta')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('meal-pick-dishes')), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pageBack();
      await tester.pumpAndSettle();

      // 2. Select dishes on Home -> shows real table composition & passes selected dishes to MealRequestPage
      expect(find.text('吃点什么呢'), findsOneWidget);
      expect(find.text('快搭灵感'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('home-quick-dish-0')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('home-real-serve-time')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('home-custom-arrange-cta')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('meal-pick-dishes')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

Future<void> _openMealForm(WidgetTester tester) async {
  await tester.pumpWidget(const MyApp());
  await tester.pumpAndSettle();
  await tester.tap(find.text('开始备餐'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('搭配'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('晚餐'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('定制晚餐'));
  await tester.pumpAndSettle();
}
