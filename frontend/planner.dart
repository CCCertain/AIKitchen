import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import '../mobile/lib/cooking_attention.dart';
import '../mobile/lib/meal_planner.dart';
import '../mobile/lib/meal_assistant.dart';
import '../mobile/lib/menu_adjustments.dart';
import '../mobile/lib/recipe_data.dart';
import '../mobile/lib/recipe_guides.dart';
import '../mobile/lib/recipe_portions.dart' show scaleRecipeInstruction;
import '../mobile/lib/serving_plan.dart';
import 'cooking_tasks.dart';

final _byId = <String, Dish>{};
final _covers = <String, dynamic>{};
final _updatedRecipeIds = <String>{};

void _requireUpdatedRecipes(Iterable<String> ids) {
  final unavailable = ids
      .where((id) => !_updatedRecipeIds.contains(id))
      .map((id) => _byId[id]?.name ?? id);
  if (unavailable.isNotEmpty) {
    throw MealProblem('「${unavailable.join('、')}」尚未更新，请从已更新菜谱中选菜。');
  }
}

List<Dish> _updatedCandidates(MealBrief brief) => brief
    .candidates()
    .where((dish) => _updatedRecipeIds.contains(dish.id))
    .toList();

@JS('webAssistantTurn')
external JSPromise<JSString> _webAssistantTurn(JSString body);
@JS('webAssistantCookingSnapshot')
external JSString _webCookingSnapshot();
@JS('webAssistantCookingTool')
external JSString _webCookingTool(JSString name, JSString body);

MealAssistantAgent? _assistant;

Future<JSString> _askAssistant(MealAssistantAgent? agent, String text) async {
  if (agent == null) return '{"error":"请先打开本餐助手。"}'.toJS;
  try {
    final before = agent.workspace.revision;
    final response = await agent.ask(text);
    final work = agent.workspace;
    final brief = work.brief;
    return jsonEncode({
      'reply': response.text,
      'changed': work.revision != before,
      'ids': work.menu.map((item) => item.id).toList(),
      'cookNames': work.cookNames.map((key, value) => MapEntry('$key', value)),
      'brief': {
        'count': work.menu.length,
        'cooks': brief.cooks,
        'burners': brief.burners,
        'wok': brief.hasWok,
        'rice': brief.hasRiceCooker,
        'steamer': brief.hasSteamer,
        'oven': brief.hasOven,
        'microwave': brief.hasMicrowave,
        'target': brief.serveAt.millisecondsSinceEpoch,
        'toolQuantities': brief.toolQuantities,
      },
    }).toJS;
  } on Object {
    return '{"error":"联网做饭助手暂不可用。"}'.toJS;
  }
}

void main() {
  globalContext['kitchenAssistantAsk'] = ((JSString text) => _askAssistant(
    _assistant,
    text.toDart,
  ).toJS).toJS;
  globalContext['kitchenPlanner'] = ((JSString method, JSString input) {
    try {
      return jsonEncode(
        _call(method.toDart, jsonDecode(input.toDart) as Map<String, dynamic>),
      ).toJS;
    } on MealProblem catch (error) {
      return jsonEncode({'error': error.message}).toJS;
    } catch (_) {
      return jsonEncode({'error': '无法处理当前计划，请核对条件后重试。'}).toJS;
    }
  }).toJS;
}

