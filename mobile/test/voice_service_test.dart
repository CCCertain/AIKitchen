import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zhiwei_kitchen/voice_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('zhiwei/kitchen');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('语音服务通过原生通道调用识别、取消与播报', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'speechListen') return '  把厨师 1 改名叫老王 ';
      if (call.method == 'speechSpeak') return true;
      return null;
    });
    final voice = VoiceService();

    expect(await voice.listen(), '把厨师 1 改名叫老王');
    expect(await voice.speak('好的'), isTrue);
    await voice.cancelListening();
    await voice.stopSpeaking();

    expect(calls.map((call) => call.method), [
      'speechListen',
      'speechSpeak',
      'speechCancel',
      'speechStopSpeaking',
    ]);
    expect(calls.first.arguments, {'locale': 'zh-CN'});
    expect(calls[1].arguments, {'text': '好的'});
  });

  test('语音识别平台错误转换为可展示的 VoiceProblem', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(
        code: 'SPEECH_PERMISSION',
        message: '需要麦克风权限才能语音提问。',
      );
    });

    await expectLater(
      VoiceService().listen(),
      throwsA(
        isA<VoiceProblem>().having(
          (error) => error.message,
          'message',
          '需要麦克风权限才能语音提问。',
        ),
      ),
    );
  });
}
