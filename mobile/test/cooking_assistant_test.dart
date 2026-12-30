import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zhiwei_kitchen/cooking_session.dart';
import 'package:zhiwei_kitchen/kitchen_store.dart';
import 'package:zhiwei_kitchen/meal_assistant.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';
import 'package:zhiwei_kitchen/serving_plan.dart';
import 'package:zhiwei_kitchen/table_cooking.dart';
import 'package:zhiwei_kitchen/voice_service.dart';

class _FakeVoice extends VoiceService {
  final spoken = <String>[];

  @override
  Future<String?> listen({String locale = 'zh-CN'}) async => null;

  @override
  Future<void> cancelListening() async {}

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
  people: 2,
  count: 2,
  budgetCents: 20000,
  serveAt: DateTime(2026, 12, 21, 19),
  request: '',
  avoid: '',
  cooks: 2,
  burners: 2,
  hasWok: true,
  hasSteamer: true,
  hasRiceCooker: true,
);

Map<String, dynamic> _mealData(
  MealBrief brief,
  List<Dish> menu,
  DateTime now, {
  Map<String, String> cookNames = const {},
}) {
  final graph = buildTableCooking(
    brief,
    menu,
    const {},
    portionBases: kitchen.recipePortionBases,
  );
  return <String, dynamic>{
    'id': 'meal-assistant-demo',
    'scene': brief.scene,
    'people': brief.people,
    'budget': brief.budgetCents,
    'target': brief.serveAt.millisecondsSinceEpoch,
    'request': brief.request,
    'avoid': brief.avoid,
    'cooks': brief.cooks,
    'burners': brief.burners,
    'wok': brief.hasWok,
    'steamer': brief.hasSteamer,
    'rice_cooker': brief.hasRiceCooker,
    'oven': brief.hasOven,
    'microwave': brief.hasMicrowave,
    'dish_ids': menu.map((dish) => dish.id).toList(),
    'portion_factors': const <String, double>{},
    'tool_quantities': brief.toolQuantities,
    'cook_skills': const <String, dynamic>{},
    if (cookNames.isNotEmpty) 'cook_names': cookNames,
    'task_graph': graph.toJson(),
    'prepared_tasks': const <String>[],
    'facts': <String, dynamic>{},
    'created': now.millisecondsSinceEpoch,
    'events': <Map<String, Object>>[],
  };
}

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

  testWidgets('做菜页助手工序计时、厨师显示名和保存全链路', (tester) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(kitchenDevice, (call) async {
      return switch (call.method) {
        'write' || 'setAlarm' => true,
        _ => null,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(kitchenDevice, null));
    await kitchen.load();
    tester.view.physicalSize = const Size(480, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final now = DateTime(2026, 12, 21, 18);
    final brief = _brief();
    final menu = dishes
        .where((dish) => {'egg', 'rice'}.contains(dish.id))
        .toList();
    final graph = buildTableCooking(
      brief,
      menu,
      const {},
      portionBases: kitchen.recipePortionBases,
    );
    final readyTask = graph.tasks.firstWhere(
      (task) => taskParents(task, graph.dependencies).isEmpty,
    );
    final turns = <AssistantModelTurn>[
      AssistantModelTurn(
        reply: '',
        toolCalls: [
          AssistantToolCall(
            name: 'start_step',
            arguments: {'task_id': readyTask.id},
          ),
        ],
      ),
      const AssistantModelTurn(reply: '已经开始这一步的计时了。'),
      AssistantModelTurn(
        reply: '',
        toolCalls: [
          AssistantToolCall(
            name: 'pause_step',
            arguments: {'task_id': readyTask.id},
          ),
        ],
      ),
      const AssistantModelTurn(reply: '已经暂停并保留厨具。'),
      AssistantModelTurn(
        reply: '',
        toolCalls: [
          AssistantToolCall(
            name: 'extend_step',
            arguments: {'task_id': readyTask.id, 'minutes': 3},
          ),
        ],
      ),
      const AssistantModelTurn(reply: '已经延长三分钟。'),
      AssistantModelTurn(
        reply: '',
        toolCalls: [
          AssistantToolCall(
            name: 'complete_step',
            arguments: {'task_id': readyTask.id},
          ),
        ],
      ),
      const AssistantModelTurn(reply: '已经确认完成并释放人手和厨具。'),
      const AssistantModelTurn(
        reply: '',
        toolCalls: [
          AssistantToolCall(
            name: 'rename_cook',
            arguments: {'cook': 1, 'name': '阿强'},
          ),
        ],
      ),
      const AssistantModelTurn(reply: '已经把厨师 1 改叫阿强了。'),
      const AssistantModelTurn(
        reply: '',
        toolCalls: [
          AssistantToolCall(name: 'preview_change', arguments: {'cooks': 3}),
        ],
      ),
      const AssistantModelTurn(reply: '多一个帮手可以更早开饭。'),
      const AssistantModelTurn(
        reply: '',
        toolCalls: [
          AssistantToolCall(name: 'adjust_resources', arguments: {'cooks': 3}),
        ],
      ),
      const AssistantModelTurn(reply: '已经改成三人下厨。'),
      const AssistantModelTurn(
        reply: '',
        toolCalls: [
          AssistantToolCall(name: 'shift_serve_at', arguments: {'minutes': 15}),
        ],
      ),
      const AssistantModelTurn(reply: '开饭目标已经推迟十五分钟。'),
    ];
    var calls = 0;
    final voice = _FakeVoice();
    final seenContexts = <Map<String, Object?>>[];
    Future<AssistantTurnClient> factory() async {
      return ({required messages, required context}) async {
        seenContexts.add(context);
        expect(context['stage'], 'cooking');
        final cooking = context['cooking'] as Map;
        expect(
          (cooking['tasks'] as List).any(
            (item) => (item as Map)['task_id'] == readyTask.id,
          ),
          isTrue,
        );
        return turns[calls++];
      };
    }

    Future<void> settle() => tester.pumpAndSettle(
      const Duration(milliseconds: 50),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 5),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: CookingPage(
          data: _mealData(brief, menu, now, cookNames: {'1': '老王'}),
          clock: () => now,
          assistantClientFactory: factory,
          assistantVoice: voice,
        ),
      ),
    );
    await settle();

    await tester.tap(find.text('菜单与本餐设置'));
    await settle();
    expect(find.text('厨师：老王、备餐人 2'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('cooking-assistant-button')));
    await settle();
    expect(find.text('做饭助手'), findsOneWidget);

    Future<void> ask(String text) async {
      await tester.enterText(find.byKey(const Key('assistant-input')), text);
      await tester.tap(find.byKey(const Key('assistant-send')));
      await settle();
    }

    Future<Map> savedFact() async {
      final saved = kitchen.object('active_meal');
      return ((saved['facts'] as Map?) ?? const {})[readyTask.id] as Map;
    }

    await ask('开始这一步');
    expect(calls, 2);
    expect(find.text('已经开始这一步的计时了。'), findsOneWidget);
    expect(voice.spoken, contains('已经开始这一步的计时了。'));
    expect((await savedFact())['status'], 'running');
    final running = seenContexts[1]['cooking'] as Map;
    expect((running['progress'] as Map)['running'], 1);
    expect((running['next_task'] as Map)['task_id'], readyTask.id);

    await ask('先暂停');
    expect((await savedFact())['status'], 'paused');
    final pausedRemaining = (await savedFact())['remaining'] as int;
    expect(pausedRemaining, greaterThan(0));
    expect(find.text('已经暂停并保留厨具。'), findsOneWidget);

    await ask('再延长 3 分钟');
    expect((await savedFact())['status'], 'paused');
    expect(
      (await savedFact())['remaining'] as int,
      pausedRemaining + 3 * minuteMs,
    );
    expect(find.text('已经延长三分钟。'), findsOneWidget);

    await ask('完成了');
    expect((await savedFact())['status'], 'done');
    expect(find.text('已经确认完成并释放人手和厨具。'), findsOneWidget);

    await ask('把厨师 1 改名叫阿强');
    expect(calls, 10);
    expect((seenContexts[8]['cooks'] as List).first['display_name'], '老王');
    expect((seenContexts[9]['cooks'] as List).first['display_name'], '阿强');
    expect(find.text('已经把厨师 1 改叫阿强了。'), findsOneWidget);
    // 改名后显示名与成员快照同步写全，未改名的通道保留默认显示名。
    expect(kitchen.object('active_meal')['cook_names'], {
      '1': '阿强',
      '2': '备餐人 2',
    });
    final renamedMembers =
        kitchen.object('active_meal')['cook_members'] as List;
    expect(renamedMembers.map((m) => m['name']).toList(), ['阿强', '备餐人 2']);

    await ask('再加一个帮手来得及吗');
    expect(calls, 12);
    expect(find.text('多一个帮手可以更早开饭。'), findsOneWidget);
    expect(kitchen.object('active_meal')['cooks'], 2);
    expect(
      kitchen.object('active_meal')['target'],
      brief.serveAt.millisecondsSinceEpoch,
    );

    await ask('改成三个人下厨');
    expect(calls, 14);
    expect(find.text('已经改成三人下厨。'), findsOneWidget);
    expect(kitchen.object('active_meal')['cooks'], 3);
    expect((seenContexts[13]['cooks'] as List).length, 3);

    await ask('开饭推迟十五分钟');
    expect(calls, 16);
    expect(find.text('开饭目标已经推迟十五分钟。'), findsOneWidget);
    expect(
      kitchen.object('active_meal')['target'],
      brief.serveAt.millisecondsSinceEpoch + 15 * minuteMs,
    );

    await tester.tap(find.byTooltip('关闭'));
    await settle();
    // AI 加人优先从常用备餐人里挑选本餐还没有的真人；
    // 测试环境默认名册只有"我"，因此第三位帮手显示为"我"。
    expect(find.text('厨师：阿强、备餐人 2、我'), findsOneWidget);
  });

  testWidgets('八道菜时做菜助手上下文仍保持在服务限制内', (tester) async {
    tester.view.physicalSize = const Size(480, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now = DateTime(2026, 12, 21, 18);
    final brief = MealBrief(
      scene: '家宴',
      people: 4,
      count: 8,
      budgetCents: 60000,
      serveAt: DateTime(2026, 12, 21, 19, 30),
      request: '家常',
      avoid: '',
      cooks: 3,
      burners: 2,
      hasWok: true,
      hasSteamer: true,
      hasRiceCooker: true,
      hasOven: true,
    );
    final menu = chooseMenu(brief, brief.candidates());
    expect(menu.length, 8);
    var contextBytes = 0;
    Future<AssistantTurnClient> factory() async {
      return ({required messages, required context}) async {
        contextBytes = utf8.encode(jsonEncode(context)).length;
        return const AssistantModelTurn(reply: '已经看到当前进度。');
      };
    }

    await tester.pumpWidget(
      MaterialApp(
        home: CookingPage(
          data: _mealData(brief, menu, now),
          clock: () => now,
          assistantClientFactory: factory,
          assistantVoice: _FakeVoice(),
        ),
      ),
    );
    await tester.pumpAndSettle(
      const Duration(milliseconds: 50),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 5),
    );
    await tester.tap(find.byKey(const ValueKey('cooking-assistant-button')));
    await tester.pumpAndSettle(
      const Duration(milliseconds: 50),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 5),
    );
    await tester.enterText(find.byKey(const Key('assistant-input')), '现在什么进度');
    await tester.tap(find.byKey(const Key('assistant-send')));
    await tester.pumpAndSettle(
      const Duration(milliseconds: 50),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 5),
    );
    expect(find.text('已经看到当前进度。'), findsOneWidget);
    expect(contextBytes, greaterThan(0));
    expect(
      contextBytes,
      lessThan(16000),
      reason: '八道菜时上下文 JSON 为 $contextBytes 字节，需为请求体留出余量',
    );
  });
}
