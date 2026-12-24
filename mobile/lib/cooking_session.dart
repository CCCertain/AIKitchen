import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'cooking_attention.dart';
import 'cook_assignments.dart';
import 'cooking_step_list.dart';
import 'kitchen_editing.dart';
import 'kitchen_equipment.dart';
import 'kitchen_scene.dart';

import 'kitchen_notes.dart';
import 'kitchen_store.dart';
import 'meal_assistant.dart';
import 'meal_assistant_sheet.dart';
import 'meal_planner.dart';
import 'recipe_cover.dart' show RecipeThumbnail;
import 'recipe_cooking.dart' show recipeTimerClock, showRecipeTimerDuration;
import 'serving_plan.dart';
import 'table_cooking.dart';
import 'voice_service.dart';

const _second = 1000;

MealBrief _restoreBrief(Map<String, dynamic> data) => MealBrief(
  scene: data['scene'] as String,
  people: data['people'] as int,
  count: (data['dish_ids'] as List).length,
  budgetCents: data['budget'] as int,
  serveAt: DateTime.fromMillisecondsSinceEpoch(data['target'] as int),
  request: data['request'] as String,
  avoid: data['avoid'] as String,
  cooks: data['cooks'] as int,
  cookSkills: readCookSkills(data['cook_skills']),
  burners: data['burners'] as int,
  hasWok: data['wok'] as bool,
  hasSteamer: data['steamer'] as bool,
  hasRiceCooker: data['rice_cooker'] as bool,
  hasOven: data['oven'] as bool? ?? false,
  hasMicrowave: data['microwave'] as bool? ?? false,
  toolQuantities: {
    for (final entry in (data['tool_quantities'] as Map? ?? const {}).entries)
      if (entry.key is String && entry.value is int)
        entry.key as String: entry.value as int,
  },
);

String _mealLabel(Map<String, dynamic> meal) {
  final names = (meal['dish_ids'] as List)
      .whereType<String>()
      .map((id) => recipeById(id)?.name ?? id)
      .join('、');
  final pans = meal['wok'] == true
      ? ((meal['tool_quantities'] as Map?)?['wok'] ?? 1)
      : 0;
  return '${meal['cooks']} 人下厨 · ${meal['burners']} 个灶口 · $pans 口炒锅\n$names';
}

Future<void> _switchAndOpen(
  BuildContext context,
  Map<String, dynamic> previous,
  Map<String, dynamic> next,
  bool kitchenView, {
  bool restoring = false,
}) async {
  var data = next;
  if (previous.isNotEmpty) {
    final running =
        (previous['facts'] as Map?)?.values.any(
          (item) => item is Map && item['status'] == 'running',
        ) ??
        false;
    final useNew = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: const Text('还有一餐未结束'),
        content: Text(
          [
            '上一餐\n${_mealLabel(previous)}',
            '本次选择\n${_mealLabel(next)}',
            running
                ? '上一餐仍在计时。请先回到上一餐，处理正在进行的步骤后再切换。'
                : '切换后可在首页的「暂存的餐次」恢复上一餐。请确认之前的锅灶已妥善处理。',
          ].join('\n\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('返回'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('继续上一餐'),
          ),
          if (!running)
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(restoring ? '暂存并切换' : '暂存上一餐，开始新餐'),
            ),
        ],
      ),
    );
    if (useNew == null || !context.mounted) return;
    if (!useNew) data = kitchen.object('active_meal');
  }
  if (identical(data, next)) {
    try {
      await kitchen.switchMeal(previous, next, restoring: restoring);
    } on StateError catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
      return;
    } on PlatformException {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('无法保存新餐，上一餐进度仍保留。')));
      }
      return;
    }
  }
  if (!context.mounted || data.isEmpty) return;
  await Navigator.push<void>(
    context,
    MaterialPageRoute<void>(
      builder: (_) => CookingPage(data: data, initialKitchenView: kitchenView),
    ),
  );
}

class SavedMeals extends StatelessWidget {
  const SavedMeals({super.key});

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: kitchen,
    builder: (context, _) {
      final meals = kitchen.rows('saved_meals');
      if (meals.isEmpty) return const SizedBox.shrink();
      return ExpansionTile(
        title: Text('暂存的餐次（${meals.length}）'),
        children: [
          for (final item in meals)
            ListTile(
              title: Text(_mealLabel(item)),
              subtitle: Text(
                '目标开饭时间 ${DateTime.fromMillisecondsSinceEpoch(item['target'] as int).toString().substring(0, 16)}',
              ),
              trailing: const Text('恢复'),
              onTap: () => _switchAndOpen(
                context,
                kitchen.object('active_meal'),
                item,
                false,
                restoring: true,
              ),
            ),
        ],
      );
    },
  );
}

Future<void> openCooking(
  BuildContext context, {
  MealBrief? brief,
  List<Dish>? menu,
  Map<String, double> portionFactors = const {},
  Set<String> prepared = const {},
  int? preparedAt,
  bool? useKitchenView,
  List<ScheduledStep> preview = const [],
  DateTime? previewBegin,
  CookSkills cookSkills = const {},
  Map<int, String> cookNames = const {},
}) async {
  await kitchen.load();
  if (!context.mounted) return;
  if (kitchen.object('active_meal').isEmpty &&
      (brief == null || menu == null)) {
    return;
  }
  final kitchenView =
      useKitchenView ??
      (brief == null
          ? false
          : await showDialog<bool>(
              context: context,
              builder: (dialog) => AlertDialog(
                title: const Text('用哪种视角开始做饭？'),
                content: const Text('在 3D 厨房点选锅灶操作计时，也可以按步骤列表跟做。'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialog, false),
                    child: const Text('使用步骤列表'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(dialog, true),
                    child: const Text('进入 3D 厨房'),
                  ),
                ],
              ),
            ));
  if (!context.mounted || kitchenView == null) return;
  final saved = kitchen.object('active_meal');
  if (saved.isNotEmpty && brief == null) {
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            CookingPage(data: saved, initialKitchenView: kitchenView),
      ),
    );
    return;
  }
  if (brief == null || menu == null) return;
  final id = newKitchenId();
  final confirmedAt = preparedAt ?? DateTime.now().millisecondsSinceEpoch;
  final graph = buildTableCooking(
    brief,
    menu,
    prepared,
    portionBases: kitchen.recipePortionBases,
    portionFactors: portionFactors.isEmpty ? null : portionFactors,
  );
  final data = <String, dynamic>{
    'id': id,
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
    'portion_factors': portionFactors,
    'tool_quantities': brief.toolQuantities,
    'cook_skills': cookSkills,
    if (cookNames.isNotEmpty)
      'cook_names': {
        for (final entry in cookNames.entries) '${entry.key}': entry.value,
      },
    'task_graph': graph.toJson(),
    if (previewBegin != null && preview.isNotEmpty)
      'preview_windows': encodePreviewWindows(previewBegin, preview),
    'prepared_tasks': prepared.toList(),
    'facts': <String, dynamic>{
      for (final task in graph.tasks)
        if (task.advancePrep && prepared.contains(task.id))
          task.id: {
            'status': 'done',
            'start': confirmedAt,
            'end': confirmedAt,
            'lanes': <String>[],
            'prepared': true,
          },
    },
    'created': DateTime.now().millisecondsSinceEpoch,
    'events': <Map<String, Object>>[],
  };
  await _switchAndOpen(context, saved, data, kitchenView);
}

/// 从会话数据里读回技能表；旧会话没有这个字段时返回空表，行为不变。
CookSkills readCookSkills(Object? raw) {
  if (raw is! Map) return const {};
  final skills = <String, Map<String, double>>{};
  for (final entry in raw.entries) {
    if (entry.key is! String || entry.value is! Map) continue;
    final profile = <String, double>{};
    for (final factor in (entry.value as Map).entries) {
      if (factor.key is String && factor.value is num) {
        profile[factor.key as String] = (factor.value as num).toDouble();
      }
    }
    if (profile.isNotEmpty) skills[entry.key as String] = profile;
  }
  return skills;
}

Map<String, Object> encodePreviewWindows(
  DateTime begin,
  List<ScheduledStep> steps,
) => {
  for (final step in steps)
    step.id: {
      'start': begin.millisecondsSinceEpoch + step.start * minuteMs,
      'end': begin.millisecondsSinceEpoch + step.end * minuteMs,
      'lanes': step.resources,
    },
};

Map<String, ActualWindow> readPreviewWindows(Object? raw) {
  if (raw is! Map) return const {};
  final windows = <String, ActualWindow>{};
  for (final entry in raw.entries) {
    final value = entry.value;
    if (entry.key is! String ||
        value is! Map ||
        value['start'] is! int ||
        value['end'] is! int ||
        value['lanes'] is! List ||
        (value['lanes'] as List).any((lane) => lane is! String)) {
      return const {};
    }
    windows[entry.key as String] = (
      start: value['start'] as int,
      end: value['end'] as int,
      lanes: (value['lanes'] as List).cast<String>(),
    );
  }
  return windows;
}

