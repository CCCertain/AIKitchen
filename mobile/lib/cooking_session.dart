import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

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
import 'recipe_cover.dart' show RecipePhoto, RecipeThumbnail;
import 'recipe_cooking.dart' show recipeTimerClock, showRecipeTimerDuration;
import 'serving_plan.dart';
import 'step_title_formatter.dart';
import 'table_cooking.dart';
import 'voice_service.dart';
import 'wechef_atmosphere.dart';
import 'wechef_theme.dart';
import 'recipe_step_visual.dart' show RecipeImage;
part 'shared_cooking.dart';

const _second = 1000;

/// 已被用户主动取消的餐次 ID 集合：阻止旧页面残余异步写回重新复活已取消的本餐。
final Set<String> _cancelledMealIds = <String>{};
int _cancelGeneration = 0;
({String mealId, int token})? _pendingMealUndo;

bool isMealCancelled(String? mealId) =>
    mealId != null && mealId.isNotEmpty && _cancelledMealIds.contains(mealId);

void invalidatePendingMealUndo() {
  _pendingMealUndo = null;
}

@visibleForTesting
void resetCancelledMealsForTest() {
  _cancelledMealIds.clear();
  _pendingMealUndo = null;
  _cancelGeneration = 0;
}

const _heatLaneKeywords = [
  '灶口',
  '炒锅',
  '蒸锅',
  '煎锅',
  '汤锅',
  '烤箱',
  '微波炉',
  '压力锅',
  '空气炸锅',
  '电饭锅',
  '电水壶',
];

bool activeMealHasRunningSteps(Map<String, dynamic> meal) {
  final facts = meal['facts'];
  if (facts is! Map) return false;
  return facts.values.any(
    (item) =>
        item is Map &&
        (item['status'] == 'running' || item['status'] == 'paused'),
  );
}

bool activeMealHasStartedSteps(Map<String, dynamic> meal) {
  final facts = meal['facts'];
  if (facts is! Map) return false;
  return facts.values.any(
    (item) =>
        item is Map &&
        item['prepared'] != true &&
        const {'running', 'paused', 'done'}.contains(item['status']),
  );
}

bool activeMealHasRunningHeat(Map<String, dynamic> meal) {
  final facts = meal['facts'];
  if (facts is! Map) return false;
  for (final item in facts.values) {
    if (item is! Map) continue;
    final status = item['status'];
    if (status != 'running' && status != 'paused') continue;
    final lanes = item['lanes'];
    if (lanes is List) {
      for (final lane in lanes.whereType<String>()) {
        if (_heatLaneKeywords.any(lane.contains)) return true;
      }
    }
  }
  return false;
}

/// 独立取消当前进行中的本餐：
/// - 在 `KitchenStore` 串行写队列内原子校验 `active_meal.id == meal.id` 后才清除，绝不误删排队中的新餐
/// - 仅在本次确实清除了目标餐次时，才取消该餐次专属的系统提醒 / 计时器并签发可撤销令牌
/// - 阻止旧页面残余回调写回活动餐次、重新创建提醒或生成完成记录
Future<int?> cancelActiveMeal(Map<String, dynamic> meal) async {
  final id = meal['id'] as String?;
  if (id == null || id.isEmpty) return null;

  final cleared = await kitchen.cancelActiveMealIfMatches(id);
  if (!cleared) return null;

  _cancelledMealIds.add(id);
  final token = ++_cancelGeneration;
  _pendingMealUndo = (mealId: id, token: token);

  final taskIds = <String>{};
  final facts = meal['facts'];
  if (facts is Map) {
    taskIds.addAll(facts.keys.whereType<String>());
  }
  final graph = meal['task_graph'];
  if (graph is Map && graph['tasks'] is List) {
    for (final row in graph['tasks'] as List) {
      if (row is Map && row['id'] is String) {
        taskIds.add(row['id'] as String);
      }
    }
  }
  for (final taskId in taskIds) {
    try {
      await kitchenDevice.invokeMethod<void>('cancelAlarm', {
        'key': '$id:$taskId',
      });
    } on MissingPluginException {
      // 单元测试环境无原生闹钟桥接
    } on PlatformException {
      // 忽略单个闹钟取消异常，确保本餐状态仍完整清除
    }
  }
  return token;
}

/// 撤销刚取消且尚未开始制作的一餐：
/// 仅在 `KitchenStore` 串行写队列内确认当前无活动餐次且撤销令牌仍对应本次取消时才恢复。
Future<bool> restoreCancelledMeal(
  Map<String, dynamic> meal, {
  int? token,
}) async {
  final id = meal['id'] as String?;
  if (id == null || id.isEmpty) return false;
  final restored = await kitchen.restoreActiveMealIfEmpty(
    meal,
    guard: () {
      if (!_cancelledMealIds.contains(id)) return false;
      final pending = _pendingMealUndo;
      if (pending == null || pending.mealId != id) return false;
      if (token != null && pending.token != token) return false;
      return true;
    },
  );
  if (restored) {
    _cancelledMealIds.remove(id);
    _pendingMealUndo = null;
  }
  return restored;
}