Object _call(String method, Map<String, dynamic> input) {
  if (method == 'attention') {
    final cue = nextCookingCue(
      (input['tasks'] as List).cast<Map>().map(
        (task) => (
          id: task['id'] as String,
          start: task['start'] as int,
          parents: (task['parents'] as List).cast<String>(),
          ready: task['ready'] as bool,
          watchedHeat: task['watchedHeat'] as bool,
        ),
      ),
      input['facts'] as Map<String, dynamic>,
      input['now'] as int,
    );
    return {
      if (cue != null) ...{
        'id': cue.id,
        'action': cue.action.name,
        'otherChecks': cue.otherChecks,
      },
    };
  }
  if (method == 'attentionRules') {
    return {
      'heat': cookingHeatKinds.toList(),
      'stations': cookingStationOrder,
      'completedMs': recentCookingCompletionMs,
    };
  }
  if (method == 'named') {
    return recipeRequest(input['request'] as String).dishes
        .where((dish) => _updatedRecipeIds.contains(dish.id))
        .map((dish) => dish.id)
        .toList();
  }
  if (method == 'init') {
    final published = readRecipeData(
      input['recipes'] as String,
      localization: input['translation'] as String,
    );
    installRecipeData(published);
    _byId
      ..clear()
      ..addEntries(dishes.map((dish) => MapEntry(dish.id, dish)));
    installRecipeData(published, published: published);
    _covers
      ..clear()
      ..addAll(jsonDecode(input['covers'] as String) as Map<String, dynamic>);
    _updatedRecipeIds
      ..clear()
      ..addAll(
        _covers.entries
            .where(
              (entry) =>
                  entry.value is Map && entry.value['team_updated'] == true,
            )
            .map((entry) => entry.key),
      );
    return dishes
        .where((dish) => _updatedRecipeIds.contains(dish.id))
        .map(_summary)
        .toList();
  }
  final brief = _brief(input['brief'] as Map);
  final menuIds = (input['menu'] as List? ?? []).cast<String>();
  if (method != 'live' && !(method == 'plan' && input['suggest'] == false)) {
    _requireUpdatedRecipes(menuIds);
  }
  if (menuIds.any((id) => !_byId.containsKey(id))) {
    throw const MealProblem('原计划含有已移除的菜谱，请从当前菜谱库重新选菜。');
  }
  final menu = menuIds.map((id) => _byId[id]!).toList();
  if (method == 'recipe') _requireUpdatedRecipes([input['id'] as String]);
  final now = input['now'] as int;
  if (method == 'assistantOpen') {
    final cooking = input['cooking'] == true;
    _assistant = MealAssistantAgent(
      workspace: MealWorkspace(
        brief: brief,
        menu: menu,
        availableFrom: DateTime.fromMillisecondsSinceEpoch(now),
        prepared: (input['prepared'] as List? ?? []).cast<String>().toSet(),
        cookNames: {
          for (final entry in (input['cookNames'] as Map? ?? {}).entries)
            int.parse(entry.key as String): entry.value as String,
        },
        stage: cooking ? 'cooking' : 'planning',
        cookingSnapshot: cooking
            ? () => (jsonDecode(_webCookingSnapshot().toDart) as Map)
                  .cast<String, Object?>()
            : null,
        cookingToolHandler: cooking
            ? (name, args) {
                final result = jsonDecode(
                  _webCookingTool(name.toJS, jsonEncode(args).toJS).toDart,
                ) as Map;
                final message = result['message'] as String;
                return result['ok'] == true
                    ? AssistantToolResult.ok(
                        message,
                        (result['data'] as Map? ?? {}).cast<String, Object?>(),
                      )
                    : AssistantToolResult.error(message);
              }
            : null,
      ),
      client: ({required messages, required context}) async {
        final raw = await _webAssistantTurn(
          jsonEncode({'messages': messages, 'context': context}).toJS,
        ).toDart;
        final result = jsonDecode(raw.toDart) as Map;
        return AssistantModelTurn(
          reply: result['reply'] as String,
          toolCalls: [
            for (final call in result['tool_calls'] as List)
              AssistantToolCall(
                name: call['name'] as String,
                arguments: (call['arguments'] as Map).cast<String, Object?>(),
              ),
          ],
        );
      },
    );
    return {'ok': true};
  }
  return switch (method) {
    'propose' => _propose(brief, input['autoCount'] == true),
    'balance' => _balance(brief, menu, now),
    'plan' => _plan(
      brief,
      menu,
      now,
      (input['prepared'] as List? ?? []).cast<String>().toSet(),
      input['suggest'] != false,
      input['tableGuide'] == true,
      const {2, tableGraphVersion}.contains(input['graphVersion']),
      input['graph'] as Map?,
    ),
    'live' => _live(
      brief,
      menu,
      input['facts'] as Map,
      now,
      (input['prepared'] as List? ?? []).cast<String>().toSet(),
      input['tableGuide'] == true,
      (input['durations'] as Map? ?? const {}),
      const {2, tableGraphVersion}.contains(input['graphVersion']),
      input['graph'] as Map?,
    ),
    'recipe' => _detail(
      _byId[input['id']]!,
      brief.people,
      mealPortionFactors(menu, brief.people)[input['id']] ?? 1,
      (input['spoon'] as num?)?.toDouble(),
    ),
    _ => throw const MealProblem('功能未找到。'),
  };
}

