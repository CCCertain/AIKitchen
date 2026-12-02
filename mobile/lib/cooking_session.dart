import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'kitchen_editing.dart';

import 'kitchen_notes.dart';
import 'kitchen_store.dart';
import 'meal_planner.dart';
import 'recipe_cover.dart' show RecipeThumbnail;
import 'recipe_cooking.dart' show recipeTimerClock, showRecipeTimerDuration;
import 'serving_plan.dart';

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
  burners: data['burners'] as int,
  hasWok: data['wok'] as bool,
  hasSteamer: data['steamer'] as bool,
  hasRiceCooker: data['rice_cooker'] as bool,
  hasOven: data['oven'] as bool? ?? false,
  hasMicrowave: data['microwave'] as bool? ?? false,
);

Future<void> openCooking(
  BuildContext context, {
  MealBrief? brief,
  List<Dish>? menu,
  Map<String, double> portionFactors = const {},
  Set<String> prepared = const {},
  int? preparedAt,
}) async {
  await kitchen.load();
  final saved = kitchen.object('active_meal');
  if (!context.mounted) return;
  if (saved.isNotEmpty) {
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(builder: (_) => CookingPage(data: saved)),
    );
    return;
  }
  if (brief == null || menu == null) return;
  final id = newKitchenId();
  final confirmedAt = preparedAt ?? DateTime.now().millisecondsSinceEpoch;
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
    'facts': <String, dynamic>{
      for (final task in mealTasks(menu))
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
  await kitchen.put('active_meal', data);
  if (!context.mounted) return;
  await Navigator.push<void>(
    context,
    MaterialPageRoute<void>(builder: (_) => CookingPage(data: data)),
  );
}

MealSchedule remainingMeal(
  List<DishTask> tasks,
  Map<String, List<String>> resources,
  Map<String, dynamic> facts,
  int now,
  int target,
) {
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
    tasks,
    resources,
    now,
    target,
    done: done,
    active: active,
    cancelled: cancelled,
    thorough: false,
  );
}

class CookingPage extends StatefulWidget {
  const CookingPage({super.key, required this.data, this.clock = DateTime.now});
  final Map<String, dynamic> data;
  final DateTime Function() clock;

  @override
  State<CookingPage> createState() => _CookingPageState();
}

class _CookingPageState extends State<CookingPage> with WidgetsBindingObserver {
  late final _data = Map<String, dynamic>.of(widget.data);
  late final _facts = Map<String, dynamic>.from(_data['facts'] as Map);
  late final _events = List<dynamic>.from(_data['events'] as List);
  final _timerOverrides = <String, int>{};
  Timer? _tick;
  var _saving = false;
  String? _update;
  bool? _exact;
  MealSchedule? _forecast;
  int _forecastRefreshAt = 0;
  int get _now => widget.clock().millisecondsSinceEpoch;
  late final _dishesById = {for (final dish in dishes) dish.id: dish};

  MealBrief get _brief => _restoreBrief(_data);
  Map<String, double> get _portionFactors => {
    for (final entry in (_data['portion_factors'] as Map? ?? const {}).entries)
      if (entry.key is String && entry.value is num)
        entry.key as String: (entry.value as num).toDouble(),
  };