MealBrief _restoreBrief(Map<String, dynamic> data) => MealBrief(
  scene: data['scene'] as String? ?? '家常',
  dishOwners: Map<String, int>.from(data['dish_owners'] as Map? ?? const {}),
  people: data['people'] as int? ?? 2,
  count: (data['dish_ids'] as List).length,
  budgetCents: data['budget'] as int? ?? 0,
  serveAt: DateTime.fromMillisecondsSinceEpoch(data['target'] as int),
  request: data['request'] as String? ?? '',
  avoid: data['avoid'] as String? ?? '',
  cooks: data['cooks'] as int? ?? 1,
  cookSkills: readCookSkills(data['cook_skills']),
  burners: data['burners'] as int? ?? 1,
  hasWok: data['wok'] as bool? ?? true,
  hasSteamer: data['steamer'] as bool? ?? true,
  hasRiceCooker: data['rice_cooker'] as bool? ?? true,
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
    invalidatePendingMealUndo();
    try {
      await kitchen.switchMeal(previous, next, restoring: restoring);
    } on StateError catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
      return;
    } on PlatformException {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('无法保存新餐，上一餐进度仍保留。')));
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
      final p = WcPalette.of(context);
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: WcCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(
                '暂存的餐次（${meals.length}）',
                style: TextStyle(
                  fontFamily: Wc.fontSans,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: p.ink,
                ),
              ),
              children: [
                for (final item in meals)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      _mealLabel(item),
                      style: TextStyle(fontSize: 13.5, color: p.ink),
                    ),
                    subtitle: Text(
                      '目标开饭时间 ${DateTime.fromMillisecondsSinceEpoch(item['target'] as int).toString().substring(0, 16)}',
                      style: TextStyle(fontSize: 12, color: p.inkSoft),
                    ),
                    trailing: Text(
                      '恢复',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: p.accent,
                      ),
                    ),
                    onTap: () => _switchAndOpen(
                      context,
                      kitchen.object('active_meal'),
                      item,
                      false,
                      restoring: true,
                    ),
                  ),
              ],
            ),
          ),
        ),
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
  List<Map<String, Object?>> cookMembers = const [],
  DateTime Function()? clock,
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
              builder: (dialog) {
                final p = WcPalette.of(dialog);
                return AlertDialog(
                  title: Text(
                    '用哪种视角开始做饭？',
                    style: Wc.serifTitle(p.ink, size: 20),
                  ),
                  content: Text(
                    '在 3D 厨房点选锅灶操作计时，也可以按步骤列表跟做。',
                    style: TextStyle(fontSize: 14, color: p.inkSoft, height: 1.45),
                  ),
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
                );
              },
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
  final enteredAt = (clock ?? DateTime.now)();
  final enteredMs = enteredAt.millisecondsSinceEpoch;
  final confirmedAt = preparedAt ?? enteredMs;
  var effectiveBrief = brief;
  var effectivePreview = preview;
  var effectivePreviewBegin = previewBegin;
  if (effectivePreviewBegin != null && effectivePreview.isNotEmpty) {
    final reuseFloor = (enteredMs ~/ minuteMs) * minuteMs;
    final stale =
        effectivePreviewBegin.millisecondsSinceEpoch < reuseFloor ||
        enteredMs - effectivePreviewBegin.millisecondsSinceEpoch >= minuteMs;
    if (stale) {
      // 用户在预览/视角弹窗停留跨越了分钟边界：按进入厨房时的真实时钟重算，
      // 避免把已过期的预览窗口带入实际跟做。
      final maxEnd = preview.fold<int>(0, (m, s) => math.max(m, s.end));
      final wasStartNow =
          effectivePreviewBegin.add(Duration(minutes: maxEnd)) == brief.serveAt;
      final refreshed = wasStartNow
          ? planTableStartingNow(
              brief,
              menu,
              availableFrom: enteredAt,
              prepared: prepared,
              portionBases: kitchen.recipePortionBases,
              portionFactors: portionFactors.isEmpty ? null : portionFactors,
              cookSkills: cookSkills,
            )
          : planTableForServing(
              brief,
              menu,
              availableFrom: enteredAt,
              prepared: prepared,
              portionBases: kitchen.recipePortionBases,
              portionFactors: portionFactors.isEmpty ? null : portionFactors,
              cookSkills: cookSkills,
            );
      effectivePreview = refreshed.steps;
      effectivePreviewBegin = refreshed.begin;
      if (wasStartNow || brief.serveAt.isBefore(refreshed.readyAt)) {
        effectiveBrief = brief.copyWith(serveAt: refreshed.readyAt);
      }
    }
  }
  final graph = buildTableCooking(
    effectiveBrief,
    menu,
    prepared,
    portionBases: kitchen.recipePortionBases,
    portionFactors: portionFactors.isEmpty ? null : portionFactors,
  );
  final data = <String, dynamic>{
    'id': id,
    'scene': effectiveBrief.scene,
    if (effectiveBrief.dishOwners.isNotEmpty)
      'dish_owners': effectiveBrief.dishOwners,
    'people': effectiveBrief.people,
    'target': effectiveBrief.serveAt.millisecondsSinceEpoch,
    'request': effectiveBrief.request,
    'avoid': effectiveBrief.avoid,
    'cooks': effectiveBrief.cooks,
    'burners': effectiveBrief.burners,
    'wok': effectiveBrief.hasWok,
    'steamer': effectiveBrief.hasSteamer,
    'rice_cooker': effectiveBrief.hasRiceCooker,
    'oven': effectiveBrief.hasOven,
    'microwave': effectiveBrief.hasMicrowave,
    'dish_ids': menu.map((dish) => dish.id).toList(),
    'portion_factors': portionFactors,
    'tool_quantities': effectiveBrief.toolQuantities,
    'cook_skills': cookSkills,
    if (cookNames.isNotEmpty)
      'cook_names': {
        for (final entry in cookNames.entries) '${entry.key}': entry.value,
      },
    if (cookMembers.isNotEmpty) 'cook_members': cookMembers,
    'task_graph': graph.toJson(),
    if (effectivePreviewBegin != null && effectivePreview.isNotEmpty)
      'preview_windows': encodePreviewWindows(
        effectivePreviewBegin,
        effectivePreview,
      ),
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
    'created': enteredMs,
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
  late bool _shared = _brief.dishOwners.isNotEmpty && !_kitchenView;
  Future<void> _sharedWrites=Future.value();
  void _sharedAction(DishTask task,String action){
    _sharedWrites=_sharedWrites.then((_)async{
      if(!mounted || _isCancelledOrSuperseded)return;
      final slot=_forecastNow().windows[task.id];
      if(slot==null)return;
      final error=_applyAct(task,slot,action);
      if(error!=null){ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(error)));return;}
      await _persistAct(task);
    });
  }
  String? _focusedListTask;
  bool _byTime = false;
  String? _selectedCook;
  String? _delaySimTaskId;
  var _foldedExpanded = false;
  var _settingsExpanded = false;
  var _finishedExpanded = false;
  final _settingsAnchor = GlobalKey();
  Timer? _tick;
  var _saving = false;
  String? _update;
  bool? _exact;
  MealSchedule? _forecast;
  int _forecastRefreshAt = 0;
  ({
    String title,
    String actionLabel,
    int beforeReady,
    int afterReady,
    List<String> shifted,
  })? _lastDelayDiff;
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

  late bool _boundToActiveStore =
      kitchen.object('active_meal')['id'] == _data['id'];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_restoreAlarms());
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_isCancelledOrSuperseded) {
        _tick?.cancel();
        return;
      }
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

  bool get _isCancelledOrSuperseded {
    final id = _data['id'] as String?;
    if (id == null || id.isEmpty) return true;
    if (_cancelledMealIds.contains(id)) return true;
    if (_boundToActiveStore) {
      final active = kitchen.object('active_meal');
      if (active.isEmpty || active['id'] != id) return true;
    }
    return false;
  }

  Future<void> _restoreAlarms() async {
    if (_isCancelledOrSuperseded) return;
    final now = _now;
    for (final task in _tasks) {
      if (_isCancelledOrSuperseded) return;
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
    if (_isCancelledOrSuperseded) return;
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
      if (_isCancelledOrSuperseded) return;
      final exact = await kitchenDevice.invokeMethod<bool>('setAlarm', {
        'key': _key(task.id),
        'title': [
          if (assigned != null) _displayLane(assigned),
          task.dish,
          task.recipe.title,
        ].join(' · '),
        'when': fact['deadline'],
      });
      if (_isCancelledOrSuperseded) {
        await _deviceAction('cancelAlarm', {'key': _key(task.id)});
        return;
      }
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
    final id = _data['id'] as String?;
    if (id == null || id.isEmpty || _isCancelledOrSuperseded) return;
    _events.add({
      'at': widget.clock().toIso8601String(),
      'message': reason,
      'task': taskId,
    });
    final saved = await kitchen.updateActiveMealIfMatches(
      id,
      {
        ..._data,
        'facts': _facts,
        'events': _events,
        'timer_durations': _timerOverrides,
      },
      allowAdopt: !_boundToActiveStore,
      guard: () => !_cancelledMealIds.contains(id),
    );
    if (saved) _boundToActiveStore = true;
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
        final beforeSchedule = _forecastNow();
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
        final simulatedFacts = Map<String, dynamic>.from(_facts)
          ..[task.id] = updated;
        final afterSchedule = remainingMeal(
          _tasks,
          _resources,
          simulatedFacts,
          now,
          _brief.serveAt.millisecondsSinceEpoch,
          dependencies: _dependencies,
          durations: _timerOverrides,
          cookSkills: _cookSkills,
        );
        final shifted = <String>[];
        for (final other in _tasks) {
          if (other.id == task.id) continue;
          final beforeW = beforeSchedule.windows[other.id];
          final afterW = afterSchedule.windows[other.id];
          if (beforeW == null || afterW == null) continue;
          final delta = ((afterW.start - beforeW.start) / minuteMs).round();
          if (delta.abs() >= 1) {
            shifted.add(
              '${other.dish}·${other.recipe.title}：${_time(beforeW.start)} → ${_time(afterW.start)}（${delta > 0 ? '+' : ''}$delta 分）',
            );
          }
        }
        _lastDelayDiff = (
          title: '${task.dish} · ${task.recipe.title}',
          actionLabel: action == 'extend' ? '延长 $extendMinutes 分钟' : '修改剩余时间',
          beforeReady: beforeSchedule.ready,
          afterReady: afterSchedule.ready,
          shifted: shifted.take(3).toList(),
        );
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
    final transfer = action == 'done'
        ? _graph?.handoff(task, _facts, _resources) : null;
    setState(() {
      _facts[task.id] = updated;
      if (transfer != null) {
        final next = transfer.task;
        final timer = (_timerOverrides[next.id] ?? next.recipe.minutes * 60) * _second;
        _facts[next.id] = <String, dynamic>{
          'status': 'running',
          'start': now,
          'deadline': now + timer,
          'timer_total_ms': timer,
          'lanes': transfer.lanes,
        };
        reason = '已接着计时「${next.recipe.title}」，可处理其他工序';
      }
      _invalidatePlan();
      if (_focusedListTask == task.id &&
          (action == 'done' || action == 'cancel')) {
        _focusedListTask = null;
      }
      if (_delaySimTaskId == task.id &&
          (action == 'done' || action == 'cancel')) {
        _delaySimTaskId = null;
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
      final timerId = _graph?.timerAfter[task.id];
      if (_facts[task.id]?['status'] == 'done' && timerId != null &&
          _facts[timerId]?['status'] == 'running') {
        await _updateAlarm(_tasks.firstWhere((t) => t.id == timerId));
      }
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
    if(_brief.dishOwners.isNotEmpty)return '双人跟做已固定分工，请先结束本餐再重新配菜。';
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
    if (_brief.dishOwners.isNotEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('当前已固定自主分工，请先结束本餐再调整菜单。')));
      return;
    }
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
    final alternatives = _brief
        .candidates()
        .where(
          (dish) =>
              dish != from &&
              !kept.any((item) => item.family == dish.family),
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
              const ListTile(title: Text('没有符合当前忌口和厨房条件的菜')),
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
    final seconds = action == 'start'
        ? (_timerOverrides[task.id] ?? task.recipe.minutes * 60)
        : null;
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
    final error = _applyAct(
      task,
      slot,
      action,
      seconds: seconds,
      extendMinutes: extendMinutes,
    );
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
            return AssistantToolResult.error('替换菜不符合当前忌口或厨具条件。');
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
    if(_brief.dishOwners.isNotEmpty){
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('双人跟做时请在各自的步骤卡片操作。')));
      return;
    }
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
            _forecast = null;
          });
        },
      ),
    );
  }

  Future<void> _finish() async {
    if (_saving || _isCancelledOrSuperseded) return;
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
    final cookedRow = ids.isEmpty
        ? null
        : <String, dynamic>{
            'id': id,
            'date': DateTime.now().toIso8601String(),
            'title': title,
            'note': '实际记录 $used 分钟 · ${_cookDisplayList().join('、')}',
            'dish_ids': ids,
            if (_cookNames.isNotEmpty)
              'cook_names': {
                for (final entry in _cookNames.entries)
                  '${entry.key}': entry.value,
              },
            if (_data['cook_members'] is List)
              'cook_members': _data['cook_members'],
            'events': _events,
          };
    final completed = await kitchen.completeActiveMealIfMatches(
      id,
      cookedRow: cookedRow,
      allowAdopt: !_boundToActiveStore,
      guard: () => !_cancelledMealIds.contains(id),
    );
    if (!completed) {
      if (mounted) setState(() => _saving = false);
      return;
    }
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
    if (_shared && !allFinished && brief.dishOwners.isNotEmpty) {
      return SharedCooking(
        tasks: ordered,
        graph: _graph!,
        owners: brief.dishOwners,
        menu: menu,
        facts: _facts,
        now: now,
        resources: _resources,
        ready: (t) => priority(t) == 1,
        act: _sharedAction,
        cookNames: _cookNames,
        cooks: brief.cooks,
        exit: () => setState(() => _shared = false),
      );
    }
    final prepUntil = soloPrepUntil(brief.cooks, _facts, tasks, now);
    bool suggested(DishTask task) => canSuggestNow(
        task, remaining[task.id]!, now, prepUntil, brief.serveAt.millisecondsSinceEpoch);
    final attentionTasks = [
      for (final task in ordered)
        (
          id: task.id,
          start: prepUntil != null && suggested(task)
              ? math.min(now, remaining[task.id]!.start)
              : remaining[task.id]!.start,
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
      CookingAction.start when prepUntil != null && suggested(
          ordered.firstWhere((t) => t.id == cue!.id)) => '现在可并行',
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
        if (priority(task) == 1 && suggested(task))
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
    final parallelTaskIds = parallelStarts.keys.toSet();
    final recentlyFreedLanes = <String>{
      for (final entry in _facts.entries)
        if (entry.value is Map &&
            entry.value['status'] == 'done' &&
            entry.value['prepared'] != true &&
            entry.value['end'] is int &&
            now >= (entry.value['end'] as int) &&
            now - (entry.value['end'] as int) <= recentCookingCompletionMs)
          for (final lane
              in (entry.value['lanes'] as List? ?? const []).cast<String>())
            if (!activeResources.contains(lane)) lane,
    };
    final dishFlows = groupDishFlows(
      orderedTasks: attentionTasks,
      dishIdOf: (id) =>
          id.startsWith('shared:') ? id : taskDishId(id),
      needsCookOf: (id) => byId[id]?.recipe.needs.contains('cook') ?? true,
      parallelTaskIds: parallelTaskIds,
      facts: _facts,
      now: now,
      cue: cue,
    );
    final rawFocused = _kitchenView ? null : byId[_focusedListTask];
    final focused = rawFocused != null &&
            !const {'done', 'cancelled'}.contains(_facts[rawFocused.id]?['status'])
        ? rawFocused
        : (rawFocused != null && _focusedListTask != null ? rawFocused : null);
    final activeFocusId = focused?.id ??
        cue?.id ??
        dishFlows.firstOrNull?.primaryTaskId;
    final dueFlowItems = dishFlows
        .where((item) => item.state == DishFlowState.due)
        .toList();
    final otherDueItems = focused == null
        ? const <DishFlowItem>[]
        : dueFlowItems
              .where((item) => item.primaryTaskId != focused.id)
              .toList();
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
    final visibleTeam =
        queue.where((t) => matchesCook(assignedLanes(t), filter)).toList()
          ..sort(
            (a, b) => remaining[a.id]!.start.compareTo(remaining[b.id]!.start),
          );
    void focusTask(String id) => setState(() {
      _focusedListTask = id;
      _delaySimTaskId = null;
    });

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
          '剩余 ${recipeTimerClock((((fact!['deadline'] as int) - now) / _second).ceil())}',
        'running' => '${_time(fact!['deadline'] as int)} 检查',
        _ when priority(task) > 1 => '${_time(timing.start)} · 待前序',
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
            !multi ||
                who == null ||
                labelled ||
                status == 'done' ||
                status == 'cancelled'
            ? caption
            : due
            ? '$caption · $who'
            : '$who · $caption',
        station: station,
        urgent: due,
      );
    }

    Widget teamQueueRow(DishTask task, int index) {
      final parallelLabel = parallelLabels[task.id];
      return CookingStepRow(
        key: ValueKey('live-step-${task.id}'),
        number: index + 1,
        label: task.id == cue?.id ? currentLabel : parallelLabel,
        highlight: task.id == cue?.id || parallelLabel != null,
        step: summarize(task),
        onTap: () => focusTask(task.id),
      );
    }

    // Separate visible primary dish bands vs quiet folded footer (5–8 dishes / future steps).
    final visibleFlows = <DishFlowItem>[];
    final foldedFlows = <DishFlowItem>[];
    final secondaryFutureTaskIds = <String>[];
    for (final flow in dishFlows) {
      final mustShow = flow.state == DishFlowState.due ||
          flow.state == DishFlowState.watchedHeat ||
          flow.state == DishFlowState.activeHandsOn ||
          flow.state == DishFlowState.paused ||
          flow.state == DishFlowState.handsFree ||
          flow.state == DishFlowState.parallelReady ||
          flow.primaryTaskId == activeFocusId ||
          visibleFlows.length < 4;
      if (mustShow) {
        visibleFlows.add(flow);
      } else {
        foldedFlows.add(flow);
      }
      secondaryFutureTaskIds.addAll(flow.secondaryTaskIds);
    }
    final foldedDishCount = foldedFlows.length;
    final foldedTasks = <DishTask>[
      for (final flow in foldedFlows) ?byId[flow.primaryTaskId],
      for (final id in secondaryFutureTaskIds) ?byId[id],
    ];
    final focusedInFolded =
        focused != null && foldedTasks.any((t) => t.id == focused.id);
    final showFoldedList = _foldedExpanded || focusedInFolded;

    final shopping = shoppingAmounts(
      menu,
      brief.people,
      portionBases: kitchen.recipePortionBases,
      portionFactors: _portionFactors,
    );
    final p = WcPalette.of(context);
    final lateMinutes = actualEnd > target
        ? ((actualEnd - target) / minuteMs).ceil()
        : 0;
    final mealDetails = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '预计上桌 ${_time(actualEnd)}',
              style: Wc.serifTitle(p.ink, size: 20).copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '目标 ${_time(brief.serveAt.millisecondsSinceEpoch)} · ${brief.people} 人用餐 · ${brief.cooks} 人下厨',
              style: TextStyle(fontSize: 13.5, color: p.inkSoft),
            ),
            const SizedBox(height: 2),
            Text(
              '厨师：${_cookDisplayList().join('、')}',
              style: TextStyle(fontSize: 13.5, color: p.inkSoft),
            ),
            Text(
              '${brief.burners} 个灶口 · ${brief.resources['wok']!.length} 口炒锅',
              style: TextStyle(fontSize: 13, color: p.inkSoft),
            ),
            if (lateMinutes > 0) ...[
              const SizedBox(height: 4),
              WcTag('距目标晚 $lateMinutes 分钟', tone: p.danger),
            ],
            for (final issue in forecast.freshness)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  issue,
                  style: TextStyle(fontSize: 13, color: p.brass),
                ),
              ),
            if (_update != null)
              Container(
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: p.accentSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _update!,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: p.accent,
                  ),
                ),
              ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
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
          ],
        ),
      ),
      ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 4),
        shape: const Border(),
        collapsedShape: const Border(),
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
        tilePadding: const EdgeInsets.symmetric(horizontal: 4),
        shape: const Border(),
        collapsedShape: const Border(),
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
          shape: const Border(),
          collapsedShape: const Border(),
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
    final teamNotice = !multi
        ? (prepUntil == null ? null :
            startableNow.where((t) => parallelStarts.containsKey(t.id) &&
                t.id != focused?.id).firstOrNull)
        : (otherDue.firstOrNull ??
              (focused != null
                  ? startableNow
                        .where(
                          (task) =>
                              task.id != focused.id &&
                              parallelStarts.containsKey(task.id),
                        )
                        .firstOrNull
                  : null));
    final teamNoticeJob = teamNotice == null ? null : jobFor(teamNotice);
    final teamNoticeHeight = math.max(
      48.0,
      MediaQuery.textScalerOf(context).scale(14) * 2.7 + 6,
    );

    void toggleSettingsPanel() {
      setState(() => _settingsExpanded = !_settingsExpanded);
      if (_settingsExpanded) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final ctx = _settingsAnchor.currentContext;
          if (ctx != null) {
            Scrollable.ensureVisible(
              ctx,
              duration: const Duration(milliseconds: 240),
              curve: Wc.curve,
            );
          }
        });
      }
    }

    return PopScope(
      canPop: focused == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _focusedListTask != null) {
          setState(() => _focusedListTask = null);
        }
      },
      child: WechefAtmosphereBackdrop(
        isNight: p.isDark,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            scrolledUnderElevation: 0,
            titleSpacing: 4,
            bottom: _kitchenView || teamNoticeJob == null
                ? null
                : PreferredSize(
                    preferredSize: Size.fromHeight(teamNoticeHeight),
                    child: Material(
                      color: teamNoticeJob.urgent
                          ? p.danger.withValues(alpha: p.isDark ? 0.22 : 0.12)
                          : p.slate.withValues(alpha: p.isDark ? 0.22 : 0.12),
                      child: Semantics(
                        liveRegion: true,
                        child: InkWell(
                          key: const ValueKey('cooking-team-notice'),
                          onTap: () => focusTask(teamNoticeJob.id),
                          child: SizedBox(
                            height: teamNoticeHeight,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    teamNoticeJob.urgent
                                        ? Icons.alarm
                                        : Icons.play_circle_outline,
                                    color: teamNoticeJob.urgent
                                        ? p.danger
                                        : p.slate,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      [
                                        if (teamNoticeJob.urgent)
                                          '到点检查'
                                        else
                                          multi ? '现在可开始' : '现在可并行',
                                        if (teamNoticeJob.cook != null)
                                          _displayLane(teamNoticeJob.cook!),
                                        teamNoticeJob.dish,
                                        if (otherDue.length > 1)
                                          '另有 ${otherDue.length - 1} 项',
                                      ].join(' · '),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14,
                                        height: 1.2,
                                        color: p.ink,
                                      ),
                                    ),
                                  ),
                                  Icon(
                                    Icons.chevron_right,
                                    color: p.inkSoft,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
            leading: BackButton(
              onPressed: () {
                if (!_kitchenView && _focusedListTask != null) {
                  setState(() {
                    _focusedListTask = null;
                    _delaySimTaskId = null;
                  });
                } else {
                  Navigator.maybePop(context);
                }
              },
            ),
            title: _kitchenView
                ? Text(
                    '3D 厨房',
                    style: Wc.serifTitle(p.ink, size: 20),
                  )
                : FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '预计 ${_time(actualEnd)} 上桌',
                          maxLines: 1,
                          style: Wc.serifTitle(p.ink, size: 18.5).copyWith(
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        if (lateMinutes > 0) ...[
                          const SizedBox(width: 6),
                          Text(
                            '+$lateMinutes 分',
                            style: TextStyle(
                              fontFamily: Wc.fontSans,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: p.danger,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
            actions: [
              _horizonIconButton(
                key: const ValueKey('cooking-assistant-button'),
                tooltip: '做饭助手',
                icon: Icons.auto_awesome_rounded,
                iconColor: p.accent,
                onPressed: _saving ? null : _openAssistant,
              ),
              const SizedBox(width: 4),
              _horizonIconButton(
                tooltip: _kitchenView ? '切换到步骤列表' : '切换到 3D 厨房',
                icon: _kitchenView
                    ? Icons.view_list_rounded
                    : Icons.view_in_ar_rounded,
                iconColor: p.ink,
                onPressed: () => setState(() {
                  _focusedListTask = null;
                  _delaySimTaskId = null;
                  _kitchenView = !_kitchenView;
                }),
              ),
              if (brief.dishOwners.isNotEmpty && !allFinished)
                IconButton(
                  tooltip: '分工跟做',
                  onPressed: () => setState(() => _shared = true),
                  icon: const Icon(Icons.view_week_outlined),
                ),
              if (!_kitchenView) ...[
                const SizedBox(width: 4),
                _horizonIconButton(
                  key: const ValueKey('cooking-settings-button'),
                  tooltip: '菜单与本餐设置',
                  icon: Icons.tune_rounded,
                  iconColor: _settingsExpanded ? p.accent : p.inkSoft,
                  onPressed: toggleSettingsPanel,
                ),
              ],
              const SizedBox(width: 10),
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
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 640),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: ListView(
                              key: multi
                                  ? ValueKey(
                                      focused?.id ??
                                          (showTeam
                                              ? 'team-board'
                                              : 'live-queue'),
                                    )
                                  : null,
                              padding: const EdgeInsets.fromLTRB(
                                14,
                                6,
                                14,
                                14,
                              ),
                              children: [
                                if (_lastDelayDiff case final diff?)
                                  _delayDiffBanner(diff),

                                if (multi && focused != null) ...[
                                  _FlowingGlassMonolith(
                                    child: _focusedLensBand(
                                      task: focused,
                                      slot: remaining[focused.id]!,
                                      now: now,
                                      occupied: activeResources,
                                      flowState:
                                          dishFlows
                                              .where(
                                                (f) =>
                                                    f.primaryTaskId ==
                                                    focused.id,
                                              )
                                              .firstOrNull
                                              ?.state ??
                                          DishFlowState.waiting,
                                      isRecentlyUnlocked: false,
                                      cue: cue,
                                      parallelLabel: parallelLabels[focused.id],
                                      showDirectGuide: true,
                                    ),
                                  ),
                                ] else if (multi) ...[
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          showTeam ? '按人分工' : '整桌工序',
                                          style: Wc.serifTitle(
                                            p.ink,
                                            size: 20,
                                          ).copyWith(
                                            fontWeight: FontWeight.w700,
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
                                        label: Text(
                                          showTeam ? '按时间看' : '按人看',
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (showTeam)
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 10),
                                      child: Text(
                                        kitchenProgress,
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: p.inkSoft,
                                        ),
                                      ),
                                    )
                                  else
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 8),
                                      child: CookFilter(
                                        cooks: cooks,
                                        displayName: _displayLane,
                                        selected: filter,
                                        hasWaits: hasWaits,
                                        onSelected: (v) =>
                                            setState(() => _selectedCook = v),
                                      ),
                                    ),
                                  if (queue.isEmpty)
                                    _FlowingGlassMonolith(
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 20,
                                          vertical: 34,
                                        ),
                                        child: Text(
                                          '待做工序已全部完成',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontFamily: Wc.fontSans,
                                            fontSize: 15,
                                            color: p.inkSoft,
                                          ),
                                        ),
                                      ),
                                    )
                                  else if (showTeam)
                                    CookAssignments(
                                      cooks: cooks,
                                      displayName: _displayLane,
                                      jobs: queue.map(jobFor).toList(),
                                      openStep: focusTask,
                                    )
                                  else ...[
                                    if (visibleTeam.isEmpty)
                                      const ListTile(title: Text('暂无待做工序')),
                                    for (final (index, task)
                                        in visibleTeam.indexed)
                                      teamQueueRow(task, index),
                                  ],
                                ] else ...[
                                // 一整面的流动玻璃 · Continuous Shared Liquid-Glass Surface
                                _FlowingGlassMonolith(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      // 非抢焦点到点提醒条：用户正操作其他菜时，只轻柔发光提示，绝不抢走焦点与按钮
                                      if (otherDueItems.isNotEmpty)
                                        _nonHijackingDueBanner(
                                          otherDueItems,
                                          byId,
                                        ),

                                      if (visibleFlows.isEmpty)
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 20,
                                            vertical: 34,
                                          ),
                                          child: Text(
                                            '待做工序已全部完成',
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              fontFamily: Wc.fontSans,
                                              fontSize: 15,
                                              fontWeight: FontWeight.w500,
                                              color: p.inkSoft,
                                            ),
                                          ),
                                        )
                                      else
                                        for (var i = 0;
                                            i < visibleFlows.length;
                                            i++) ...[
                                          if (i > 0)
                                            _GlassLightHairline(isDark: p.isDark),
                                          _dishStreamBand(
                                            task: byId[
                                                visibleFlows[i].primaryTaskId]!,
                                            flow: visibleFlows[i],
                                            slot: remaining[
                                                visibleFlows[i].primaryTaskId]!,
                                            now: now,
                                            occupied: activeResources,
                                            isFocused: activeFocusId ==
                                                visibleFlows[i].primaryTaskId,
                                            cue: cue,
                                            recentlyFreedLanes:
                                                recentlyFreedLanes,
                                            parallelLanes: parallelStarts[
                                                visibleFlows[i].primaryTaskId],
                                            parallelLabel: parallelLabels[
                                                visibleFlows[i].primaryTaskId],
                                          ),
                                        ],

                                      // 5–8 道菜或同菜后续工序：静谧收拢在整面玻璃底端（到点与运行中永不折叠）
                                      if (foldedTasks.isNotEmpty) ...[
                                        _GlassLightHairline(isDark: p.isDark),
                                        _foldedFooterSection(
                                          foldedDishCount: foldedDishCount,
                                          foldedTasks: foldedTasks,
                                          remaining: remaining,
                                          now: now,
                                          occupied: activeResources,
                                          activeFocusId: activeFocusId,
                                          cue: cue,
                                          recentlyFreedLanes:
                                              recentlyFreedLanes,
                                          parallelStarts: parallelStarts,
                                          parallelLabels: parallelLabels,
                                          expanded: showFoldedList,
                                          onToggle: () => setState(
                                            () => _foldedExpanded =
                                                !_foldedExpanded,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),

                                // 如果用户点击查看已完成的某步（从“已处理”展开），平滑展示其记录
                                if (focused != null &&
                                    const {'done', 'cancelled'}.contains(
                                      _facts[focused.id]?['status'],
                                    )) ...[
                                  const SizedBox(height: 12),
                                  _FlowingGlassMonolith(
                                    child: _focusedLensBand(
                                      task: focused,
                                      slot: remaining[focused.id]!,
                                      now: now,
                                      occupied: activeResources,
                                      flowState: DishFlowState.waiting,
                                      isRecentlyUnlocked: false,
                                      cue: cue,
                                    ),
                                  ),
                                ],
                                ],

                                const SizedBox(height: 14),
                                // 静谧底栏：菜单与本餐设置（保留 meal-settings-tile 与 厨师：... / 增加帮手 / 换未开始的菜）
                                _quietGlassCollapsible(
                                  anchorKey: _settingsAnchor,
                                  tileKey: const ValueKey('meal-settings-tile'),
                                  title: '菜单与本餐设置',
                                  trailingMeta: '$completed/${tasks.length} 步',
                                  expanded: _settingsExpanded,
                                  onToggle: () => setState(
                                    () =>
                                        _settingsExpanded = !_settingsExpanded,
                                  ),
                                  children: mealDetails,
                                ),

                                if (finished.isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  _quietGlassCollapsible(
                                    title: '已处理 ${finished.length} 步',
                                    expanded: _finishedExpanded,
                                    onToggle: () => setState(
                                      () => _finishedExpanded =
                                          !_finishedExpanded,
                                    ),
                                    children: [
                                      for (final (index, task)
                                          in finished.indexed)
                                        CookingStepRow(
                                          number: index + 1,
                                          step: summarize(task),
                                          compact: true,
                                          onTap: () => setState(
                                            () => _focusedListTask = task.id,
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                                if (history.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  ...history,
                                ],
                              ],
                            ),
                          ),
                          // 屏幕底端「我的厨具」图标化状态坞（厨具 Logo + 名称 + 实时状态 + 结束红叹号 !）
                          _cookwareBottomDock(
                            context,
                            queue,
                            remaining,
                            now,
                            cue,
                            activeFocusId,
                            recentlyFreedLanes,
                          ),
                        ],
                      ),
                    ),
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
      ),
    );
  }

  Widget _horizonIconButton({
    Key? key,
    required String tooltip,
    required IconData icon,
    required Color iconColor,
    required VoidCallback? onPressed,
  }) {
    final p = WcPalette.of(context);
    final compact = MediaQuery.sizeOf(context).width < 360;
    final size = compact ? 32.0 : 36.0;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: p.glass.withValues(alpha: p.isDark ? 0.62 : 0.78),
        shape: BoxShape.circle,
        border: Border.all(color: p.glassEdge, width: 0.85),
      ),
      child: IconButton(
        key: key,
        tooltip: tooltip,
        padding: EdgeInsets.zero,
        icon: Icon(icon, size: compact ? 16 : 17.5, color: iconColor),
        onPressed: onPressed,
      ),
    );
  }

  Widget _nonHijackingDueBanner(
    List<DishFlowItem> dueItems,
    Map<String, DishTask> byId,
  ) {
    final p = WcPalette.of(context);
    final firstTask = byId[dueItems.first.primaryTaskId];
    if (firstTask == null) return const SizedBox.shrink();
    final label = dueItems.length == 1
        ? '${firstTask.dish} 到点 · 请检查'
        : '${firstTask.dish} 等 ${dueItems.length} 道菜已到点';
    return Container(
      key: const ValueKey('non-hijacking-due-banner'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            p.danger.withValues(alpha: p.isDark ? 0.24 : 0.14),
            p.danger.withValues(alpha: p.isDark ? 0.12 : 0.06),
          ],
        ),
        border: Border(
          bottom: BorderSide(
            color: p.danger.withValues(alpha: p.isDark ? 0.34 : 0.22),
            width: 0.8,
          ),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: p.danger,
              boxShadow: [
                BoxShadow(
                  color: p.danger.withValues(alpha: 0.55),
                  blurRadius: 6,
                ),
              ],
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: Wc.fontSans,
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: p.danger,
              ),
            ),
          ),
          TextButton(
            onPressed: () => setState(() {
              _focusedListTask = firstTask.id;
              _delaySimTaskId = null;
            }),
            style: TextButton.styleFrom(
              foregroundColor: p.danger,
              minimumSize: const Size(0, 30),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: const TextStyle(
                fontFamily: Wc.fontSans,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: const Text('去检查'),
          ),
        ],
      ),
    );
  }

  Widget _dishStreamBand({
    required DishTask task,
    required DishFlowItem flow,
    required ActualWindow slot,
    required int now,
    required Set<String> occupied,
    required bool isFocused,
    required CookingCue? cue,
    required Set<String> recentlyFreedLanes,
    required List<String>? parallelLanes,
    String? parallelLabel,
  }) {
    final reduce =
        wechefMood.reduceMotion || MediaQuery.disableAnimationsOf(context);
    final freedUnlock = flow.recentlyUnlocked ||
        (_facts[task.id] == null &&
            _canStart(task, slot, occupied) &&
            task.recipe.needs.any(
              (need) => (_resources[need] ?? const []).any(
                recentlyFreedLanes.contains,
              ),
            ));
    return AnimatedSize(
      duration: reduce ? Duration.zero : const Duration(milliseconds: 240),
      curve: Wc.curve,
      alignment: Alignment.topCenter,
      child: isFocused
          ? _focusedLensBand(
              task: task,
              slot: slot,
              now: now,
              occupied: occupied,
              flowState: flow.state,
              isRecentlyUnlocked: freedUnlock,
              cue: cue,
              parallelLabel: parallelLabel,
            )
          : KeyedSubtree(
              key: ValueKey('live-step-${task.id}'),
              child: _compactStreamBand(
                task: task,
                slot: slot,
                now: now,
                occupied: occupied,
                flowState: flow.state,
                isRecentlyUnlocked: freedUnlock,
                cue: cue,
                parallelLanes: parallelLanes,
                parallelLabel: parallelLabel,
              ),
            ),
    );
  }

  Widget _focusedLensBand({
    required DishTask task,
    required ActualWindow slot,
    required int now,
    required Set<String> occupied,
    required DishFlowState flowState,
    required bool isRecentlyUnlocked,
    required CookingCue? cue,
    String? parallelLabel,
    bool showDirectGuide = false,
  }) {
    final p = WcPalette.of(context);
    final narrow = MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(14) > 16.5;
    final fact = _facts[task.id] as Map?;
    final status = fact?['status'];
    final ready = status == null && _canStart(task, slot, occupied);
    final displayLanes = status == null && ready
        ? freeTaskLanes(task, _resources, occupied, slot.lanes) ?? slot.lanes
        : (fact?['lanes'] as List?)?.cast<String>() ?? slot.lanes;
    final stationText = _conciseStationLabel(displayLanes);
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
    final progress = (status == 'running' || status == 'paused')
        ? (1 - ms / math.max(1, timerTotal)).clamp(0.0, 1.0)
        : 0.0;
    final isRunning = status == 'running';
    final isPaused = status == 'paused';
    final isActive = isRunning || isPaused;
    final isExpired = isActive && ms == 0;
    final soonBurnerCheck = isRunning &&
        !isExpired &&
        ms <= 3 * minuteMs &&
        task.recipe.needs.contains('burner');
    final dish = recipeById(taskDishId(task.id));

    // Single authoritative countdown widget (NEVER duplicated!)
    final Widget singleCountdownWidget;
    if (isExpired) {
      singleCountdownWidget = Text(
        '00:00',
        maxLines: 1,
        style: Wc.heroClock(p.danger, size: 24).copyWith(
          fontWeight: FontWeight.w600,
        ),
      );
    } else if (isPaused) {
      singleCountdownWidget = Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '已暂停 · 剩余 ',
              style: TextStyle(
                fontFamily: Wc.fontSans,
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: p.brass,
              ),
            ),
            TextSpan(
              text: clock,
              style: Wc.heroClock(p.brass, size: 19).copyWith(
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        maxLines: 1,
      );
    } else if (isRunning) {
      singleCountdownWidget = Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '剩余 ',
              style: TextStyle(
                fontFamily: Wc.fontSans,
                fontSize: 12,
                fontWeight: FontWeight.w400,
                color: p.inkSoft,
              ),
            ),
            TextSpan(
              text: clock,
              style: Wc.heroClock(
                soonBurnerCheck ? p.warm : p.ink,
                size: 24,
              ).copyWith(fontWeight: FontWeight.w500),
            ),
          ],
        ),
        maxLines: 1,
      );
    } else if (selectedSeconds != recommendedSeconds) {
      singleCountdownWidget = Text(
        '本次计时 ${recipeTimerClock(selectedSeconds)}',
        maxLines: 1,
        style: TextStyle(
          fontFamily: Wc.fontSans,
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: p.accent,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      );
    } else {
      singleCountdownWidget = Text(
        recipeTimerClock(selectedSeconds),
        maxLines: 1,
        style: Wc.heroClock(
          status == 'cancelled' ? p.faint : p.ink,
          size: 22,
        ).copyWith(fontWeight: FontWeight.w400),
      );
    }

    final String phaseTag;
    final Color phaseColor;
    if (isExpired) {
      phaseTag = '现在检查 · 到点';
      phaseColor = p.danger;
    } else if (isPaused) {
      phaseTag = '保留厨具';
      phaseColor = p.brass;
    } else if (isRunning) {
      phaseTag = soonBurnerCheck
          ? '即将检查'
          : flowState == DishFlowState.watchedHeat
          ? '需看火'
          : flowState == DishFlowState.handsFree
          ? _passiveLabel(task)
          : '进行中';
      phaseColor = soonBurnerCheck
          ? p.warm
          : flowState == DishFlowState.handsFree
          ? p.brass
          : p.warm;
    } else if (status == 'done') {
      phaseTag = fact?['prepared'] == true ? '已确认提前备好' : '已确认完成';
      phaseColor = p.success;
    } else if (status == 'cancelled') {
      phaseTag = '已取消';
      phaseColor = p.faint;
    } else if (ready) {
      phaseTag = parallelLabel ??
          (isRecentlyUnlocked
              ? '接下来 · 已解锁'
              : flowState == DishFlowState.parallelReady
              ? '可同时开始'
              : '接下来');
      phaseColor = isRecentlyUnlocked ? p.success : p.accent;
    } else {
      phaseTag = _shortWaitingCue(task);
      phaseColor = p.inkSoft;
    }

    final lensTint = isExpired
        ? p.danger
        : isRecentlyUnlocked
        ? p.success
        : isActive
        ? p.warm
        : p.accent;

    // Zero-chrome Card preserves semantic container & serving_session_test Card ancestor
    // while visually remaining an in-place luminous optical lens on the ONE shared glass surface!
    return Card(
      margin: EdgeInsets.zero,
      color: Colors.transparent,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: const RoundedRectangleBorder(),
      child: Container(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(-0.78, -0.65),
            radius: 1.55,
            colors: [
              lensTint.withValues(
                alpha: p.isDark
                    ? (isExpired ? 0.22 : 0.14)
                    : (isExpired ? 0.12 : 0.08),
              ),
              p.isDark
                  ? const Color(0x20FFFFFF)
                  : const Color(0x66FFFFFF),
              Colors.transparent,
            ],
            stops: const [0.0, 0.46, 1.0],
          ),
        ),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Row 1: Photo Optical Ring + Full-Width Title + Clean Metadata & Single Countdown
            GestureDetector(
              key: ValueKey('live-step-${task.id}'),
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _focusedListTask = task.id),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  _DishPhotoHalo(
                    dish: dish,
                    size: narrow ? 46 : 52,
                    flowState: isExpired ? DishFlowState.due : flowState,
                    progress: progress,
                    isRecentlyUnlocked: isRecentlyUnlocked,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${task.dish} · ${task.recipe.title}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Wc.serifTitle(
                            p.ink,
                            size: narrow ? 16 : 17.5,
                          ).copyWith(
                            fontWeight: FontWeight.w700,
                            height: 1.24,
                          ),
                        ),
                        const SizedBox(height: 4),
                        if (narrow) ...[
                          Text(
                            [
                              if (stationText.isNotEmpty) stationText,
                              phaseTag,
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: Wc.fontSans,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: phaseColor,
                            ),
                          ),
                          if (status == null && ready)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                '推荐时长 ${recommendedSeconds ~/ 60} 分钟',
                                style: TextStyle(
                                  fontFamily: Wc.fontSans,
                                  fontSize: 11.5,
                                  color: p.inkSoft,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          const SizedBox(height: 3),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: singleCountdownWidget,
                          ),
                        ] else
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Expanded(
                                child: Wrap(
                                  spacing: 5,
                                  runSpacing: 2,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    if (stationText.isNotEmpty)
                                      Text(
                                        stationText,
                                        style: TextStyle(
                                          fontFamily: Wc.fontSans,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                          color: p.inkSoft,
                                        ),
                                      ),
                                    if (stationText.isNotEmpty)
                                      Text(
                                        '·',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: p.faint,
                                        ),
                                      ),
                                    Text(
                                      phaseTag,
                                      style: TextStyle(
                                        fontFamily: Wc.fontSans,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: phaseColor,
                                      ),
                                    ),
                                    if (status == null && ready) ...[
                                      Text(
                                        '·',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: p.faint,
                                        ),
                                      ),
                                      Text(
                                        '推荐时长 ${recommendedSeconds ~/ 60} 分钟',
                                        style: TextStyle(
                                          fontFamily: Wc.fontSans,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                          color: p.inkSoft,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerRight,
                                child: singleCountdownWidget,
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Due check prompt (exact contract copy, shown only when expired!)
            if (isExpired) ...[
              const SizedBox(height: 8),
              Text(
                '计时到，请检查状态，再延长或确认完成。',
                style: TextStyle(
                  fontFamily: Wc.fontSans,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: p.danger,
                  height: 1.35,
                ),
              ),
            ],

            // Expressive Primary Action + Companion + Quiet Secondary Controls
            if (isActive) ...[
              const SizedBox(height: 11),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(26),
                        boxShadow: [
                          BoxShadow(
                            color: p.accent.withValues(
                              alpha: p.isDark ? 0.16 : 0.20,
                            ),
                            blurRadius: 16,
                            offset: const Offset(0, 5),
                          ),
                        ],
                      ),
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: p.accent,
                          foregroundColor: p.onAccent,
                          minimumSize: const Size(0, 46),
                        ),
                        onPressed: _saving
                            ? null
                            : () => _act(task, slot, 'done'),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(_graph?.handoff(task, _facts, _resources) != null
                              ? '确认并开始计时' : '确认完成', maxLines: 1),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    flex: 2,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.ink,
                        backgroundColor: p.glass.withValues(
                          alpha: p.isDark ? 0.55 : 0.72,
                        ),
                        side: BorderSide(color: p.glassEdge, width: 0.9),
                        minimumSize: const Size(0, 46),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      onPressed: _saving || ms <= 0
                          ? null
                          : () => _act(
                              task,
                              slot,
                              isPaused ? 'resume' : 'pause',
                            ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(isPaused ? '继续' : '暂停', maxLines: 1),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 4,
                runSpacing: 0,
                children: [
                  _quietActionLink(
                    label: '延长 5 分钟',
                    onPressed: _saving
                        ? null
                        : () => _act(task, slot, 'extend'),
                  ),
                  _quietActionLink(
                    label: '修改剩余时间',
                    onPressed: _saving
                        ? null
                        : () => _setTimer(
                            task,
                            slot,
                            timerSeconds,
                            beforeStart: false,
                          ),
                  ),
                  _quietActionLink(
                    key: ValueKey('delay-sim-trigger-${task.id}'),
                    label: _delaySimTaskId == task.id
                        ? '收起试算'
                        : '试算慢 5 分钟',
                    accent: _delaySimTaskId == task.id,
                    onPressed: () => setState(() {
                      _delaySimTaskId =
                          _delaySimTaskId == task.id ? null : task.id;
                    }),
                  ),
                  if (!(_graph?.batches.containsKey(task.id) ?? false))
                    _quietActionLink(
                      label: '取消此菜',
                      muted: true,
                      onPressed: _saving
                          ? null
                          : () => _act(task, slot, 'cancel'),
                    ),
                ],
              ),
            ] else if (ready) ...[
              const SizedBox(height: 11),
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(26),
                  boxShadow: [
                    BoxShadow(
                      color: p.accent.withValues(alpha: p.isDark ? 0.20 : 0.18),
                      blurRadius: 16,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: p.accent,
                    foregroundColor: p.onAccent,
                    minimumSize: const Size.fromHeight(46),
                  ),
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
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 4,
                runSpacing: 0,
                children: [
                  _quietActionLink(
                    label: '修改时长',
                    onPressed: _saving
                        ? null
                        : () => _setTimer(
                            task,
                            slot,
                            selectedSeconds,
                            beforeStart: true,
                          ),
                  ),
                  if (selectedSeconds != recommendedSeconds)
                    _quietActionLink(
                      label: '恢复推荐',
                      accent: true,
                      onPressed: _saving
                          ? null
                          : () async {
                              setState(() {
                                _timerOverrides.remove(task.id);
                                _invalidatePlan();
                              });
                              await _save('已恢复推荐时长', taskId: task.id);
                            },
                    ),
                  _quietActionLink(
                    key: ValueKey('delay-sim-trigger-${task.id}'),
                    label: _delaySimTaskId == task.id
                        ? '收起试算'
                        : '试算慢 5 分钟',
                    accent: _delaySimTaskId == task.id,
                    onPressed: () => setState(() {
                      _delaySimTaskId =
                          _delaySimTaskId == task.id ? null : task.id;
                    }),
                  ),
                ],
              ),
            ] else if (status == null) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(Icons.schedule_rounded, size: 14, color: p.inkSoft),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _waitingFor(task),
                      style: TextStyle(
                        fontFamily: Wc.fontSans,
                        fontSize: 12.5,
                        color: p.inkSoft,
                      ),
                    ),
                  ),
                  _quietActionLink(
                    key: ValueKey('delay-sim-trigger-${task.id}'),
                    label: _delaySimTaskId == task.id ? '收起试算' : '试算慢 5 分钟',
                    accent: _delaySimTaskId == task.id,
                    onPressed: () => setState(() {
                      _delaySimTaskId =
                          _delaySimTaskId == task.id ? null : task.id;
                    }),
                  ),
                ],
              ),
            ],

            // On-demand non-mutating delay simulation (ONLY rendered when tapped!)
            if (_delaySimTaskId == task.id &&
                status != 'done' &&
                status != 'cancelled')
              _onDemandDelayPreview(task, now),

            if (isRunning && ms > 0 && _exact == false)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '系统提醒可能延迟。可在「菜单与本餐设置」检查通知权限和准时提醒。',
                  style: TextStyle(fontSize: 12, color: p.inkSoft),
                ),
              ),

            // Minimal collapsible recipe guide (or stepped CookingDirections in multi-cook focus)
            if (_graph?.instructions[task.id] case final guide?
                when guide.isNotEmpty) ...[
              if (showDirectGuide)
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
                )
              else ...[
                const SizedBox(height: 4),
                Theme(
                  data: Theme.of(
                    context,
                  ).copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(bottom: 4),
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    title: Text(
                      '本步做法与用量',
                      style: TextStyle(
                        fontFamily: Wc.fontSans,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: p.inkSoft,
                      ),
                    ),
                    children: [
                      for (final step in guide)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                step.title,
                                style: TextStyle(
                                  fontFamily: Wc.fontSans,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: p.ink,
                                ),
                              ),
                              Text(
                                step.detail,
                                style: TextStyle(
                                  fontFamily: Wc.fontSans,
                                  fontSize: 12.5,
                                  color: p.inkSoft,
                                  height: 1.4,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _compactStreamBand({
    required DishTask task,
    required ActualWindow slot,
    required int now,
    required Set<String> occupied,
    required DishFlowState flowState,
    required bool isRecentlyUnlocked,
    required CookingCue? cue,
    required List<String>? parallelLanes,
    String? parallelLabel,
  }) {
    final p = WcPalette.of(context);
    final fact = _facts[task.id] as Map?;
    final status = fact?['status'];
    final isRunning = status == 'running';
    final isPaused = status == 'paused';
    final ms = switch (status) {
      'running' => math.max(0, (fact!['deadline'] as int) - now),
      'paused' => fact!['remaining'] as int,
      _ => 0,
    };
    final isExpired = isRunning && ms == 0;
    final displayLanes = (fact?['lanes'] as List?)?.cast<String>() ??
        parallelLanes ??
        slot.lanes;
    final recommendedSeconds =
        taskMinutesFor(task, displayLanes, _cookSkills) * 60;
    final selectedSeconds = _timerOverrides[task.id] ?? recommendedSeconds;
    final timerTotal = math.max(
      ms,
      fact?['timer_total_ms'] as int? ?? selectedSeconds * _second,
    );
    final progress = (isRunning || isPaused)
        ? (1 - ms / math.max(1, timerTotal)).clamp(0.0, 1.0)
        : 0.0;
    final station = _conciseStationLabel(displayLanes);
    final dish = recipeById(taskDishId(task.id));
    final canQuickStart = status == null && _canStart(task, slot, occupied);

    final String subtitle;
    final Color subtitleColor;
    if (isExpired) {
      subtitle = '现在检查 · 到点';
      subtitleColor = p.danger;
    } else if (isPaused) {
      subtitle = '已暂停 · $station';
      subtitleColor = p.brass;
    } else if (isRunning) {
      final mode = flowState == DishFlowState.handsFree
          ? _passiveLabel(task)
          : flowState == DishFlowState.watchedHeat
          ? '需看火'
          : '进行中';
      subtitle = [
        mode,
        if (station.isNotEmpty) station,
      ].join(' · ');
      subtitleColor = flowState == DishFlowState.watchedHeat
          ? p.warm
          : p.inkSoft;
    } else if (canQuickStart) {
      final burnerUnlocked = task.recipe.needs.any(
        (need) =>
            cookingHeatKinds.contains(need) &&
            (_resources[need] ?? const []).any(
              (lane) => !occupied.contains(lane),
            ),
      );
      if (parallelLabel != null) {
        subtitle = '$parallelLabel · ${task.recipe.title}';
        subtitleColor = p.accent;
      } else if (isRecentlyUnlocked) {
        subtitle = burnerUnlocked
            ? '接下来 · 灶口已空'
            : '接下来 · ${task.recipe.title}';
        subtitleColor = p.success;
      } else if (flowState == DishFlowState.parallelReady) {
        subtitle = '可同时开始 · ${task.recipe.title}';
        subtitleColor = p.slate;
      } else {
        subtitle = '接下来 · ${task.recipe.title}';
        subtitleColor = p.slate;
      }
    } else {
      subtitle = _shortWaitingCue(task);
      subtitleColor = p.faint;
    }

    final Widget trailing;
    if (isExpired) {
      trailing = Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: p.danger.withValues(alpha: p.isDark ? 0.24 : 0.13),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(
          '检查',
          style: TextStyle(
            fontFamily: Wc.fontSans,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: p.danger,
          ),
        ),
      );
    } else if (isRunning || isPaused) {
      final clock = recipeTimerClock((ms / _second).ceil());
      trailing = Text(
        clock,
        maxLines: 1,
        style: TextStyle(
          fontFamily: Wc.fontSans,
          fontSize: 16.5,
          fontWeight: isPaused ? FontWeight.w500 : FontWeight.w600,
          color: isPaused
              ? p.brass
              : flowState == DishFlowState.watchedHeat
              ? p.warm
              : p.ink,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      );
    } else if (canQuickStart) {
      final startColor = isRecentlyUnlocked ? p.success : p.slate;
      trailing = FilledButton.tonal(
        key: ValueKey('quick-start-${task.id}'),
        onPressed: _saving
            ? null
            : () => _act(task, slot, 'start', seconds: selectedSeconds),
        style: FilledButton.styleFrom(
          backgroundColor: startColor.withValues(
            alpha: p.isDark ? 0.22 : 0.13,
          ),
          foregroundColor: p.isDark ? p.slate : startColor,
          side: BorderSide(
            color: startColor.withValues(alpha: p.isDark ? 0.36 : 0.24),
            width: 0.75,
          ),
          minimumSize: const Size(56, 34),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 0),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          textStyle: const TextStyle(
            fontFamily: Wc.fontSans,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
        child: const Text('开始'),
      );
    } else {
      trailing = Text(
        _time(slot.start),
        maxLines: 1,
        style: TextStyle(
          fontFamily: Wc.fontSans,
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: p.faint,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      );
    }

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: () => setState(() {
          _focusedListTask = task.id;
          _delaySimTaskId = null;
        }),
        child: Stack(
          children: [
            if (isExpired || isRecentlyUnlocked)
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: [
                          (isExpired ? p.danger : p.success).withValues(
                            alpha: p.isDark ? 0.16 : 0.08,
                          ),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 11, 16, 12),
              child: Row(
                children: [
                  _DishPhotoHalo(
                    dish: dish,
                    size: 40,
                    flowState: isExpired ? DishFlowState.due : flowState,
                    progress: progress,
                    isRecentlyUnlocked: isRecentlyUnlocked,
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                task.dish,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: Wc.fontSans,
                                  fontSize: 15,
                                  fontWeight: isExpired
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                  color: flowState == DishFlowState.waiting
                                      ? p.inkSoft
                                      : p.ink,
                                ),
                              ),
                            ),
                            if (station.isNotEmpty &&
                                flowState != DishFlowState.waiting &&
                                !isRunning &&
                                !isPaused) ...[
                              Text(
                                ' · $station',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: Wc.fontSans,
                                  fontSize: 12,
                                  color: p.faint,
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: Wc.fontSans,
                            fontSize: 12.5,
                            fontWeight: isExpired || canQuickStart
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: subtitleColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  trailing,
                ],
              ),
            ),
            // 底部连续微光进度丝线（运行中的菜如电饭锅/蒸鱼，一眼看清进度，不喧宾夺主）
            if (isRunning && !isExpired)
              Positioned(
                left: 16,
                right: 16,
                bottom: 0,
                height: 2.0,
                child: IgnorePointer(
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: progress.clamp(0.04, 1.0),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(2),
                        gradient: LinearGradient(
                          colors: [
                            (flowState == DishFlowState.handsFree
                                    ? p.brass
                                    : p.accent)
                                .withValues(alpha: 0.25),
                            (flowState == DishFlowState.handsFree
                                    ? p.brass
                                    : p.accent)
                                .withValues(alpha: p.isDark ? 0.85 : 0.72),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _foldedFooterSection({
    required int foldedDishCount,
    required List<DishTask> foldedTasks,
    required Map<String, ActualWindow> remaining,
    required int now,
    required Set<String> occupied,
    required String? activeFocusId,
    required CookingCue? cue,
    required Set<String> recentlyFreedLanes,
    required Map<String, List<String>> parallelStarts,
    required Map<String, String> parallelLabels,
    required bool expanded,
    required VoidCallback onToggle,
  }) {
    final p = WcPalette.of(context);
    final label = foldedDishCount > 0
        ? '其余 $foldedDishCount 道待开火'
        : '其余 ${foldedTasks.length} 步';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: onToggle,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            child: Row(
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontFamily: Wc.fontSans,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: p.inkSoft,
                  ),
                ),
                const Spacer(),
                Icon(
                  expanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  size: 18,
                  color: p.faint,
                ),
              ],
            ),
          ),
        ),
        if (expanded)
          for (final task in foldedTasks) ...[
            _GlassLightHairline(isDark: p.isDark),
            _dishStreamBand(
              task: task,
              flow: (
                dishId: taskDishId(task.id),
                primaryTaskId: task.id,
                secondaryTaskIds: const [],
                state: classifyDishFlowState(
                  fact: _facts[task.id] as Map?,
                  now: now,
                  watchedHeat: task.recipe.needs.contains('cook') &&
                      task.recipe.needs.any(cookingHeatKinds.contains),
                  needsCook: task.recipe.needs.contains('cook'),
                  parallelReady: parallelStarts.containsKey(task.id),
                  canStart: _canStart(task, remaining[task.id]!, occupied),
                ),
                sortTimeMs: remaining[task.id]!.start,
                isCue: task.id == cue?.id,
                recentlyUnlocked: false,
              ),
              slot: remaining[task.id]!,
              now: now,
              occupied: occupied,
              isFocused: activeFocusId == task.id,
              cue: cue,
              recentlyFreedLanes: recentlyFreedLanes,
              parallelLanes: parallelStarts[task.id],
              parallelLabel: parallelLabels[task.id],
            ),
          ],
      ],
    );
  }

  Widget _quietGlassCollapsible({
    Key? anchorKey,
    Key? tileKey,
    required String title,
    String? trailingMeta,
    required bool expanded,
    required VoidCallback onToggle,
    required List<Widget> children,
  }) {
    final p = WcPalette.of(context);
    return Container(
      key: anchorKey,
      decoration: BoxDecoration(
        color: p.glass.withValues(alpha: p.isDark ? 0.44 : 0.62),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: p.glassEdge, width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            type: MaterialType.transparency,
            borderRadius: BorderRadius.circular(20),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: tileKey,
              onTap: onToggle,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: TextStyle(
                          fontFamily: Wc.fontSans,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: p.ink,
                        ),
                      ),
                    ),
                    if (trailingMeta != null) ...[
                      Text(
                        trailingMeta,
                        style: TextStyle(
                          fontFamily: Wc.fontSans,
                          fontSize: 12,
                          color: p.inkSoft,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Icon(
                      expanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: p.faint,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
        ],
      ),
    );
  }

  Widget _quietActionLink({
    Key? key,
    required String label,
    required VoidCallback? onPressed,
    bool accent = false,
    bool muted = false,
  }) {
    final p = WcPalette.of(context);
    return TextButton(
      key: key,
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: accent
            ? p.accent
            : muted
            ? p.faint
            : p.inkSoft,
        minimumSize: const Size(0, 32),
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: const TextStyle(
          fontFamily: Wc.fontSans,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
      ),
      child: Text(label),
    );
  }

  String _conciseStationLabel(List<String> lanes) {
    final devices = lanes.where((lane) => !lane.startsWith('备餐人 ')).toList();
    if (devices.isNotEmpty) return devices.take(2).join(' · ');
    final cooks = lanes.map(_displayLane).toList();
    return cooks.isEmpty ? '' : cooks.first;
  }

  String _passiveLabel(DishTask task) =>
      _graph?.mode(task) == Attendance.light || task.recipe.needs.contains('burner')
          ? '后台计时 · 留意火候'
          : '后台计时 · 可备菜';

  String _shortWaitingCue(DishTask task) {
    final parents = taskParents(task, _dependencies);
    final missing = _tasks
        .where(
          (step) =>
              parents.contains(step.id) && _facts[step.id]?['status'] != 'done',
        )
        .firstOrNull;
    if (missing != null) {
      return missing.dish == task.dish
          ? '等 ${missing.recipe.title}'
          : '等 ${missing.dish}出锅';
    }
    for (final other in _tasks) {
      final f = _facts[other.id] as Map?;
      if (f == null || !const {'running', 'paused'}.contains(f['status'])) {
        continue;
      }
      final lanes = (f['lanes'] as List).cast<String>();
      final shared = lanes
          .where(
            (lane) =>
                !lane.startsWith('备餐人 ') &&
                task.recipe.needs.any(
                  (need) => (_resources[need] ?? const []).contains(lane),
                ),
          )
          .firstOrNull;
      if (shared != null) {
        return '等 $shared（${other.dish}）';
      }
    }
    return '等人手空出';
  }

  /// 屏幕底端「我的厨具」图标化状态坞（参考网页端呈现：厨具 Logo + 名称 + 状态，步骤结束亮红感叹号 !）
  Widget _cookwareBottomDock(
    BuildContext context,
    List<DishTask> queue,
    Map<String, ActualWindow> windows,
    int now,
    CookingCue? cue,
    String? activeHeroId,
    Set<String> recentlyFreedLanes,
  ) {
    final p = WcPalette.of(context);
    final compact =
        MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.sizeOf(context).height < 680;
    final stations = [
      for (final entry in _resources.entries)
        for (final lane in entry.value) (id: lane, kind: entry.key),
    ];
    if (stations.isEmpty) return const SizedBox.shrink();

    // 预计算每个厨具的实时状态、剩余计时与是否到点结束
    final entries = <({
      String id,
      String kind,
      String displayName,
      DishTask? next,
      StationUse status,
      bool selected,
      bool isExpired,
      bool isRunning,
      bool isPaused,
      bool isJustFreed,
      String statusText,
    })>[];
    var expiredCount = 0;
    var runningCount = 0;

    for (final station in stations) {
      final assigned = queue.where(
        (task) => windows[task.id]?.lanes.contains(station.id) ?? false,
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
          cue?.id == inUse?.id ? StationUse.expired : StationUse.queuedCheck,
        'running' => StationUse.running,
        _ => StationUse.idle,
      };
      final selected = next != null && next.id == activeHeroId;
      final isExpired =
          status == StationUse.expired || status == StationUse.queuedCheck;
      final isRunning = status == StationUse.running;
      final isPaused = status == StationUse.paused;
      final isJustFreed =
          status == StationUse.idle && recentlyFreedLanes.contains(station.id);
      if (isExpired) expiredCount++;
      if (isRunning) runningCount++;

      String statusText;
      if (isExpired) {
        statusText = '已结束';
      } else if (isRunning && fact != null) {
        final remSec = math
            .max(0, ((fact['deadline'] as int) - now) / _second)
            .ceil();
        statusText = recipeTimerClock(remSec);
      } else if (isPaused) {
        statusText = '已暂停';
      } else if (isJustFreed) {
        statusText = '已空';
      } else {
        statusText = '空闲';
      }

      entries.add((
        id: station.id,
        kind: station.kind,
        displayName: _displayLane(station.id),
        next: next,
        status: status,
        selected: selected,
        isExpired: isExpired,
        isRunning: isRunning,
        isPaused: isPaused,
        isJustFreed: isJustFreed,
        statusText: statusText,
      ));
    }

    // 到点已结束的厨具优先排在最左侧，确保醒目红叹号（!）无需横滑即可第一时间看见
    entries.sort((a, b) {
      if (a.isExpired != b.isExpired) return a.isExpired ? -1 : 1;
      return 0;
    });

    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final extraScaleH = textScale > 1.0 ? (textScale - 1.0) * 30.0 : 0.0;
    final tileW = (compact ? 72.0 : 78.0) + (textScale > 1.15 ? 8.0 : 0.0);
    final tileH = (compact ? 74.0 : 84.0) + extraScaleH;

    return Padding(
      key: const ValueKey('cookware-rail'),
      padding: EdgeInsets.fromLTRB(12, 4, 12, compact ? 6 : 10),
      child: Container(
        decoration: BoxDecoration(
          color: p.isDark
              ? const Color(0xCC141820)
              : const Color(0xD4FFFDFB),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: expiredCount > 0
                ? p.danger.withValues(alpha: p.isDark ? 0.52 : 0.38)
                : p.glassEdge,
            width: 0.95,
          ),
          boxShadow: [
            BoxShadow(
              color: (p.isDark ? Colors.black : const Color(0xFF3E2417))
                  .withValues(alpha: p.isDark ? 0.34 : 0.08),
              blurRadius: 20,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        padding: EdgeInsets.fromLTRB(12, compact ? 7 : 9, 12, compact ? 8 : 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  '我的厨具',
                  style: TextStyle(
                    fontFamily: Wc.fontSans,
                    fontSize: compact ? 11.5 : 12.5,
                    fontWeight: FontWeight.w700,
                    color: p.ink,
                    letterSpacing: 0.3,
                  ),
                ),
                const Spacer(),
                if (expiredCount > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: p.danger.withValues(
                        alpha: p.isDark ? 0.22 : 0.11,
                      ),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '! $expiredCount 项已结束',
                      style: TextStyle(
                        fontFamily: Wc.fontSans,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: p.danger,
                      ),
                    ),
                  )
                else if (runningCount > 0)
                  Text(
                    '$runningCount 项运行中',
                    style: TextStyle(
                      fontFamily: Wc.fontSans,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: p.warm,
                    ),
                  ),
              ],
            ),
            SizedBox(height: compact ? 6 : 8),
            SizedBox(
              height: tileH,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: entries.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final item = entries[index];
                  final statusColor = item.isExpired
                      ? p.danger
                      : item.isRunning
                      ? p.warm
                      : item.isPaused
                      ? p.brass
                      : item.isJustFreed
                      ? p.success
                      : p.faint;

                  return Semantics(
                    button: item.next != null,
                    selected: item.selected,
                    label:
                        '${item.displayName} ${item.statusText}${item.isExpired ? '，步骤已结束请检查' : ''}',
                    child: Material(
                      type: MaterialType.transparency,
                      borderRadius: BorderRadius.circular(16),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        key: ValueKey('cookware-${item.id}'),
                        onTap: item.next == null
                            ? null
                            : () => setState(() {
                                _focusedListTask = item.next!.id;
                                _delaySimTaskId = null;
                              }),
                        child: AnimatedContainer(
                          duration: Wc.fast,
                          curve: Wc.curve,
                          width: tileW,
                          height: tileH,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: item.isExpired
                                ? (p.isDark
                                      ? const Color(0xFF281D1E)
                                      : const Color(0xFFFDF3EE))
                                : item.selected
                                ? (p.isDark
                                      ? const Color(0xFF202632)
                                      : const Color(0xFFFFF6EF))
                                : item.isRunning
                                ? p.warm.withValues(
                                    alpha: p.isDark ? 0.14 : 0.08,
                                  )
                                : (p.isDark
                                      ? const Color(0x751B202A)
                                      : const Color(0x8AF7F1EC)),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: item.isExpired
                                  ? p.danger.withValues(
                                      alpha: p.isDark ? 0.72 : 0.42,
                                    )
                                  : item.selected
                                  ? p.accent.withValues(alpha: 0.65)
                                  : item.isRunning
                                  ? p.warm.withValues(alpha: 0.42)
                                  : item.isJustFreed
                                  ? p.success.withValues(alpha: 0.48)
                                  : p.line,
                              width: item.isExpired ? 1.0 : 0.85,
                            ),
                          ),
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Center(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    SizedBox(
                                      width: compact ? 32 : 36,
                                      height: compact ? 28 : 32,
                                      child: CustomPaint(
                                        painter: _CookwareLogoPainter(
                                          kind: item.kind,
                                          active:
                                              item.isRunning || item.isExpired,
                                          expired: item.isExpired,
                                          isDark: p.isDark,
                                          accent: p.warm,
                                        ),
                                      ),
                                    ),
                                    SizedBox(height: compact ? 3 : 4),
                                    Text(
                                      item.displayName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: Wc.fontSans,
                                        fontSize: compact ? 10.5 : 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: p.ink,
                                        height: 1.15,
                                      ),
                                    ),
                                    const SizedBox(height: 1.5),
                                    Text(
                                      item.statusText,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: Wc.fontSans,
                                        fontSize: compact ? 9.5 : 10.5,
                                        fontWeight:
                                            item.isExpired || item.isRunning
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: statusColor,
                                        height: 1.15,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              // 步骤结束时亮起醒目红色感叹号徽标（!）
                              if (item.isExpired)
                                Positioned(
                                  top: -2,
                                  right: -2,
                                  child: Container(
                                    key: ValueKey('cookware-alert-${item.id}'),
                                    width: 18,
                                    height: 18,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: p.isDark
                                          ? const Color(0xFFFF5C63)
                                          : const Color(0xFFDC4C46),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: p.isDark
                                            ? const Color(0xFF141820)
                                            : Colors.white,
                                        width: 1.5,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: const Color(
                                            0xFFD64B45,
                                          ).withValues(alpha: 0.36),
                                          blurRadius: 5,
                                        ),
                                      ],
                                    ),
                                    child: const Text(
                                      '!',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w900,
                                        height: 1.0,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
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
      onSkinChanged: (skin) {
        final next = KitchenEquipment.saved().copyWith(skin: skin);
        kitchen.put('equipment', next.toJson());
      },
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
    Set<String> occupied, {
    bool isStageHero = false,
  }) {
    final p = WcPalette.of(context);
    final compact = MediaQuery.sizeOf(context).width < 360;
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
    final timerProgress = (1 - ms / math.max(1, timerTotal)).clamp(0.0, 1.0);
    final temperatureCheck = task.recipe.needs.any(
      const {'burner', 'steamer', 'rice_cooker', 'oven', 'microwave'}.contains,
    );
    final isRunning = status == 'running';
    final isPaused = status == 'paused';
    final isActive = isRunning || isPaused;
    final isExpired = isActive && ms == 0;
    final haloSize = isStageHero ? (compact ? 186.0 : 212.0) : 162.0;

    final haloAccent = isExpired
        ? p.danger
        : isPaused
        ? p.brass
        : isRunning
        ? p.accent
        : p.accent.withValues(alpha: 0.72);
    final haloCaption = isExpired
        ? '已到点'
        : isPaused
        ? '已暂停 · 厨具保留'
        : isRunning
        ? '计时中 · 实时火候'
        : status == 'done'
        ? (fact?['prepared'] == true ? '提前备好' : '已完成')
        : status == 'cancelled'
        ? '已取消'
        : ready
        ? '待开始'
        : '等待前置';

    final Widget haloCenter;
    if (isActive && ms == 0) {
      haloCenter = Text(
        '00:00',
        maxLines: 1,
        style: Wc.heroClock(
          p.danger,
          size: haloSize * 0.21,
        ).copyWith(fontWeight: FontWeight.w300),
      );
    } else if (isActive) {
      haloCenter = Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: isPaused ? '已暂停 · 剩余 ' : '剩余 ',
              style: TextStyle(
                fontFamily: Wc.fontSans,
                fontSize: isPaused ? 12.0 : 12.5,
                fontWeight: FontWeight.w400,
                color: isPaused ? p.brass : p.inkSoft,
              ),
            ),
            TextSpan(
              text: clock,
              style: Wc.heroClock(
                p.ink,
                size: isPaused ? haloSize * 0.145 : haloSize * 0.195,
              ).copyWith(fontWeight: FontWeight.w300),
            ),
          ],
        ),
        maxLines: 1,
        textAlign: TextAlign.center,
      );
    } else {
      haloCenter = Text(
        recipeTimerClock(selectedSeconds),
        maxLines: 1,
        style: Wc.heroClock(
          status == 'cancelled' ? p.faint : p.ink,
          size: haloSize * 0.20,
        ).copyWith(fontWeight: FontWeight.w300),
      );
    }

    // 透明无框 Card：主舞台直接悬浮于晨光/暮色渐变中（零暗框、零套娃白盒），同时保留 Card 语义契约
    return Card(
      margin: isStageHero
          ? const EdgeInsets.only(top: 2, bottom: 6)
          : const EdgeInsets.symmetric(vertical: 4),
      color: isStageHero ? Colors.transparent : p.glass,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      clipBehavior: Clip.none,
      shape: isStageHero
          ? const RoundedRectangleBorder()
          : RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Wc.radius),
              side: BorderSide(color: p.glassEdge, width: 0.9),
            ),
      child: Padding(
        padding: isStageHero
            ? const EdgeInsets.symmetric(horizontal: 2, vertical: 6)
            : const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. 静谧居中菜名与工位眉标（点击可聚焦当前步骤）
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _focusedListTask == task.id
                  ? null
                  : () => setState(() => _focusedListTask = task.id),
              child: Column(
                children: [
                  Text(
                    '${task.dish} · ${task.recipe.title}',
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Wc.serifTitle(
                      p.ink,
                      size: isStageHero ? (compact ? 19 : 22) : 18,
                    ).copyWith(
                      fontWeight: FontWeight.w500,
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Text(
                        '${_time(slot.start)}–${_time(slot.end)} · ${displayLanes.map(_displayLane).join('、')}',
                        style: TextStyle(
                          fontFamily: Wc.fontSans,
                          fontSize: 12,
                          color: p.inkSoft,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: p.glass,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isExpired
                                ? p.danger.withValues(alpha: 0.35)
                                : p.glassEdge,
                            width: 0.8,
                          ),
                        ),
                        child: Text(
                          status == null
                              ? '推荐时长 ${recommendedSeconds ~/ 60} 分钟'
                              : '计划用时 ${task.recipe.minutes} 分钟',
                          style: TextStyle(
                            fontFamily: Wc.fontSans,
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: isExpired
                                ? p.danger
                                : isRunning
                                ? p.accent
                                : p.inkSoft,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // 2. 中心悬浮瓷盘计时光环（与 Welcome / Home 同源同心瓷环 + 柔和热气 + 轻盈进度弧）
            SizedBox(height: isStageHero ? 12 : 8),
            Center(
              child: _LiveTimerHalo(
                size: haloSize,
                progress: isExpired
                    ? 1.0
                    : isActive
                    ? timerProgress
                    : 0.0,
                showProgress: isActive,
                accent: haloAccent,
                caption: haloCaption,
                isExpired: isExpired,
                child: haloCenter,
              ),
            ),

            // 到点提示语（保留精确提示文案）
            if (isActive && ms == 0) ...[
              const SizedBox(height: 8),
              Text(
                '计时到，请检查状态，再延长或确认完成。',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: Wc.fontSans,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: p.danger,
                  height: 1.4,
                ),
              ),
            ],

            // 3. 轻透丝玻璃看管提示（仅一行静谧轻语）
            if (isActive && temperatureCheck) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: p.glass,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: p.glassEdge, width: 0.85),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 14,
                      color: p.inkSoft,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        task.recipe.needs.contains('cook')
                            ? '请留在厨房看管，按设备调节火力并确认熟度。'
                            : '期间注意设备状态，结束后检查熟度。',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: Wc.fontSans,
                          color: p.inkSoft,
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // 4. 克制控制簇：1 枚柔润主钮 + 1 枚轻透玻璃次钮 + 下方极简无框文字操作
            if (isActive) ...[
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(28),
                        boxShadow: [
                          BoxShadow(
                            color: p.accent.withValues(
                              alpha: p.isDark ? 0.20 : 0.22,
                            ),
                            blurRadius: 18,
                            offset: const Offset(0, 7),
                          ),
                        ],
                      ),
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: p.accent,
                          foregroundColor: p.onAccent,
                          minimumSize: const Size(0, 48),
                        ),
                        onPressed: _saving
                            ? null
                            : () => _act(task, slot, 'done'),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(_graph?.handoff(task, _facts, _resources) != null
                              ? '确认并开始计时' : '确认完成', maxLines: 1),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.ink,
                        backgroundColor: p.glass,
                        side: BorderSide(color: p.glassEdge, width: 0.9),
                        minimumSize: const Size(0, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      onPressed: _saving || ms <= 0
                          ? null
                          : () => _act(
                              task,
                              slot,
                              isPaused ? 'resume' : 'pause',
                            ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(isPaused ? '继续' : '暂停', maxLines: 1),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 10,
                runSpacing: 2,
                children: [
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () => _act(task, slot, 'extend'),
                    style: TextButton.styleFrom(
                      foregroundColor: p.inkSoft,
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      textStyle: const TextStyle(
                        fontFamily: Wc.fontSans,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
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
                    style: TextButton.styleFrom(
                      foregroundColor: p.inkSoft,
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      textStyle: const TextStyle(
                        fontFamily: Wc.fontSans,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    child: const Text('修改剩余时间'),
                  ),
                  if (!(_graph?.batches.containsKey(task.id) ?? false))
                    TextButton(
                      onPressed: _saving
                          ? null
                          : () => _act(task, slot, 'cancel'),
                      style: TextButton.styleFrom(
                        foregroundColor: p.faint,
                        minimumSize: const Size(0, 36),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        textStyle: const TextStyle(
                          fontFamily: Wc.fontSans,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      child: const Text('取消此菜'),
                    ),
                ],
              ),
            ] else if (status == 'done')
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Center(
                  child: WcTag(
                    fact?['prepared'] == true ? '已确认提前备好' : '已确认完成',
                    tone: p.success,
                  ),
                ),
              )
            else if (status == 'cancelled')
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Center(child: WcTag('已取消', tone: p.faint)),
              )
            else if (ready) ...[
              if (slot.start > now + minuteMs)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    '建议 ${_time(slot.start)} 开始，提前操作会重新估算上桌时间。',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: Wc.fontSans,
                      fontSize: 12.5,
                      color: p.inkSoft,
                    ),
                  ),
                ),
              if (selectedSeconds != recommendedSeconds)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '本次计时 ${recipeTimerClock(selectedSeconds)}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: Wc.fontSans,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: p.accent,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              const SizedBox(height: 14),
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(28),
                  boxShadow: [
                    BoxShadow(
                      color: p.accent.withValues(
                        alpha: p.isDark ? 0.20 : 0.22,
                      ),
                      blurRadius: 18,
                      offset: const Offset(0, 7),
                    ),
                  ],
                ),
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: p.accent,
                    foregroundColor: p.onAccent,
                    minimumSize: const Size.fromHeight(48),
                  ),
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
              ),
              const SizedBox(height: 4),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 10,
                children: [
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () => _setTimer(
                            task,
                            slot,
                            selectedSeconds,
                            beforeStart: true,
                          ),
                    style: TextButton.styleFrom(
                      foregroundColor: p.inkSoft,
                      minimumSize: const Size(0, 36),
                      textStyle: const TextStyle(
                        fontFamily: Wc.fontSans,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                      ),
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
                      style: TextButton.styleFrom(
                        foregroundColor: p.accent,
                        minimumSize: const Size(0, 36),
                        textStyle: const TextStyle(
                          fontFamily: Wc.fontSans,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      child: const Text('恢复推荐'),
                    ),
                ],
              ),
            ] else
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: p.glass,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: p.glassEdge, width: 0.85),
                  ),
                  child: Text(
                    _waitingFor(task),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: Wc.fontSans,
                      fontSize: 13,
                      color: p.inkSoft,
                    ),
                  ),
                ),
              ),

            // 5. 按需触发的非破坏性慢 5 分钟试算（绝不常驻干扰，绝不改真实计时）
            if (status != 'done' && status != 'cancelled') ...[
              const SizedBox(height: 4),
              Center(
                child: _quietActionLink(
                  key: ValueKey('delay-sim-3d-${task.id}'),
                  label: _delaySimTaskId == task.id ? '收起试算' : '试算慢 5 分钟',
                  accent: _delaySimTaskId == task.id,
                  onPressed: () => setState(() {
                    _delaySimTaskId =
                        _delaySimTaskId == task.id ? null : task.id;
                  }),
                ),
              ),
              if (_delaySimTaskId == task.id) _onDemandDelayPreview(task, now),
            ],

            if (_graph?.instructions[task.id] case final guide?
                when guide.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: WcCard(
                  padding: EdgeInsets.zero,
                  elevated: false,
                  child: ExpansionTile(
                    tilePadding: const EdgeInsets.symmetric(horizontal: 14),
                    childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                    shape: const Border(),
                    collapsedShape: const Border(),
                    title: Text(
                      '本步做法与用量',
                      style: TextStyle(
                        fontFamily: Wc.fontSans,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: p.ink,
                      ),
                    ),
                    children: [
                      for (final step in guide)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(step.title),
                          subtitle: Text(step.detail),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _delayDiffBanner(
    ({
      String title,
      String actionLabel,
      int beforeReady,
      int afterReady,
      List<String> shifted,
    }) diff,
  ) {
    final p = WcPalette.of(context);
    final delta = ((diff.afterReady - diff.beforeReady) / minuteMs).round();
    final readyNote = delta == 0
        ? '预计上桌维持 ${_time(diff.afterReady)}（未推迟开饭）'
        : '预计上桌 ${_time(diff.beforeReady)} → ${_time(diff.afterReady)}（${delta > 0 ? '+' : ''}$delta 分）';
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.glass,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: p.brass.withValues(alpha: p.isDark ? 0.38 : 0.30),
          width: 0.9,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '已更新排程：${diff.title}（${diff.actionLabel}）',
                  style: TextStyle(
                    fontFamily: Wc.fontSans,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: p.ink,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => setState(() => _lastDelayDiff = null),
                style: TextButton.styleFrom(
                  foregroundColor: p.brass,
                  minimumSize: const Size(0, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  textStyle: const TextStyle(
                    fontFamily: Wc.fontSans,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: const Text('知道了'),
              ),
            ],
          ),
          Text(
            '$readyNote；进行中与已完成工序事实保持锁定。',
            style: TextStyle(
              fontFamily: Wc.fontSans,
              fontSize: 12,
              color: p.inkSoft,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          for (final row in diff.shifted)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '• $row',
                style: TextStyle(
                  fontFamily: Wc.fontSans,
                  fontSize: 12,
                  color: p.inkSoft,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _onDemandDelayPreview(DishTask task, int now) {
    final baseline = _forecast ?? _forecastNow();
    final simFacts = <String, dynamic>{
      for (final entry in _facts.entries)
        entry.key: entry.value is Map
            ? Map<String, dynamic>.from(entry.value as Map)
            : entry.value,
    };
    final simDurations = Map<String, int>.from(_timerOverrides);
    final fact = simFacts[task.id] as Map?;
    if (fact != null && fact['status'] != 'done') {
      if (fact['status'] == 'paused') {
        fact['remaining'] = (fact['remaining'] as int) + 5 * minuteMs;
      } else {
        fact['deadline'] =
            math.max(now, fact['deadline'] as int) + 5 * minuteMs;
      }
    } else if (fact == null) {
      simDurations[task.id] =
          (simDurations[task.id] ?? task.recipe.minutes * 60) + 300;
    } else {
      return const SizedBox.shrink();
    }
    final sim = remainingMeal(
      _tasks,
      _resources,
      simFacts,
      now,
      _brief.serveAt.millisecondsSinceEpoch,
      dependencies: _dependencies,
      durations: simDurations,
      cookSkills: _cookSkills,
    );
    final readyDelta = ((sim.ready - baseline.ready) / minuteMs).round();
    final affected = <String>[];
    for (final other in _tasks) {
      if (other.id == task.id) continue;
      if (const {'done', 'cancelled'}.contains(_facts[other.id]?['status'])) {
        continue;
      }
      final b = baseline.windows[other.id];
      final a = sim.windows[other.id];
      if (b == null || a == null) continue;
      final d = ((a.end - b.end) / minuteMs).round();
      if (d >= 1) {
        affected.add(
          '${other.dish}·${other.recipe.title}（${_time(b.start)}→${_time(a.start)}）',
        );
      }
    }
    final p = WcPalette.of(context);
    final isLate = readyDelta > 0;
    final tone = isLate ? p.danger : p.accent;
    return Container(
      key: ValueKey('delay-sim-panel-${task.id}'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: p.isDark ? 0.14 : 0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: tone.withValues(alpha: p.isDark ? 0.30 : 0.20),
          width: 0.8,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  isLate
                      ? '试算慢 5 分钟：预计 ${_time(baseline.ready)} → ${_time(sim.ready)}（+$readyDelta 分）'
                      : '试算慢 5 分钟：照常 ${_time(sim.ready)} 上桌',
                  style: TextStyle(
                    fontFamily: Wc.fontSans,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: isLate ? p.danger : p.ink,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Text(
                '不改计时',
                style: TextStyle(
                  fontFamily: Wc.fontSans,
                  fontSize: 11,
                  color: tone,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          if (affected.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '受波及：${affected.take(2).join('、')}',
                style: TextStyle(
                  fontFamily: Wc.fontSans,
                  fontSize: 11.5,
                  color: p.inkSoft,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
        ],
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
    if (missing.isNotEmpty) {
      return '先完成：${missing.map((step) => step.recipe.title).join('、')}';
    }
    for (final other in _tasks) {
      final f = _facts[other.id] as Map?;
      if (f == null || !const {'running', 'paused'}.contains(f['status'])) {
        continue;
      }
      final lanes = (f['lanes'] as List).cast<String>();
      final shared = lanes.where(
        (lane) => task.recipe.needs.any((need) => (_resources[need] ?? const []).contains(lane)),
      );
      if (shared.isNotEmpty) {
        return '等「${shared.map(_displayLane).join('、')}」空出（当前：${other.dish} · ${other.recipe.title}）';
      }
    }
    return '等厨具或人手空出';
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
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('餐后反馈')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Text('餐后复盘', style: Wc.microEyebrow(p.accent)),
          const SizedBox(height: 4),
          Text(widget.title, style: Wc.serifDisplay(p.ink, size: 24)),
          const SizedBox(height: 16),
          WcCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _choices('咸淡', _salt, ['偏淡', '合适', '偏咸'], (value) => _salt = value),
                const SizedBox(height: 12),
                _choices('辣度', _spice, ['不辣', '微辣', '较辣'], (value) => _spice = value),
                const SizedBox(height: 12),
                _choices('难度', _effort, ['轻松', '适中', '费力'], (value) => _effort = value),
              ],
            ),
          ),
          const SizedBox(height: 14),
          WcCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  cursorHeight: kitchenCaretHeight(context),
                  controller: _note,
                  maxLength: 240,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(labelText: '有什么问题或想调整的地方？'),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('记住这次确认的偏好'),
                  value: _remember,
                  onChanged: (v) => setState(() => _remember = v!),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('同时记为实际吃过的一餐'),
                  value: _eaten,
                  onChanged: (v) => setState(() => _eaten = v!),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _saved ? null : _save,
            child: Text(_saved ? '已保存' : '保存反馈'),
          ),
          const SizedBox(height: 6),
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
}

String _time(int stamp) {
  final d = DateTime.fromMillisecondsSinceEpoch(stamp);
  return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

/// 沉浸式单焦点实时火候光环：复用 Welcome / Home 同源同心瓷盘微澜 + 上浮丝绸热气，
/// 并在中瓷环叠绘极细腻实时进度弧光，零黑框、直接浮于晨光/暮色渐变中。
class _LiveTimerHalo extends StatefulWidget {
  const _LiveTimerHalo({
    required this.size,
    required this.progress,
    required this.showProgress,
    required this.accent,
    required this.caption,
    required this.isExpired,
    required this.child,
  });

  final double size;
  final double progress;
  final bool showProgress;
  final Color accent;
  final String caption;
  final bool isExpired;
  final Widget child;

  @override
  State<_LiveTimerHalo> createState() => _LiveTimerHaloState();
}

class _LiveTimerHaloState extends State<_LiveTimerHalo>
    with SingleTickerProviderStateMixin {
  late final AnimationController _breathCtrl;

  @override
  void initState() {
    super.initState();
    _breathCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    );
    _syncAnimation();
  }

  void _syncAnimation() {
    final isTestBinding = WidgetsBinding.instance.runtimeType
        .toString()
        .contains('Test');
    if (!wechefMood.reduceMotion && !isTestBinding) {
      if (!_breathCtrl.isAnimating) {
        _breathCtrl.repeat(reverse: true);
      }
    } else {
      _breathCtrl.stop();
      _breathCtrl.value = 0.34;
    }
  }

  @override
  void didUpdateWidget(covariant _LiveTimerHalo oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimation();
  }

  @override
  void dispose() {
    _breathCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final d = widget.size;
    return SizedBox(
      width: d,
      height: d,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: ExcludeSemantics(
              child: AnimatedBuilder(
                animation: _breathCtrl,
                builder: (context, _) => CustomPaint(
                  painter: _LiveTimerHaloPainter(
                    breath: _breathCtrl.value,
                    isDark: p.isDark,
                    progress: widget.progress,
                    showProgress: widget.showProgress,
                    accent: widget.accent,
                    isExpired: widget.isExpired,
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: d * 0.18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(height: d * 0.03),
                FittedBox(fit: BoxFit.scaleDown, child: widget.child),
                SizedBox(height: d * 0.035),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    widget.caption,
                    maxLines: 1,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: Wc.fontSans,
                      fontSize: (d * 0.056).clamp(11.0, 12.5),
                      fontWeight: widget.isExpired
                          ? FontWeight.w600
                          : FontWeight.w400,
                      letterSpacing: 0.6,
                      color: widget.isExpired ? p.danger : p.inkSoft,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LiveTimerHaloPainter extends CustomPainter {
  const _LiveTimerHaloPainter({
    required this.breath,
    required this.isDark,
    required this.progress,
    required this.showProgress,
    required this.accent,
    required this.isExpired,
  });

  final double breath;
  final bool isDark;
  final double progress;
  final bool showProgress;
  final Color accent;
  final bool isExpired;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height * 0.52);
    final r = math.min(size.width, size.height) * 0.5;
    final pulse = math.sin(breath * math.pi);

    // 1. 柔和径向光晕（日间暖瓷余温，夜间纯净银灰星辉、零黄偏色）
    final outerGlowR = r * (0.98 + pulse * 0.035);
    final warmTint = isExpired
        ? (isDark ? const Color(0xFFEB8274) : const Color(0xFFE36846))
        : (isDark ? const Color(0xFFA6B3C8) : const Color(0xFFF2AA7E));
    canvas.drawCircle(
      c,
      outerGlowR,
      Paint()
        ..shader = RadialGradient(
          colors: [
            warmTint.withValues(alpha: isDark ? 0.22 : 0.25),
            warmTint.withValues(alpha: isDark ? 0.09 : 0.09),
            Colors.transparent,
          ],
          stops: const [0.0, 0.54, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: outerGlowR)),
    );

    // 2. 内层透光核
    final coreR = r * (0.65 + pulse * 0.018);
    canvas.drawCircle(
      c,
      coreR,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.22, -0.28),
          radius: 0.95,
          colors: isDark
              ? const [
                  Color(0x26EBF1FA),
                  Color(0x129EACC2),
                  Colors.transparent,
                ]
              : const [
                  Color(0xA8FFFFFF),
                  Color(0x52FFF7F1),
                  Color(0x00FFF3EA),
                ],
          stops: const [0.0, 0.62, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: coreR)),
    );

    // 3. 三道极细同心细环
    final outerRingR = r * (0.91 + pulse * 0.012);
    final midRingR = r * (0.77 + pulse * 0.010);
    final innerRingR = r * 0.64;

    canvas.drawArc(
      Rect.fromCircle(center: c, radius: outerRingR),
      -math.pi * 0.34,
      math.pi * 1.68,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85
        ..strokeCap = StrokeCap.round
        ..color = isDark
            ? const Color(0x2CE6EEF8)
            : const Color(0x30C7825E),
    );

    // 中环：微光泽完整细环
    canvas.drawCircle(
      c,
      midRingR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = isDark
            ? const Color(0x24C6D2E4)
            : const Color(0x8FFFFFFF),
    );

    // 中环实时进度弧光（进行中/暂停/到点时呈现细腻进度弧，待开始时呈柔和装饰弧）
    final midRect = Rect.fromCircle(center: c, radius: midRingR);
    if (showProgress) {
      final sweep = progress.clamp(0.06, 1.0) * math.pi * 2;
      canvas.drawArc(
        midRect,
        -math.pi / 2,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round
          ..color = accent.withValues(alpha: isDark ? 0.86 : 0.78),
      );
      final tipAngle = -math.pi / 2 + sweep;
      final tipPos = Offset(
        c.dx + math.cos(tipAngle) * midRingR,
        c.dy + math.sin(tipAngle) * midRingR,
      );
      canvas.drawCircle(
        tipPos,
        5.5,
        Paint()..color = accent.withValues(alpha: isDark ? 0.30 : 0.22),
      );
      canvas.drawCircle(
        tipPos,
        2.5,
        Paint()..color = isDark ? const Color(0xFFF0F5FC) : accent,
      );
    } else {
      final startA = -math.pi * 0.18 + pulse * 0.14;
      canvas.drawArc(
        midRect,
        startA,
        math.pi * 0.72,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.15
          ..strokeCap = StrokeCap.round
          ..color = warmTint.withValues(alpha: isDark ? 0.48 : 0.42),
      );
      final dotPos = Offset(
        c.dx + math.cos(startA) * midRingR,
        c.dy + math.sin(startA) * midRingR,
      );
      canvas.drawCircle(
        dotPos,
        4.2,
        Paint()..color = accent.withValues(alpha: isDark ? 0.26 : 0.16),
      );
      canvas.drawCircle(
        dotPos,
        2.0,
        Paint()..color = isDark ? const Color(0xFFF0F5FC) : accent,
      );
    }

    // 内环细边
    canvas.drawCircle(
      c,
      innerRingR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.75
        ..color = isDark
            ? const Color(0x2AE6EEF8)
            : const Color(0xB8FFFFFF),
    );

    // 4. 两缕极轻柔上浮丝绸热气曲线
    void drawSteamArc({
      required double xOffsetFrac,
      required double heightFrac,
      required double sway,
      required double alpha,
    }) {
      final baseX = c.dx + r * xOffsetFrac;
      final startY = c.dy - r * 0.64;
      final endY = startY - r * heightFrac;
      final midY = (startY + endY) * 0.5;
      final path = Path()
        ..moveTo(baseX, startY)
        ..cubicTo(
          baseX - r * (0.07 + sway),
          startY - r * heightFrac * 0.34,
          baseX + r * (0.08 - sway),
          midY - r * heightFrac * 0.16,
          baseX + r * (0.02 + sway * 0.6),
          endY,
        );
      final steamRect = Rect.fromLTRB(
        baseX - r * 0.15,
        endY,
        baseX + r * 0.15,
        startY,
      );
      final baseColor = isDark
          ? const Color(0xFFDCE5F2)
          : const Color(0xFFD67B52);
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.25
          ..strokeCap = StrokeCap.round
          ..shader = LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [
              baseColor.withValues(alpha: 0.0),
              baseColor.withValues(alpha: alpha),
              baseColor.withValues(alpha: 0.0),
            ],
            stops: const [0.0, 0.45, 1.0],
          ).createShader(steamRect),
      );
    }

    drawSteamArc(
      xOffsetFrac: -0.09,
      heightFrac: 0.34,
      sway: (pulse - 0.5) * 0.03,
      alpha: isDark ? 0.40 : 0.32,
    );
    drawSteamArc(
      xOffsetFrac: 0.10,
      heightFrac: 0.28,
      sway: (0.5 - pulse) * 0.03,
      alpha: isDark ? 0.30 : 0.24,
    );
  }

  @override
  bool shouldRepaint(covariant _LiveTimerHaloPainter old) =>
      old.breath != breath ||
      old.isDark != isDark ||
      old.progress != progress ||
      old.showProgress != showProgress ||
      old.accent != accent ||
      old.isExpired != isExpired;
}

/// 一整面的流动玻璃（Continuous Shared Liquid-Glass Surface）：
/// 整桌所有菜共享一块通透有光泽的表面，日间晨瓷轻透、夜间暮紫低眩光，
/// 复用 Wechef 液态玻璃的薄边折射与接触阴影语言，绝不照搬导航栏药丸外形。
class _FlowingGlassMonolith extends StatelessWidget {
  const _FlowingGlassMonolith({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final reduce =
        wechefMood.reduceMotion || MediaQuery.disableAnimationsOf(context);
    const radius = 28.0;

    final surface = CustomPaint(
      painter: _SharedGlassSurfacePainter(
        isDark: p.isDark,
        accent: p.accent,
        radius: radius,
        gloss: wechefMood.glassGloss,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Material(type: MaterialType.transparency, child: child),
      ),
    );

    final container = Container(
      key: const ValueKey('flowing-glass-surface'),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: (p.isDark ? Colors.black : const Color(0xFF3E2417))
                .withValues(alpha: p.isDark ? 0.34 : 0.065),
            blurRadius: p.isDark ? 26 : 24,
            offset: const Offset(0, 10),
          ),
          BoxShadow(
            color: (p.isDark ? Colors.black : const Color(0xFF3E2417))
                .withValues(alpha: p.isDark ? 0.16 : 0.025),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: reduce
          ? surface
          : ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                child: surface,
              ),
            ),
    );

    return container;
  }
}

class _SharedGlassSurfacePainter extends CustomPainter {
  const _SharedGlassSurfacePainter({
    required this.isDark,
    required this.accent,
    required this.radius,
    required this.gloss,
  });

  final bool isDark;
  final Color accent;
  final double radius;
  final double gloss;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    final glossMul = (0.65 + gloss * 0.45).clamp(0.7, 1.15);

    // 1. 连续通透玻璃基底（日间暖瓷微透，夜间纯净墨岩冷晶玻璃）
    final baseColors = isDark
        ? const [
            Color(0xA81A1E26),
            Color(0x9214181F),
            Color(0xA40F1218),
          ]
        : const [
            Color(0xCCFFFDFB),
            Color(0xADFFF8F1),
            Color(0xBDFAF1E8),
          ];
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: baseColors,
          stops: const [0.0, 0.52, 1.0],
        ).createShader(rect),
    );

    // 2. 顶部极柔镜面漫反射光晕
    canvas.save();
    canvas.clipRRect(rrect);
    final sheenRect = Rect.fromLTWH(0, 0, size.width, math.min(120, size.height));
    canvas.drawRect(
      sheenRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            (isDark ? const Color(0xFFEAF0F8) : Colors.white).withValues(
              alpha: (isDark ? 0.065 : 0.34) * glossMul,
            ),
            Colors.transparent,
          ],
        ).createShader(sheenRect),
    );
    canvas.restore();

    // 3. 薄边光学折射描边（左上高光 → 右下微回光，轻盈不刺眼）
    final rimPeak = isDark
        ? const Color(0xFFEAF0F8).withValues(alpha: (0.28 * glossMul).clamp(0.16, 0.42))
        : Colors.white.withValues(alpha: (0.86 * glossMul).clamp(0.65, 0.96));
    final rimMid = accent.withValues(alpha: isDark ? 0.14 : 0.12);
    final rimBottom = isDark
        ? const Color(0xFFD0DAE8).withValues(alpha: (0.16 * glossMul).clamp(0.10, 0.28))
        : const Color(0xFFFFFAF4).withValues(alpha: (0.68 * glossMul).clamp(0.50, 0.85));

    canvas.drawRRect(
      rrect.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [rimPeak, rimMid, rimBottom],
          stops: const [0.0, 0.50, 1.0],
        ).createShader(rect),
    );

    // 4. 顶肩微弧高光丝线
    final inset = math.min(radius * 0.9, size.width * 0.2);
    if (size.width - inset * 2 > 12) {
      final lineRect = Rect.fromLTWH(inset, 0.8, size.width - inset * 2, 1.2);
      canvas.drawLine(
        Offset(lineRect.left, 1.0),
        Offset(lineRect.right, 1.0),
        Paint()
          ..strokeWidth = 0.85
          ..strokeCap = StrokeCap.round
          ..shader = LinearGradient(
            colors: [
              Colors.transparent,
              (isDark ? const Color(0xFFF0F5FC) : Colors.white).withValues(
                alpha: (isDark ? 0.22 : 0.72) * glossMul,
              ),
              Colors.transparent,
            ],
          ).createShader(lineRect),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SharedGlassSurfacePainter old) =>
      old.isDark != isDark ||
      old.accent != accent ||
      old.radius != radius ||
      (old.gloss - gloss).abs() > 0.01;
}

/// 整面玻璃内部的 1px 柔光细分隔线（不切割成盒子，只轻柔标识菜品流边界）
class _GlassLightHairline extends StatelessWidget {
  const _GlassLightHairline({required this.isDark});

  final bool isDark;

  @override
  Widget build(BuildContext context) => Container(
    height: 1.0,
    margin: const EdgeInsets.symmetric(horizontal: 16),
    decoration: BoxDecoration(
      gradient: LinearGradient(
        colors: [
          Colors.transparent,
          (isDark ? const Color(0x24E6EEF8) : const Color(0x1F5A3F30)),
          Colors.transparent,
        ],
        stops: const [0.0, 0.5, 1.0],
      ),
    ),
  );
}

/// 菜品成菜近景视觉锚点 + 实时火候光学环（无切菜洗菜充数图，支持脉冲到点与减少动效）
class _DishPhotoHalo extends StatefulWidget {
  const _DishPhotoHalo({
    required this.dish,
    required this.size,
    required this.flowState,
    required this.progress,
    required this.isRecentlyUnlocked,
  });

  final Dish? dish;
  final double size;
  final DishFlowState flowState;
  final double progress;
  final bool isRecentlyUnlocked;

  @override
  State<_DishPhotoHalo> createState() => _DishPhotoHaloState();
}

class _DishPhotoHaloState extends State<_DishPhotoHalo>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    _syncPulse();
  }

  void _syncPulse() {
    final isTestBinding = WidgetsBinding.instance.runtimeType
        .toString()
        .contains('Test');
    final shouldPulse =
        widget.flowState == DishFlowState.due &&
        !wechefMood.reduceMotion &&
        !isTestBinding;
    if (shouldPulse) {
      if (!_pulseCtrl.isAnimating) {
        _pulseCtrl.repeat(reverse: true);
      }
    } else {
      _pulseCtrl.stop();
      _pulseCtrl.value = widget.flowState == DishFlowState.due ? 0.65 : 0.0;
    }
  }

  @override
  void didUpdateWidget(covariant _DishPhotoHalo oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncPulse();
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final outer = widget.size;
    final inner = outer - 8;
    final dish = widget.dish;

    return SizedBox(
      width: outer,
      height: outer,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: ExcludeSemantics(
              child: AnimatedBuilder(
                animation: _pulseCtrl,
                builder: (context, _) => CustomPaint(
                  painter: _DishOpticalRingPainter(
                    state: widget.flowState,
                    progress: widget.progress,
                    pulse: _pulseCtrl.value,
                    isRecentlyUnlocked: widget.isRecentlyUnlocked,
                    isDark: p.isDark,
                    accent: p.warm,
                    danger: p.danger,
                    brass: p.brass,
                    slate: p.slate,
                    success: p.success,
                    faint: p.faint,
                  ),
                ),
              ),
            ),
          ),
          ClipOval(
            child: SizedBox(
              width: inner,
              height: inner,
              child: dish != null
                  ? RecipePhoto(dish: dish)
                  : Container(
                      color: p.isDark
                          ? const Color(0xFF2B222D)
                          : const Color(0xFFF3E9DF),
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.soup_kitchen_outlined,
                        size: inner * 0.48,
                        color: p.accent,
                      ),
                    ),
            ),
          ),
          if (widget.flowState == DishFlowState.parallelReady)
            Positioned(
              right: 1,
              bottom: 1,
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.isRecentlyUnlocked ? p.success : p.slate,
                  border: Border.all(
                    color: p.isDark ? const Color(0xFF211A24) : Colors.white,
                    width: 1.5,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DishOpticalRingPainter extends CustomPainter {
  const _DishOpticalRingPainter({
    required this.state,
    required this.progress,
    required this.pulse,
    required this.isRecentlyUnlocked,
    required this.isDark,
    required this.accent,
    required this.danger,
    required this.brass,
    required this.slate,
    required this.success,
    required this.faint,
  });

  final DishFlowState state;
  final double progress;
  final double pulse;
  final bool isRecentlyUnlocked;
  final bool isDark;
  final Color accent;
  final Color danger;
  final Color brass;
  final Color slate;
  final Color success;
  final Color faint;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - 2.4) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    if (state == DishFlowState.due) {
      // 脉冲到点余温环
      canvas.drawCircle(
        center,
        radius + 1.5,
        Paint()
          ..color = danger.withValues(alpha: 0.16 + pulse * 0.18)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.5),
      );
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..color = danger
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2,
      );
      return;
    }

    if (isRecentlyUnlocked) {
      canvas.drawCircle(
        center,
        radius + 1.2,
        Paint()
          ..color = success.withValues(alpha: 0.22)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.0),
      );
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..color = success
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.9,
      );
      return;
    }

    final isActive =
        state == DishFlowState.watchedHeat ||
        state == DishFlowState.activeHandsOn ||
        state == DishFlowState.handsFree ||
        state == DishFlowState.paused;

    if (isActive) {
      final ringColor = switch (state) {
        DishFlowState.handsFree => brass,
        DishFlowState.paused => brass,
        _ => accent,
      };
      // 柔轨
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..color = ringColor.withValues(alpha: isDark ? 0.22 : 0.16)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.7,
      );
      // 实时进度弧
      final sweep = progress.clamp(0.08, 1.0) * math.pi * 2;
      canvas.drawArc(
        rect,
        -math.pi / 2,
        sweep,
        false,
        Paint()
          ..color = ringColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round,
      );
      return;
    }

    final passiveColor = state == DishFlowState.parallelReady
        ? slate.withValues(alpha: isDark ? 0.65 : 0.48)
        : faint.withValues(alpha: isDark ? 0.34 : 0.26);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = passiveColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = state == DishFlowState.parallelReady ? 1.5 : 1.0,
    );
  }

  @override
  bool shouldRepaint(covariant _DishOpticalRingPainter old) =>
      old.state != state ||
      (old.progress - progress).abs() > 0.002 ||
      (old.pulse - pulse).abs() > 0.01 ||
      old.isRecentlyUnlocked != isRecentlyUnlocked ||
      old.isDark != isDark;
}

/// 网页端同款温润插画风厨具图标绘制器（灶口、炒锅、蒸锅、电饭锅、菜板、烤箱、微波炉、汤锅、备餐人）
class _CookwareLogoPainter extends CustomPainter {
  const _CookwareLogoPainter({
    required this.kind,
    required this.active,
    required this.expired,
    required this.isDark,
    required this.accent,
  });

  final String kind;
  final bool active;
  final bool expired;
  final bool isDark;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w * 0.5;
    final cy = h * 0.54;

    // 柔和底座光晕（运行/到点时更温暖醒目）
    final glowColor = expired
        ? (isDark ? const Color(0xFFFF6B6B) : const Color(0xFFC86A54))
        : active
        ? accent
        : (isDark ? const Color(0xFF8AA8D8) : const Color(0xFFD6A884));
    canvas.drawCircle(
      Offset(cx, cy),
      w * 0.42,
      Paint()
        ..shader = RadialGradient(
          colors: [
            glowColor.withValues(alpha: active || expired ? 0.30 : 0.14),
            glowColor.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: w * 0.42)),
    );

    final celadon = isDark ? const Color(0xFF7D95C4) : const Color(0xFF746B65);
    final celadonLight = isDark
        ? const Color(0xFFB3C7EC)
        : const Color(0xFFA79C94);
    final cream = isDark ? const Color(0xFFEAF0FC) : const Color(0xFFF6F1EA);
    final strokeCol = isDark
        ? const Color(0x55DCE8FF)
        : const Color(0x453A312C);
    final wood = isDark ? const Color(0xFFDDA976) : const Color(0xFFDCA877);
    final woodDark = isDark
        ? const Color(0x66FFE4C4)
        : const Color(0x5594643A);
    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = strokeCol;

    switch (kind) {
      case 'burner':
        // 燃气灶底座 + 炉架 + 温润火苗
        final flame = Path()
          ..moveTo(cx, h * 0.12)
          ..quadraticBezierTo(cx + w * 0.22, h * 0.42, cx + w * 0.12, h * 0.64)
          ..quadraticBezierTo(cx, h * 0.72, cx - w * 0.12, h * 0.64)
          ..quadraticBezierTo(cx - w * 0.22, h * 0.42, cx, h * 0.12)
          ..close();
        canvas.drawPath(
          flame,
          Paint()
            ..color = expired
                ? (isDark ? const Color(0xFFFF6B6B) : const Color(0xFFD4624B))
                : active
                ? const Color(0xFFE88A48)
                : const Color(0xFFC29B76).withValues(alpha: 0.65),
        );
        final innerFlame = Path()
          ..moveTo(cx, h * 0.30)
          ..quadraticBezierTo(cx + w * 0.10, h * 0.48, cx, h * 0.62)
          ..quadraticBezierTo(cx - w * 0.10, h * 0.48, cx, h * 0.30)
          ..close();
        canvas.drawPath(
          innerFlame,
          Paint()
            ..color = active || expired
                ? const Color(0xFFFFE09E)
                : cream.withValues(alpha: 0.55),
        );
        // 灶台条与旋钮
        final baseRect = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.14, h * 0.68, w * 0.72, h * 0.22),
          const Radius.circular(4),
        );
        canvas.drawRRect(baseRect, Paint()..color = celadon);
        canvas.drawRRect(baseRect, outline);
        canvas.drawLine(
          Offset(w * 0.24, h * 0.62),
          Offset(w * 0.34, h * 0.68),
          outline,
        );
        canvas.drawLine(
          Offset(w * 0.76, h * 0.62),
          Offset(w * 0.66, h * 0.68),
          outline,
        );
        canvas.drawCircle(
          Offset(w * 0.30, h * 0.79),
          1.8,
          Paint()..color = cream,
        );
        break;

      case 'wok':
        // 经典圆底中式炒锅 + 斜手柄 + 小耳
        final bowl = Path()
          ..moveTo(w * 0.18, h * 0.48)
          ..lineTo(w * 0.72, h * 0.48)
          ..quadraticBezierTo(w * 0.68, h * 0.84, w * 0.45, h * 0.84)
          ..quadraticBezierTo(w * 0.22, h * 0.84, w * 0.18, h * 0.48)
          ..close();
        canvas.drawPath(bowl, Paint()..color = celadon);
        canvas.drawPath(bowl, outline);
        // 锅沿高光
        canvas.drawLine(
          Offset(w * 0.20, h * 0.50),
          Offset(w * 0.70, h * 0.50),
          Paint()
            ..color = cream
            ..strokeWidth = 1.6
            ..strokeCap = StrokeCap.round,
        );
        // 左侧小耳
        canvas.drawLine(
          Offset(w * 0.10, h * 0.48),
          Offset(w * 0.19, h * 0.48),
          Paint()
            ..color = celadonLight
            ..strokeWidth = 2.6
            ..strokeCap = StrokeCap.round,
        );
        // 右侧斜木柄
        canvas.drawLine(
          Offset(w * 0.71, h * 0.47),
          Offset(w * 0.90, h * 0.30),
          Paint()
            ..color = wood
            ..strokeWidth = 3.6
            ..strokeCap = StrokeCap.round,
        );
        canvas.drawLine(
          Offset(w * 0.71, h * 0.47),
          Offset(w * 0.90, h * 0.30),
          outline,
        );
        break;

      case 'steamer':
        // 双层蒸锅 + 拱形盖 + 提手
        final lid = Path()
          ..moveTo(w * 0.20, h * 0.42)
          ..quadraticBezierTo(cx, h * 0.18, w * 0.80, h * 0.42)
          ..close();
        canvas.drawPath(lid, Paint()..color = cream);
        canvas.drawPath(lid, outline);
        canvas.drawCircle(
          Offset(cx, h * 0.22),
          2.6,
          Paint()..color = celadonLight,
        );
        final body = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.20, h * 0.42, w * 0.60, h * 0.44),
          const Radius.circular(5),
        );
        canvas.drawRRect(body, Paint()..color = celadon);
        canvas.drawRRect(body, outline);
        // 中层分隔腰线
        canvas.drawLine(
          Offset(w * 0.20, h * 0.63),
          Offset(w * 0.80, h * 0.63),
          outline,
        );
        // 左右锅耳
        canvas.drawLine(
          Offset(w * 0.11, h * 0.56),
          Offset(w * 0.20, h * 0.56),
          outline..strokeWidth = 2.0,
        );
        canvas.drawLine(
          Offset(w * 0.80, h * 0.56),
          Offset(w * 0.89, h * 0.56),
          outline..strokeWidth = 2.0,
        );
        break;

      case 'rice_cooker':
        // 圆润现代电饭锅 + 锅盖提手 + 前置数显屏
        final lid = Path()
          ..moveTo(w * 0.22, h * 0.38)
          ..quadraticBezierTo(cx, h * 0.20, w * 0.78, h * 0.38)
          ..close();
        canvas.drawPath(lid, Paint()..color = cream);
        canvas.drawPath(lid, outline);
        canvas.drawLine(
          Offset(cx - 4, h * 0.22),
          Offset(cx + 4, h * 0.22),
          Paint()
            ..color = celadon
            ..strokeWidth = 2.6
            ..strokeCap = StrokeCap.round,
        );
        final pot = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.20, h * 0.38, w * 0.60, h * 0.48),
          const Radius.circular(8),
        );
        canvas.drawRRect(pot, Paint()..color = celadonLight);
        canvas.drawRRect(pot, outline);
        final display = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.34, h * 0.54, w * 0.32, h * 0.16),
          const Radius.circular(3),
        );
        canvas.drawRRect(display, Paint()..color = strokeCol);
        canvas.drawCircle(
          Offset(cx, h * 0.62),
          1.8,
          Paint()
            ..color = expired
                ? const Color(0xFFFF5252)
                : active
                ? const Color(0xFFFFB74D)
                : cream,
        );
        break;

      case 'oven':
        // 嵌入式烤箱 + 视窗 + 旋钮
        final box = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.16, h * 0.20, w * 0.68, h * 0.66),
          const Radius.circular(6),
        );
        canvas.drawRRect(box, Paint()..color = celadon);
        canvas.drawRRect(box, outline);
        for (final dx in [-0.14, 0.0, 0.14]) {
          canvas.drawCircle(
            Offset(cx + w * dx, h * 0.30),
            1.7,
            Paint()..color = cream,
          );
        }
        final window = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.24, h * 0.40, w * 0.52, h * 0.36),
          const Radius.circular(4),
        );
        canvas.drawRRect(
          window,
          Paint()
            ..color = active || expired
                ? const Color(0xFFE88B4D).withValues(alpha: 0.72)
                : strokeCol,
        );
        canvas.drawRRect(window, outline);
        break;

      case 'microwave':
        // 微波炉 + 炉门窗 + 旋钮面板
        final mw = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.12, h * 0.28, w * 0.76, h * 0.54),
          const Radius.circular(6),
        );
        canvas.drawRRect(mw, Paint()..color = celadonLight);
        canvas.drawRRect(mw, outline);
        final door = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.18, h * 0.36, w * 0.44, h * 0.38),
          const Radius.circular(3.5),
        );
        canvas.drawRRect(
          door,
          Paint()
            ..color = active || expired
                ? const Color(0xFFE8A45C).withValues(alpha: 0.68)
                : strokeCol,
        );
        canvas.drawCircle(
          Offset(w * 0.75, h * 0.48),
          2.2,
          Paint()..color = cream,
        );
        canvas.drawCircle(
          Offset(w * 0.75, h * 0.64),
          2.2,
          Paint()..color = cream,
        );
        break;

      case 'stockpot':
        // 深汤锅 + 盖
        final pot = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.22, h * 0.36, w * 0.56, h * 0.50),
          const Radius.circular(6),
        );
        canvas.drawRRect(pot, Paint()..color = celadon);
        canvas.drawRRect(pot, outline);
        canvas.drawLine(
          Offset(w * 0.18, h * 0.36),
          Offset(w * 0.82, h * 0.36),
          outline..strokeWidth = 1.8,
        );
        canvas.drawArc(
          Rect.fromCenter(center: Offset(cx, h * 0.34), width: 10, height: 8),
          math.pi,
          math.pi,
          false,
          outline..strokeWidth = 1.5,
        );
        break;

      case 'cook':
      case 'board':
      case 'prep':
      case 'sink':
      default:
        // 原木菜板 + 厨刀 + 鲜绿葱段（致敬网页端经典视觉！）
        final board = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.16, h * 0.24, w * 0.68, h * 0.62),
          const Radius.circular(6),
        );
        canvas.drawRRect(board, Paint()..color = wood);
        canvas.drawRRect(
          board,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.3
            ..color = woodDark,
        );
        // 白色斜放厨刀
        final blade = Path()
          ..moveTo(w * 0.32, h * 0.44)
          ..lineTo(w * 0.58, h * 0.22)
          ..lineTo(w * 0.68, h * 0.33)
          ..lineTo(w * 0.45, h * 0.56)
          ..close();
        canvas.drawPath(blade, Paint()..color = cream);
        canvas.drawPath(blade, outline);
        canvas.drawLine(
          Offset(w * 0.61, h * 0.27),
          Offset(w * 0.72, h * 0.16),
          Paint()
            ..color = celadon
            ..strokeWidth = 3.2
            ..strokeCap = StrokeCap.round,
        );
        // 两片鲜绿葱花点缀
        final herbPaint = Paint()..color = const Color(0xFF5FA26B);
        canvas.drawCircle(Offset(w * 0.64, h * 0.66), 3.2, herbPaint);
        canvas.drawCircle(Offset(w * 0.54, h * 0.74), 2.7, herbPaint);
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _CookwareLogoPainter old) =>
      old.kind != kind ||
      old.active != active ||
      old.expired != expired ||
      old.isDark != isDark ||
      old.accent != accent;
}
