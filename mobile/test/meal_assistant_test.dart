import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zhiwei_kitchen/meal_assistant.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';

MealBrief _brief({
  int count = 3,
  int cooks = 2,
  String request = '',
  String avoid = '',
  Set<String> locked = const {},
}) => MealBrief(
  scene: '家常',
  people: 3,
  count: count,
  budgetCents: 30000,
  serveAt: DateTime(2026, 12, 21, 19),
  request: request,
  avoid: avoid,
  cooks: cooks,
  burners: 2,
  hasWok: true,
  hasSteamer: true,
  hasRiceCooker: true,
  locked: locked,
);

MealWorkspace _workspace() {
  final brief = _brief();
  final menu = chooseMenu(brief, brief.candidates());
  return MealWorkspace(
    brief: brief,
    menu: menu,
    availableFrom: DateTime(2026, 12, 21, 16),
  );
}

Dish _candidateOutside(MealWorkspace workspace, {String? replacing}) {
  final menuIds = workspace.menu.map((dish) => dish.id).toSet();
  final blockedFamilies = {
    for (final dish in workspace.menu)
      if (dish.id != replacing) dish.family,
  };
  return workspace.brief.candidates().firstWhere(
    (dish) =>
        !menuIds.contains(dish.id) &&
        !blockedFamilies.contains(dish.family) &&
        dish.costCents(workspace.brief.people) <= workspace.brief.budgetCents,
  );
}

