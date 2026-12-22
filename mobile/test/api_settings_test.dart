import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zhiwei_kitchen/api_settings.dart';
import 'package:zhiwei_kitchen/kitchen_store.dart';
import 'package:zhiwei_kitchen/model_connection.dart';

void main() {
  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(kitchenDevice, (call) async {
          if (call.method == 'read') return '{}';
          if (call.method == 'write') return true;
          if (call.method == 'kitchenAccess') return null;
          return null;
        });
    await kitchen.load();
    await kitchen.put('model_connection', null);
  });

  group('ModelConnection', () {
    test('validates address, scheme, token and path', () {
      final publicUrl = 'https://kitchen.example.com';
      final token = 'a' * 32;
      expect(ModelConnection.online(publicUrl, token), isNotNull);
      expect(ModelConnection.online(publicUrl, ''), isNull);
      expect(ModelConnection.online(publicUrl, 'short'), isNull);
      expect(ModelConnection.online('$publicUrl/api', token), isNull);
      expect(ModelConnection.online('http://example.com', token), isNull);
      expect(ModelConnection.online('http://127.0.0.1:8765', ''), isNotNull);
      expect(ModelConnection.online('http://localhost:8765', ''), isNotNull);
      expect(
        ModelConnection.online('http://127.0.0.1:8765', 'bad token'),
        isNull,
      );
    });

    test('saves, loads and clears the user connection', () async {
      final saved = ModelConnection.online(
        'https://kitchen.example.com',
        'a' * 32,
      )!;
      await ModelConnection.save(saved);
      final loaded = ModelConnection.saved;
      expect(loaded, isNotNull);
      expect(loaded!.origin.toString(), 'https://kitchen.example.com');
      expect(loaded.token, 'a' * 32);
      final current = await ModelConnection.current();
      expect(current.origin.toString(), 'https://kitchen.example.com');

      await ModelConnection.clearSaved();
      expect(ModelConnection.saved, isNull);
    });
  });

  testWidgets(
    'API settings page renders fields and rejects an invalid address',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: ApiSettingsPage()));
      await tester.pumpAndSettle();

      expect(find.text('API 配置'), findsOneWidget);
      expect(find.byKey(const Key('api-address')), findsOneWidget);
      expect(find.byKey(const Key('api-token')), findsOneWidget);
      expect(find.byKey(const Key('api-model')), findsOneWidget);
      expect(find.byKey(const Key('api-key')), findsOneWidget);
      expect(find.text('保存并连接'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('api-address')),
        'http://example.com',
      );
      await tester.tap(find.byKey(const Key('api-save-connection')));
      await tester.pumpAndSettle();
      expect(find.textContaining('服务地址或访问口令格式不对'), findsOneWidget);
      expect(ModelConnection.saved, isNull);

      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(find.text('保存 API 配置'), findsOneWidget);
      expect(find.byKey(const Key('api-key')), findsOneWidget);
    },
  );
}
