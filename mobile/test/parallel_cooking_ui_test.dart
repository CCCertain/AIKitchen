import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zhiwei_kitchen/cooking_session.dart';
import 'package:zhiwei_kitchen/kitchen_store.dart';

void main() {
  testWidgets('Two cooks get parallel start labels and cook stations', (
    tester,
  ) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      kitchenDevice,
      (call) async => switch (call.method) {
        'write' || 'setAlarm' => true,
        _ => null,
      },
    );
    addTearDown(() => messenger.setMockMethodCallHandler(kitchenDevice, null));
    tester.view.physicalSize = const Size(480, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final now = DateTime(2026, 12, 21, 18);
    final data = <String, dynamic>{
      'id': 'parallel-cooks-test',
      'scene': '家常',
      'people': 2,
      'budget': 9000,
      'target': now.add(const Duration(minutes: 10)).millisecondsSinceEpoch,
      'request': '',
      'avoid': '',
      'cooks': 2,
      'burners': 1,
      'wok': true,
      'steamer': true,
      'rice_cooker': true,
      'dish_ids': ['noodle', 'pan_fish'],
      'facts': <String, dynamic>{},
      'events': <Object>[],
    };
    await tester.pumpWidget(
      MaterialApp(home: CookingPage(data: data, clock: () => now)),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('现在做 · 备餐人 1'), findsOneWidget);
    expect(find.textContaining('现在做 · 备餐人 2'), findsOneWidget);
    expect(find.byKey(const ValueKey('live-step-noodle-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('live-step-pan_fish-0')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('cooking-kitchen-view-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('station-备餐人 1')), findsOneWidget);
    expect(find.byKey(const ValueKey('station-备餐人 2')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}