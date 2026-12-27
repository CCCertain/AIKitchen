import 'dart:convert';

import 'meal_planner.dart';
import 'serving_plan.dart';
import 'table_cooking.dart';

class AssistantToolResult {
  const AssistantToolResult._(this.ok, this.message, this.data);

  factory AssistantToolResult.ok(
    String message, [
    Map<String, Object?> data = const {},
  ]) => AssistantToolResult._(true, message, data);

  factory AssistantToolResult.error(
    String message, [
    Map<String, Object?> data = const {},
  ]) => AssistantToolResult._(false, message, data);

  final bool ok;
  final String message;
  final Map<String, Object?> data;

  Map<String, Object?> toJson() => {'ok': ok, 'message': message, 'data': data};
}

class AssistantToolCall {
  const AssistantToolCall({required this.name, required this.arguments});

  final String name;
  final Map<String, Object?> arguments;

  Map<String, Object?> toJson() => {'name': name, 'arguments': arguments};
}

class AssistantModelTurn {
  const AssistantModelTurn({required this.reply, this.toolCalls = const []});

  final String reply;
  final List<AssistantToolCall> toolCalls;
}

typedef AssistantTurnClient = Future<AssistantModelTurn> Function({
  required List<Map<String, Object?>> messages,
  required Map<String, Object?> context,
});

/// 读取实际做菜页的当前进度、计时与排程预测；只读。
typedef CookingSnapshotReader = Map<String, Object?> Function();

/// 执行实际做菜页的本地操作；由做菜页校验当前工序状态、持久化并更新界面。
typedef CookingToolHandler = AssistantToolResult Function(
  String name,
  Map<String, Object?> arguments,
);

class AssistantReply {
  const AssistantReply({
    required this.text,
    required this.toolResults,
    required this.rounds,
  });

  final String text;
  final List<AssistantToolResult> toolResults;
  final int rounds;
}

class _WorkspaceState {
  const _WorkspaceState(
    this.brief,
    this.menu,
    this.cookNames,
    this.selectedDishId,
  );

  final MealBrief brief;
  final List<Dish> menu;
  final Map<int, String> cookNames;
  final String? selectedDishId;
}

/// 手机本地的本次做饭会话与工具执行器。
///
/// 模型只负责提出工具调用；所有预算、忌口、厨具与排程校验都在这里完成。
class MealWorkspace {
  MealWorkspace({
    required MealBrief brief,
    required List<Dish> menu,
    DateTime? availableFrom,
    Set<String> prepared = const {},
    Map<int, String> cookNames = const {},
    String? selectedDishId,
    this.stage = 'planning',
    this.cookingSnapshot,
    this.cookingToolHandler,
  }) : _brief = brief,
       _menu = List.of(menu),
       _cookNames = {...cookNames},
       _selectedDishId = selectedDishId ?? menu.firstOrNull?.id,
       prepared = Set.of(prepared),
       availableFrom = availableFrom ?? DateTime.now();

  final DateTime availableFrom;
  final Set<String> prepared;
  final String stage;
  final CookingSnapshotReader? cookingSnapshot;
  final CookingToolHandler? cookingToolHandler;

  MealBrief _brief;
  List<Dish> _menu;
  Map<int, String> _cookNames;
  String? _selectedDishId;
  final List<_WorkspaceState> _undoStack = [];
  int _revision = 0;

  MealBrief get brief => _brief;
  List<Dish> get menu => List.unmodifiable(_menu);
  Map<int, String> get cookNames => Map.unmodifiable(_cookNames);
  String? get selectedDishId => _selectedDishId;
  int get revision => _revision;
  int get undoCount => _undoStack.length;

  String cookLane(int cook) => '备餐人 $cook';

  String cookDisplayName(int cook) => _cookNames[cook] ?? cookLane(cook);

  void selectDish(String? dishId) {
    if (dishId != null && !_menu.any((dish) => dish.id == dishId)) {
      return;
    }
    _selectedDishId = dishId;
  }

  Map<String, Object?> snapshot() {
    if (stage == 'cooking' && cookingSnapshot != null) {
      final cooking = cookingSnapshot!();
      final schedule = cooking['forecast'];
      return {
        'stage': 'cooking',
        'brief': _briefSummary(),
        'menu': _menuSummary(),
        'cooks': _cookSummary(),
        'selected_dish_id': _selectedDishId,
        'prepared': prepared.toList(),
        'cooking': cooking,
        'schedule': schedule is Map ? schedule : const <String, Object?>{},
      };
    }
    final schedule = <String, Object?>{};
    try {
      schedule.addAll(_scheduleSummary(_planFor(_brief, _menu)));
    } on MealProblem catch (error) {
      schedule['error'] = error.message;
    }
    return {
      'stage': stage,
      'brief': _briefSummary(),
      'menu': _menuSummary(),
      'cooks': _cookSummary(),
      'selected_dish_id': _selectedDishId,
      'prepared': prepared.toList(),
      'schedule': schedule,
    };
  }

