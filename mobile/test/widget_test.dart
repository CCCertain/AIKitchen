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
  testWidgets('Local menu opens a schedule for eight dishes on a phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MyApp());
    await tester.tap(find.text('正式招待'));
    final add = find.byTooltip('增加菜数（含主食）');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.tap(find.text('本地安排'));
    await tester.pumpAndSettle();
    expect(find.text('正式招待 · 4 人 · 8 道'), findsOneWidget);
    expect(find.text('本地菜谱搭配'), findsOneWidget);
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
    expect(find.textContaining('比目标晚'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('An invalid budget stays on the meal form', (tester) async {
    await tester.pumpWidget(const MyApp());
    final budget = find.byKey(const Key('budget'));
    await tester.ensureVisible(budget);
    await tester.enterText(budget, '0');
    await tester.tap(find.text('本地安排'));
    await tester.pumpAndSettle();
    expect(find.text('请输入大于 0 的金额，最多两位小数'), findsOneWidget);
    expect(find.text('这桌菜单'), findsNothing);
  });
}
