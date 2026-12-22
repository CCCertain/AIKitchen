import 'package:flutter/services.dart';

/// 语音服务返回的可展示错误。
class VoiceProblem implements Exception {
  const VoiceProblem(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 调用 Android 系统语音识别与 TTS 的薄封装；识别用于填回输入框，播报用于读出助手回复。
class VoiceService {
  VoiceService({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('zhiwei/kitchen');

  final MethodChannel _channel;

  Future<String?> listen({String locale = 'zh-CN'}) async {
    try {
      final text = await _channel.invokeMethod<String>('speechListen', {
        'locale': locale,
      });
      final clean = text?.trim();
      return clean == null || clean.isEmpty ? null : clean;
    } on PlatformException catch (error) {
      throw VoiceProblem(
        error.message?.trim().isNotEmpty == true
            ? error.message!.trim()
            : '语音识别暂时不可用，请改用文字输入。',
      );
    } on MissingPluginException {
      throw const VoiceProblem('当前设备暂不支持语音识别，请改用文字输入。');
    }
  }

  Future<void> cancelListening() async {
    try {
      await _channel.invokeMethod<void>('speechCancel');
    } on PlatformException {
      // 取消收音失败不阻断界面恢复。
    } on MissingPluginException {
      // 桌面或测试环境没有原生语音通道。
    }
  }

  Future<bool> speak(String text) async {
    if (text.trim().isEmpty) return false;
    try {
      return await _channel.invokeMethod<bool>('speechSpeak', {
            'text': text.trim(),
          }) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> stopSpeaking() async {
    try {
      await _channel.invokeMethod<void>('speechStopSpeaking');
    } on PlatformException {
      // 停止播报失败不阻断界面。
    } on MissingPluginException {
      // 桌面或测试环境没有原生语音通道。
    }
  }
}
