import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zhiwei_kitchen/sample_meal.dart';

void main() {
  testWidgets('Demo permits prep during rice cooking and shows an overrun', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: SampleMealPage()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看示例时间线'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始模拟做饭'));
    await tester.pumpAndSettle();
    expect(find.text('预计开饭 · 开始后 30分'), findsOneWidget);

    Finder action(String id, String label) => find.descendant(
      of: find.byKey(ValueKey(id)),
      matching: find.text(label),
    );
    Future<void> tapStep(String id, String label) async {
      final button = action(id, label);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    expect(action('rice_load', '开始'), findsNothing);
    await tapStep('rice_prep', '开始');
    expect(action('rice_load', '开始'), findsNothing);
    await tapStep('rice_prep', '确认完成');
    await tapStep('rice_load', '开始');
    await tapStep('rice_load', '确认完成');
    await tapStep('rice_cook', '开始');
    await tapStep('rice_cook', '延误5分钟');
    await tapStep('rice_cook', '延误5分钟');
    expect(find.text('比原计划晚 3分'), findsOneWidget);
    await tapStep('veg_prep', '开始');
    expect(action('veg_prep', '确认完成'), findsOneWidget);
    expect(action('rice_cook', '确认完成'), findsOneWidget);
    await tapStep('rice_cook', '确认完成');
    await tapStep('veg_prep', '确认完成');
    await tapStep('tomato_prep', '开始');
    await tapStep('tomato_prep', '确认完成');
    await tapStep('tomato_cook', '开始');
    expect(action('greens_cook', '开始'), findsNothing);
    await tapStep('tomato_cook', '确认完成');
    await tapStep('wash_wok', '开始');
    expect(action('greens_cook', '开始'), findsNothing);
    await tapStep('wash_wok', '确认完成');
    await tapStep('greens_cook', '开始');
    await tapStep('greens_cook', '确认完成');
    expect(find.text('全部步骤已完成'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