MealSchedule remainingMeal(
  List<DishTask> tasks,
  Map<String, List<String>> resources,
  Map<String, dynamic> facts,
  int now,
  int target, {
  Map<String, Set<String>> dependencies = const {},
  Map<String, int> durations = const {},
  Map<String, ActualWindow> confirmed = const {},
  CookSkills cookSkills = const {},
}) {
  final done = <String, ActualWindow>{};
  final active = <String, ActualWindow>{};
  final cancelled = <String>{};
  for (final task in tasks) {
    final fact = facts[task.id] as Map?;
    if (fact == null) continue;
    final status = fact['status'];
    final lanes = (fact['lanes'] as List).cast<String>();
    final start = fact['start'] as int;
    final estimateBuffer = fact['estimate_buffer'] as int? ?? 0;
    final end = switch (status) {
      'done' || 'cancelled' => fact['end'] as int,
      'paused' => now + (fact['remaining'] as int) + estimateBuffer,
      _ => switch ((fact['deadline'] as int) + estimateBuffer) {
        final end when end > now => end,
        _ => now + minuteMs,
      },
    };
    final slot = (start: start, end: end, lanes: lanes);
    if (status == 'running' || status == 'paused') {
      active[task.id] = slot;
    } else {
      done[task.id] = slot;
      if (status == 'cancelled') cancelled.add(task.id);
    }
  }
  return scheduleForServing(
    [
      for (final task in tasks)
        if (durations[task.id] case final seconds?
            when !facts.containsKey(task.id))
          (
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
          )
        else
          task,
    ],
    resources,
    now,
    target,
    done: done,
    active: active,
    cancelled: cancelled,
    thorough: facts.values.every((fact) => fact['prepared'] == true),
    confirmed: confirmed,
    dependencies: dependencies,
    cookSkills: cookSkills,
    // 手动改过计时的工序是实测证据，技能系数不再二次缩放。
    unscaled: durations.keys.toSet(),
  );
}

class CookingPage extends StatefulWidget {
  const CookingPage({
    super.key,
    required this.data,
    this.clock = DateTime.now,
    this.initialKitchenView = false,
    this.assistantClientFactory,
    this.assistantVoice,
  });
  final Map<String, dynamic> data;
  final DateTime Function() clock;
  final bool initialKitchenView;
  final AssistantClientFactory? assistantClientFactory;
  final VoiceService? assistantVoice;

  @override
  State<CookingPage> createState() => _CookingPageState();
}

class _CookingPageState extends State<CookingPage> with WidgetsBindingObserver {
  late final _data = Map<String, dynamic>.of(widget.data);
  late final _facts = Map<String, dynamic>.from(_data['facts'] as Map);
  late final _events = List<dynamic>.from(_data['events'] as List);
  late final _timerOverrides = <String, int>{
    for (final entry in (_data['timer_durations'] as Map? ?? const {}).entries)
      if (entry.key is String && entry.value is int)
        entry.key as String: entry.value as int,
  };
  late final _cookSkills = readCookSkills(_data['cook_skills']);
  late TableCooking? _graph = _data['task_graph'] is Map
      ? TableCooking.restore(_data['task_graph'] as Map)
      : null;
  List<DishTask> get _tasks => _graph?.tasks ?? mealTasks(_menu);
  Map<String, Set<String>> get _dependencies =>
      _graph?.dependencies ?? const {};
  Map<String, List<String>> get _resources =>
      _graph == null ? _brief.resources : tableResources(_brief);

  bool _startedDish(String id) => _tasks.any(
    (task) =>
        _facts.containsKey(task.id) &&
        (_graph?.dishIds(task) ?? [taskDishId(task.id)]).contains(id),
  );
  late bool _kitchenView = widget.initialKitchenView;
  String? _focusedListTask;
  bool _byTime = false;
  String? _selectedCook;
  Timer? _tick;
  var _saving = false;
  String? _update;
  bool? _exact;
  MealSchedule? _forecast;
  int _forecastRefreshAt = 0;
  int get _now => widget.clock().millisecondsSinceEpoch;

  MealBrief get _brief => _restoreBrief(_data);
  Map<int, String> get _cookNames {
    final raw = _data['cook_names'];
    if (raw is! Map) return const {};
    return {
      for (final entry in raw.entries)
        if (int.tryParse('${entry.key}') case final cook?
            when entry.value is String &&
                (entry.value as String).trim().isNotEmpty)
          cook: (entry.value as String).trim(),
    };
  }

  String _displayLane(String lane) {
    if (lane.startsWith('备餐人 ')) {
      final cook = int.tryParse(lane.substring(4));
      final name = cook == null ? null : _cookNames[cook];
      if (name != null) return name;
    }
    return lane;
  }

  List<String> _cookDisplayList() => [
    for (var cook = 1; cook <= _brief.cooks; cook++)
      _cookNames[cook] ?? '备餐人 $cook',
  ];

  Map<String, double> get _portionFactors => {
    for (final entry in (_data['portion_factors'] as Map? ?? const {}).entries)
      if (entry.key is String && entry.value is num)
        entry.key as String: (entry.value as num).toDouble(),
  };