  Map<String, Object?> _briefSummary() => {
    'scene': _brief.scene,
    'people': _brief.people,
    'dish_count': _brief.count,
    'budget_cents': _brief.budgetCents,
    'serve_at': _brief.serveAt.toIso8601String(),
    'request': _brief.request,
    'avoid': _brief.avoid,
    'excluded': _brief.excluded.toList(),
    'cooks': _brief.cooks,
    'burners': _brief.burners,
    'tool_quantities': _toolQuantitiesSnapshot(),
  };

  AssistantToolResult handleTool(String name, Map<String, Object?> arguments) {
    try {
      if (name == 'get_state') {
        return AssistantToolResult.ok('已读取当前做饭状态。', {'state': snapshot()});
      }
      if (stage == 'cooking' && cookingToolHandler != null) {
        final delegated = _handleCookingTool(name, arguments);
        if (delegated != null) return delegated;
      }
      return switch (name) {
        'get_state' => AssistantToolResult.ok('已读取当前做饭状态。', {
          'state': snapshot(),
        }),
        'search_recipes' => _searchRecipes(arguments),
        'replace_dish' => _replaceDish(arguments),
        'add_dish' => _addDish(arguments),
        'remove_dish' => _removeDish(arguments),
        'rename_cook' => _renameCook(arguments),
        'adjust_resources' => _adjustResources(arguments),
        'shift_serve_at' => _shiftServeAt(arguments),
        'preview_change' => _previewChange(arguments),
        'undo' => _undo(),
        'start_step' ||
        'pause_step' ||
        'resume_step' ||
        'complete_step' ||
        'extend_step' => AssistantToolResult.error('当前还在规划阶段，进入做菜计时后才能操作工序。'),
        _ => AssistantToolResult.error('未知工具：$name'),
      };
    } on FormatException catch (error) {
      return AssistantToolResult.error(error.message);
    } on MealProblem catch (error) {
      return AssistantToolResult.error(error.message);
    }
  }

  AssistantToolResult? _handleCookingTool(
    String name,
    Map<String, Object?> arguments,
  ) {
    switch (name) {
      case 'replace_dish':
        return _cookingReplaceDish(arguments);
      case 'add_dish':
        return _cookingAddDish(arguments);
      case 'remove_dish':
        return _cookingRemoveDish(arguments);
      case 'rename_cook':
        final result = _renameCook(arguments);
        if (!result.ok) return result;
        final synced = cookingToolHandler!('sync_cook_names', {
          'cook_names': {
            for (final entry in _cookNames.entries) '${entry.key}': entry.value,
          },
        });
        return synced.ok ? result : synced;
      case 'adjust_resources':
        return _cookingAdjustResources(arguments);
      case 'shift_serve_at':
        return _cookingShiftServeAt(arguments);
      case 'preview_change':
      case 'start_step':
      case 'pause_step':
      case 'resume_step':
      case 'complete_step':
      case 'extend_step':
        return cookingToolHandler!(name, arguments);
      case 'undo':
        return AssistantToolResult.error('开始做饭后暂不支持撤销，请直接告诉我怎么调整回来。');
      default:
        return null;
    }
  }

  Set<String> _cookingStartedDishes() {
    final snapshot = cookingSnapshot?.call();
    final raw = snapshot?['started_dish_ids'];
    if (raw is! List) return const {};
    return raw.whereType<String>().toSet();
  }