MealBrief _brief(Map values) => MealBrief(
  scene: values['scene'] as String,
  people: values['people'] as int,
  count: values['count'] as int,
  budgetCents: (values['budget'] as int) * 100,
  serveAt: DateTime.fromMillisecondsSinceEpoch(values['target'] as int),
  request: values['request'] as String,
  avoid: values['avoid'] as String,
  cooks: values['cooks'] as int,
  burners: values['burners'] as int,
  hasWok: values['wok'] == true,
  hasSteamer: values['steamer'] == true,
  hasRiceCooker: values['rice'] == true,
  hasOven: values['oven'] == true,
  hasMicrowave: values['microwave'] == true,
  toolQuantities: {
    if (values['toolQuantities'] case final Map quantities)
      for (final entry in quantities.entries)
        if (kitchenResourceNames.containsKey(entry.key) && entry.value is int)
          entry.key as String: (entry.value as int).clamp(0, 4),
  },
  inventory: ingredientNames(values['inventory'] as String),
  savedTaste: values['taste'] as String? ?? '',
  favorites: (values['favorites'] as List? ?? []).cast<String>().toSet(),
  lessLiked: (values['lessLiked'] as List? ?? []).cast<String>().toSet(),
  recentSuggestions: (values['recent'] as List? ?? []).cast<String>().toSet(),
  completedRecipeCounts: {
    for (final entry in (values['completedCounts'] as Map? ?? const {}).entries)
      if (entry.key is String && entry.value is int)
        entry.key as String: entry.value as int,
  },
  cookingHistory: [
    for (final entry in (values['history'] as Map? ?? const {}).entries)
      if (_byId[entry.key] case final dish?)
        (dish: dish, meals: entry.value as int),
  ],
  locked: (values['locked'] as List).cast<String>().toSet(),
);

Map<String, Object?> _summary(Dish dish) {
  final featured = const {
    'egg',
    'fish',
    'noodle',
    'cucumber',
  }.contains(dish.id);
  final info = _covers[dish.id] as Map?;
  final illustrated = dish.profile?.illustrated == true;
  return {
    'id': dish.id,
    'name': dish.name,
    'kind': dish.kind,
    'image': illustrated
        ? 'recipe_steps/' + dish.id + '-0.jpg'
        : featured
        ? 'recipe-' + dish.id + '.jpg'
        : info == null || info['text_only'] == true
        ? null
        : 'recipe_covers/' + dish.id + '.jpg',
    'tags': dish.tags,
    'category': dish.category,
    'catalogFilters': [
      for (final term in ['减脂', '减脂餐', '非减脂', '非减脂餐', '低卡', '低热量', '素食', '素食餐'])
        if (dish.matchesCatalogFilter(term) == true) term,
    ],
    'searchNames': dish.amounts
        .take(12)
        .map((item) => item.displayName)
        .toList(),
    'minutes': dish.estimatedMinutes,
    'origin': dish.profile?.originLabel,
    'originalName': dish.profile?.originalName,
    'credit': info == null || featured || illustrated
        ? null
        : [info['author'], info['license']].whereType<String>().join(' · '),
    'illustration': featured || illustrated || info?['generated'] == true,
  };
}

Map<String, Object?> _propose(MealBrief brief, bool autoCount) {
  if (brief.request.trim().isEmpty && brief.locked.isEmpty) {
    throw const MealProblem('请描述这顿饭，或从菜谱库选菜。');
  }
  _requireUpdatedRecipes(brief.locked);
  final candidates = _updatedCandidates(brief);
  final manual = brief.locked.length == brief.count;
  final selected = manual
      ? brief.locked.map((id) => _byId[id]!).toList()
      : chooseMenu(brief, candidates);
  _validate(brief, selected);
  final pricedCandidates = candidates.where((dish) => dish.hasPrice).toList();
  final canVerifyOnline = !manual && selected.every((dish) => dish.hasPrice);
  return {
    'ids': selected.map((dish) => dish.id).toList(),
    'automatic': !manual,
    'modelRequest': !canVerifyOnline
        ? null
        : {
            'meal': {
              ...brief.toJson(
                includeDishCount: !autoCount,
                includeFeedback: false,
              ),
              'available_minutes': brief.serveAt
                  .difference(DateTime.now())
                  .inMinutes,
            },
            'eligible_ids': pricedCandidates.map((dish) => dish.id).toList(),
            'ranked_ids': shortlistRecipes(
              brief,
              pricedCandidates,
              24,
            ).map((dish) => dish.id).toList(),
          },
  };
}