  List<Dish> get _menu => [
    for (final id in (_data['dish_ids'] as List).whereType<String>())
      ?recipeById(id),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_restoreAlarms());
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_restoreAlarms());
  }

  String _key(String task) => '${_data['id']}:$task';

  Future<void> _restoreAlarms() async {
    final now = _now;
    for (final task in _tasks) {
      final fact = _facts[task.id] as Map?;
      if (fact?['status'] == 'running' && (fact!['deadline'] as int) > now) {
        await _updateAlarm(task);
      }
    }
  }

  Future<void> _deviceAction(
    String method, [
    Map<String, Object>? values,
  ]) async {
    try {
      await kitchenDevice.invokeMethod<void>(method, values);
    } on MissingPluginException {
      // The local widget runner has no Android bridge.
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('系统提醒设置未能更新。')));
      }
    }
  }

  Future<void> _updateAlarm(DishTask task) async {
    final fact = _facts[task.id] as Map?;
    if (fact?['status'] != 'running' || (fact!['deadline'] as int) <= _now) {
      await _deviceAction('cancelAlarm', {'key': _key(task.id)});
      return;
    }
    try {
      final assigned = (fact['lanes'] as List)
          .whereType<String>()
          .where((s) => s.startsWith('备餐人 '))
          .firstOrNull;
      final exact = await kitchenDevice.invokeMethod<bool>('setAlarm', {
        'key': _key(task.id),
        'title': [
          if (assigned != null) _displayLane(assigned),
          task.dish,
          task.recipe.title,
        ].join(' · '),
        'when': fact['deadline'],
      });
      if (mounted) setState(() => _exact = exact);
    } on MissingPluginException {
      // The local widget runner has no Android bridge.
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('系统提醒未能设置，计时仍会保留。')));
      }
    }
  }

  Future<void> _save(String reason, {String? taskId}) async {
    _events.add({
      'at': widget.clock().toIso8601String(),
      'message': reason,
      'task': taskId,
    });
    await kitchen.put('active_meal', {
      ..._data,
      'facts': _facts,
      'events': _events,
      'timer_durations': _timerOverrides,
    });
  }

  Future<void> _setTimer(
    DishTask task,
    ActualWindow slot,
    int seconds, {
    required bool beforeStart,
  }) async {
    final duration = await showRecipeTimerDuration(
      context,
      initialSeconds: seconds.clamp(1, 43200),
      title: beforeStart ? '修改计时时长' : '修改剩余时间',
      confirm: beforeStart ? '保存时长' : '保存时间',
    );
    if (!mounted || duration == null) return;
    if (beforeStart) {
      setState(() {
        _timerOverrides[task.id] = duration;
        _invalidatePlan();
      });
      await _save('已修改建议时长', taskId: task.id);
    } else {
      await _act(task, slot, 'retime', seconds: duration);
    }
  }

  String _actVerb(String action) => switch (action) {
    'start' => '开始',
    'pause' => '暂停',
    'resume' => '继续',
    'extend' => '延长',
    'retime' => '修改剩余时间',
    'done' => '确认完成',
    'cancel' => '取消',
    _ => '操作',
  };

  String? _applyAct(
    DishTask task,
    ActualWindow slot,
    String action, {
    int? seconds,
    int extendMinutes = 5,
  }) {
    final now = _now;
    final before = _facts[task.id] as Map?;
    final updated = before == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(before);
    final status = before?['status'];
    if (action != 'start' && status != 'running' && status != 'paused') {
      final label = switch (status) {
        'done' => '已完成',
        'cancelled' => '已取消',
        null => '还没开始',
        _ => '当前状态不可操作',
      };
      return '“${task.dish} · ${task.recipe.title}”$label，不能${_actVerb(action)}。';
    }
    String reason;
    switch (action) {
      case 'start':
        if (before != null) {
          return '“${task.dish} · ${task.recipe.title}”已经开始过，不能重复开始。';
        }
        final blockers = taskParents(
          task,
          _dependencies,
        ).where((id) => _facts[id]?['status'] != 'done').toList();
        if (blockers.isNotEmpty) {
          final names = [
            for (final id in blockers)
              _tasks.where((item) => item.id == id).firstOrNull?.recipe.title ??
                  id,
          ];
          return '前置工序还没完成：${names.join('、')}。';
        }
        final inUse = _facts.values.cast<Map>().where(
          (fact) => ['running', 'paused'].contains(fact['status']),
        );
        final used = {
          for (final fact in inUse) ...(fact['lanes'] as List).cast<String>(),
        };
        final lanes = freeTaskLanes(task, _resources, used, slot.lanes);
        if (lanes == null) {
          return '当前没有空闲的人手或厨具，先完成其他步骤，再开始“${task.recipe.title}”。';
        }
        // An early start may use a different free cook. Keep a manual timer
        // exactly as entered, otherwise use the actual assignee's skill.
        final timer =
            (_timerOverrides[task.id] ??
                taskMinutesFor(task, lanes, _cookSkills) * 60) *
            _second;
        updated.addAll({
          'status': 'running',
          'start': now,
          'deadline': now + timer,
          'timer_total_ms': timer,
          'lanes': lanes,
        });
        reason = '已开始计时 ${recipeTimerClock(timer ~/ _second)}';
      case 'pause':
        updated['remaining'] = math.max(0, (before!['deadline'] as int) - now);
        updated['status'] = 'paused';
        reason = '计时已暂停，厨具仍保留';
      case 'resume':
        updated['status'] = 'running';
        updated['deadline'] = now + (before!['remaining'] as int);
        reason = '计时已恢复';
      case 'retime':
      case 'extend':
        final remaining = status == 'paused'
            ? before!['remaining'] as int
            : math.max(0, (before!['deadline'] as int) - now);
        final duration = action == 'extend'
            ? remaining + extendMinutes * minuteMs
            : (seconds ?? 0) * _second;
        if (action == 'retime' && seconds == null) return '缺少新的剩余时间。';
        final previousTotal =
            before['timer_total_ms'] as int? ??
            (_timerOverrides[task.id] ?? task.recipe.minutes * 60) * _second;
        updated['timer_total_ms'] =
            math.max(0, previousTotal - remaining) + duration;
        if (status == 'paused') {
          updated['remaining'] = duration;
        } else {
          updated['deadline'] = now + duration;
        }
        if (action == 'retime') updated['estimate_buffer'] = 0;
        reason = action == 'extend'
            ? '延长 $extendMinutes 分钟，后续安排已更新'
            : '剩余时间已调整，后续安排已更新';
      case 'done':
        updated['status'] = 'done';
        updated['end'] = now;
        reason = '已确认完成，释放设备和人手';
      case 'cancel':
        if (_graph?.batches.containsKey(task.id) ?? false) {
          return '这道菜的剩余步骤需要一起取消，请按菜取消。';
        }
        updated['status'] = 'cancelled';
        updated['end'] = now;
        reason = '取消这道菜的剩余步骤';
      default:
        return '不支持的操作。';
    }
    setState(() {
      _facts[task.id] = updated;
      _invalidatePlan();
      if (_focusedListTask == task.id &&
          (action == 'done' || action == 'cancel')) {
        _focusedListTask = null;
      }
      if (action == 'cancel') {
        for (final pending in _tasks.where(
          (step) => taskDishId(step.id) == taskDishId(task.id),
        )) {
          _facts.putIfAbsent(
            pending.id,
            () => {
              'status': 'cancelled',
              'start': now,
              'end': now,
              'lanes': <String>[],
            },
          );
        }
        final cancelledDishes = {
          for (final entry in _facts.entries)
            if (entry.value['status'] == 'cancelled') taskDishId(entry.key),
        };
        for (final batch in _graph?.batches.keys ?? const <String>[]) {
          if (_graph!.dishes[batch]!.every(cancelledDishes.contains)) {
            _facts.putIfAbsent(
              batch,
              () => {
                'status': 'cancelled',
                'start': now,
                'end': now,
                'lanes': <String>[],
              },
            );
          }
        }
      }
      _update = '${task.dish}：$reason';
    });
    return null;
  }

  Future<void> _persistAct(DishTask task) async {
    try {
      await _save(_update!, taskId: task.id);
      await _updateAlarm(task);
    } on PlatformException {
      if (mounted) setState(() => _update = '本次操作未能写入手机，请检查存储。');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _act(
    DishTask task,
    ActualWindow slot,
    String action, {
    int? seconds,
  }) async {
    if (_saving) return;
    final error = _applyAct(task, slot, action, seconds: seconds);
    if (error != null) return;
    setState(() => _saving = true);
    await _persistAct(task);
  }

  String? _applyCookingMenu(List<Dish> menu, String message) {
    final portions = _portionFactors;
    final updatedPortions = mealPortionFactors(
      menu,
      _brief.people,
      portionBases: kitchen.recipePortionBases,
      fixedFactors: {
        for (final dish in menu)
          if (_startedDish(dish.id)) dish.id: portions[dish.id] ?? 1,
      },
    );
    TableCooking? newGraph;
    if (_graph case final old?) {
      final prepared = (_data['prepared_tasks'] as List? ?? const [])
          .cast<String>()
          .toSet();
      newGraph = buildTableCooking(
        _brief,
        menu,
        prepared,
        portionBases: kitchen.recipePortionBases,
        portionFactors: updatedPortions,
      );
      final before = {
        for (final row in (old.toJson()['tasks'] as List).cast<Map>())
          row['id']: row,
      };
      final after = {
        for (final row in (newGraph.toJson()['tasks'] as List).cast<Map>())
          row['id']: row,
      };
      if (_facts.keys.any(
        (id) => jsonEncode(before[id]) != jsonEncode(after[id]),
      )) {
        return '换菜会影响已经开始或确认的备料，请选另一道菜。';
      }
    }
    setState(() {
      _data['dish_ids'] = menu.map((dish) => dish.id).toList();
      _invalidatePlan();
      if (portions.isNotEmpty) _data['portion_factors'] = updatedPortions;
      if (newGraph != null) {
        _graph = newGraph;
        _data['task_graph'] = newGraph.toJson();
      }
      _update = message;
    });
    return null;
  }

  Future<void> _changeMenu() async {
    if (_saving) return;
    final untouched = _menu.where((dish) => !_startedDish(dish.id)).toList();
    if (untouched.isEmpty) return;
    final from = await showModalBottomSheet<Dish>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('仅可更换尚未开始的菜')),
            for (final dish in untouched)
              ListTile(
                title: Text(dish.name),
                onTap: () => Navigator.pop(sheet, dish),
              ),
          ],
        ),
      ),
    );
    if (from == null || !mounted) return;
    final kept = _menu.where((dish) => dish != from);
    final remaining =
        _brief.budgetCents -
        kept.fold(0, (sum, dish) => sum + dish.costCents(_brief.people));
    final alternatives = _brief
        .candidates()
        .where(
          (dish) =>
              dish != from &&
              !kept.any((item) => item.family == dish.family) &&
              dish.costCents(_brief.people) <= remaining,
        )
        .toList();
    final replacement = await showModalBottomSheet<Dish>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            if (alternatives.isEmpty)
              const ListTile(title: Text('没有符合剩余预算和厨房条件的菜')),
            for (final dish in alternatives)
              ListTile(
                title: Text(dish.name),
                onTap: () => Navigator.pop(sheet, dish),
              ),
          ],
        ),
      ),
    );
    if (replacement == null || !mounted) return;
    final menu = [for (final dish in _menu) dish == from ? replacement : dish];
    final error = _applyCookingMenu(
      menu,
      '已将${from.name}换成${replacement.name}，剩余步骤重新安排。',
    );
    if (error != null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    await _save(_update!);
  }

  void _invalidatePlan() {
    _data.remove('preview_windows');
    _forecast = null;
  }

  MealSchedule _forecastNow() => remainingMeal(
    _tasks,
    _resources,
    _facts,
    _now,
    _brief.serveAt.millisecondsSinceEpoch,
    dependencies: _dependencies,
    durations: _timerOverrides,
    confirmed: readPreviewWindows(_data['preview_windows']),
    cookSkills: _cookSkills,
  );

  void _queueAssistantSave(String reason, {String? taskId}) {
    setState(() => _saving = true);
    unawaited(() async {
      try {
        await _save(reason, taskId: taskId);
      } on PlatformException {
        if (mounted) setState(() => _update = '本次操作未能写入手机，请检查存储。');
      } finally {
        if (mounted) setState(() => _saving = false);
      }
    }());
  }

  String _assistantArgString(Map<String, Object?> arguments, String key) {
    final raw = arguments[key];
    if (raw is String && raw.trim().isNotEmpty) return raw.trim();
    throw FormatException('缺少参数 $key。');
  }

  Map<String, Object?> _assistantSnapshot() {
    final now = _now;
    final brief = _brief;
    final forecast = _forecastNow();
    final occupied = {
      for (final item in _facts.values.cast<Map>())
        if (['running', 'paused'].contains(item['status']))
          ...(item['lanes'] as List).cast<String>(),
    };
    final taskLabels = {
      for (final task in _tasks) task.id: '${task.dish} · ${task.recipe.title}',
    };
    final startedDishIds = [
      for (final dish in _menu)
        if (_startedDish(dish.id)) dish.id,
    ];
    final tasks = <Map<String, Object?>>[];
    for (final task in _tasks) {
      final fact = _facts[task.id] as Map?;
      final status = fact?['status'] as String? ?? 'pending';
      final slot = forecast.windows[task.id];
      final ready =
          status == 'pending' &&
          slot != null &&
          _canStart(task, slot, occupied);
      final remainingSeconds = switch (status) {
        'running' =>
          math.max(0, ((fact!['deadline'] as int) - now) / _second).ceil(),
        'paused' => ((fact!['remaining'] as int) / _second).ceil(),
        _ => null,
      };
      final blockers = [
        for (final parent in taskParents(task, _dependencies))
          if (_facts[parent]?['status'] != 'done') taskLabels[parent] ?? parent,
      ];
      final item = <String, Object?>{
        'task_id': task.id,
        'dish_id': taskDishId(task.id),
        'dish': task.dish,
        'title': task.recipe.title,
        'status': status,
        'ready': ready,
        if (fact?['prepared'] == true) 'prepared': true,
        if (slot != null) 'plan_start': _time(slot.start),
        if (slot != null) 'plan_end': _time(slot.end),
        'lanes': [
          for (final lane
              in (fact?['lanes'] as List? ?? slot?.lanes ?? const []))
            _displayLane('$lane'),
        ],
        'remaining_seconds': ?remainingSeconds,
        if (status == 'running' && fact?['deadline'] is int)
          'deadline_at': _time(fact!['deadline'] as int),
        if (blockers.isNotEmpty && status == 'pending') 'blocked_by': blockers,
      };
      tasks.add(item);
    }
    int rank(Map<String, Object?> task) => switch (task['status']) {
      'running' || 'paused' => 0,
      _ when task['ready'] == true => 1,
      'done' || 'cancelled' => 3,
      _ => 2,
    };
    tasks.sort((a, b) {
      final diff = rank(a).compareTo(rank(b));
      if (diff != 0) return diff;
      return '${a['plan_start'] ?? ''}'.compareTo('${b['plan_start'] ?? ''}');
    });
    final focus = [
      ...tasks.where((task) => rank(task) == 0),
      ...tasks.where((task) => rank(task) == 1),
    ].take(4).toList();
    for (final item in focus) {
      final id = item['task_id'] as String?;
      final guides = id == null ? null : _graph?.instructions[id];
      if (guides == null || guides.isEmpty) continue;
      item['instructions'] = [
        for (final guide in guides.take(3))
          {
            'title': guide.title,
            'detail': guide.detail.length > 140
                ? '${guide.detail.substring(0, 140)}…'
                : guide.detail,
          },
      ];
    }
    final readyAt = forecast.ready;
    final targetAt = brief.serveAt.millisecondsSinceEpoch;
    final late = math.max(0, ((readyAt - targetAt) / minuteMs).ceil());
    final remainingMinutes = math.max(0, ((readyAt - now) / minuteMs).ceil());
    return {
      'now': widget.clock().toIso8601String(),
      'target_at': brief.serveAt.toIso8601String(),
      'ready_at': _time(readyAt),
      'late_minutes': late,
      'remaining_minutes': remainingMinutes,
      'freshness': forecast.freshness,
      'progress': {
        'done': tasks.where((task) => task['status'] == 'done').length,
        'cancelled': tasks
            .where((task) => task['status'] == 'cancelled')
            .length,
        'running': tasks.where((task) => task['status'] == 'running').length,
        'paused': tasks.where((task) => task['status'] == 'paused').length,
        'pending': tasks.where((task) => task['status'] == 'pending').length,
        'total': tasks.length,
      },
      'current_tasks': focus,
      'next_task': focus.firstOrNull,
      'tasks': tasks.take(48).toList(),
      'started_dish_ids': startedDishIds,
      'cook_names': {
        for (final entry in _cookNames.entries) '${entry.key}': entry.value,
      },
      'cook_display': _cookDisplayList(),
      'forecast': {
        'ready_at': _time(readyAt),
        'target_at': brief.serveAt.toIso8601String(),
        'late_minutes': late,
        'remaining_minutes': remainingMinutes,
        'freshness': forecast.freshness,
        'score': forecast.score,
      },
    };
  }

  AssistantToolResult _assistantStep(
    String action,
    Map<String, Object?> arguments,
  ) {
    if (_saving) {
      return AssistantToolResult.error('正在保存上一次操作，请稍等一下再试。');
    }
    final taskId = _assistantArgString(arguments, 'task_id');
    final task = _tasks.where((item) => item.id == taskId).firstOrNull;
    if (task == null) {
      return AssistantToolResult.error('没有编号为 $taskId 的工序，请重新读取状态。');
    }
    final forecast = _forecastNow();
    final slot = forecast.windows[task.id];
    if (slot == null) {
      return AssistantToolResult.error('这道工序当前无法排入时间线。');
    }
    var extendMinutes = 5;
    if (action == 'extend') {
      final raw = arguments['minutes'];
      if (raw != null) {
        if (raw is! int || raw < 1 || raw > 120) {
          return AssistantToolResult.error('延长分钟数需要是 1 到 120 的整数。');
        }
        extendMinutes = raw;
      }
    }
    final error = _applyAct(task, slot, action, extendMinutes: extendMinutes);
    if (error != null) return AssistantToolResult.error(error);
    final message = _update ?? '已更新工序。';
    setState(() => _saving = true);
    unawaited(_persistAct(task));
    return AssistantToolResult.ok(message, {
      'task_id': task.id,
      'status': _facts[task.id]?['status'],
    });
  }

  AssistantToolResult _assistantTool(
    String name,
    Map<String, Object?> arguments,
  ) {
    if (_saving && name != 'preview_change') {
      return AssistantToolResult.error('正在保存上一次操作，请稍等一下再试。');
    }
    try {
      switch (name) {
        case 'sync_cook_names':
          final raw = arguments['cook_names'];
          if (raw is! Map) {
            return AssistantToolResult.error('厨师名称数据有误。');
          }
          final names = <String, String>{};
          for (final entry in raw.entries) {
            final cook = int.tryParse('${entry.key}');
            final value = entry.value;
            if (cook == null || cook < 1 || cook > 8) continue;
            if (value is! String) continue;
            final trimmed = value.trim();
            if (trimmed.isEmpty || trimmed.length > 16) continue;
            names['$cook'] = trimmed;
          }
          setState(() {
            if (names.isEmpty) {
              _data.remove('cook_names');
            } else {
              _data['cook_names'] = names;
            }
            _update = '已更新厨师显示名。';
          });
          _queueAssistantSave(_update!);
          return AssistantToolResult.ok('已保存厨师显示名。');
        case 'start_step':
          return _assistantStep('start', arguments);
        case 'pause_step':
          return _assistantStep('pause', arguments);
        case 'resume_step':
          return _assistantStep('resume', arguments);
        case 'complete_step':
          return _assistantStep('done', arguments);
        case 'extend_step':
          return _assistantStep('extend', arguments);
        case 'adjust_resources':
          final raw = arguments['cooks'];
          if (raw is! int || raw < 1 || raw > 8) {
            return AssistantToolResult.error('下厨人数需要是 1 到 8 的整数。');
          }
          if (raw == _brief.cooks) {
            return AssistantToolResult.error('当前已经有 $raw 人下厨。');
          }
          setState(() {
            _data['cooks'] = raw;
            _invalidatePlan();
            _update = '已调整为 $raw 人下厨，仅重新安排未开始的任务。';
          });
          _queueAssistantSave(_update!);
          return AssistantToolResult.ok(_update!, {'cooks': raw});
        case 'shift_serve_at':
          final raw = arguments['minutes'];
          if (raw is! int || raw < -480 || raw > 480 || raw == 0) {
            return AssistantToolResult.error('平移分钟数需要是非零整数，范围 -480 到 480。');
          }
          final target = _brief.serveAt.millisecondsSinceEpoch + raw * minuteMs;
          if (target <= _now) {
            return AssistantToolResult.error('调整后的开饭时间不能早于现在。');
          }
          setState(() {
            _data['target'] = target;
            _invalidatePlan();
            _update = '开饭目标调整为 ${_time(target)}，剩余步骤已重排。';
          });
          _queueAssistantSave(_update!);
          return AssistantToolResult.ok(_update!, {'target_at': _time(target)});
        case 'preview_change':
          return _previewCookingChange(arguments);
        case 'replace_dish':
          final targetId = _assistantArgString(arguments, 'dish_id');
          final replacementId = _assistantArgString(
            arguments,
            'replacement_id',
          );
          final index = _menu.indexWhere((dish) => dish.id == targetId);
          if (index < 0) {
            return AssistantToolResult.error('当前菜单里没有编号为 $targetId 的菜。');
          }
          final current = _menu[index];
          final replacement = recipeById(replacementId);
          if (replacement == null ||
              !_brief.candidates().contains(replacement)) {
            return AssistantToolResult.error('替换菜不符合当前预算、忌口或厨具条件。');
          }
          if (_startedDish(current.id)) {
            return AssistantToolResult.error('“${current.name}”已经开始做了，不能整道替换。');
          }
          final menu = List<Dish>.of(_menu)..[index] = replacement;
          final message =
              '已将“${current.name}”换成“${replacement.name}”，剩余步骤已重新安排。';
          final error = _applyCookingMenu(menu, message);
          if (error != null) return AssistantToolResult.error(error);
          _queueAssistantSave(message);
          return AssistantToolResult.ok(message, {'dish_id': replacement.id});
        case 'add_dish':
          final dishId = _assistantArgString(arguments, 'dish_id');
          final dish = recipeById(dishId);
          if (dish == null) {
            return AssistantToolResult.error('找不到编号为 $dishId 的菜。');
          }
          if (_menu.length >= 8) {
            return AssistantToolResult.error('菜单已经有 8 道菜，不能再加了。');
          }
          if (_menu.any((item) => item.id == dish.id)) {
            return AssistantToolResult.error('“${dish.name}”已经在菜单里了。');
          }
          final message = '已加入“${dish.name}”，剩余步骤已重新安排。';
          final error = _applyCookingMenu([..._menu, dish], message);
          if (error != null) return AssistantToolResult.error(error);
          _queueAssistantSave(message);
          return AssistantToolResult.ok(message, {'dish_id': dish.id});
        case 'remove_dish':
          final dishId = _assistantArgString(arguments, 'dish_id');
          final index = _menu.indexWhere((dish) => dish.id == dishId);
          if (index < 0) {
            return AssistantToolResult.error('当前菜单里没有编号为 $dishId 的菜。');
          }
          if (_menu.length <= 1) {
            return AssistantToolResult.error('菜单至少需要保留 1 道菜。');
          }
          final current = _menu[index];
          if (_startedDish(current.id)) {
            return AssistantToolResult.error('“${current.name}”已经开始做了，不能删除。');
          }
          final menu = List<Dish>.of(_menu)..removeAt(index);
          final message = '已删除“${current.name}”，剩余步骤已重新安排。';
          final error = _applyCookingMenu(menu, message);
          if (error != null) return AssistantToolResult.error(error);
          _queueAssistantSave(message);
          return AssistantToolResult.ok(message, {'dish_id': dishId});
        default:
          return AssistantToolResult.error('做菜进行中不支持该操作。');
      }
    } on FormatException catch (error) {
      return AssistantToolResult.error(error.message);
    }
  }

  AssistantToolResult _previewCookingChange(Map<String, Object?> arguments) {
    const cookingTools = {
      'burners',
      'wok',
      'steamer',
      'rice_cooker',
      'oven',
      'microwave',
    };
    if (cookingTools.any(arguments.containsKey)) {
      return AssistantToolResult.error('开始做饭后厨具已经投入使用，不能预演改厨具数量。');
    }
    final now = _now;
    var candidate = _brief;
    final cooksRaw = arguments['cooks'];
    if (cooksRaw != null) {
      if (cooksRaw is! int || cooksRaw < 1 || cooksRaw > 8) {
        return AssistantToolResult.error('下厨人数需要是 1 到 8 的整数。');
      }
      candidate = candidate.copyWith(cooks: cooksRaw);
    }
    final delayRaw = arguments['delay_minutes'];
    if (delayRaw != null &&
        (delayRaw is! int || delayRaw < -480 || delayRaw > 480)) {
      return AssistantToolResult.error('开饭时间平移需要是 -480 到 480 的整数。');
    }
    final delay = delayRaw is int ? delayRaw : 0;
    final target = candidate.serveAt.millisecondsSinceEpoch + delay * minuteMs;
    if (target <= now) {
      return AssistantToolResult.error('预演后的开饭时间早于现在。');
    }
    final before = _forecastNow();
    final after = remainingMeal(
      _tasks,
      tableResources(candidate),
      _facts,
      now,
      target,
      dependencies: _dependencies,
      durations: _timerOverrides,
      cookSkills: _cookSkills,
    );
    final beforeReady = before.ready;
    final afterReady = after.ready;
    final delta = ((afterReady - beforeReady) / minuteMs).ceil();
    final late = math.max(0, ((afterReady - target) / minuteMs).ceil());
    final parts = <String>[];
    if (cooksRaw is int) parts.add('人手改为 $cooksRaw 人');
    if (delay > 0) parts.add('开饭目标推迟 $delay 分钟');
    if (delay < 0) parts.add('开饭目标提前 ${-delay} 分钟');
    final change = parts.isEmpty ? '当前设置不变' : parts.join('、');
    final impact = delta == 0
        ? '预计上桌时间基本不变'
        : delta < 0
        ? '预计上桌最多提前 ${-delta} 分钟'
        : '预计上桌推迟 $delta 分钟';
    final message =
        '按当前进度预演：$change，预计上桌从 ${_time(beforeReady)} 变为 ${_time(afterReady)}，$impact'
        '${late > 0 ? '，仍比目标晚 $late 分钟' : '，可以赶上目标'}。';
    return AssistantToolResult.ok(message, {
      'before_ready_at': _time(beforeReady),
      'after_ready_at': _time(afterReady),
      'ready_delta_minutes': delta,
      'late_minutes': late,
      'freshness': after.freshness,
    });
  }

  Future<void> _openAssistant() async {
    if (_saving) return;
    final started = [
      for (final dish in _menu)
        if (_startedDish(dish.id)) '${dish.id}-0',
    ];
    final workspace = MealWorkspace(
      brief: _brief,
      menu: _menu,
      prepared: started.toSet(),
      cookNames: _cookNames,
      availableFrom: DateTime.fromMillisecondsSinceEpoch(_now),
      stage: 'cooking',
      cookingSnapshot: _assistantSnapshot,
      cookingToolHandler: _assistantTool,
    );
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => MealAssistantSheet(
        brief: _brief,
        menu: _menu,
        prepared: started.toSet(),
        cookNames: _cookNames,
        workspace: workspace,
        clientFactory: widget.assistantClientFactory,
        voice: widget.assistantVoice,
        greeting: '我在帮你盯着这桌菜，可以问下一步、剩余时间，或让我开始、暂停、完成工序、调人手。',
        suggestions: const ['现在该做什么', '还有多久能开饭', '把厨师 1 改名叫老王'],
        onChanged: (brief, menu, cookNames) {
          if (!mounted) return;
          setState(() {
            _data['cooks'] = brief.cooks;
            _data['target'] = brief.serveAt.millisecondsSinceEpoch;
            _data['dish_ids'] = menu.map((dish) => dish.id).toList();
            if (cookNames.isEmpty) {
              _data.remove('cook_names');
            } else {
              _data['cook_names'] = {
                for (final entry in cookNames.entries)
                  '${entry.key}': entry.value,
              };
            }
          });
        },
      ),
    );
  }

  Future<void> _finish() async {
    if (_saving) return;
    setState(() => _saving = true);
    final id = _data['id'] as String;
    final dates = _facts.values.cast<Map>().where(
      (fact) => fact['prepared'] != true,
    );
    final used = dates.isEmpty
        ? 0
        : ((dates.map((f) => f['end'] as int).reduce(math.max) -
                      dates.map((f) => f['start'] as int).reduce(math.min)) /
                  minuteMs)
              .ceil();
    final ids = [
      for (final dish in _menu)
        if (!_facts.entries.any(
          (entry) =>
              taskDishId(entry.key) == dish.id &&
              entry.value['status'] == 'cancelled',
        ))
          dish.id,
    ];
    final title = '${_brief.scene} · ${ids.length} 道菜';
    if (ids.isNotEmpty) {
      await kitchen.upsert('cooked', {
        'id': id,
        'date': DateTime.now().toIso8601String(),
        'title': title,
        'note': '实际记录 $used 分钟',
        'dish_ids': ids,
        'events': _events,
      });
    }
    await kitchen.put('active_meal', null);
    if (!mounted) return;
    if (ids.isEmpty) {
      Navigator.pop(context);
      return;
    }
    await Navigator.pushReplacement(
      context,
      MaterialPageRoute<void>(
        builder: (_) => MealFeedbackPage(id: id, title: title, dishIds: ids),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final menu = _menu;
    final tasks = _tasks;
    final now = _now;
    final brief = _brief;
    final target = brief.serveAt.millisecondsSinceEpoch;
    if (_forecast == null || now >= _forecastRefreshAt) {
      _forecast = _forecastNow();
      _forecastRefreshAt = (now ~/ minuteMs + 1) * minuteMs;
      for (final fact in _facts.values.cast<Map>()) {
        if (fact['status'] != 'running') continue;
        final deadline = fact['deadline'] as int;
        if (deadline > now) {
          _forecastRefreshAt = math.min(_forecastRefreshAt, deadline);
        }
      }
    }
    final forecast = _forecast!;
    final remaining = forecast.windows;
    final actualEnd = forecast.ready;
    final allFinished = tasks.every(
      (task) => ['done', 'cancelled'].contains(_facts[task.id]?['status']),
    );
    final activeResources = {
      for (final item in _facts.values.cast<Map>())
        if (['running', 'paused'].contains(item['status']))
          ...(item['lanes'] as List).cast<String>(),
    };
    int priority(DishTask task) => switch (_facts[task.id]?['status']) {
      'running' || 'paused' => 0,
      'done' || 'cancelled' => 3,
      _ => _canStart(task, remaining[task.id]!, activeResources) ? 1 : 2,
    };
    final ordered = [...tasks]
      ..sort((a, b) {
        final rank = priority(a).compareTo(priority(b));
        return rank == 0
            ? remaining[a.id]!.start.compareTo(remaining[b.id]!.start)
            : rank;
      });
    final attentionTasks = [
      for (final task in ordered)
        (
          id: task.id,
          start: remaining[task.id]!.start,
          parents: taskParents(task, _dependencies).toList(),
          ready: priority(task) == 1,
          watchedHeat:
              task.recipe.needs.contains('cook') &&
              task.recipe.needs.any(cookingHeatKinds.contains),
        ),
    ];
    final cue = nextCookingCue(attentionTasks, _facts, now);
    final currentLabel = switch (cue?.action) {
      CookingAction.check => '现在检查',
      CookingAction.watch => '现在看计时',
      CookingAction.resume => '现在继续',
      CookingAction.start when remaining[cue!.id]!.start > now + minuteMs =>
        '待开工',
      CookingAction.start => cookingStepLabels.first,
      null => '等待条件',
    };
    final byId = {for (final task in ordered) task.id: task};
    final queue = cookingStepOrder(
      attentionTasks,
      _facts,
      now,
      cue,
    ).map((task) => byId[task.id]!).toList();
    final startableNow = [
      for (final task in queue)
        if (priority(task) == 1 && remaining[task.id]!.start <= now + minuteMs)
          task,
    ];
    final parallelStarts = parallelStartLanes(
      startableNow,
      _resources,
      activeResources,
      preferred: {
        for (final task in startableNow) task.id: remaining[task.id]!.lanes,
      },
    );
    final parallelLabels = <String, String>{
      if (cue != null &&
          parallelStarts.containsKey(cue.id) &&
          cue.action == CookingAction.start)
        cue.id: currentLabel,
      for (final task in startableNow)
        if (parallelStarts.containsKey(task.id) && task.id != cue?.id)
          task.id: [
            cookingStepLabels.first,
            () {
              final cookLane = parallelStarts[task.id]!
                  .where((lane) => lane.startsWith('备餐人 '))
                  .firstOrNull;
              return cookLane == null ? null : _displayLane(cookLane);
            }(),
          ].nonNulls.join(' · '),
    };
    final finished = ordered.where((task) => priority(task) == 3).toList();
    final focused = _kitchenView ? null : byId[_focusedListTask];
    final multi = brief.cooks > 1;
    final showTeam = multi && !_byTime;
    final cooks = _resources['cook']!;
    final hasWaits = queue.any((t) => !t.recipe.needs.contains('cook'));
    final filter = _selectedCook == ''
        ? (hasWaits ? '' : null)
        : cooks.contains(_selectedCook)
        ? _selectedCook
        : null;
    List<String> assignedLanes(DishTask task) =>
        parallelStarts[task.id] ?? remaining[task.id]!.lanes;
    final visible =
        queue.where((t) => matchesCook(assignedLanes(t), filter)).toList()
          ..sort(
            (a, b) => remaining[a.id]!.start.compareTo(remaining[b.id]!.start),
          );
    void focus(String id) => setState(() => _focusedListTask = id);

    CookJob jobFor(DishTask task) {
      final fact = _facts[task.id] as Map?;
      final slot = remaining[task.id]!;
      final status = fact?['status'];
      final running = status == 'running';
      final due = running && (fact!['deadline'] as int) <= now;
      final ready = parallelStarts.containsKey(task.id);
      final label = switch (status) {
        'running' when due => '到点检查',
        'running' => '进行中',
        'paused' => '已暂停',
        _ when ready => task.recipe.needs.contains('cook') ? '现在做' : '开始等待',
        _ when slot.start > now + minuteMs => '待开工',
        _ => '等前序或厨具',
      };
      return CookJob(
        id: task.id,
        dish: task.dish,
        status: label,
        action: cookingAction(
          task.recipe.title,
          _graph?.instructions[task.id],
          index: running || status == 'paused'
              ? viewedAction(context, task.id)
              : 0,
        ),
        window: (
          start: slot.start,
          end: running ? fact!['deadline'] as int : slot.end,
          lanes: assignedLanes(task),
        ),
        urgent: due,
        inProgress: running || status == 'paused',
        ready: ready,
      );
    }

    final otherDue = queue.where((t) {
      final fact = _facts[t.id] as Map?;
      return t.id != focused?.id &&
          fact?['status'] == 'running' &&
          (fact!['deadline'] as int) <= now;
    }).toList();

    CookingStepSummary summarize(DishTask task, {String? station}) {
      final fact = _facts[task.id] as Map?;
      final status = fact?['status'];
      final timing = remaining[task.id]!;
      final due = status == 'running' && (fact!['deadline'] as int) <= now;
      final caption = switch (status) {
        'done' => fact!['prepared'] == true ? '提前备好' : '已确认完成',
        'cancelled' => '已取消',
        'paused' => '已暂停 · 点开继续计时',
        'running' when due => '到点 · 检查熟度或状态',
        'running' when cue?.id == task.id =>
          '计时中 · 剩余 ${recipeTimerClock((((fact!['deadline'] as int) - now) / _second).ceil())}',
        'running' => '${_time(fact!['deadline'] as int)} 检查',
        _ when priority(task) > 1 => '待前置工序或厨具 · ${_time(timing.start)}',
        _ when timing.start > now + minuteMs => '建议 ${_time(timing.start)} 开始',
        _ => '可开始 · ${(timing.end - timing.start) ~/ minuteMs} 分钟',
      };
      final lanes = parallelStarts[task.id] ?? timing.lanes;
      final cook = lanes.where((lane) => lane.startsWith('备餐人 ')).firstOrNull;
      final who = cook == null
          ? (task.recipe.needs.contains('cook') ? null : '等待 · 可腾手')
          : _displayLane(cook);
      final labelled =
          who != null && (parallelLabels[task.id]?.contains(who) ?? false);
      return (
        id: task.id,
        title: {task.dish, jobFor(task).action}.join(' · '),
        caption:
            who == null || labelled || status == 'done' || status == 'cancelled'
            ? caption
            : due
            ? '$caption · $who'
            : '$who · $caption',
        station: station,
        urgent: due,
      );
    }

    Widget queueRow(DishTask task, int index) {
      final parallelLabel = parallelLabels[task.id];
      return CookingStepRow(
        key: ValueKey('live-step-${task.id}'),
        number: index + 1,
        label: multi
            ? (task.id == cue?.id ? currentLabel : parallelLabel)
            : index == 0
            ? currentLabel
            : parallelLabel ??
                  (index < cookingStepLabels.length
                      ? cookingStepLabels[index]
                      : null),
        highlight: task.id == cue?.id || parallelLabel != null,
        step: summarize(task),
        onTap: () => focus(task.id),
      );
    }

    final cost = menu.fold(
      0,
      (sum, dish) => sum + dish.costCents(brief.people),
    );
    final shopping = shoppingAmounts(
      menu,
      brief.people,
      portionBases: kitchen.recipePortionBases,
      portionFactors: _portionFactors,
    );
    final mealDetails = <Widget>[
      Text(
        '预计上桌 ${_time(actualEnd)}',
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      Text(
        '目标 ${_time(brief.serveAt.millisecondsSinceEpoch)} · ${brief.cooks} 人下厨 · 食材估算 ¥${(cost / 100).toStringAsFixed(2)}',
      ),
      Text('厨师：${_cookDisplayList().join('、')}'),
      Text('${brief.burners} 个灶口 · ${brief.resources['wok']!.length} 口炒锅'),
      if (actualEnd > target)
        Text('距目标晚 ${((actualEnd - target) / minuteMs).ceil()} 分钟'),
      for (final issue in forecast.freshness) Text(issue),
      if (_update != null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(_update!),
        ),
      Wrap(
        spacing: 8,
        children: [
          OutlinedButton(
            onPressed: brief.cooks >= 8 || _saving
                ? null
                : () async {
                    setState(() {
                      _data['cooks'] = brief.cooks + 1;
                      _invalidatePlan();
                      _update = '增加一位帮手，仅重新安排未开始的任务。';
                    });
                    await _save(_update!);
                  },
            child: const Text('增加帮手'),
          ),
          OutlinedButton(
            onPressed: _saving ? null : _changeMenu,
            child: const Text('换未开始的菜'),
          ),
          TextButton(
            onPressed: () => _deviceAction('notificationPermission'),
            child: const Text('通知权限'),
          ),
          if (_exact == false)
            TextButton(
              onPressed: () => _deviceAction('exactAlarmSettings'),
              child: const Text('开启准时提醒'),
            ),
        ],
      ),
      ExpansionTile(
        title: const Text('本餐菜谱与做法'),
        children: [
          for (final dish in menu)
            ListTile(
              leading: RecipeThumbnail(dish: dish),
              title: Text(dish.name),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => openRecipe(
                context,
                dish,
                brief.people,
                portionFactor: _portionFactors[dish.id] ?? 1,
              ),
            ),
        ],
      ),
      ExpansionTile(
        title: const Text('当前采购清单'),
        children: [
          for (final entry in shopping)
            ListTile(title: Text(entry.name), trailing: Text(entry.amount)),
        ],
      ),
    ];
    final history = <Widget>[
      if (_events.isNotEmpty)
        ExpansionTile(
          title: const Text('调整记录'),
          children: [
            for (final event in _events.reversed.take(12))
              ListTile(title: Text(event['message'] as String)),
          ],
        ),
    ];
    final completed =
        tasks.length - ordered.where((task) => priority(task) < 3).length;
    final kitchenProgress =
        '工序 $completed/${tasks.length} · 预计上桌 ${_time(actualEnd)}';
    final notice =
        otherDue.firstOrNull ??
        (multi && focused != null
            ? startableNow
                  .where(
                    (task) =>
                        task.id != focused.id &&
                        parallelStarts.containsKey(task.id),
                  )
                  .firstOrNull
            : null);
    final noticeJob = notice == null ? null : jobFor(notice);
    final noticeHeight = math.max(
      48.0,
      MediaQuery.textScalerOf(context).scale(14) * 2.7 + 6,
    );
    return PopScope(
      canPop: focused == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _focusedListTask != null) {
          setState(() => _focusedListTask = null);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_kitchenView ? '3D 厨房' : '做菜计时'),
          bottom: _kitchenView || noticeJob == null
              ? null
              : PreferredSize(
                  preferredSize: Size.fromHeight(noticeHeight),
                  child: Material(
                    color: noticeJob.urgent
                        ? const Color(0xFFFFEBE6)
                        : const Color(0xFFE6EEE7),
                    child: Semantics(
                      liveRegion: true,
                      child: InkWell(
                        key: const ValueKey('cooking-team-notice'),
                        onTap: () => focus(noticeJob.id),
                        child: SizedBox(
                          height: noticeHeight,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            child: Row(
                              children: [
                                Icon(
                                  noticeJob.urgent
                                      ? Icons.alarm
                                      : Icons.play_circle_outline,
                                  color: noticeJob.urgent
                                      ? const Color(0xFFAA3022)
                                      : const Color(0xFF30543F),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    [
                                      if (noticeJob.urgent) '到点检查' else '现在可开始',
                                      if (noticeJob.cook != null)
                                        _displayLane(noticeJob.cook!),
                                      noticeJob.dish,
                                      if (otherDue.length > 1)
                                        '另有 ${otherDue.length - 1} 项',
                                    ].join(' · '),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                      height: 1.2,
                                    ),
                                  ),
                                ),
                                const Icon(Icons.chevron_right),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
          leading: focused == null
              ? null
              : BackButton(
                  onPressed: () => setState(() => _focusedListTask = null),
                ),
          actions: [
            IconButton(
              key: const ValueKey('cooking-assistant-button'),
              tooltip: '做饭助手',
              icon: const Icon(Icons.auto_awesome),
              onPressed: _saving ? null : _openAssistant,
            ),
            IconButton(
              tooltip: _kitchenView ? '切换到步骤列表' : '切换到 3D 厨房',
              icon: Icon(_kitchenView ? Icons.view_list : Icons.view_in_ar),
              onPressed: () => setState(() {
                _focusedListTask = null;
                _kitchenView = !_kitchenView;
              }),
            ),
          ],
        ),
        body: _kitchenView
            ? _kitchenWorktop(
                ordered,
                remaining,
                now,
                activeResources,
                cue,
                currentLabel,
                queue,
                summarize,
                kitchenProgress,
                parallelLabels,
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ExpansionTile(
                      title: const Text('菜单与本餐设置'),
                      children: mealDetails,
                    ),
                    ...history,
                  ],
                ),
              )
            : SafeArea(
                top: false,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!showTeam && focused == null)
                      _cookwareRail(context, queue, remaining, now, cue),
                    Expanded(
                      child: ListView(
                        key: ValueKey(
                          focused?.id ??
                              (showTeam ? 'team-board' : 'live-queue'),
                        ),
                        padding: EdgeInsets.fromLTRB(
                          showTeam ? 16 : 10,
                          6,
                          showTeam ? 16 : 12,
                          20,
                        ),
                        children: [
                          if (multi && focused == null) ...[
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    showTeam ? '按人分工' : '整桌工序',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 20,
                                    ),
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed: () => setState(() {
                                    _byTime = !_byTime;
                                    _selectedCook = null;
                                  }),
                                  icon: Icon(
                                    showTeam
                                        ? Icons.schedule
                                        : Icons.group_outlined,
                                    size: 18,
                                  ),
                                  label: Text(showTeam ? '按时间看' : '按人看'),
                                ),
                              ],
                            ),
                            if (showTeam)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: Text(
                                  kitchenProgress,
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                              )
                            else
                              CookFilter(
                                cooks: cooks,
                                displayName: _displayLane,
                                selected: filter,
                                hasWaits: hasWaits,
                                onSelected: (v) =>
                                    setState(() => _selectedCook = v),
                              ),
                          ],
                          if (focused != null)
                            _taskCard(
                              focused,
                              remaining[focused.id]!,
                              now,
                              activeResources,
                            )
                          else ...[
                            if (queue.isEmpty)
                              const ListTile(title: Text('待做工序已清空'))
                            else if (showTeam)
                              CookAssignments(
                                cooks: cooks,
                                displayName: _displayLane,
                                jobs: queue.map(jobFor).toList(),
                                openStep: focus,
                              )
                            else if (multi) ...[
                              if (visible.isEmpty)
                                const ListTile(title: Text('暂无待做工序')),
                              for (final (index, task) in visible.indexed)
                                queueRow(task, index),
                            ] else ...[
                              for (final (index, task) in queue.take(3).indexed)
                                queueRow(task, index),
                              if (queue.length > 3)
                                ExpansionTile(
                                  title: Text('其余 ${queue.length - 3} 步'),
                                  children: [
                                    for (final (index, task)
                                        in queue.skip(3).indexed)
                                      queueRow(task, index + 3),
                                  ],
                                ),
                            ],
                            ExpansionTile(
                              title: Text(
                                showTeam ? '菜单与本餐设置' : kitchenProgress,
                              ),
                              subtitle: showTeam ? null : const Text('菜单与本餐设置'),
                              children: mealDetails,
                            ),
                            if (finished.isNotEmpty)
                              ExpansionTile(
                                title: Text('已处理 ${finished.length} 步'),
                                children: [
                                  for (final (index, task) in finished.indexed)
                                    CookingStepRow(
                                      number: index + 1,
                                      step: summarize(task),
                                      onTap: () => setState(
                                        () => _focusedListTask = task.id,
                                      ),
                                    ),
                                ],
                              ),
                            ...history,
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
        bottomNavigationBar: allFinished
            ? SafeArea(
                top: false,
                minimum: const EdgeInsets.all(20),
                child: FilledButton(
                  onPressed: _saving ? null : _finish,
                  child: const Text('结束本餐并记录'),
                ),
              )
            : null,
      ),
    );
  }

  Widget _cookwareRail(
    BuildContext context,
    List<DishTask> queue,
    Map<String, ActualWindow> windows,
    int now,
    CookingCue? cue,
  ) {
    final colors = Theme.of(context).colorScheme;
    final stations = [
      for (final entry in _resources.entries)
        if (entry.key != 'cook')
          for (final lane in entry.value) (id: lane, kind: entry.key),
    ];
    return SizedBox(
      key: const ValueKey('cookware-rail'),
      width: MediaQuery.sizeOf(context).width < 360 ? 66 : 78,
      child: Material(
        color: colors.surfaceContainerHighest,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
              child: Text('厨具', style: Theme.of(context).textTheme.labelLarge),
            ),
            Expanded(
              child: ListView.builder(
                primary: false,
                padding: const EdgeInsets.fromLTRB(5, 2, 5, 12),
                itemCount: stations.length,
                itemBuilder: (context, index) {
                  final station = stations[index];
                  final assigned = queue.where(
                    (task) =>
                        windows[task.id]?.lanes.contains(station.id) ?? false,
                  );
                  final inUse = assigned
                      .where(
                        (task) => const {
                          'running',
                          'paused',
                        }.contains(_facts[task.id]?['status']),
                      )
                      .firstOrNull;
                  final next = inUse ?? assigned.firstOrNull;
                  final fact = inUse == null ? null : _facts[inUse.id] as Map;
                  final status = switch (fact?['status']) {
                    'paused' => StationUse.paused,
                    'running' when (fact!['deadline'] as int) <= now =>
                      cue?.id == inUse?.id
                          ? StationUse.expired
                          : StationUse.queuedCheck,
                    'running' => StationUse.running,
                    _ => StationUse.idle,
                  };
                  final icon = switch (station.kind) {
                    'burner' => Icons.local_fire_department_outlined,
                    'rice_cooker' => Icons.rice_bowl_outlined,
                    'oven' || 'microwave' => Icons.microwave_outlined,
                    'sink' => Icons.water_drop_outlined,
                    'wok' || 'steamer' => Icons.soup_kitchen_outlined,
                    _ => Icons.restaurant_menu_outlined,
                  };
                  final selected = next != null && next.id == _focusedListTask;
                  final marker = status == StationUse.expired
                      ? '待确认'
                      : status.label;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Semantics(
                      selected: selected,
                      child: Material(
                        color: selected
                            ? colors.secondaryContainer
                            : colors.surface.withValues(alpha: 0.78),
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          key: ValueKey('cookware-${station.id}'),
                          borderRadius: BorderRadius.circular(12),
                          onTap: next == null
                              ? null
                              : () =>
                                    setState(() => _focusedListTask = next.id),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 3,
                              vertical: 8,
                            ),
                            child: Column(
                              children: [
                                Icon(icon, size: 20, color: status.color),
                                const SizedBox(height: 3),
                                Text(
                                  station.id,
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelMedium,
                                ),
                                Text(
                                  marker,
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.labelSmall
                                      ?.copyWith(color: status.color),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool _canStart(DishTask task, ActualWindow slot, Set<String> occupied) =>
      taskParents(
        task,
        _dependencies,
      ).every((id) => _facts[id]?['status'] == 'done') &&
      freeTaskLanes(task, _resources, occupied, slot.lanes) != null;

  Widget _kitchenWorktop(
    List<DishTask> ordered,
    Map<String, ActualWindow> windows,
    int now,
    Set<String> occupied,
    CookingCue? cue,
    String currentLabel,
    List<DishTask> guide,
    CookingStepSummary Function(DishTask, {String? station}) summarize,
    String progress,
    Map<String, String> parallelLabels,
    Widget mealTools,
  ) {
    final active = <String, List<DishTask>>{};
    final next = <String, DishTask>{};
    final recentlyDone = <String>{};
    final taskStations = <String, List<String>>{};
    final stationKinds = {
      preparationStation: 'prep',
      platingStation: 'plate',
      for (final entry in _resources.entries)
        for (final lane in entry.value) lane: entry.key,
    };
    for (final task in ordered) {
      final fact = _facts[task.id] as Map?;
      final running =
          fact?['status'] == 'running' || fact?['status'] == 'paused';
      final justFinished =
          fact?['status'] == 'done' &&
          fact?['prepared'] != true &&
          now - (fact!['end'] as int) <= recentCookingCompletionMs;
      if (fact != null && !running && !justFinished) continue;

      // Running and completed work retain the physical lanes actually used.
      final planned = windows[task.id]!.lanes;
      final lanes = fact != null
          ? (fact['lanes'] as List).cast<String>()
          : freeTaskLanes(task, _resources, occupied, planned) ?? planned;
      final stations = [
        ...lanes.where(stationKinds.containsKey),
        if (task.servingWindow != null)
          platingStation
        else if (task.recipe.needs.every(
          (need) => const {'cook', 'board', 'sink', 'prep_bowl'}.contains(need),
        ))
          preparationStation,
      ];
      taskStations[task.id] = stations;
      for (final lane in stations) {
        if (justFinished) {
          recentlyDone.add(lane);
        } else if (running) {
          active.putIfAbsent(lane, () => []).add(task);
        } else {
          final first = next[lane];
          final isWorkArea =
              lane == preparationStation || lane == platingStation;
          if (first == null ||
              (isWorkArea &&
                  !_canStart(first, windows[first.id]!, occupied) &&
                  _canStart(task, windows[task.id]!, occupied))) {
            next[lane] = task;
          }
        }
      }
    }

    String? primaryStation(String id) {
      final lanes = taskStations[id] ?? const <String>[];
      for (final kind in cookingStationOrder) {
        for (final lane in lanes) {
          if (stationKinds[lane] == kind) return lane;
        }
      }
      return lanes.firstOrNull;
    }

    final cueStation = cue == null ? null : primaryStation(cue.id);

    StationUse status(String lane) {
      final current = active[lane];
      if (current != null) {
        final running = current.where(
          (task) => _facts[task.id]['status'] == 'running',
        );
        final overdue = running.where(
          (task) => (_facts[task.id]['deadline'] as int) <= now,
        );
        if (overdue.isNotEmpty) {
          if (lane == cueStation && cue?.action == CookingAction.check) {
            return StationUse.expired;
          }
          return overdue.any((task) => primaryStation(task.id) == lane)
              ? StationUse.queuedCheck
              : StationUse.held;
        }
        return running.isNotEmpty ? StationUse.running : StationUse.paused;
      }
      if (recentlyDone.contains(lane)) return StationUse.complete;
      final waiting = next[lane];
      if (waiting == null) return StationUse.idle;
      return _canStart(waiting, windows[waiting.id]!, occupied)
          ? StationUse.ready
          : StationUse.waiting;
    }

    return KitchenScene(
      key: const ValueKey('live-kitchen-scene'),
      equipment: KitchenEquipment.saved(),
      immersive: true,
      progress: progress,
      mealTools: mealTools,
      currentStepLabel: currentLabel,
      stepLabels: parallelLabels,
      stepGuide: [
        for (final task in guide)
          summarize(task, station: primaryStation(task.id)),
      ],
      stations: [
        KitchenStation(preparationStation, 'prep', status(preparationStation)),
        for (final entry in _resources.entries)
          for (final lane in entry.value)
            KitchenStation(
              lane,
              entry.key,
              status(lane),
              label: _displayLane(lane),
            ),
        KitchenStation(platingStation, 'plate', status(platingStation)),
      ],
      focusedDetails: (id) {
        final task = ordered.where((task) => task.id == id).firstOrNull;
        if (task == null ||
            ['done', 'cancelled'].contains(_facts[id]?['status'])) {
          return null;
        }
        return _taskCard(task, windows[id]!, now, occupied);
      },
      stationDetails: (station) {
        final current = active[station.id];
        final waiting = next[station.id];
        if (current == null && waiting == null) {
          return ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(_displayLane(station.id)),
            subtitle: const Text('暂无待做工序'),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final task in current ?? [waiting!])
              _taskCard(task, windows[task.id]!, now, occupied),
          ],
        );
      },
    );
  }

  Widget _taskCard(
    DishTask task,
    ActualWindow slot,
    int now,
    Set<String> occupied,
  ) {
    final fact = _facts[task.id] as Map?;
    final status = fact?['status'];
    final ready = _canStart(task, slot, occupied);
    final displayLanes = status == null && ready
        ? freeTaskLanes(task, _resources, occupied, slot.lanes) ?? slot.lanes
        : slot.lanes;
    final ms = switch (status) {
      'running' => math.max(0, (fact!['deadline'] as int) - now),
      'paused' => fact!['remaining'] as int,
      _ => 0,
    };
    final recommendedSeconds =
        taskMinutesFor(task, displayLanes, _cookSkills) * 60;
    final selectedSeconds = _timerOverrides[task.id] ?? recommendedSeconds;
    final timerSeconds = (ms / _second).ceil();
    final clock = recipeTimerClock(timerSeconds);
    final timerTotal = math.max(
      ms,
      fact?['timer_total_ms'] as int? ?? selectedSeconds * _second,
    );
    final timerProgress = 1 - ms / math.max(1, timerTotal);
    final guide = _graph?.instructions[task.id];
    final grouped =
        guide != null &&
        guide.where((s) => s.title != '这道菜的用量' && s.title != '接着开始计时').length >
            1;
    final temperatureCheck = task.recipe.needs.any(
      const {'burner', 'steamer', 'rice_cooker', 'oven', 'microwave'}.contains,
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${task.dish} · ${task.recipe.title}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            Text(
              '${_time(slot.start)}–${_time(slot.end)} · ${displayLanes.isEmpty ? '等待期间可做其他步骤' : displayLanes.map(_displayLane).join('、')}',
            ),
            if (status == null)
              Text(
                '${grouped ? '整段推荐时长' : '推荐时长'} ${recommendedSeconds ~/ 60} 分钟',
                style: Theme.of(context).textTheme.titleMedium,
              )
            else if (status == 'running' || status == 'paused')
              Text(
                '${grouped ? '整段计时' : '本次计时'} ${recipeTimerClock((timerTotal / _second).ceil())}',
              ),
            if (guide != null && guide.isNotEmpty)
              CookingDirections(
                key: ValueKey(task.id),
                id: task.id,
                guide: guide,
                elapsedMs:
                    status == 'running' &&
                        ms > 0 &&
                        timerTotal == task.recipe.minutes * minuteMs
                    ? timerTotal - ms
                    : null,
              ),
            if (status == 'running' || status == 'paused') ...[
              Container(
                margin: const EdgeInsets.symmetric(vertical: 10),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: ms == 0
                      ? const Color(0xFF471610)
                      : const Color(0xFF211B18),
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Row(
                  spacing: 16,
                  children: [
                    ExcludeSemantics(
                      child: SizedBox.square(
                        dimension: 60,
                        child: CircularProgressIndicator(
                          value: timerProgress,
                          strokeWidth: 6,
                          strokeCap: StrokeCap.round,
                          backgroundColor: const Color(0x2EFFFFFF),
                          color: ms == 0
                              ? const Color(0xFFFF6B4A)
                              : const Color(0xFF2AD192),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        status == 'paused'
                            ? '已暂停 · 剩余 $clock'
                            : ms > 0
                            ? '${grouped ? '整段剩余' : '剩余'} $clock'
                            : '计时到，请检查状态，再延长或确认完成。',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                      ),
                    ),
                  ],
                ),
              ),
              if (status == 'running' && ms > 0 && _exact == false)
                const Text('系统提醒可能延迟。可在「菜单与本餐设置」检查通知权限和准时提醒。'),
              if (temperatureCheck)
                Text(
                  task.recipe.needs.contains('cook')
                      ? '请留在厨房看管，按设备调节火力并确认熟度。'
                      : '期间注意设备状态，结束后检查熟度。',
                ),
              Wrap(
                spacing: 5,
                children: [
                  TextButton(
                    onPressed: _saving || ms <= 0
                        ? null
                        : () => _act(
                            task,
                            slot,
                            status == 'paused' ? 'resume' : 'pause',
                          ),
                    child: Text(status == 'paused' ? '继续' : '暂停'),
                  ),
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () => _act(task, slot, 'extend'),
                    child: const Text('延长 5 分钟'),
                  ),
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () => _setTimer(
                            task,
                            slot,
                            timerSeconds,
                            beforeStart: false,
                          ),
                    child: const Text('修改剩余时间'),
                  ),
                  TextButton(
                    onPressed: _saving ? null : () => _act(task, slot, 'done'),
                    child: const Text('确认完成'),
                  ),
                  if (!(_graph?.batches.containsKey(task.id) ?? false))
                    TextButton(
                      onPressed: _saving
                          ? null
                          : () => _act(task, slot, 'cancel'),
                      child: const Text('取消此菜'),
                    ),
                ],
              ),
            ] else if (status == 'done')
              Text(fact?['prepared'] == true ? '已确认提前备好' : '已确认完成')
            else if (status == 'cancelled')
              const Text('已取消')
            else if (ready) ...[
              if (slot.start > now + minuteMs)
                Text('建议 ${_time(slot.start)} 开始，提前操作会重新估算上桌时间。'),
              if (selectedSeconds != recommendedSeconds)
                Text('本次计时 ${recipeTimerClock(selectedSeconds)}'),
              Wrap(
                spacing: 8,
                children: [
                  FilledButton(
                    onPressed: _saving ? null : () => _act(task, slot, 'start'),
                    child: const Text('开始计时'),
                  ),
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () => _setTimer(
                            task,
                            slot,
                            selectedSeconds,
                            beforeStart: true,
                          ),
                    child: const Text('修改时长'),
                  ),
                  if (selectedSeconds != recommendedSeconds)
                    TextButton(
                      onPressed: _saving
                          ? null
                          : () async {
                              setState(() {
                                _timerOverrides.remove(task.id);
                                _invalidatePlan();
                              });
                              await _save('已恢复推荐时长', taskId: task.id);
                            },
                      child: const Text('恢复推荐'),
                    ),
                ],
              ),
            ] else
              Text(_waitingFor(task)),
          ],
        ),
      ),
    );
  }

  String _waitingFor(DishTask task) {
    if (_graph == null) return '等待前置步骤或厨具';
    final parents = taskParents(task, _dependencies);
    final missing = _tasks.where(
      (step) =>
          parents.contains(step.id) && _facts[step.id]?['status'] != 'done',
    );
    return missing.isEmpty
        ? '等厨具或人手空出'
        : '先完成：${missing.map((step) => step.recipe.title).join('、')}';
  }
}

class MealFeedbackPage extends StatefulWidget {
  const MealFeedbackPage({
    super.key,
    required this.id,
    required this.title,
    required this.dishIds,
  });
  final String id;
  final String title;
  final List<String> dishIds;

  @override
  State<MealFeedbackPage> createState() => _MealFeedbackPageState();
}

class _MealFeedbackPageState extends State<MealFeedbackPage> {
  final _note = TextEditingController();
  String _salt = '合适';
  String _spice = '不辣';
  String _effort = '适中';
  var _remember = false;
  var _eaten = false;
  var _saved = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final stamp = DateTime.now().toIso8601String();
    await kitchen.upsert('feedback', {
      'id': widget.id,
      'title': widget.title,
      'date': stamp,
      'note': '咸淡：$_salt · 辣度：$_spice · 难度：$_effort。 ${_note.text.trim()}',
      'dish_ids': widget.dishIds,
    });
    if (_remember) {
      await kitchen.put('preferences', {
        ...kitchen.object('preferences'),
        '咸淡': _salt,
        '辣度': _spice,
        '难度': _effort,
      });
    }
    if (_eaten) {
      await kitchen.upsert('eaten', {
        'id': widget.id,
        'title': widget.title,
        'date': stamp,
        'dish_ids': widget.dishIds,
      });
    }
    if (mounted) setState(() => _saved = true);
  }

  Widget _choices(
    String name,
    String chosen,
    List<String> choices,
    ValueChanged<String> select,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(name),
      Wrap(
        spacing: 6,
        children: [
          for (final choice in choices)
            ChoiceChip(
              label: Text(choice),
              selected: chosen == choice,
              onSelected: (_) => setState(() => select(choice)),
            ),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('餐后反馈')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(widget.title, style: Theme.of(context).textTheme.headlineSmall),
        _choices('咸淡', _salt, ['偏淡', '合适', '偏咸'], (value) => _salt = value),
        _choices('辣度', _spice, ['不辣', '微辣', '较辣'], (value) => _spice = value),
        _choices('难度', _effort, ['轻松', '适中', '费力'], (value) => _effort = value),
        const SizedBox(height: 10),
        TextField(
          cursorHeight: kitchenCaretHeight(context),
          controller: _note,
          maxLength: 240,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(labelText: '有什么问题或想调整的地方？'),
        ),
        CheckboxListTile(
          title: const Text('记住这次确认的偏好'),
          value: _remember,
          onChanged: (v) => setState(() => _remember = v!),
        ),
        CheckboxListTile(
          title: const Text('同时记为实际吃过的一餐'),
          value: _eaten,
          onChanged: (v) => setState(() => _eaten = v!),
        ),
        FilledButton(
          onPressed: _saved ? null : _save,
          child: Text(_saved ? '已保存' : '保存反馈'),
        ),
        TextButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => const KitchenNotesPage(initialSection: '相册'),
            ),
          ),
          child: const Text('去我的页面添加成品照片'),
        ),
      ],
    ),
  );
}

String _time(int stamp) {
  final d = DateTime.fromMillisecondsSinceEpoch(stamp);
  return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}
