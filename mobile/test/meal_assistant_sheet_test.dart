import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zhiwei_kitchen/meal_assistant.dart';
import 'package:zhiwei_kitchen/meal_assistant_sheet.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';
import 'package:zhiwei_kitchen/voice_service.dart';

class _FakeVoice extends VoiceService {
  _FakeVoice({this.transcript});

  String? transcript;
  VoiceProblem? failure;
  Completer<String?>? pending;
  final spoken = <String>[];
  var cancelCalls = 0;

  @override
  Future<String?> listen({String locale = 'zh-CN'}) async {
    if (failure != null) throw failure!;
    if (pending != null) return pending!.future;
    return transcript;
  }

  @override
  Future<void> cancelListening() async {
    cancelCalls++;
  }

  @override
  Future<bool> speak(String text) async {
    spoken.add(text);
    return true;
  }

  @override
  Future<void> stopSpeaking() async {}
}

MealBrief _brief() => MealBrief(
  scene: '家常',
  people: 3,
  count: 3,
  budgetCents: 30000,
  serveAt: DateTime(2026, 12, 21, 19),
  request: '',
  avoid: '',
  cooks: 2,
  burners: 2,
  hasWok: true,
  hasSteamer: true,
  hasRiceCooker: true,
);

void main() {
  setUpAll(() {
    final catalog = readRecipeData(
      File(recipeDataAsset).readAsStringSync(),
      localization: File(recipeLocalizationAsset).readAsStringSync(),
    );
    installRecipeData(catalog);
  });

  tearDownAll(() {
    installRecipeData(const []);
  });

  testWidgets('文字助手发送请求、执行本地改名并回传页面状态', (tester) async {
    final brief = _brief();
    final menu = chooseMenu(brief, brief.candidates());
    final turns = <AssistantModelTurn>[
      const AssistantModelTurn(
        reply: '',
        toolCalls: [
          AssistantToolCall(
            name: 'rename_cook',
            arguments: {'cook': 1, 'name': '老王'},
          ),
        ],
      ),
      const AssistantModelTurn(reply: '已把厨师 1 改名为老王。'),
    ];
    var calls = 0;
    MealBrief? updatedBrief;
    List<Dish>? updatedMenu;
    Map<int, String>? updatedNames;
    final voice = _FakeVoice();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MealAssistantSheet(
            brief: brief,
            menu: menu,
            prepared: const {},
            availableFrom: DateTime(2026, 12, 21, 16),
            voice: voice,
            onChanged: (nextBrief, nextMenu, nextNames) {
              updatedBrief = nextBrief;
              updatedMenu = nextMenu;
              updatedNames = nextNames;
            },
            clientFactory: () async {
              return ({
                required List<Map<String, Object?>> messages,
                required Map<String, Object?> context,
              }) async {
                expect(messages.first['content'], '把厨师 1 改名叫老王');
                expect(context['stage'], 'planning');
                if (calls == 1) {
                  final cooks = context['cooks'] as List;
                  expect((cooks.first as Map)['display_name'], '老王');
                }
                return turns[calls++];
              };
            },
          ),
        ),
      ),
    );

    await tester.enterText(
      find.byKey(const Key('assistant-input')),
      '把厨师 1 改名叫老王',
    );
    await tester.tap(find.byKey(const Key('assistant-send')));
    await tester.pumpAndSettle();

    expect(calls, 2);
    expect(updatedBrief, isNotNull);
    expect(updatedMenu?.map((dish) => dish.id), menu.map((dish) => dish.id));
    expect(updatedNames, {1: '老王'});
    expect(find.text('已把厨师 1 改名为老王。'), findsOneWidget);
    expect(find.byKey(const Key('assistant-send')), findsOneWidget);
    expect(voice.spoken, contains('已把厨师 1 改名为老王。'));
  });

  testWidgets('文字助手请求失败时恢复输入并显示原因', (tester) async {
    final brief = _brief();
    final menu = chooseMenu(brief, brief.candidates());

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MealAssistantSheet(
            brief: brief,
            menu: menu,
            prepared: const {},
            availableFrom: DateTime(2026, 12, 21, 16),
            voice: _FakeVoice(),
            onChanged: (_, _, _) {},
            clientFactory: () async {
              throw const MealProblem('模型服务暂时不可用。');
            },
          ),
        ),
      ),
    );

    await tester.enterText(
      find.byKey(const Key('assistant-input')),
      '再加一个帮手来得及吗',
    );
    await tester.tap(find.byKey(const Key('assistant-send')));
    await tester.pumpAndSettle();

    expect(find.text('模型服务暂时不可用。'), findsOneWidget);
    expect(find.text('再加一个帮手来得及吗'), findsOneWidget);
    final send = tester.widget<IconButton>(
      find.byKey(const Key('assistant-send')),
    );
    expect(send.onPressed, isNotNull);
  });

  testWidgets('语音提问先转写回输入框，确认发送后播报回复', (tester) async {
    final brief = _brief();
    final menu = chooseMenu(brief, brief.candidates());
    final voice = _FakeVoice(transcript: '再加一个帮手来得及吗');
    var calls = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MealAssistantSheet(
            brief: brief,
            menu: menu,
            prepared: const {},
            availableFrom: DateTime(2026, 12, 21, 16),
            voice: voice,
            onChanged: (_, _, _) {},
            clientFactory: () async {
              return ({
                required List<Map<String, Object?>> messages,
                required Map<String, Object?> context,
              }) async {
                calls++;
                return const AssistantModelTurn(reply: '已收到，助手正在处理。');
              };
            },
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('assistant-mic')));
    await tester.pumpAndSettle();
    expect(calls, 0);
    expect(find.text('已转写，可修改后点发送确认'), findsOneWidget);
    final field = tester.widget<TextField>(
      find.byKey(const Key('assistant-input')),
    );
    expect(field.controller?.text, '再加一个帮手来得及吗');

    await tester.tap(find.byKey(const Key('assistant-send')));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.text('已收到，助手正在处理。'), findsOneWidget);
    expect(voice.spoken, contains('已收到，助手正在处理。'));
  });

  testWidgets('收音过程中再点麦克风可取消，迟到结果不会覆盖输入框', (tester) async {
    final brief = _brief();
    final menu = chooseMenu(brief, brief.candidates());
    final voice = _FakeVoice();
    final pending = Completer<String?>();
    voice.pending = pending;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MealAssistantSheet(
            brief: brief,
            menu: menu,
            prepared: const {},
            availableFrom: DateTime(2026, 12, 21, 16),
            voice: voice,
            onChanged: (_, _, _) {},
            clientFactory: () async =>
                ({required messages, required context}) async =>
                    const AssistantModelTurn(reply: '不会用到'),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('assistant-mic')));
    await tester.pump();
    expect(find.text('正在听，请说话…再点麦克风可取消'), findsOneWidget);

    await tester.tap(find.byKey(const Key('assistant-mic')));
    await tester.pumpAndSettle();
    expect(voice.cancelCalls, 1);
    expect(find.text('正在听，请说话…再点麦克风可取消'), findsNothing);

    pending.complete('迟到的转写结果');
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(
      find.byKey(const Key('assistant-input')),
    );
    expect(field.controller?.text, isEmpty);
  });

  testWidgets('语音识别失败时显示原因并恢复可用', (tester) async {
    final brief = _brief();
    final menu = chooseMenu(brief, brief.candidates());
    final voice = _FakeVoice()..failure = const VoiceProblem('需要麦克风权限才能语音提问。');

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MealAssistantSheet(
            brief: brief,
            menu: menu,
            prepared: const {},
            availableFrom: DateTime(2026, 12, 21, 16),
            voice: voice,
            onChanged: (_, _, _) {},
            clientFactory: () async =>
                ({required messages, required context}) async =>
                    const AssistantModelTurn(reply: '不会用到'),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('assistant-mic')));
    await tester.pumpAndSettle();
    expect(find.text('需要麦克风权限才能语音提问。'), findsOneWidget);
    final mic = tester.widget<IconButton>(
      find.byKey(const Key('assistant-mic')),
    );
    expect(mic.onPressed, isNotNull);
  });
}