  AssistantToolResult _cookingReplaceDish(Map<String, Object?> arguments) {
    final targetId = _requiredString(arguments, 'dish_id');
    final replacementId = _requiredString(arguments, 'replacement_id');
    if (targetId == replacementId) {
      return AssistantToolResult.error('替换菜和被替换菜是同一道。');
    }
    final index = _menu.indexWhere((dish) => dish.id == targetId);
    if (index < 0) {
      return AssistantToolResult.error('当前菜单里没有编号为 $targetId 的菜。');
    }
    final current = _menu[index];
    if (_cookingStartedDishes().contains(current.id)) {
      return AssistantToolResult.error('“${current.name}”已经开始做了，不能整道替换。');
    }
    if (prepared.contains('${current.id}-0')) {
      return AssistantToolResult.error('“${current.name}”已经备菜，不能整道替换。');
    }
    if (_brief.locked.contains(current.id)) {
      return AssistantToolResult.error('“${current.name}”是保留菜，不能直接替换。');
    }
    final replacement = _findDish(replacementId);
    if (!_isAvailable(replacement)) {
      return AssistantToolResult.error('“${replacement.name}”不符合当前预算、忌口或厨具条件。');
    }
    if (_menu.any((dish) => dish.id == replacement.id)) {
      return AssistantToolResult.error('“${replacement.name}”已经在菜单里了。');
    }
    final nextMenu = List<Dish>.of(_menu)..[index] = replacement;
    _validateMenu(_brief, nextMenu);
    final handled = cookingToolHandler!('replace_dish', {
      'dish_id': targetId,
      'replacement_id': replacementId,
    });
    if (!handled.ok) return handled;
    _commit(brief: _brief, menu: nextMenu, selectedDishId: replacement.id);
    return AssistantToolResult.ok(handled.message, {
      ...handled.data,
      'menu': _menuSummary(),
    });
  }

  AssistantToolResult _cookingAddDish(Map<String, Object?> arguments) {
    final dishId = _requiredString(arguments, 'dish_id');
    if (_menu.length >= 8) {
      return AssistantToolResult.error('菜单已经有 8 道菜，不能再加了。');
    }
    final dish = _findDish(dishId);
    if (!_isAvailable(dish)) {
      return AssistantToolResult.error('“${dish.name}”不符合当前预算、忌口或厨具条件。');
    }
    if (_menu.any((item) => item.id == dish.id)) {
      return AssistantToolResult.error('“${dish.name}”已经在菜单里了。');
    }
    final nextMenu = [..._menu, dish];
    final nextBrief = _brief.copyWith(count: nextMenu.length);
    _validateMenu(nextBrief, nextMenu);
    final handled = cookingToolHandler!('add_dish', {'dish_id': dishId});
    if (!handled.ok) return handled;
    _commit(brief: nextBrief, menu: nextMenu, selectedDishId: dish.id);
    return AssistantToolResult.ok(handled.message, {
      ...handled.data,
      'menu': _menuSummary(),
    });
  }

  AssistantToolResult _cookingRemoveDish(Map<String, Object?> arguments) {
    final dishId = _requiredString(arguments, 'dish_id');
    final index = _menu.indexWhere((dish) => dish.id == dishId);
    if (index < 0) {
      return AssistantToolResult.error('当前菜单里没有编号为 $dishId 的菜。');
    }
    if (_menu.length <= 1) {
      return AssistantToolResult.error('菜单至少需要保留 1 道菜。');
    }
    final current = _menu[index];
    if (_cookingStartedDishes().contains(current.id)) {
      return AssistantToolResult.error('“${current.name}”已经开始做了，不能删除。');
    }
    if (prepared.contains('${current.id}-0')) {
      return AssistantToolResult.error('“${current.name}”已经备菜，不能删除。');
    }
    if (_brief.locked.contains(current.id)) {
      return AssistantToolResult.error('“${current.name}”是保留菜，不能直接删除。');
    }
    final nextMenu = List<Dish>.of(_menu)..removeAt(index);
    final nextBrief = _brief.copyWith(count: nextMenu.length);
    _validateMenu(nextBrief, nextMenu);
    final handled = cookingToolHandler!('remove_dish', {'dish_id': dishId});
    if (!handled.ok) return handled;
    final nextSelected = _selectedDishId == dishId
        ? nextMenu[index < nextMenu.length ? index : nextMenu.length - 1].id
        : _selectedDishId;
    _commit(brief: nextBrief, menu: nextMenu, selectedDishId: nextSelected);
    return AssistantToolResult.ok(handled.message, {
      ...handled.data,
      'menu': _menuSummary(),
    });
  }

  AssistantToolResult _cookingAdjustResources(Map<String, Object?> arguments) {
    const cookingTools = {
      'burners',
      'wok',
      'steamer',
      'rice_cooker',
      'oven',
      'microwave',
    };
    if (cookingTools.any(arguments.containsKey)) {
      return AssistantToolResult.error('开始做饭后只能调整下厨人数，厨具数量请在开始前调整。');
    }
    final cooks = _optionalInt(arguments, 'cooks', min: 1, max: 8);
    if (cooks == null) {
      return AssistantToolResult.error('请指定要调整的下厨人数。');
    }
    if (cooks == _brief.cooks) {
      return AssistantToolResult.error('当前已经有 $cooks 人下厨。');
    }
    final handled = cookingToolHandler!('adjust_resources', {'cooks': cooks});
    if (!handled.ok) return handled;
    _commit(
      brief: _brief.copyWith(cooks: cooks),
      menu: _menu,
      selectedDishId: _selectedDishId,
    );
    return AssistantToolResult.ok(handled.message, {
      ...handled.data,
      'cooks': _cookSummary(),
    });
  }