void main() {
  late List<Dish> catalog;

  test('助手保留预算追问和食材用量', () async {
    var calls = 0;
    final agent = MealAssistantAgent(
      workspace: _workspace(),
      client: ({required messages, required context}) async {
        calls++;
        expect(messages.first['content'], '人均30块');
        expect((context['brief'] as Map)['budget_mode'], 'soft');
        if (calls == 2) {
          expect(messages.last['content'], '花费30分钟，价格50元，买菜3块豆腐');
        }
        return const AssistantModelTurn(reply: '好的', toolCalls: []);
      },
    );
    await agent.ask('人均30块');
    await agent.ask('花费30分钟，价格50元，买菜3块豆腐');
    expect(calls, 2);
  });

  setUpAll(() {
    catalog = readRecipeData(
      File(recipeDataAsset).readAsStringSync(),
      localization: File(recipeLocalizationAsset).readAsStringSync(),
    );
    installRecipeData(catalog);
  });

  tearDownAll(() {
    installRecipeData(const []);
  });

  test('snapshot describes current menu, cooks and local schedule', () {
    final workspace = _workspace();
    final snapshot = workspace.snapshot();
    expect(snapshot['stage'], 'planning');
    expect((snapshot['brief'] as Map)['people'], 3);
    expect((snapshot['menu'] as List).length, workspace.menu.length);
    expect((snapshot['cooks'] as List).length, 2);
    expect((snapshot['cooks'] as List).first, {
      'cook': 1,
      'lane': '备餐人 1',
      'display_name': '备餐人 1',
    });
    final schedule = snapshot['schedule'] as Map;
    expect(schedule['status'], isA<String>());
    expect(schedule['target_at'], '2026-12-21T19:00:00.000');
    expect(schedule['bottleneck'], isA<String>());
  });

  test('rename_cook changes display name only and can be undone', () {
    final workspace = _workspace();
    final renamed = workspace.handleTool('rename_cook', <String, Object?>{
      'cook': 1,
      'name': '  老王 ',
    });
    expect(renamed.ok, isTrue, reason: renamed.message);
    expect(workspace.cookDisplayName(1), '老王');
    expect(workspace.cookLane(1), '备餐人 1');
    expect(workspace.cookNames, {1: '老王'});
    final snapshotCooks = workspace.snapshot()['cooks'] as List;
    expect((snapshotCooks.first as Map)['display_name'], '老王');
    expect((snapshotCooks.first as Map)['lane'], '备餐人 1');

    final duplicate = workspace.handleTool('rename_cook', <String, Object?>{
      'cook': 2,
      'name': '老王',
    });
    expect(duplicate.ok, isFalse);
    expect(workspace.cookDisplayName(2), '备餐人 2');

    final missing = workspace.handleTool('rename_cook', <String, Object?>{
      'cook': 3,
      'name': '小李',
    });
    expect(missing.ok, isFalse);

    final undone = workspace.handleTool('undo', const <String, Object?>{});
    expect(undone.ok, isTrue);
    expect(workspace.cookDisplayName(1), '备餐人 1');
  });

  test('search_recipes only returns locally allowed candidates', () {
    final workspace = _workspace();
    final target = _candidateOutside(workspace);
    final found = workspace.handleTool('search_recipes', <String, Object?>{
      'query': target.name,
      'limit': 5,
    });
    expect(found.ok, isTrue, reason: found.message);
    final matches = (found.data['matches'] as List).cast<Map>();
    expect(matches, isNotEmpty);
    expect(matches.first['id'], target.id);

    final spicyBrief = _brief(request: '不要麻辣');
    final spicyWorkspace = MealWorkspace(
      brief: spicyBrief,
      menu: chooseMenu(spicyBrief, spicyBrief.candidates()),
      availableFrom: DateTime(2026, 12, 21, 16),
    );
    final rejected = spicyWorkspace.handleTool(
      'search_recipes',
      <String, Object?>{'query': '麻辣'},
    );
    expect(rejected.ok, isFalse);

    final empty = workspace.handleTool('search_recipes', <String, Object?>{
      'query': '完全不存在的菜名xyz',
    });
    expect(empty.ok, isFalse);
  });

  test(
    'replace_dish validates constraints, updates schedule and supports undo',
    () {
      final workspace = _workspace();
      final original = workspace.menu[0];
      final replacement = _candidateOutside(workspace, replacing: original.id);
      final result = workspace.handleTool('replace_dish', <String, Object?>{
        'dish_id': original.id,
        'replacement_id': replacement.id,
      });
      expect(result.ok, isTrue, reason: result.message);
      expect(workspace.menu[0].id, replacement.id);
      expect(result.message, contains('换成'));
      expect((result.data['after'] as Map)['status'], isA<String>());
      expect(workspace.revision, 1);

      final undone = workspace.handleTool('undo', const <String, Object?>{});
      expect(undone.ok, isTrue);
      expect(workspace.menu[0].id, original.id);

      final same = workspace.handleTool('replace_dish', <String, Object?>{
        'dish_id': original.id,
        'replacement_id': original.id,
      });
      expect(same.ok, isFalse);

      final prepared = MealWorkspace(
        brief: workspace.brief,
        menu: workspace.menu,
        availableFrom: DateTime(2026, 12, 21, 16),
        prepared: {'${original.id}-0'},
      );
      final blocked = prepared.handleTool('replace_dish', <String, Object?>{
        'dish_id': original.id,
        'replacement_id': replacement.id,
      });
      expect(blocked.ok, isFalse);
      expect(prepared.menu[0].id, original.id);

      final lockedWorkspace = MealWorkspace(
        brief: _brief(locked: {original.id}),
        menu: workspace.menu,
        availableFrom: DateTime(2026, 12, 21, 16),
      );
      final locked = lockedWorkspace.handleTool(
        'replace_dish',
        <String, Object?>{
          'dish_id': original.id,
          'replacement_id': replacement.id,
        },
      );
      expect(locked.ok, isFalse);
    },
  );

  test('add_dish and remove_dish keep count and brief in sync', () {
    final workspace = _workspace();
    final extra = _candidateOutside(workspace);
    final added = workspace.handleTool('add_dish', <String, Object?>{
      'dish_id': extra.id,
    });
    expect(added.ok, isTrue, reason: added.message);
    expect(workspace.menu.length, 4);
    expect(workspace.brief.count, 4);
    expect(workspace.selectedDishId, extra.id);

    final removed = workspace.handleTool('remove_dish', <String, Object?>{
      'dish_id': extra.id,
    });
    expect(removed.ok, isTrue, reason: removed.message);
    expect(workspace.menu.length, 3);
    expect(workspace.brief.count, 3);
    expect(workspace.selectedDishId, isNotNull);

    final unknown = workspace.handleTool('remove_dish', <String, Object?>{
      'dish_id': 'not-a-dish',
    });
    expect(unknown.ok, isFalse);
  });

  test(
    'resource/time changes and preview_change never skip local rescheduling',
    () {
      final workspace = _workspace();
      final revision = workspace.revision;
      final preview = workspace.handleTool('preview_change', <String, Object?>{
        'cooks': 3,
        'wok': 2,
      });
      expect(preview.ok, isTrue, reason: preview.message);
      expect(preview.data['applied'], isFalse);
      expect(workspace.revision, revision);
      expect(workspace.brief.cooks, 2);
      expect((preview.data['after'] as Map)['status'], isA<String>());

      final adjusted = workspace.handleTool(
        'adjust_resources',
        <String, Object?>{'cooks': 3, 'wok': 2},
      );
      expect(adjusted.ok, isTrue, reason: adjusted.message);
      expect(workspace.brief.cooks, 3);
      expect(workspace.brief.toolQuantities['wok'], 2);
      expect(workspace.revision, revision + 1);
      expect(workspace.menu.map((dish) => dish.id), isNotEmpty);

      final shifted = workspace.handleTool('shift_serve_at', <String, Object?>{
        'minutes': 15,
      });
      expect(shifted.ok, isTrue, reason: shifted.message);
      expect(workspace.brief.serveAt, DateTime(2026, 12, 21, 19, 15));

      final tooEarly = workspace.handleTool('shift_serve_at', <String, Object?>{
        'minutes': -480,
      });
      expect(tooEarly.ok, isFalse);

      final noChange = workspace.handleTool(
        'preview_change',
        const <String, Object?>{},
      );
      expect(noChange.ok, isFalse);
    },
  );

  test(
    'agent loop executes tool calls locally and returns final reply',
    () async {
      final workspace = _workspace();
      final seenContexts = <Map<String, Object?>>[];
      var calls = 0;
      Future<AssistantModelTurn> fakeClient({
        required List<Map<String, Object?>> messages,
        required Map<String, Object?> context,
      }) async {
        calls++;
        seenContexts.add(context);
        if (calls == 1) {
          return const AssistantModelTurn(
            reply: '',
            toolCalls: [
              AssistantToolCall(
                name: 'rename_cook',
                arguments: {'cook': 1, 'name': '阿杰'},
              ),
              AssistantToolCall(name: 'get_state', arguments: {}),
            ],
          );
        }
        final toolMessage = messages.lastWhere(
          (item) => item['role'] == 'tool',
        );
        expect(toolMessage['name'], 'get_state');
        final content = jsonDecode(toolMessage['content'] as String) as Map;
        expect(content['ok'], isTrue);
        return const AssistantModelTurn(reply: '已经把厨师 1 改名叫阿杰。');
      }

      final agent = MealAssistantAgent(
        workspace: workspace,
        client: fakeClient,
      );
      final reply = await agent.ask('把厨师 1 改名叫阿杰');
      expect(reply.text, '已经把厨师 1 改名叫阿杰。');
      expect(reply.rounds, 2);
      expect(reply.toolResults.length, 2);
      expect(reply.toolResults.every((result) => result.ok), isTrue);
      expect(workspace.cookDisplayName(1), '阿杰');
      expect(
        (seenContexts.first['cooks'] as List).first['display_name'],
        '备餐人 1',
      );
      expect((seenContexts.last['cooks'] as List).first['display_name'], '阿杰');
      expect(agent.messages.where((item) => item['role'] == 'tool').length, 2);
    },
  );

  test('agent stops after max tool rounds with a clear fallback', () async {
    final workspace = _workspace();
    Future<AssistantModelTurn> loopingClient({
      required List<Map<String, Object?>> messages,
      required Map<String, Object?> context,
    }) async => const AssistantModelTurn(
      reply: '',
      toolCalls: [AssistantToolCall(name: 'get_state', arguments: {})],
    );
    final agent = MealAssistantAgent(
      workspace: workspace,
      client: loopingClient,
      maxToolRounds: 2,
    );
    final reply = await agent.ask('看看状态');
    expect(reply.rounds, 2);
    expect(reply.text, contains('更多步骤'));
    expect(reply.toolResults.length, 2);
  });

  test('cooking workspace reads live snapshot and delegates step actions', () {
    final brief = _brief();
    final menu = chooseMenu(brief, brief.candidates());
    final handled = <({String name, Map<String, Object?> arguments})>[];
    final snapshot = <String, Object?>{
      'progress': {
        'done': 0,
        'running': 0,
        'paused': 0,
        'pending': 2,
        'total': 2,
      },
      'current_tasks': [
        {
          'task_id': 'egg-0',
          'status': 'pending',
          'ready': true,
          'plan_start': '18:05',
        },
      ],
      'tasks': [
        {'task_id': 'egg-0', 'status': 'pending', 'ready': true},
      ],
      'started_dish_ids': [menu.first.id],
      'forecast': {
        'ready_at': '19:00',
        'late_minutes': 0,
        'remaining_minutes': 25,
      },
    };
    final workspace = MealWorkspace(
      brief: brief,
      menu: menu,
      stage: 'cooking',
      cookingSnapshot: () => snapshot,
      cookingToolHandler: (name, arguments) {
        handled.add((name: name, arguments: arguments));
        return switch (name) {
          'start_step' when arguments['task_id'] == 'egg-0' =>
            AssistantToolResult.ok('已开始计时 08:00', {'task_id': 'egg-0'}),
          'start_step' => AssistantToolResult.error('没有编号为该值的工序。'),
          'preview_change' => AssistantToolResult.ok('预演完成', {
            'ready_delta_minutes': -5,
          }),
          'replace_dish' => AssistantToolResult.ok('已换菜。'),
          _ => AssistantToolResult.ok('已执行 $name。'),
        };
      },
    );

    final state = workspace.snapshot();
    expect(state['stage'], 'cooking');
    expect((state['cooking'] as Map)['progress']['pending'], 2);
    expect(state['schedule'], snapshot['forecast']);

    final started = workspace.handleTool('start_step', {'task_id': 'egg-0'});
    expect(started.ok, isTrue, reason: started.message);
    expect(started.message, '已开始计时 08:00');
    expect(handled.last.name, 'start_step');
    expect(handled.last.arguments, {'task_id': 'egg-0'});

    final badTask = workspace.handleTool('start_step', {'task_id': 'missing'});
    expect(badTask.ok, isFalse);

    final renamed = workspace.handleTool('rename_cook', {
      'cook': 1,
      'name': '老王',
    });
    expect(renamed.ok, isTrue, reason: renamed.message);
    expect(workspace.cookNames, {1: '老王'});
    expect(handled.last.name, 'sync_cook_names');
    expect(handled.last.arguments['cook_names'], {'1': '老王'});

    final preview = workspace.handleTool('preview_change', {'cooks': 3});
    expect(preview.ok, isTrue, reason: preview.message);
    expect(preview.data['ready_delta_minutes'], -5);
    expect(handled.last.name, 'preview_change');
    expect(workspace.revision, 1);

    final badResource = workspace.handleTool('adjust_resources', {
      'burners': 3,
    });
    expect(badResource.ok, isFalse);
    expect(badResource.message, contains('只能调整下厨人数'));

    final cooks = workspace.handleTool('adjust_resources', {'cooks': 3});
    expect(cooks.ok, isTrue, reason: cooks.message);
    expect(workspace.brief.cooks, 3);
    expect(handled.last.name, 'adjust_resources');
    expect(handled.last.arguments, {'cooks': 3});

    final shifted = workspace.handleTool('shift_serve_at', {'minutes': 15});
    expect(shifted.ok, isTrue, reason: shifted.message);
    expect(workspace.brief.serveAt, DateTime(2026, 12, 21, 19, 15));
    expect(handled.last.name, 'shift_serve_at');
    expect(handled.last.arguments, {'minutes': 15});

    final undo = workspace.handleTool('undo', const {});
    expect(undo.ok, isFalse);
    expect(undo.message, contains('暂不支持撤销'));

    final startedDish = workspace.menu.first;
    final replacement = _candidateOutside(workspace, replacing: startedDish.id);
    final blocked = workspace.handleTool('replace_dish', {
      'dish_id': startedDish.id,
      'replacement_id': replacement.id,
    });
    expect(blocked.ok, isFalse);
    expect(blocked.message, contains('已经开始'));
    expect(handled.where((call) => call.name == 'replace_dish'), isEmpty);
  });

  test('cooking planning-only step tools are rejected before cooking', () {
    final workspace = _workspace();
    final result = workspace.handleTool('start_step', {'task_id': 'egg-0'});
    expect(result.ok, isFalse);
    expect(result.message, contains('进入做菜计时'));
  });
}
