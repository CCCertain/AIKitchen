import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zhiwei_kitchen/main.dart';
import 'package:zhiwei_kitchen/kitchen_store.dart';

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
      await tester.pumpAndSettle();
      final title = find.textContaining('正式招待 · 5 人 ·');
      expect(title, findsOneWidget);
      final count = RegExp(r'([1-8]) 道')
          .firstMatch(tester.widget<Text>(title).data!)!
          .group(1)!;
      expect(int.parse(count), greaterThan(3));
      expect(find.text('离线菜谱推荐'), findsOneWidget);
      expect(find.text('各道菜的做法'), findsOneWidget);
      expect(find.text('做法'), findsWidgets);
      expect(find.text('开饭安排'), findsNothing);
      await tester.tap(find.text('查看整桌排程'));
      await tester.pumpAndSettle();
      expect(find.text('开饭安排'), findsOneWidget);
      await tester.tap(find.text('查看做菜顺序'));
      await tester.pumpAndSettle();
      expect(find.text('整桌时间线'), findsOneWidget);
      await tester.tap(find.text('开始下厨演练'));
      await tester.pumpAndSettle();
      expect(find.text('下厨演练'), findsOneWidget);
      await tester.tap(find.text('开始').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('延误 5 分钟').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('预计上桌'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('A casual two-person description produces a smaller menu', (
    tester,
  ) async {
    await _openMealForm(tester);
    await tester.enterText(
      find.byKey(const Key('meal-description')),
      '两人家常晚饭，清淡，预算 50 元',
    );
    await tester.tap(find.text('离线搭配'));
    await tester.pumpAndSettle();
    expect(find.text('家常 · 2 人 · 3 道'), findsOneWidget);
    expect(find.textContaining('/ 预算 ¥50'), findsOneWidget);
  });

  testWidgets(
    'A named recipe opens its directions directly even from the online button',
    (tester) async {
      await _openMealForm(tester);
      await tester.enterText(
        find.byKey(const Key('meal-description')),
        '两人吃，西红柿炒鸡蛋怎么做',
      );
      await tester.tap(find.text('推荐菜单'));
      await tester.pumpAndSettle();
      expect(find.text('番茄炒蛋'), findsOneWidget);
      expect(find.text('做法'), findsOneWidget);
      expect(find.text('番茄洗净切块，鸡蛋打散。'), findsOneWidget);
      expect(find.text('查看这道菜的安排'), findsOneWidget);
      expect(find.text('整桌时间线'), findsNothing);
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
    await tester.tap(find.text('推荐菜单'));
    await tester.pumpAndSettle();
    expect(find.text('各道菜的做法'), findsOneWidget);
    expect(find.text('番茄炒蛋'), findsOneWidget);
    final rice = find.text('米饭');
    await tester.scrollUntilVisible(rice, 120);
    await tester.ensureVisible(rice);
    await tester.tap(rice);
    await tester.pumpAndSettle();
    expect(find.textContaining('按电饭锅内胆刻度'), findsOneWidget);
    expect(find.text('整桌时间线'), findsNothing);
    await tester.tap(find.text('查看整桌排程'));
    await tester.pumpAndSettle();
    expect(find.text('开饭安排'), findsOneWidget);
    expect(find.text('查看做菜顺序'), findsOneWidget);
  });

  testWidgets('Empty or whitespace-only requests never generate a menu', (
    tester,
  ) async {
    await _openMealForm(tester);
    const prompt = '请先描述这顿饭，或填写一项用餐条件。';
    await tester.tap(find.text('推荐菜单'));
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

  testWidgets('An invalid budget stays on the meal form', (tester) async {
    await _openMealForm(tester);
    final extra = find.text('补充人数、预算和食材');
    await tester.ensureVisible(extra);
    await tester.tap(extra);
    await tester.pumpAndSettle();
    final budget = find.byKey(const Key('budget'));
    await tester.ensureVisible(budget);
    await tester.enterText(budget, '0');
    await tester.tap(find.text('离线搭配'));
    await tester.pumpAndSettle();
    expect(find.text('请输入大于 0 的金额，最多两位小数'), findsOneWidget);
    expect(find.text('这桌菜单'), findsNothing);
  });
  testWidgets(
    'Home offers separate cooking tools and keeps the request form inside Design',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const MyApp());
      await tester.pumpAndSettle();
      for (final name in ['搜索菜谱', '做饭安排', '三餐搭配', '膳食计划', '热门话题']) {
        expect(find.text(name), findsOneWidget);
      }
      expect(find.byKey(const Key('meal-description')), findsNothing);

      await tester.tap(find.text('搜索菜谱'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '西红柿');
      await tester.pumpAndSettle();
      expect(find.text('番茄炒蛋'), findsOneWidget);
      expect(find.text('清蒸鲈鱼'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.text('设计'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('早餐'));
      await tester.pumpAndSettle();
      expect(find.text('定制早餐'), findsOneWidget);
      expect(find.text('家常早饭'), findsOneWidget);
      await tester.tap(find.text('我的'));
      await tester.pumpAndSettle();
      expect(find.text('定制厨具'), findsOneWidget);
      expect(find.text('自定义口味'), findsOneWidget);
      await tester.tap(find.text('动态'));
      await tester.pumpAndSettle();
      expect(find.text('记录我的一餐'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

Future<void> _openMealForm(WidgetTester tester) async {
  await tester.pumpWidget(const MyApp());
  await tester.pumpAndSettle();
  await tester.tap(find.text('设计'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('定制晚餐'));
  await tester.pumpAndSettle();
}
