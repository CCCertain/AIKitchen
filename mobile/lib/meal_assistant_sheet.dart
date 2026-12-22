import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'assistant_connection.dart';
import 'meal_assistant.dart';
import 'meal_planner.dart';
import 'model_connection.dart';
import 'voice_service.dart';

typedef AssistantClientFactory = Future<AssistantTurnClient> Function();

/// 做饭助手面板：模型提出工具调用，所有状态修改仍由本地 MealWorkspace 校验执行。
/// 语音输入会先填回输入框供确认，助手回复可通过系统 TTS 播报。
class MealAssistantSheet extends StatefulWidget {
  const MealAssistantSheet({
    super.key,
    required this.brief,
    required this.menu,
    required this.prepared,
    this.cookNames = const {},
    required this.onChanged,
    this.clientFactory,
    this.availableFrom,
    this.voice,
    this.workspace,
    this.greeting = '我是本次做饭助手，可以换菜、给厨师改名、加帮手或问排程。',
    this.suggestions = const ['把厨师 1 改名叫老王', '再加一个帮手来得及吗', '把最后一道菜换成不辣的荤菜'],
  });

  final MealBrief brief;
  final List<Dish> menu;
  final Set<String> prepared;
  final Map<int, String> cookNames;
  final void Function(
    MealBrief brief,
    List<Dish> menu,
    Map<int, String> cookNames,
  )
  onChanged;
  final AssistantClientFactory? clientFactory;
  final DateTime? availableFrom;
  final VoiceService? voice;
  final MealWorkspace? workspace;
  final String greeting;
  final List<String> suggestions;

  @override
  State<MealAssistantSheet> createState() => _MealAssistantSheetState();
}

class _MealAssistantSheetState extends State<MealAssistantSheet> {
  late final MealWorkspace _workspace =
      widget.workspace ??
      MealWorkspace(
        brief: widget.brief,
        menu: widget.menu,
        prepared: widget.prepared,
        cookNames: widget.cookNames,
        availableFrom: widget.availableFrom,
      );
  late final VoiceService _voice = widget.voice ?? VoiceService();
  late int _lastRevision;
  final _input = TextEditingController();
  final _scroll = ScrollController();
  late final _messages = <({String role, String text})>[
    (role: 'assistant', text: widget.greeting),
  ];
  MealAssistantAgent? _agent;
  var _sending = false;
  var _listening = false;
  var _listenAttempt = 0;
  var _speakReplies = true;
  String? _voiceHint;
  String? _error;

  @override
  void initState() {
    super.initState();
    _lastRevision = _workspace.revision;
  }