int _cost(MealBrief brief, List<Dish> menu) =>
    menu.fold(0, (total, dish) => total + dish.costCents(brief.people));

void _validate(MealBrief brief, List<Dish> menu) {
  if (menu.length != brief.count ||
      menu.isEmpty ||
      menu.length > 8 ||
      menu.map((dish) => dish.family).toSet().length != menu.length ||
      !menu.map((dish) => dish.id).toSet().containsAll(brief.locked)) {
    throw const MealProblem('请核对菜数或重复选择的同类菜。');
  }
  if (menu.any((dish) => !brief.allowsIngredients(dish))) {
    throw const MealProblem('菜单有菜品与忌口冲突，请调整后再试。');
  }
  if (menu.any(
    (dish) => dish.steps.any(
      (step) =>
          step.needs.any((need) => brief.resources[need]?.isEmpty ?? true),
    ),
  )) {
    throw const MealProblem('有菜需要尚未启用的厨具，请补充厨具或换菜。');
  }
  if (_cost(brief, menu) > brief.budgetCents) {
    throw const MealProblem('当前菜单超过预算，请调整后再试。');
  }
}

List<String> _balance(MealBrief brief, List<Dish> menu, int now) {
  _requireUpdatedRecipes(menu.map((dish) => dish.id));
  _validate(brief, menu);
  final balanced = improveMenuBalance(
    brief,
    menu,
    _updatedCandidates(brief).where((dish) => dish.hasPrice).toList(),
    availableMinutes: brief.serveAt
        .difference(DateTime.fromMillisecondsSinceEpoch(now))
        .inMinutes,
  );
  return balanced.map((dish) => dish.id).toList();
}

Map<String, Object?> _detail(
  Dish dish,
  int people,
  double factor,
  double? spoon,
) {
  final profile = dish.profile;
  final base = dish.portionBase(const {});
  final portions = people * factor;
  final directions = profile?.directions;
  return {
    ..._summary(dish),
    'scaleKnown': base != null,
    'ingredients': [
      for (final item in dish.amounts)
        {
          'name': item.displayName,
          'amount': item.scaled(portions, base) ?? item.displayRaw,
          if (spoon != null &&
              spoon > 0 &&
              base != null &&
              item.seasoning &&
              item.unit == 'mL' &&
              item.quantity != null)
            'measure':
                '约 ' +
                recipeQuantity(
                  item.quantity! * portions / base / spoon,
                  '平勺',
                  maximum: item.maximum == null
                      ? null
                      : item.maximum! * portions / base / spoon,
                ),
        },
    ],
    'directions': [
      if (directions != null)
        for (final (i, step) in directions.indexed)
          {
            'title': step.title,
            'detail': scaleRecipeInstruction(
              profile!.translatedSteps.elementAtOrNull(i) ?? step.detail,
              portions,
              base,
            ),
            'minutes': step.minutes,
            'image': step.image == null
                ? null
                : 'recipe_steps/' +
                      dish.id +
                      '-' +
                      step.image.toString() +
                      '.jpg',
          }
      else
        for (final step in recipeGuides[dish.id]?.steps ?? [])
          {'title': step.title, 'detail': step.detail},
    ],
  };
}

