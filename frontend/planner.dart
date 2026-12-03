import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import '../mobile/lib/meal_planner.dart';
import '../mobile/lib/menu_adjustments.dart';
import '../mobile/lib/recipe_data.dart';
import '../mobile/lib/recipe_guides.dart';
import '../mobile/lib/recipe_portions.dart' show scaleRecipeInstruction;
import '../mobile/lib/serving_plan.dart';
import 'cooking_tasks.dart';

final _byId = <String, Dish>{};
final _covers = <String, dynamic>{};

void main() {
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
  if (method == 'init') {
    installRecipeData(
      readRecipeData(
        input['recipes'] as String,
        localization: input['translation'] as String,
      ),
    );
    _byId.addEntries(dishes.map((dish) => MapEntry(dish.id, dish)));
    _covers.addAll(
      jsonDecode(input['covers'] as String) as Map<String, dynamic>,
    );
    return dishes.map(_summary).toList();
  }
  final brief = _brief(input['brief'] as Map);
  final menu = (input['menu'] as List? ?? []).map((id) => _byId[id]!).toList();
  final now = input['now'] as int;
  return switch (method) {
    'propose' => _propose(brief, input['autoCount'] == true),
    'plan' => _plan(
      brief,
      menu,
      now,
      (input['prepared'] as List? ?? []).cast<String>().toSet(),
      input['suggest'] != false,
      input['tableGuide'] == true,
    ),
    'live' => _live(
      brief,
      menu,
      input['facts'] as Map,
      now,
      (input['prepared'] as List? ?? []).cast<String>().toSet(),
      input['tableGuide'] == true,
      (input['durations'] as Map? ?? const {}),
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
  inventory: ingredientNames(values['inventory'] as String),
  savedTaste: values['taste'] as String? ?? '',
  favorites: (values['favorites'] as List? ?? []).cast<String>().toSet(),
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
        : info == null
        ? null
        : 'recipe_covers/' + dish.id + '.jpg',
    'tags': dish.tags,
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
  final candidates = brief.candidates(requirePrices: true);
  final manual = brief.locked.length == brief.count;
  final selected = manual
      ? brief.locked.map((id) => _byId[id]!).toList()
      : chooseMenu(brief, candidates);
  _validate(brief, selected);
  return {
    'ids': selected.map((dish) => dish.id).toList(),
    'modelRequest': manual
        ? null
        : {
            'meal': {
              ...brief.toJson(includeDishCount: !autoCount),
              'available_minutes': brief.serveAt
                  .difference(DateTime.now())
                  .inMinutes,
            },
            'candidates': [
              for (final dish in shortlistRecipes(brief, candidates, 24))
                {
                  'id': dish.id,
                  'name': dish.name,
                  'family': dish.family,
                  'course': dish.mealCourse.label,
                  'total_cents': dish.costCents(brief.people),
                  'estimated_minutes': dish.estimatedMinutes,
                  'tags': dish.tags.take(6).toList(),
                  'tastes': recipeTastes(dish).toList(),
                },
            ],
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
) {
  _validate(brief, menu);
  final cooking = tableGuide ? buildTableCooking(brief, menu, prepared) : null;
  final tasks = cooking?.tasks ?? mealTasks(menu);
  final tasksById = {for (final task in tasks) task.id: task};
  final resources = tableGuide ? tableResources(brief) : brief.resources;
  final plan = planForServing(
    brief,
    menu,
    availableFrom: DateTime.fromMillisecondsSinceEpoch(now),
    prepared: prepared,
    taskGraph: tasks,
    kitchenResources: resources,
  );
  final adjustments = suggest && plan.status != ServingStatus.feasible
      ? calculateAdjustments(
          (
            brief: brief,
            menu: menu,
            candidates: shortlistRecipes(
              brief,
              brief.candidates(requirePrices: true),
              24,
            ),
            availableFrom: DateTime.fromMillisecondsSinceEpoch(now),
            prepared: prepared,
            baseline: plan,
          ),
          planMenu: tableGuide
              ? (options, ready) => planForServing(
                  brief,
                  options,
                  availableFrom: DateTime.fromMillisecondsSinceEpoch(now),
                  prepared: ready,
                  thorough: false,
                  taskGraph: buildTableCooking(brief, options, ready).tasks,
                  kitchenResources: resources,
                )
              : null,
        )
      : <MenuAdjustment>[];
  final factors = mealPortionFactors(menu, brief.people);
  return {
    'status': plan.status.name,
    'message': planOutcome(plan),
    'bottleneck': plan.bottleneck,
    'notes': plan.freshness,
    'begin': plan.begin.millisecondsSinceEpoch,
    'ready': plan.readyAt.millisecondsSinceEpoch,
    'target': plan.target.millisecondsSinceEpoch,
    'minutes': plan.minutes,
    'cost': _cost(brief, menu),
    'priced': menu.every((dish) => dish.hasPrice),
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
) {
  final cooking = tableGuide ? buildTableCooking(brief, menu, prepared) : null;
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
  );
  final ordered = tasks.toList()
    ..sort(
      (a, b) => schedule.windows[a.id]!.start.compareTo(
        schedule.windows[b.id]!.start,
      ),
    );
  return {
    'ready': schedule.ready,
    'notes': schedule.freshness,
    'stations': [
      for (final entry in resources.entries)
        if (entry.key != 'cook')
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
          'minutes': task.recipe.minutes,
          'previous': task.previous ?? '',
          if (cooking != null) ...cooking.explain(task),
          'canStart':
              !facts.containsKey(task.id) &&
              (task.previous == null || done.containsKey(task.previous)) &&
              !schedule.windows[task.id]!.lanes.any(occupied.contains),
        },
    ],
  };
}