  AssistantToolResult _cookingShiftServeAt(Map<String, Object?> arguments) {
    final minutes = _requiredInt(arguments, 'minutes', min: -480, max: 480);
    if (minutes == 0) {
      return AssistantToolResult.error('平移分钟数不能为 0。');
    }
    final target = _brief.serveAt.add(Duration(minutes: minutes));
    final handled = cookingToolHandler!('shift_serve_at', {'minutes': minutes});
    if (!handled.ok) return handled;
    _commit(
      brief: _brief.copyWith(serveAt: target),
      menu: _menu,
      selectedDishId: _selectedDishId,
    );
    return AssistantToolResult.ok(handled.message, {
      ...handled.data,
      'serve_at': target.toIso8601String(),
    });
  }

  ServingPlan _planFor(MealBrief brief, List<Dish> menu) => planTableForServing(
    brief,
    menu,
    availableFrom: availableFrom,
    prepared: prepared,
    thorough: false,
  );

  Map<String, Object?> _scheduleSummary(ServingPlan plan) => {
    'status': plan.status.name,
    'ready_at': plan.readyAt.toIso8601String(),
    'target_at': plan.target.toIso8601String(),
    'late_minutes': plan.lateMinutes,
    'minutes': plan.minutes,
    'freshness_penalty': plan.freshnessPenalty,
    'bottleneck': plan.bottleneck,
    'step_count': plan.steps.length,
    'steps': [
      for (final step in plan.steps.take(24))
        {
          'id': step.id,
          'dish': step.dish,
          'title': step.title,
          'start_minute': step.start,
          'minutes': step.minutes,
          'resources': step.resources,
        },
    ],
  };

  Map<String, Object?> _toolQuantitiesSnapshot() => {
    'wok': _toolCount('wok'),
    'steamer': _toolCount('steamer'),
    'rice_cooker': _toolCount('rice_cooker'),
    'oven': _toolCount('oven'),
    'microwave': _toolCount('microwave'),
  };

  int _toolCount(String kind) {
    final enabled = switch (kind) {
      'wok' => _brief.hasWok,
      'steamer' => _brief.hasSteamer,
      'rice_cooker' => _brief.hasRiceCooker,
      'oven' => _brief.hasOven,
      'microwave' => _brief.hasMicrowave,
      _ => false,
    };
    if (!enabled) return 0;
    return (_brief.toolQuantities[kind] ?? 1).clamp(1, 4);
  }

  List<Map<String, Object?>> _menuSummary() => [
    for (final (index, dish) in _menu.indexed)
      {
        'index': index + 1,
        'id': dish.id,
        'name': dish.name,
        'kind': dish.category,
        'table_role': dish.tableRole.name,
        'minutes': dish.estimatedMinutes,
        'cost_cents': dish.costCents(_brief.people),
        'tags': dish.recommendationTags,
        'selected': dish.id == _selectedDishId,
      },
  ];

  List<Map<String, Object?>> _cookSummary() => [
    for (var cook = 1; cook <= _brief.cooks; cook++)
      {
        'cook': cook,
        'lane': cookLane(cook),
        'display_name': cookDisplayName(cook),
      },
  ];

  Dish _findDish(String id) {
    for (final dish in dishes) {
      if (dish.id == id) return dish;
    }
    throw FormatException('菜谱库里没有编号为 $id 的菜。');
  }

  bool _isAvailable(Dish dish) =>
      _brief.candidates().any((candidate) => candidate.id == dish.id);

  void _validateMenu(MealBrief brief, List<Dish> menu) {
    if (menu.isEmpty) throw const MealProblem('菜单至少需要保留 1 道菜。');
    if (menu.length > 8) throw const MealProblem('最多安排 8 道菜。');
    final ids = <String>{};
    final families = <String>{};
    var total = 0;
    for (final dish in menu) {
      if (!ids.add(dish.id)) {
        throw const MealProblem('菜单中出现了重复菜品。');
      }
      if (!families.add(dish.family)) {
        throw const MealProblem('菜单里不能同时出现同一主料的两种菜。');
      }
      if (!brief.allowsIngredients(dish)) {
        throw MealProblem('“${dish.name}”与本餐口味、忌口或饮食限制冲突。');
      }
      total += dish.costCents(brief.people);
    }
    if (total > brief.budgetCents) {
      throw const MealProblem('这桌菜总价超过预算。');
    }
  }