  List<Dish> get _menu => [
    for (final id in (_data['dish_ids'] as List)) ?_dishesById[id],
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
    for (final task in mealTasks(_menu)) {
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
      final exact = await kitchenDevice.invokeMethod<bool>('setAlarm', {
        'key': _key(task.id),
        'title': '${task.dish} · ${task.recipe.title}',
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
      setState(() => _timerOverrides[task.id] = duration);
    } else {
      await _act(task, slot, 'retime', seconds: duration);
    }
  }

  Future<void> _act(
    DishTask task,
    ActualWindow slot,
    String action, {
    int? seconds,
  }) async {
    if (_saving) return;
    final now = _now;
    final before = _facts[task.id] as Map?;
    final updated = before == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(before);
    final status = before?['status'];
    if (action != 'start' && status != 'running' && status != 'paused') return;
    String reason;
    switch (action) {
      case 'start':
        if (before != null) return;
        if (task.previous != null &&
            _facts[task.previous]?['status'] != 'done') {
          return;
        }
        final inUse = _facts.values.cast<Map>().where(
          (fact) => ['running', 'paused'].contains(fact['status']),
        );
        if (inUse.any(
          (fact) => (fact['lanes'] as List).any(slot.lanes.contains),
        )) {
          return;
        }
        final timer = seconds! * _second;
        updated.addAll({
          'status': 'running',
          'start': now,
          'deadline': now + timer,
          'lanes': slot.lanes,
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
        final duration = seconds == null
            ? remaining + 5 * minuteMs
            : seconds * _second;
        if (status == 'paused') {
          updated['remaining'] = duration;
        } else {
          updated['deadline'] = now + duration;
        }
        if (action == 'retime') updated['estimate_buffer'] = 0;
        reason = action == 'extend' ? '延长 5 分钟，后续安排已更新' : '剩余时间已调整，后续安排已更新';
      case 'done':
        updated['status'] = 'done';
        updated['end'] = now;
        reason = '已确认完成，释放设备和人手';
      case 'cancel':
        updated['status'] = 'cancelled';
        updated['end'] = now;
        reason = '取消这道菜的剩余步骤';
      default:
        return;
    }
    setState(() {
      _saving = true;
      _facts[task.id] = updated;
      _forecast = null;
      if (action == 'cancel') {
        for (final pending in mealTasks(
          _menu,
        ).where((step) => taskDishId(step.id) == taskDishId(task.id))) {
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
      }
      _update = '${task.dish}：$reason';
    });
    try {
      await _save(_update!, taskId: task.id);
      await _updateAlarm(task);
    } on PlatformException {
      if (mounted) setState(() => _update = '本次操作未能写入手机，请检查存储。');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _changeMenu() async {
    if (_saving) return;
    final untouched = _menu
        .where((dish) => !_facts.keys.any((key) => taskDishId(key) == dish.id))
        .toList();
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
    setState(() {
      final menu = [
        for (final dish in _menu) dish == from ? replacement : dish,
      ];
      final portions = _portionFactors;
      _data['dish_ids'] = menu.map((dish) => dish.id).toList();
      _forecast = null;
      if (portions.isNotEmpty) {
        _data['portion_factors'] = mealPortionFactors(
          menu,
          _brief.people,
          portionBases: kitchen.recipePortionBases,
          fixedFactors: {
            for (final dish in menu)
              if (_facts.keys.any((key) => taskDishId(key) == dish.id))
                dish.id: portions[dish.id] ?? 1,
          },
        );
      }
      _update = '已将${from.name}换成${replacement.name}，剩余步骤重新安排。';
    });
    await _save(_update!);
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
    final tasks = mealTasks(menu);
    final now = _now;
    final brief = _brief;
    final target = brief.serveAt.millisecondsSinceEpoch;
    if (_forecast == null || now >= _forecastRefreshAt) {
      _forecast = remainingMeal(tasks, brief.resources, _facts, now, target);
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
    final ordered = [
      ...tasks,
    ]..sort((a, b) => remaining[a.id]!.start.compareTo(remaining[b.id]!.start));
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
    return Scaffold(
      appBar: AppBar(title: const Text('做菜计时')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            '预计上桌 ${_time(actualEnd)}',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          Text(
            '目标 ${_time(brief.serveAt.millisecondsSinceEpoch)} · ${brief.cooks} 人下厨 · 食材估算 ¥${(cost / 100).toStringAsFixed(2)}',
          ),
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
                onPressed: brief.cooks >= 3 || _saving
                    ? null
                    : () async {
                        setState(() {
                          _data['cooks'] = brief.cooks + 1;
                          _forecast = null;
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
          const SizedBox(height: 10),
          for (final task in ordered)
            _taskCard(task, remaining[task.id]!, now, activeResources),
          if (_events.isNotEmpty)
            ExpansionTile(
              title: const Text('调整记录'),
              children: [
                for (final event in _events.reversed.take(12))
                  ListTile(title: Text(event['message'] as String)),
              ],
            ),
        ],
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
    final ready =
        (task.previous == null || _facts[task.previous]?['status'] == 'done') &&
        !slot.lanes.any(occupied.contains);
    final ms = switch (status) {
      'running' => math.max(0, (fact!['deadline'] as int) - now),
      'paused' => fact!['remaining'] as int,
      _ => 0,
    };
    final recommendedSeconds = status == null
        ? (slot.end - slot.start) ~/ _second
        : task.recipe.minutes * 60;
    final selectedSeconds = _timerOverrides[task.id] ?? recommendedSeconds;
    final timerSeconds = (ms / _second).ceil();
    final clock = recipeTimerClock(timerSeconds);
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
              '${_time(slot.start)}–${_time(slot.end)} · ${slot.lanes.join('、')}',
            ),
            if (status == null)
              Text(
                '推荐时长 ${recommendedSeconds ~/ 60} 分钟',
                style: Theme.of(context).textTheme.titleMedium,
              )
            else
              Text('计划用时 ${task.recipe.minutes} 分钟'),
            if (status == 'running' || status == 'paused') ...[
              Text(
                status == 'paused'
                    ? '已暂停 · 剩余 $clock'
                    : ms > 0
                    ? '剩余 $clock'
                    : '计时到，请检查状态，再延长或确认完成。',
                style: Theme.of(context).textTheme.titleMedium,
              ),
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
                    onPressed: _saving
                        ? null
                        : () => _act(
                            task,
                            slot,
                            'start',
                            seconds: selectedSeconds,
                          ),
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
                          : () =>
                                setState(() => _timerOverrides.remove(task.id)),
                      child: const Text('恢复推荐'),
                    ),
                ],
              ),
            ] else
              const Text('等待前置步骤或厨具'),
          ],
        ),
      ),
    );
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
          child: const Text('去我的厨房添加成品照片'),
        ),
      ],
    ),
  );
}

String _time(int stamp) {
  final d = DateTime.fromMillisecondsSinceEpoch(stamp);
  return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}