Map<String, Object?> _plan(
  MealBrief brief,
  List<Dish> menu,
  int now,
  Set<String> prepared,
  bool suggest,
  bool tableGuide,
  bool shared,
  Map? graph,
) {
  if (suggest) _requireUpdatedRecipes(menu.map((dish) => dish.id));
  _validate(brief, menu);
  final cooking = tableGuide
      ? graph == null
            ? buildTableCooking(brief, menu, prepared, legacy: !shared)
            : TableCooking.restore(graph)
      : null;
  final tasks = cooking?.tasks ?? mealTasks(menu);
  final tasksById = {for (final task in tasks) task.id: task};
  final resources = tableGuide ? tableResources(brief) : brief.resources;
  for (final task in tasks) {
    if (task.advancePrep && prepared.contains(task.id)) continue;
    for (final need in task.recipe.needs) {
      if (resources[need]?.isNotEmpty != true) {
        throw MealProblem(
          '「${task.recipe.title}」需要${kitchenResourceNames[need]}，请调整厨房条件。',
        );
      }
    }
  }
  final plan = planForServing(
    brief,
    menu,
    availableFrom: DateTime.fromMillisecondsSinceEpoch(now),
    prepared: prepared,
    taskGraph: tasks,
    kitchenResources: resources,
    dependencies: cooking?.dependencies ?? const {},
    taskDishes: cooking?.dishes ?? const {},
  );
  final adjustments = suggest && plan.status != ServingStatus.feasible
      ? calculateAdjustments(
          (
            brief: brief,
            menu: menu,
            candidates: shortlistRecipes(brief, _updatedCandidates(brief), 24),
            availableFrom: DateTime.fromMillisecondsSinceEpoch(now),
            prepared: prepared,
            baseline: plan,
          ),
          planMenu: tableGuide
              ? (options, ready) {
                  final candidate = buildTableCooking(
                    brief,
                    options,
                    ready,
                    legacy: !shared,
                  );
                  return planForServing(
                    brief,
                    options,
                    availableFrom: DateTime.fromMillisecondsSinceEpoch(now),
                    prepared: ready,
                    thorough: false,
                    taskGraph: candidate.tasks,
                    kitchenResources: resources,
                    dependencies: candidate.dependencies,
                    taskDishes: candidate.dishes,
                  );
                }
              : null,
        )
      : <MenuAdjustment>[];
  final factors = mealPortionFactors(menu, brief.people);
  return {
    if (shared && cooking != null) 'graph': cooking.toJson(),
    'status': plan.status.name,
    'mixPenalty': menuMixPenalty(brief, menu),
    'message': planOutcome(plan),
    'bottleneck': plan.bottleneck,
    'notes': plan.freshness,
    'begin': plan.begin.millisecondsSinceEpoch,
    'ready': plan.readyAt.millisecondsSinceEpoch,
    'target': plan.target.millisecondsSinceEpoch,
    'minutes': plan.minutes,
    'cost': _cost(brief, menu),
    'priced': menu.every((dish) => dish.hasPrice),
    if (feasibleMenuSwap(adjustments) case final swap?)
      'feasibleSwap': swap.menu.map((dish) => dish.id).toList(),
    'adjustments': [
      for (final option in adjustments)
        {
          'title': option.title,
          'ids': option.menu.map((dish) => dish.id).toList(),
          'prepared': option.prepared.toList(),
          'ready': option.plan.readyAt.millisecondsSinceEpoch,
        },
    ],
    'preparedTasks': [
      for (final task in tasks)
        if (prepared.contains(task.id) && task.advancePrep) task.id,
    ],
    'menu': [
      for (final dish in menu)
        {
          ..._summary(dish),
          'portion': mealPortionLabel(
            dish,
            brief.people,
            factors[dish.id] ?? 1,
            const {},
          ),
          'cost': dish.hasPrice ? dish.costCents(brief.people) : null,
        },
    ],
    'shopping': [
      for (final item in shoppingAmounts(
        menu,
        brief.people,
        portionFactors: factors,
      ))
        {'name': item.name, 'amount': item.amount},
    ],
    'tasks': [
      for (final step in plan.steps)
        {
          'id': step.id,
          'dish': step.dish,
          'title': step.title,
          'lanes': step.resources,
          'start': plan.begin.millisecondsSinceEpoch + step.start * minuteMs,
          'end': plan.begin.millisecondsSinceEpoch + step.end * minuteMs,
          'minutes': step.minutes,
          if (cooking != null) ...cooking.explain(tasksById[step.id]!),
        },
    ],
  };
}

