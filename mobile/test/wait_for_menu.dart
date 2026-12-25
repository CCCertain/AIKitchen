import 'package:flutter_test/flutter_test.dart';

/// The initial scheduling search may complete in a real background isolate.
/// Pumping only the fake widget clock can finish before the result is delivered.
Future<void> waitForMenu(WidgetTester tester) async {
  await tester.pump();
  final title = find.text('这桌菜单');
  for (var i = 0; i < 50 && title.evaluate().isEmpty; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pumpAndSettle();
  expect(title, findsOneWidget);
}