  void _commit({
    required MealBrief brief,
    required List<Dish> menu,
    Map<int, String>? cookNames,
    String? selectedDishId,
  }) {
    if (_undoStack.length >= 10) _undoStack.removeAt(0);
    _undoStack.add(
      _WorkspaceState(
        _brief,
        List.of(_menu),
        Map.of(_cookNames),
        _selectedDishId,
      ),
    );
    _brief = brief;
    _menu = List.of(menu);
    if (cookNames != null) _cookNames = Map.of(cookNames);
    _selectedDishId = selectedDishId;
    _revision++;
  }

  AssistantToolResult _searchRecipes(Map<String, Object?> arguments) {
    final query = (_optionalString(arguments, 'query') ?? '').toLowerCase();
    final limit = _optionalInt(arguments, 'limit', min: 1, max: 12) ?? 8;
    final candidates = _brief.candidates();
    final scored = <(int, Dish)>[];
    for (final dish in candidates) {
      final name = dish.name.toLowerCase();
      var score = 0;
      if (query.isNotEmpty) {
        if (dish.matchesCatalogFilter(query) == false) continue;
        if (dish.id.toLowerCase() == query || name == query) score += 200;
        if (name.contains(query)) score += 80;
        if (dish.category.toLowerCase().contains(query)) score += 30;
        if (dish.matchesCatalogTag(query)) {
          score += 20;
        }
        if (dish.ingredientNames.any(
          (item) => item.toLowerCase().contains(query),
        )) {
          score += 15;
        }
        if (query.length >= 2 && dish.id.toLowerCase().contains(query)) {
          score += 10;
        }
        if (score == 0) continue;
      } else {
        score = _brief.discoveryFit(dish) + _brief.tasteFit(dish);
      }
      scored.add((score, dish));
    }
    if (query.isNotEmpty && scored.isEmpty) {
      return AssistantToolResult.error('当前预算、忌口和厨具条件下没有找到与“$query”匹配的候选菜。');
    }
    scored.sort((a, b) {
      final byScore = b.$1.compareTo(a.$1);
      if (byScore != 0) return byScore;
      final byDiscovery = _brief
          .discoveryFit(b.$2)
          .compareTo(_brief.discoveryFit(a.$2));
      if (byDiscovery != 0) return byDiscovery;
      return a.$2.id.compareTo(b.$2.id);
    });
    final matches = scored.take(limit).toList();
    return AssistantToolResult.ok('找到 ${matches.length} 道候选菜。', {
      'matches': [
        for (final (_, dish) in matches)
          {
            'id': dish.id,
            'name': dish.name,
            'kind': dish.category,
            'table_role': dish.tableRole.name,
            'minutes': dish.estimatedMinutes,
            'cost_cents': dish.costCents(_brief.people),
            'tags': dish.recommendationTags,
          },
      ],
    });
  }

  AssistantToolResult _replaceDish(Map<String, Object?> arguments) {
    final targetId = _requiredString(arguments, 'dish_id');
    final replacementId = _requiredString(arguments, 'replacement_id');
    if (targetId == replacementId) {
      return AssistantToolResult.error('替换菜和被替换菜是同一道。');
    }
    final index = _menu.indexWhere((dish) => dish.id == targetId);
    if (index < 0) {
      return AssistantToolResult.error('当前菜单里没有编号为 $targetId 的菜。');
    }
    final current = _menu[index];
    if (prepared.contains('${current.id}-0')) {
      return AssistantToolResult.error('“${current.name}”已经备菜，不能整道替换。');
    }
    if (_brief.locked.contains(current.id)) {
      return AssistantToolResult.error('“${current.name}”是保留菜，不能直接替换。');
    }
    final replacement = _findDish(replacementId);
    if (!_isAvailable(replacement)) {
      return AssistantToolResult.error('“${replacement.name}”不符合当前预算、忌口或厨具条件。');
    }
    if (_menu.any((dish) => dish.id == replacement.id)) {
      return AssistantToolResult.error('“${replacement.name}”已经在菜单里了。');
    }
    final nextMenu = List<Dish>.of(_menu)..[index] = replacement;
    _validateMenu(_brief, nextMenu);
    final before = _planFor(_brief, _menu);
    final after = _planFor(_brief, nextMenu);
    _commit(brief: _brief, menu: nextMenu, selectedDishId: replacement.id);
    return AssistantToolResult.ok(
      '已将“${current.name}”换成“${replacement.name}”。'
      '${_planChangeMessage(before, after)}',
      {
        'removed': {'id': current.id, 'name': current.name},
        'added': {'id': replacement.id, 'name': replacement.name},
        'menu': _menuSummary(),
        'before': _scheduleSummary(before),
        'after': _scheduleSummary(after),
      },
    );
  }

