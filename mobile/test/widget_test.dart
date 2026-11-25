import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zhiwei_kitchen/main.dart';

void main() {
  testWidgets('Missing required inputs do not create a request preview', (
    tester,
  ) async {
    await tester.pumpWidget(const MyApp());
    await tester.tap(find.byKey(const Key('preview')));
    await tester.pumpAndSettle();
    expect(find.byType(RequestPreviewPage), findsNothing);
    expect(find.text('请输入1至99之间的整数人数'), findsOneWidget);
  });

  testWidgets(
    'Phone form preserves free text and decimal budget through preview and back',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const MyApp());
      Future<void> fill(String key, String text) async {
        final field = find.byKey(Key(key));
        await tester.ensureVisible(field);
        await tester.enterText(field, text);
      }

      await fill('request', '朋友来吃饭，不放葱');
      await fill('people', '4');
      await fill('budget', '150.05');
      await fill('equipment', '一口炒锅、两个灶口');
      await tester.tap(find.byKey(const Key('preview')));
      await tester.pumpAndSettle();
      expect(find.byType(RequestPreviewPage), findsOneWidget);
      expect(find.text('¥150.05'), findsOneWidget);
      expect(find.text('朋友来吃饭，不放葱'), findsOneWidget);
      await tester.ensureVisible(find.text('返回修改'));
      await tester.tap(find.text('返回修改'));
      await tester.pumpAndSettle();
      expect(find.byType(RequestPreviewPage), findsNothing);
      final people = tester.widget<TextFormField>(
        find.byKey(const Key('people')),
      );
      expect(people.controller!.text, '4');
      expect(tester.takeException(), isNull);
    },
  );
}