  @override
  void dispose() {
    _listenAttempt++;
    unawaited(_voice.cancelListening());
    unawaited(_voice.stopSpeaking());
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<AssistantTurnClient> _defaultClient() async {
    final connection = await ModelConnection.current();
    final client = ConnectionAssistantClient(connection);
    return ({required messages, required context}) =>
        client.call(messages: messages, context: context);
  }

  Future<void> _send([String? preset]) async {
    if (_sending || _listening) return;
    final text = (preset ?? _input.text).trim();
    if (text.isEmpty) return;
    _input.clear();
    unawaited(_voice.stopSpeaking());
    setState(() {
      _messages.add((role: 'user', text: text));
      _sending = true;
      _error = null;
      _voiceHint = null;
    });
    _scrollToBottom();
    try {
      if (_agent == null) {
        final client = await (widget.clientFactory ?? _defaultClient)();
        _agent = MealAssistantAgent(workspace: _workspace, client: client);
      }
      final reply = await _agent!.ask(text);
      if (!mounted) return;
      _syncWorkspace();
      final responseText = reply.text.trim().isEmpty
          ? '已完成。'
          : reply.text.trim();
      setState(() {
        _sending = false;
        _messages.add((role: 'assistant', text: responseText));
      });
      unawaited(_speakReply(responseText));
    } on MealProblem catch (error) {
      if (!mounted) return;
      _syncWorkspace();
      setState(() {
        _sending = false;
        _error = error.message;
      });
    } on Exception {
      if (!mounted) return;
      _syncWorkspace();
      setState(() {
        _sending = false;
        _error = '做饭助手暂时不可用，请检查网络后重试。';
      });
    }
    _scrollToBottom();
  }

  Future<void> _toggleListening() async {
    if (_listening) {
      _listenAttempt++;
      await _voice.cancelListening();
      if (!mounted) return;
      setState(() {
        _listening = false;
        _voiceHint = null;
      });
      return;
    }
    if (_sending) return;
    final attempt = ++_listenAttempt;
    setState(() {
      _listening = true;
      _error = null;
      _voiceHint = null;
    });
    try {
      final text = await _voice.listen();
      if (!mounted || attempt != _listenAttempt) return;
      if (text == null || text.trim().isEmpty) {
        setState(() {
          _listening = false;
          _error = '没有听清，再说一次试试。';
        });
        return;
      }
      final clean = text.trim();
      _input.value = TextEditingValue(
        text: clean,
        selection: TextSelection.collapsed(offset: clean.length),
      );
      setState(() {
        _listening = false;
        _voiceHint = '已转写，可修改后点发送确认';
      });
    } on VoiceProblem catch (error) {
      if (!mounted || attempt != _listenAttempt) return;
      setState(() {
        _listening = false;
        _error = error.message;
      });
    } on Exception {
      if (!mounted || attempt != _listenAttempt) return;
      setState(() {
        _listening = false;
        _error = '语音识别暂时不可用，请改用文字输入。';
      });
    }
  }

  Future<void> _speakReply(String text) async {
    if (!_speakReplies || text.trim().isEmpty) return;
    try {
      await _voice.speak(text);
    } on Exception {
      // 播报失败不影响文字回复。
    }
  }

  void _syncWorkspace() {
    if (_workspace.revision == _lastRevision) return;
    _lastRevision = _workspace.revision;
    widget.onChanged(_workspace.brief, _workspace.menu, _workspace.cookNames);
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
            child: Row(
              children: [
                const Icon(Icons.auto_awesome_outlined, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '做饭助手',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  key: const Key('assistant-tts-toggle'),
                  tooltip: _speakReplies ? '关闭语音播报' : '开启语音播报',
                  onPressed: () {
                    setState(() => _speakReplies = !_speakReplies);
                    if (!_speakReplies) unawaited(_voice.stopSpeaking());
                  },
                  icon: Icon(
                    _speakReplies
                        ? Icons.volume_up_outlined
                        : Icons.volume_off_outlined,
                  ),
                ),
                IconButton(
                  tooltip: '关闭',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              itemCount: _messages.length + (_sending ? 1 : 0),
              itemBuilder: (context, index) {
                if (index >= _messages.length) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        SizedBox(width: 10),
                        Text('正在思考并调用本地排程…'),
                      ],
                    ),
                  );
                }
                final message = _messages[index];
                final mine = message.role == 'user';
                return Align(
                  alignment: mine
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 5),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    constraints: const BoxConstraints(maxWidth: 300),
                    decoration: BoxDecoration(
                      color: mine
                          ? theme.colorScheme.primaryContainer
                          : theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(message.text),
                  ),
                );
              },
            ),
          ),
          if (_messages.length == 1 && !_sending && !_listening)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(
                children: [
                  for (final suggestion in widget.suggestions)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ActionChip(
                        label: Text(suggestion),
                        onPressed: () => _send(suggestion),
                      ),
                    ),
                ],
              ),
            ),
          if (_listening)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(
                children: [
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text('正在听，请说话…再点麦克风可取消')),
                ],
              ),
            ),
          if (_voiceHint != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  _voiceHint!,
                  style: TextStyle(color: theme.colorScheme.primary),
                ),
              ),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  _error!,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 8, 10),
              child: Row(
                children: [
                  IconButton.outlined(
                    key: const Key('assistant-mic'),
                    tooltip: _listening ? '停止收音' : '语音提问',
                    onPressed: _sending ? null : _toggleListening,
                    icon: Icon(
                      _listening ? Icons.stop_rounded : Icons.mic_none_rounded,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: TextField(
                      key: const Key('assistant-input'),
                      controller: _input,
                      enabled: !_sending && !_listening,
                      minLines: 1,
                      maxLines: 3,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: const InputDecoration(
                        hintText: '问问这桌菜，或直接让它改…',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filled(
                    key: const Key('assistant-send'),
                    tooltip: '发送',
                    onPressed: _sending || _listening ? null : _send,
                    icon: const Icon(Icons.send),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