  AssistantToolResult _addDish(Map<String, Object?> arguments) {
    final dishId = _requiredString(arguments, 'dish_id');
    if (_menu.length >= 8) {
      return AssistantToolResult.error('菜单已经有 8 道菜，不能再加了。');
    }
    final dish = _findDish(dishId);
    if (!_isAvailable(dish)) {
      return AssistantToolResult.error('“${dish.name}”不符合当前预算、忌口或厨具条件。');
    }
    if (_menu.any((item) => item.id == dish.id)) {
      return AssistantToolResult.error('“${dish.name}”已经在菜单里了。');
    }
    final nextMenu = [..._menu, dish];
    final nextBrief = _brief.copyWith(count: nextMenu.length);
    _validateMenu(nextBrief, nextMenu);
    final before = _planFor(_brief, _menu);
    final after = _planFor(nextBrief, nextMenu);
    _commit(brief: nextBrief, menu: nextMenu, selectedDishId: dish.id);
    return AssistantToolResult.ok(
      '已加入“${dish.name}”，现在共 ${nextMenu.length} 道菜。'
      '${_planChangeMessage(before, after)}',
      {
        'added': {'id': dish.id, 'name': dish.name},
        'menu': _menuSummary(),
        'before': _scheduleSummary(before),
        'after': _scheduleSummary(after),
      },
    );
  }

  AssistantToolResult _removeDish(Map<String, Object?> arguments) {
    final dishId = _requiredString(arguments, 'dish_id');
    final index = _menu.indexWhere((dish) => dish.id == dishId);
    if (index < 0) {
      return AssistantToolResult.error('当前菜单里没有编号为 $dishId 的菜。');
    }
    if (_menu.length <= 1) {
      return AssistantToolResult.error('菜单至少需要保留 1 道菜。');
    }
    final current = _menu[index];
    if (prepared.contains('${current.id}-0')) {
      return AssistantToolResult.error('“${current.name}”已经备菜，不能删除。');
    }
    if (_brief.locked.contains(current.id)) {
      return AssistantToolResult.error('“${current.name}”是保留菜，不能直接删除。');
    }
    final nextMenu = List<Dish>.of(_menu)..removeAt(index);
    final nextBrief = _brief.copyWith(count: nextMenu.length);
    _validateMenu(nextBrief, nextMenu);
    final before = _planFor(_brief, _menu);
    final after = _planFor(nextBrief, nextMenu);
    final nextSelected = _selectedDishId == dishId
        ? nextMenu[index < nextMenu.length ? index : nextMenu.length - 1].id
        : _selectedDishId;
    _commit(brief: nextBrief, menu: nextMenu, selectedDishId: nextSelected);
    return AssistantToolResult.ok(
      '已删除“${current.name}”，现在共 ${nextMenu.length} 道菜。'
      '${_planChangeMessage(before, after)}',
      {
        'removed': {'id': current.id, 'name': current.name},
        'menu': _menuSummary(),
        'before': _scheduleSummary(before),
        'after': _scheduleSummary(after),
      },
    );
  }

  AssistantToolResult _renameCook(Map<String, Object?> arguments) {
    final cook = _requiredInt(arguments, 'cook', min: 1, max: 8);
    if (cook > _brief.cooks) {
      return AssistantToolResult.error(
        '当前只有 ${_brief.cooks} 位备餐人，没有备餐人 $cook。',
      );
    }
    final rawName = _requiredString(arguments, 'name');
    final name = rawName.replaceAll(RegExp(r'\s+'), ' ');
    if (name.length > 16) {
      return AssistantToolResult.error('厨师显示名最多 16 个字符。');
    }
    for (var other = 1; other <= _brief.cooks; other++) {
      if (other != cook && cookDisplayName(other) == name) {
        return AssistantToolResult.error('已经有一位厨师叫“$name”了。');
      }
    }
    final nextNames = Map<int, String>.of(_cookNames);
    if (name == cookLane(cook)) {
      nextNames.remove(cook);
    } else {
      nextNames[cook] = name;
    }
    final oldName = cookDisplayName(cook);
    _commit(
      brief: _brief,
      menu: _menu,
      cookNames: nextNames,
      selectedDishId: _selectedDishId,
    );
    return AssistantToolResult.ok(
      '已将“$oldName”的显示名称改为“$name”，排程内部仍使用 ${cookLane(cook)} 通道。',
      {
        'cook': cook,
        'old_name': oldName,
        'display_name': name,
        'cooks': _cookSummary(),
      },
    );
  }