Map<String, Object?> _live(
  MealBrief brief,
  List<Dish> menu,
  Map facts,
  int now,
  Set<String> prepared,
  bool tableGuide,
  Map durations,
  bool shared,
  Map? graph,
) {
  final cooking = tableGuide
      ? graph == null
            ? buildTableCooking(brief, menu, prepared, legacy: !shared)
            : TableCooking.restore(graph)
      : null;
  final tasks = cooking?.tasks ?? mealTasks(menu);
  final scheduledTasks = tasks.map((task) {
    final seconds = durations[task.id];
    if (facts.containsKey(task.id) ||
        seconds is! int ||
        seconds < 1 ||
        seconds > 43200) {
      return task;
    }
    return (
      id: task.id,
      dish: task.dish,
      previous: task.previous,
      recipe: (
        title: task.recipe.title,
        minutes: (seconds / 60).ceil(),
        needs: task.recipe.needs,
      ),
      servingWindow: task.servingWindow,
      advancePrep: task.advancePrep,
    );
  }).toList();
  final resources = tableGuide ? tableResources(brief) : brief.resources;
  final done = <String, ActualWindow>{};
  final active = <String, ActualWindow>{};
  for (final task in tasks) {
    final fact = facts[task.id] as Map?;
    if (fact == null) continue;
    final start = fact['start'] as int;
    final lanes = (fact['lanes'] as List).cast<String>();
    if (fact['status'] == 'done') {
      done[task.id] = (start: start, end: fact['end'] as int, lanes: lanes);
    } else {
      final deadline = fact['deadline'] as int;
      final end = fact['status'] == 'paused'
          ? now + (fact['remaining'] as int)
          : deadline > now
          ? deadline
          : now + minuteMs;
      active[task.id] = (start: start, end: end, lanes: lanes);
    }
  }
  final occupied = active.values.expand((slot) => slot.lanes).toSet();
  final schedule = scheduleForServing(
    scheduledTasks,
    resources,
    now,
    brief.serveAt.millisecondsSinceEpoch,
    done: done,
    active: active,
    thorough: false,
    dependencies: cooking?.dependencies ?? const {},
  );
  final ordered = tasks.toList()
    ..sort(
      (a, b) => schedule.windows[a.id]!.start.compareTo(
        schedule.windows[b.id]!.start,
      ),
    );
  final startable = {
    for (final task in ordered)
      if (!facts.containsKey(task.id) &&
          taskParents(
            task,
            cooking?.dependencies ?? const {},
          ).every(done.containsKey))
        task.id: freeTaskLanes(
          task,
          resources,
          occupied,
          schedule.windows[task.id]!.lanes,
        ),
  };
  final prepUntil = soloPrepUntil(brief.cooks, facts, tasks, now);
  bool suggested(DishTask t) => canSuggestNow(
      t, schedule.windows[t.id]!, now, prepUntil, schedule.ready);
  final readyNow = [
    for (final task in ordered)
      if (startable[task.id] != null &&
          suggested(task))
        task,
  ];
  final parallelStarts = parallelStartLanes(
    readyNow,
    resources,
    occupied,
    preferred: {
      for (final task in readyNow) task.id: schedule.windows[task.id]!.lanes,
    },
  );
  return {
    'ready': schedule.ready,
    'notes': schedule.freshness,
    'stations': [
      for (final entry in resources.entries)
        for (final name in entry.value) {'id': name, 'kind': entry.key},
    ],
    'tasks': [
      for (final task in ordered)
        {
          'id': task.id,
          'dish': task.dish,
          'title': task.recipe.title,
          'start': schedule.windows[task.id]!.start,
          'end': schedule.windows[task.id]!.end,
          'lanes': schedule.windows[task.id]!.lanes,
          if (startable[task.id] case final lanes?) 'startLanes': lanes,
          'minutes': task.recipe.minutes,
          'needs': task.recipe.needs.toList(),
          'previous': task.previous ?? '',
          'serving': task.servingWindow != null,
          if (cooking != null) ...cooking.explain(task),
          if (cooking?.handoff(task, facts, resources) case final transfer?)
            'handoff': {'id': transfer.task.id, 'lanes': transfer.lanes},
          'canStart': startable[task.id] != null,
          'parallelStart': parallelStarts.containsKey(task.id),
          if (parallelStarts[task.id] case final lanes?) 'parallelLanes': lanes,
        },
    ],
  };
}