  AssistantToolResult _adjustResources(Map<String, Object?> arguments) {
    final before = _planFor(_brief, _menu);
    final nextBrief = _briefWithResources(arguments, _brief);
    if (identical(nextBrief, _brief)) {
      return AssistantToolResult.error('请至少指定一项要调整的人手或厨具数量。');
    }
    final after = _planFor(nextBrief, _menu);
    _commit(brief: nextBrief, menu: _menu, selectedDishId: _selectedDishId);
    return AssistantToolResult.ok(
      '已调整人手和厨具。${_planChangeMessage(before, after)}',
      {'before': _scheduleSummary(before), 'after': _scheduleSummary(after)},
    );
  }

  AssistantToolResult _shiftServeAt(Map<String, Object?> arguments) {
    final minutes = _requiredInt(arguments, 'minutes', min: -480, max: 480);
    if (minutes == 0) {
      return AssistantToolResult.error('平移分钟数不能为 0。');
    }
    final target = _brief.serveAt.add(Duration(minutes: minutes));
    if (!target.isAfter(availableFrom)) {
      return AssistantToolResult.error('调整后的开饭时间必须晚于当前可用时间。');
    }
    final nextBrief = _brief.copyWith(serveAt: target);
    final before = _planFor(_brief, _menu);
    final after = _planFor(nextBrief, _menu);
    _commit(brief: nextBrief, menu: _menu, selectedDishId: _selectedDishId);
    return AssistantToolResult.ok(
      '开饭目标已改为 ${_formatClock(target)}。${_planChangeMessage(before, after)}',
      {
        'serve_at': target.toIso8601String(),
        'before': _scheduleSummary(before),
        'after': _scheduleSummary(after),
      },
    );
  }

  AssistantToolResult _previewChange(Map<String, Object?> arguments) {
    final delayMinutes = _optionalInt(
      arguments,
      'delay_minutes',
      min: -480,
      max: 480,
    );
    final nextBrief = _briefWithResources(arguments, _brief);
    final hasResourceChange = !identical(nextBrief, _brief);
    if (!hasResourceChange && (delayMinutes == null || delayMinutes == 0)) {
      return AssistantToolResult.error('请至少指定一项要预演的改动。');
    }
    var candidateBrief = nextBrief;
    if (delayMinutes != null && delayMinutes != 0) {
      final target = candidateBrief.serveAt.add(
        Duration(minutes: delayMinutes),
      );
      if (!target.isAfter(availableFrom)) {
        return AssistantToolResult.error('预演的开饭时间必须晚于当前可用时间。');
      }
      candidateBrief = candidateBrief.copyWith(serveAt: target);
    }
    final before = _planFor(_brief, _menu);
    final after = _planFor(candidateBrief, _menu);
    return AssistantToolResult.ok(
      '预演完成（未应用改动）。${_planChangeMessage(before, after)}',
      {
        'applied': false,
        'before': _scheduleSummary(before),
        'after': _scheduleSummary(after),
      },
    );
  }

  AssistantToolResult _undo() {
    if (_undoStack.isEmpty) {
      return AssistantToolResult.error('没有可以撤销的操作。');
    }
    final state = _undoStack.removeLast();
    _brief = state.brief;
    _menu = List.of(state.menu);
    _cookNames = Map.of(state.cookNames);
    _selectedDishId = state.selectedDishId;
    _revision++;
    return AssistantToolResult.ok('已撤销上一步操作。', {
      'menu': _menuSummary(),
      'cooks': _cookSummary(),
      'state': snapshot(),
    });
  }

  MealBrief _briefWithResources(
    Map<String, Object?> arguments,
    MealBrief current,
  ) {
    final cooks = _optionalInt(arguments, 'cooks', min: 1, max: 8);
    final burners = _optionalInt(arguments, 'burners', min: 1, max: 4);
    final quantities = <String, int>{
      ...current.toolQuantities,
      'wok': _toolCount('wok'),
      'steamer': _toolCount('steamer'),
      'rice_cooker': _toolCount('rice_cooker'),
      'oven': _toolCount('oven'),
      'microwave': _toolCount('microwave'),
    };
    var changed = false;
    for (final kind in const [
      'wok',
      'steamer',
      'rice_cooker',
      'oven',
      'microwave',
    ]) {
      final count = _optionalInt(arguments, kind, min: 0, max: 4);
      if (count == null) continue;
      quantities[kind] = count;
      changed = true;
    }
    if (cooks == null && burners == null && !changed) return current;
    return current.copyWith(
      cooks: cooks,
      burners: burners,
      hasWok: quantities['wok']! > 0,
      hasSteamer: quantities['steamer']! > 0,
      hasRiceCooker: quantities['rice_cooker']! > 0,
      hasOven: quantities['oven']! > 0,
      hasMicrowave: quantities['microwave']! > 0,
      toolQuantities: quantities,
    );
  }

  String _planChangeMessage(ServingPlan before, ServingPlan after) {
    final late = after.lateMinutes == 0
        ? '可按目标时间上桌'
        : '比目标时间晚 ${after.lateMinutes} 分钟';
    final delta = after.lateMinutes - before.lateMinutes;
    final change = delta == 0
        ? '迟到情况不变'
        : delta > 0
        ? '迟到增加 $delta 分钟'
        : '迟到减少 ${-delta} 分钟';
    return '预计 ${_formatClock(after.readyAt)} 上桌（$late，$change）；'
        '整桌占用 ${after.minutes} 分钟。';
  }

  String _formatClock(DateTime value) =>
      '${value.hour.toString().padLeft(2, '0')}:'
      '${value.minute.toString().padLeft(2, '0')}';

  String _requiredString(Map<String, Object?> arguments, String key) {
    final value = arguments[key];
    if (value is! String || value.trim().isEmpty) {
      throw FormatException('参数 $key 必须是非空字符串。');
    }
    return value.trim();
  }

  String? _optionalString(Map<String, Object?> arguments, String key) {
    final value = arguments[key];
    if (value == null) return null;
    if (value is! String) throw FormatException('参数 $key 必须是字符串。');
    return value.trim();
  }

  int _requiredInt(
    Map<String, Object?> arguments,
    String key, {
    int? min,
    int? max,
  }) {
    final value = _optionalInt(arguments, key, min: min, max: max);
    if (value == null) throw FormatException('缺少整数参数 $key。');
    return value;
  }

  int? _optionalInt(
    Map<String, Object?> arguments,
    String key, {
    int? min,
    int? max,
  }) {
    final value = arguments[key];
    if (value == null) return null;
    if (value is! int) throw FormatException('参数 $key 必须是整数。');
    if (min != null && value < min) {
      throw FormatException('参数 $key 不能小于 $min。');
    }
    if (max != null && value > max) {
      throw FormatException('参数 $key 不能大于 $max。');
    }
    return value;
  }
}

/// 多回合工具调用循环：模型提出工具 → 手机本地执行 → 结果交回模型 → 直到给出最终回复。
class MealAssistantAgent {
  MealAssistantAgent({
    required this.workspace,
    required this.client,
    this.maxToolRounds = 4,
  });

  final MealWorkspace workspace;
  final AssistantTurnClient client;
  final int maxToolRounds;
  final List<Map<String, Object?>> _messages = [];

  List<Map<String, Object?>> get messages => List.unmodifiable(_messages);

  void reset() => _messages.clear();

  Future<AssistantReply> ask(String text) async {
    final clean = text.trim();
    if (clean.isEmpty) throw ArgumentError('输入内容不能为空。');
    _messages.add({'role': 'user', 'content': clean});
    final results = <AssistantToolResult>[];
    for (var round = 1; round <= maxToolRounds; round++) {
      final turn = await client(
        messages: List.unmodifiable(_messages),
        context: workspace.snapshot(),
      );
      if (turn.toolCalls.isEmpty) {
        final reply = turn.reply.trim();
        _messages.add({'role': 'assistant', 'content': reply});
        _trimHistory();
        return AssistantReply(
          text: reply,
          toolResults: List.unmodifiable(results),
          rounds: round,
        );
      }
      _messages.add({
        'role': 'assistant',
        'content': turn.reply.trim(),
        'tool_calls': [for (final call in turn.toolCalls) call.toJson()],
      });
      for (final call in turn.toolCalls) {
        final result = workspace.handleTool(call.name, call.arguments);
        results.add(result);
        _messages.add({
          'role': 'tool',
          'name': call.name,
          'arguments': call.arguments,
          'content': jsonEncode(result.toJson()),
        });
      }
      _trimHistory();
    }
    const fallback = '这个请求需要更多步骤才能完成，我先停在这里。你可以换一种说法或把要求拆开。';
    _messages.add({'role': 'assistant', 'content': fallback});
    return AssistantReply(
      text: fallback,
      toolResults: List.unmodifiable(results),
      rounds: maxToolRounds,
    );
  }

  void _trimHistory() {
    while (_messages.length > 32) {
      _messages.removeAt(0);
    }
  }
}
