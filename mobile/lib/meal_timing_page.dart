import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show compute;
import 'package:material_ui/material_ui.dart';

import 'cook_assignments.dart';
import 'cooking_session.dart';
import 'cooking_step_list.dart';
import 'crew_roster.dart';
import 'kitchen_equipment.dart';
import 'kitchen_notes.dart';
import 'kitchen_store.dart';
import 'meal_assistant_sheet.dart';
import 'meal_config_pages.dart';
import 'meal_planner.dart';
import 'menu_adjustments.dart';
import 'model_connection.dart';
import 'recipe_cover.dart' show RecipeThumbnail;
import 'serving_plan.dart';
import 'step_title_formatter.dart';
import 'table_cooking.dart';
import 'wechef_atmosphere.dart';
import 'wechef_theme.dart';

/// 从自然语言需求中识别明确的开饭时间（相对时长或具体时刻）。
/// 仅在用户尚未手动设定预约时间时作为预填参考；任何手动修改都优先于识别结果。
DateTime? parseRequestedServeTime(String request, DateTime now) {
  final text = request.replaceAll(RegExp(r'\s+'), '');
  if (text.isEmpty) return null;

  // 1. 相对时间：例如 “半小时后开饭” / “45分钟后上桌” / “两个小时后开饭”
  if (RegExp(r'半小时(?:之?内|后|上桌|开饭)').hasMatch(text)) {
    return now.add(const Duration(minutes: 30));
  }
  final relMin = RegExp(r'(\d{1,3})\s*分钟(?:之?内|后|上桌|开饭)').firstMatch(text);
  if (relMin != null) {
    final value = int.tryParse(relMin.group(1)!);
    if (value != null && value >= 5 && value <= 480) {
      return now.add(Duration(minutes: value));
    }
  }
  final relHour = RegExp(
    r'([0-9一二两三四五六七八]|1[0-2])个?小时(?:之?内|后|上桌|开饭)',
  ).firstMatch(text);
  if (relHour != null) {
    final hours = _parseChineseSmallInt(relHour.group(1)!);
    if (hours != null && hours >= 1 && hours <= 12) {
      return now.add(Duration(hours: hours));
    }
  }

  // 2. 明确钟点：例如 “晚上七点开饭” / “今晚19:30” / “明天中午12点” / “18点半开饭”
  final clockMatch = RegExp(
    r'(明天|明日|后天|今晚|今天|今日)?(早上|早晨|清晨|上午|中午|下午|傍晚|晚上|晚间)?'
    r'(?<h>\d{1,2}|十[一二]?|[一二两三四五六七八九])'
    r'(?:(?::|：)(?<colonM>\d{2})|点(?<dotM>半|\d{1,2}分?)?)'
    r'(?=(?:开饭|上桌|吃|左右|前|$|[，,。；;！!]))',
  ).firstMatch(text);
  if (clockMatch == null) return null;

  final dayWord = clockMatch.group(1) ?? '';
  final periodWord = clockMatch.group(2) ?? '';
  final rawHour = _parseChineseSmallInt(clockMatch.namedGroup('h')!);
  if (rawHour == null || rawHour < 0 || rawHour > 23) return null;

  var minute = 0;
  final colonM = clockMatch.namedGroup('colonM');
  final dotM = clockMatch.namedGroup('dotM');
  if (colonM != null) {
    minute = int.tryParse(colonM) ?? 0;
  } else if (dotM != null && dotM.isNotEmpty) {
    if (dotM == '半') {
      minute = 30;
    } else {
      minute = int.tryParse(dotM.replaceAll('分', '')) ?? 0;
    }
  }
  if (minute < 0 || minute > 59) return null;

  var hour = rawHour;
  if (periodWord.isNotEmpty) {
    if (const {'下午', '傍晚', '晚上', '晚间'}.contains(periodWord) &&
        hour >= 1 &&
        hour <= 11) {
      hour += 12;
    } else if (periodWord == '中午' && hour >= 1 && hour <= 3) {
      hour += 12;
    }
  } else if (dayWord == '今晚' && hour >= 1 && hour <= 11) {
    hour += 12;
  }

  var dayOffset = 0;
  if (dayWord == '明天' || dayWord == '明日') {
    dayOffset = 1;
  } else if (dayWord == '后天') {
    dayOffset = 2;
  }

  var candidate = DateTime(
    now.year,
    now.month,
    now.day + dayOffset,
    hour,
    minute,
  );
  // 未显式指定日期且该时刻已过：
  // - 凌晨 00:00–05:59 在晚间说出时自动跨午夜到次日；
  // - 1–11 点在午后说出且加 12 小时仍在未来时按晚间理解。
  if (dayWord.isEmpty && periodWord.isEmpty && !candidate.isAfter(now)) {
    if (hour == 0 || (hour <= 5 && now.hour >= 18)) {
      candidate = DateTime(now.year, now.month, now.day + 1, hour, minute);
    } else if (hour <= 11 && now.hour >= 12) {
      final pm = DateTime(now.year, now.month, now.day, hour + 12, minute);
      if (pm.isAfter(now)) candidate = pm;
    }
  }
  return candidate;
}

int? _parseChineseSmallInt(String raw) {
  final direct = int.tryParse(raw);
  if (direct != null) return direct;
  const map = {
    '零': 0,
    '一': 1,
    '二': 2,
    '两': 2,
    '三': 3,
    '四': 4,
    '五': 5,
    '六': 6,
    '七': 7,
    '八': 8,
    '九': 9,
    '十': 10,
    '十一': 11,
    '十二': 12,
  };
  return map[raw];
}

String formatMealDateTime(DateTime value, DateTime now) {
  final today = DateUtils.dateOnly(now);
  final target = DateUtils.dateOnly(value);
  final diff = target.difference(today).inDays;
  final clock =
      '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
  if (diff == 0) return clock;
  if (diff == 1) return '明天 $clock';
  if (diff == 2) return '后天 $clock';
  return '${value.month}月${value.day}日 $clock';
}

String formatClockOnly(DateTime value) =>
    '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

/// 菜单初选、改菜和开饭安排共用同一时间基准。
/// 推荐阶段临时使用的 serveAt 不代表用户有预约。
ServingPlan planMealPreview(
  MealBrief brief,
  List<Dish> menu, {
  required DateTime availableFrom,
  required DateTime? scheduledAt,
  Set<String> prepared = const {},
  Map<String, int> portionBases = const {},
  Map<String, double>? portionFactors,
}) {
  if (scheduledAt == null) {
    return planTableStartingNow(
      brief,
      menu,
      availableFrom: availableFrom,
      prepared: prepared,
      portionBases: portionBases,
      portionFactors: portionFactors,
    );
  }
  // 过期的原始预约留给界面提示，试排只使用有效的未来时间。
  final target = scheduledAt.isAfter(availableFrom)
      ? scheduledAt
      : availableFrom.add(const Duration(minutes: 1));
  return planTableForServing(
    brief.copyWith(serveAt: target),
    menu,
    availableFrom: availableFrom,
    prepared: prepared,
    portionBases: portionBases,
    portionFactors: portionFactors,
  );
}

/// 任务 08：重构后的「开饭安排与时间确认」页。
///
/// 位于整桌方案与人员分工之后、正式进入跟做之前。
/// 两种清晰模式：
/// - 「现在开始」：以真实排程得出预计制作时长与预计开饭时间，不强制预约；
/// - 「预约开饭」：用户选择目标日期与时间，真实反向排程得出建议开工与预计完成时间。
class MealTimingPage extends StatefulWidget {
  const MealTimingPage({
    super.key,
    required this.brief,
    required this.candidates,
    required this.menu,
    required this.crew,
    required this.equipment,
    required this.onOpenTimeline,
    this.modelReason,
    this.initialPlan,
    this.initialScheduled = false,
    this.detectedServeAt,
    this.analyze = false,
    this.clock,
  });

  final MealBrief brief;
  final List<Dish> candidates;
  final List<Dish> menu;
  final List<CookMember> crew;
  final KitchenEquipment equipment;
  final void Function(
    BuildContext context, {
    required ServingPlan plan,
    required MealBrief brief,
    required List<Dish> menu,
    required Map<String, double> portionFactors,
    required Set<String> prepared,
    required int? preparedAt,
    required Map<int, String> cookNames,
    required List<Map<String, Object?>> cookMembers,
    String? initialStep,
  })
  onOpenTimeline;
  final String? modelReason;
  final ({ServingPlan plan, DateTime checkedAt})? initialPlan;
  final bool initialScheduled;
  final DateTime? detectedServeAt;
  final bool analyze;
  final DateTime Function()? clock;

  @override
  State<MealTimingPage> createState() => _MealTimingPageState();
}

class _MealTimingPageState extends State<MealTimingPage> {
  late List<Dish> _menu = List<Dish>.of(widget.menu);
  late List<CookMember> _crew = List<CookMember>.of(widget.crew);
  late KitchenEquipment _equipment = widget.equipment;
  late bool _scheduled = widget.initialScheduled || widget.detectedServeAt != null;
  late bool _fromDetectedTime =
      widget.detectedServeAt != null && !widget.initialScheduled;
  late DateTime _targetServeAt = _initialTarget();
  late MealBrief _brief = widget.brief;
  late Map<String, double> _portionFactors = _calculatePortions(_menu);
  var _prepared = <String>{};
  int? _preparedAt;
  final _purchased = <String>{};

  late ServingPlan _serving;
  late TableCooking _previewGraph;
  late DateTime _now = _currentNow();
  Future<List<MenuAdjustment>>? _adjustments;
  Future<String?>? _advice;
  Timer? _clockPulse;
  bool _starting = false;

  DateTime _currentNow() => (widget.clock ?? DateTime.now)();

  DateTime _initialTarget() {
    if (widget.detectedServeAt != null) return widget.detectedServeAt!;
    if (widget.initialScheduled) return widget.brief.serveAt;
    final now = _currentNow();
    final rounded = DateTime.fromMillisecondsSinceEpoch(
      ((now.millisecondsSinceEpoch + minuteMs - 1) ~/ minuteMs) * minuteMs,
    );
    return rounded.add(const Duration(minutes: 90));
  }

  Map<int, String> get _cookNames => CrewRoster.laneNames(_crew);

  List<Map<String, Object?>> get _cookSnapshot => CrewRoster.mealSnapshot(_crew);

  bool get _isManualSplit => _brief.dishOwners.isNotEmpty && _crew.length >= 2;

  bool get _targetInPast => _scheduled && !_targetServeAt.isAfter(_now);

  @override
  void initState() {
    super.initState();
    _syncBriefFromCrewAndEquipment();
    _refreshPlan();
    if (widget.analyze && _serving.steps.isNotEmpty) {
      _advice = _analyzePlan();
    }
    final isTestBinding = WidgetsBinding.instance.runtimeType
        .toString()
        .contains('Test');
    if (!isTestBinding) {
      _clockPulse = Timer.periodic(const Duration(seconds: 20), (_) {
        if (!mounted) return;
        final current = _currentNow();
        if (current.minute != _now.minute || current.hour != _now.hour) {
          setState(() {
            _now = current;
            _refreshPlan(clearAdvice: false);
          });
        }
      });
    }
  }

  @override
  void dispose() {
    _clockPulse?.cancel();
    super.dispose();
  }

  void _syncBriefFromCrewAndEquipment({List<CookMember>? previousCrew}) {
    final cookCount = math.max(1, _crew.length);
    final reconciledOwners = _brief.dishOwners.isEmpty || cookCount < 2
        ? const <String, int>{}
        : CrewRoster.reconcileDishOwners(
            previousOwners: _brief.dishOwners,
            menu: _menu,
            cookCount: cookCount,
            previousCrew: previousCrew,
            nextCrew: previousCrew != null ? _crew : null,
            autoFillMissing: true,
          );
    _brief = MealBrief(
      scene: _brief.scene,
      people: _brief.people,
      count: _menu.length,
      dishOwners: reconciledOwners,
      serveAt: _targetServeAt,
      request: _brief.request,
      avoid: _brief.avoid,
      cooks: cookCount,
      burners: _equipment.burners,
      hasWok: _equipment.wok,
      hasSteamer: _equipment.steamer,
      hasRiceCooker: _equipment.riceCooker,
      hasOven: _equipment.oven,
      hasMicrowave: _equipment.microwave,
      toolQuantities: _equipment.toolQuantities,
      cookSkills: CrewRoster.laneSkills(_crew),
      inventory: _brief.inventory,
      locked: _brief.locked,
      favorites: _brief.favorites,
      lessLiked: _brief.lessLiked,
      cookingHistory: _brief.cookingHistory,
      completedRecipeCounts: _brief.completedRecipeCounts,
      goal: _brief.goal,
      skill: _brief.skill,
      savedTaste: _brief.savedTaste,
      historyTastes: _brief.historyTastes,
      recentSuggestions: _brief.recentSuggestions,
      intent: _brief.intent,
    );
  }

  Map<String, double> _calculatePortions(
    List<Dish> menu, {
    Map<String, double> fixed = const {},
  }) => mealPortionFactors(
    menu,
    _brief.people,
    portionBases: kitchen.recipePortionBases,
    fixedFactors: fixed,
  );

  void _replaceMenu(List<Dish> next) {
    _portionFactors = _calculatePortions(
      next,
      fixed: {
        for (final dish in next)
          if (_portionFactors.containsKey(dish.id) &&
              (_prepared.contains('${dish.id}-0') || _purchased.isNotEmpty))
            dish.id: _portionFactors[dish.id]!,
      },
    );
    _menu = List<Dish>.of(next);
    _syncBriefFromCrewAndEquipment();
  }

  void _refreshPlan({bool clearAdvice = true}) {
    if (clearAdvice) _advice = null;
    _now = _currentNow();
    _syncBriefFromCrewAndEquipment();

    final availableFrom = _now;
    _serving = planMealPreview(
      _brief,
      _menu,
      availableFrom: availableFrom,
      scheduledAt: _scheduled ? _targetServeAt : null,
      prepared: _prepared,
      portionBases: kitchen.recipePortionBases,
      portionFactors: _portionFactors,
    );
    _brief = _brief.copyWith(serveAt: _serving.target);
    _previewGraph = buildTableCooking(
      _brief,
      _menu,
      _prepared,
      portionBases: kitchen.recipePortionBases,
      portionFactors: _portionFactors,
    );

    final needsRecovery =
        _scheduled && (_serving.status != ServingStatus.feasible || _targetInPast);
    _adjustments = !needsRecovery
        ? null
        : compute(tableAdjustments, (
            (
              brief: _brief,
              menu: List.of(_menu),
              candidates: widget.candidates,
              availableFrom: availableFrom,
              prepared: Set.of(_prepared),
              baseline: _serving,
            ),
            kitchen.recipePortionBases,
            _portionFactors,
          ));
  }

  Future<String?> _analyzePlan() async {
    final plan = _serving;
    final payload = <String, Object>{
      'timing': {
        'start': plan.begin.toIso8601String(),
        'target': plan.target.toIso8601String(),
        'ready': plan.readyAt.toIso8601String(),
        'status': plan.status.name,
        'late_minutes': plan.lateMinutes,
        'bottleneck': plan.bottleneck,
        'total_steps': plan.steps.length,
        'resources': _brief.resources,
      },
      'steps': [
        for (final step in plan.steps.take(60))
          {
            'dish': step.dish,
            'task': step.title,
            'from_minute': step.start,
            'to_minute': step.end,
            'resources': step.resources,
          },
      ],
    };
    try {
      final connection = await ModelConnection.current();
      final response = await connection.request(
        '/demo/plan/analyze',
        body: payload,
      );
      final advice = response['advice'];
      if (response['source'] != 'deepseek' ||
          advice is! String ||
          advice.trim().isEmpty) {
        return null;
      }
      return advice;
    } on Object {
      return null;
    }
  }

  Future<void> _pickReservedDateTime() async {
    final now = _currentNow();
    final initial = _targetServeAt.isAfter(now)
        ? _targetServeAt
        : now.add(const Duration(minutes: 60));
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365)),
      helpText: '选择希望开饭日期',
      cancelText: '取消',
      confirmText: '下一步',
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
      helpText: '选择希望开饭时间',
      cancelText: '取消',
      confirmText: '确定',
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (time == null || !mounted) return;
    setState(() {
      _scheduled = true;
      _fromDetectedTime = false;
      _targetServeAt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
      _refreshPlan();
    });
  }

  void _setQuickReserve(DateTime next) {
    setState(() {
      _scheduled = true;
      _fromDetectedTime = false;
      _targetServeAt = next;
      _refreshPlan();
    });
  }

  Future<void> _editCrew() async {
    final picked = await Navigator.of(context).push<List<CookMember>>(
      MaterialPageRoute(
        builder: (_) => CrewManagementPage(
          initialSelectedIds: _crew.map((m) => m.id).toList(),
        ),
      ),
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    setState(() {
      _crew = picked;
      _equipment = _equipment.copyWith(
        cooks: _crew.length,
        cookTiers: CrewRoster.laneTiers(_crew),
      );
      _refreshPlan();
    });
  }

  Future<void> _editEquipment() async {
    final picked = await Navigator.of(context).push<KitchenEquipment>(
      MaterialPageRoute(
        builder: (_) => MealEquipmentPage(initial: _equipment),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _equipment = picked.copyWith(
        cooks: _crew.length,
        cookTiers: CrewRoster.laneTiers(_crew),
      );
      _refreshPlan();
    });
  }

  void _setAssignmentMode(bool manual) {
    if (_crew.length < 2) return;
    setState(() {
      if (manual) {
        final owners = CrewRoster.reconcileDishOwners(
          previousOwners: _brief.dishOwners,
          menu: _menu,
          cookCount: _crew.length,
          autoFillMissing: true,
        );
        _brief = _brief.copyWith(dishOwners: owners);
      } else {
        _brief = _brief.copyWith(dishOwners: const {});
      }
      _refreshPlan();
    });
  }

  Future<void> _applyAdjustment(MenuAdjustment option) async {
    if (option.kind == AdjustmentKind.preparation) {
      final tasks = mealTasks(_menu).where(
        (task) =>
            option.prepared.contains(task.id) && !_prepared.contains(task.id),
      );
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('这些备菜都完成了吗？'),
          content: Text(
            tasks
                .map((task) => '${task.dish} · ${formatStepTitle(task.recipe.title)}')
                .join('\n'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('还没做完'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('确认已完成'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      _preparedAt = _currentNow().millisecondsSinceEpoch;
    }
    setState(() {
      _prepared = Set.of(option.prepared);
      _replaceMenu(option.menu);
      _refreshPlan();
    });
  }

  Future<void> _swapDish(int index, {bool methodOnly = false}) async {
    final current = _menu[index];
    final options = widget.candidates
        .where(
          (dish) =>
              dish != current &&
              (!methodOnly || dish.family == current.family) &&
              !_menu.any(
                (other) => other != current && other.family == dish.family,
              ),
        )
        .toList();
    final choice = await showModalBottomSheet<Dish>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text(
                methodOnly ? '换一种做法' : '换一道菜',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            if (options.isEmpty)
              const ListTile(title: Text('当前条件下没有可替换的候选菜。')),
            for (final item in options.take(30))
              ListTile(
                leading: RecipeThumbnail(dish: item),
                title: Text(item.name),
                subtitle: Text(
                  '${item.family == current.family ? '同食材 · 换做法' : item.category} · 约 ${item.estimatedMinutes} 分钟',
                ),
                onTap: () => Navigator.pop(sheet, item),
              ),
          ],
        ),
      ),
    );
    if (choice != null && mounted) {
      setState(() {
        _replaceMenu(List.of(_menu)..[index] = choice);
        _refreshPlan();
      });
    }
  }

  Future<void> _openAssistant() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.82,
        child: MealAssistantSheet(
          brief: _brief,
          menu: List.of(_menu),
          prepared: Set.of(_prepared),
          cookNames: _cookNames,
          availableFrom: _currentNow(),
          onChanged: (brief, menu, cookNames) {
            if (!mounted) return;
            setState(() {
              // 同步人数或改名到当餐人员快照
              var nextCrew = List<CookMember>.of(_crew);
              if (brief.cooks != nextCrew.length) {
                nextCrew = CrewRoster.matchCount(
                  nextCrew,
                  CrewRoster.savedRoster(),
                  brief.cooks,
                );
              }
              nextCrew = [
                for (var i = 0; i < nextCrew.length; i++)
                  nextCrew[i].copyWith(name: cookNames[i + 1] ?? nextCrew[i].name),
              ];
              _crew = nextCrew;
              _equipment = _equipment.copyWith(
                cooks: brief.cooks,
                burners: brief.burners,
                wok: brief.hasWok,
                steamer: brief.hasSteamer,
                riceCooker: brief.hasRiceCooker,
                oven: brief.hasOven,
                microwave: brief.hasMicrowave,
                wokCount: brief.toolQuantities['wok'] ?? _equipment.wokCount,
                steamerCount:
                    brief.toolQuantities['steamer'] ?? _equipment.steamerCount,
                riceCookerCount:
                    brief.toolQuantities['rice_cooker'] ??
                    _equipment.riceCookerCount,
                ovenCount: brief.toolQuantities['oven'] ?? _equipment.ovenCount,
                microwaveCount:
                    brief.toolQuantities['microwave'] ??
                    _equipment.microwaveCount,
                cookTiers: CrewRoster.laneTiers(_crew),
              );
              if (_scheduled) {
                _targetServeAt = brief.serveAt;
                _fromDetectedTime = false;
              }
              _brief = brief;
              _replaceMenu(menu);
              _refreshPlan();
            });
          },
        ),
      ),
    );
  }

  Future<void> _openTimeline([String? stepId]) async {
    setState(() => _refreshPlan(clearAdvice: false));
    await kitchen.upsert('planned', {
      'id': newKitchenId(),
      'title': '${_brief.scene} · ${_menu.length} 道',
      'date': _currentNow().toIso8601String(),
      'dish_ids': _menu.map((dish) => dish.id).toList(),
      'cook_names': {
        for (final entry in _cookNames.entries) '${entry.key}': entry.value,
      },
    });
    if (!mounted) return;
    widget.onOpenTimeline(
      context,
      plan: _serving,
      brief: _brief,
      menu: List.of(_menu),
      portionFactors: Map.of(_portionFactors),
      prepared: Set.of(_prepared),
      preparedAt: _preparedAt,
      cookNames: _cookNames,
      cookMembers: _cookSnapshot,
      initialStep: stepId,
    );
  }

  Future<void> _startCooking({bool acceptDelay = false}) async {
    if (_starting) return;
    final previousMinute = _now.millisecondsSinceEpoch ~/ minuteMs;
    final wasReadyOnTime =
        !_targetInPast &&
        _serving.status == ServingStatus.feasible &&
        _serving.lateMinutes == 0;
    final currentMinute = _currentNow().millisecondsSinceEpoch ~/ minuteMs;
    final crossedMinute = currentMinute != previousMinute;
    setState(() => _refreshPlan(clearAdvice: false));
    if (_scheduled && _targetInPast && !acceptDelay) {
      showWcToast(context, '预约时间已过，请调整时间或切换为「现在开始」');
      return;
    }
    if (_scheduled &&
        crossedMinute &&
        wasReadyOnTime &&
        !acceptDelay &&
        (_serving.status != ServingStatus.feasible || _serving.lateMinutes > 0)) {
      showWcToast(context, '时间已推进，已按最新时刻刷新排程，请确认后再开始');
      return;
    }
    if (_scheduled &&
        !acceptDelay &&
        (_serving.status != ServingStatus.feasible || _serving.lateMinutes > 0)) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (dialog) {
          final p = WcPalette.of(dialog);
          return AlertDialog(
            title: Text('确认按当前排程开始？', style: Wc.serifTitle(p.ink, size: 20)),
            content: Text(
              [
                _statusHeadline(),
                '预计完成时间：${formatMealDateTime(_serving.readyAt, _now)}',
                if (_serving.freshness.isNotEmpty) ..._serving.freshness,
              ].join('\n'),
              style: TextStyle(
                fontFamily: Wc.fontSans,
                fontSize: 14,
                height: 1.5,
                color: p.inkSoft,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('继续调整'),
              ),
              FilledButton(
                key: const ValueKey('timing-accept-delay-confirm'),
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text('接受延迟并开始'),
              ),
            ],
          );
        },
      );
      if (ok != true || !mounted) return;
    }

    setState(() => _starting = true);
    try {
      await openCooking(
        context,
        brief: _brief,
        menu: List.of(_menu),
        portionFactors: Map.of(_portionFactors),
        prepared: Set.of(_prepared),
        preparedAt: _preparedAt,
        cookSkills: _brief.cookSkills,
        preview: _serving.steps,
        previewBegin: _serving.begin,
        cookNames: _cookNames,
        cookMembers: _cookSnapshot,
        clock: widget.clock,
      );
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  String _statusHeadline() {
    if (!_scheduled) {
      return '现在开工 · 预计 ${formatMealDateTime(_serving.readyAt, _now)} 上桌';
    }
    if (_targetInPast) {
      return '所选预约时间已过，请重新选择或切换为「现在开始」';
    }
    return switch (_serving.status) {
      ServingStatus.feasible => '预计可按时上桌，各菜满足出菜窗口',
      ServingStatus.infeasible =>
        '当前条件下无法按时上桌（预计晚 ${_serving.lateMinutes} 分钟）',
      ServingStatus.unresolved =>
        _serving.lateMinutes > 0
            ? '本轮排程比目标晚 ${_serving.lateMinutes} 分钟（暂未找到更短可行解）'
            : '能按时完成，部分菜品出锅偏早',
    };
  }

  List<String> _realParallelPairs() {
    final pairs = <String>[];
    final seen = <String>{};
    final steps = _serving.steps;
    for (var i = 0; i < steps.length && pairs.length < 3; i++) {
      final a = steps[i];
      for (var j = i + 1; j < steps.length && pairs.length < 3; j++) {
        final b = steps[j];
        if (a.dish == b.dish) continue;
        if (a.start < b.end && b.start < a.end) {
          final key = [a.dish, b.dish]..sort();
          if (!seen.add(key.join('|'))) continue;
          final overlap = formatClockOnly(
            _serving.begin.add(Duration(minutes: math.max(a.start, b.start))),
          );
          pairs.add(
            '$overlap · ${a.dish}（${formatStepTitle(a.title)}）与 ${b.dish}（${formatStepTitle(b.title)}）',
          );
        }
      }
    }
    return pairs;
  }

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final shopping = shoppingAmounts(
      _menu,
      _brief.people,
      portionBases: kitchen.recipePortionBases,
      portionFactors: _portionFactors,
    );
    final parallelPairs = _realParallelPairs();
    final isFeasible =
        !_scheduled || (!_targetInPast && _serving.status == ServingStatus.feasible);
    final statusColor = isFeasible
        ? p.success
        : (_serving.status == ServingStatus.unresolved ? p.warm : p.danger);

    final quickSlots = <(String, DateTime)>[
      ('+1 小时', _now.add(const Duration(hours: 1))),
      ('+2 小时', _now.add(const Duration(hours: 2))),
      ..._smartClockPresets(_now),
    ];

    return WechefAtmosphereBackdrop(
      isNight: p.isDark,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          title: Text('开饭安排', style: Wc.serifTitle(p.ink, size: 20)),
          actions: [
            TextButton.icon(
              key: const Key('meal-assistant-button'),
              onPressed: _openAssistant,
              icon: Icon(Icons.auto_awesome_outlined, size: 16, color: p.accent),
              label: Text(
                'AI 助手',
                style: TextStyle(
                  fontFamily: Wc.fontSans,
                  fontWeight: FontWeight.w700,
                  color: p.accent,
                ),
              ),
            ),
            const SizedBox(width: 6),
          ],
        ),
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 28),
              children: [
                // ========== 1. Wechef 品牌时间确认舞台（现在开始 / 预约开饭） ==========
                WcCard(
                  radius: Wc.radiusLg,
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      WcLiquidSegmented(
                        key: const ValueKey('timing-mode-segmented'),
                        options: const ['现在开始', '预约开饭'],
                        index: _scheduled ? 1 : 0,
                        height: 40,
                        radius: 22,
                        accentActiveText: true,
                        onChanged: (i) {
                          setState(() {
                            _scheduled = i == 1;
                            if (_scheduled && !_targetServeAt.isAfter(_now)) {
                              _targetServeAt = _now.add(
                                Duration(
                                  minutes: math.max(60, _serving.minutes + 15),
                                ),
                              );
                            }
                            _refreshPlan();
                          });
                        },
                      ),
                      const SizedBox(height: 18),

                      // 核心时刻主焦区（柔和瓷光圆晕 + 清晰双时序表达）
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _scheduled ? '预计完成时间' : '预计开饭时间',
                                  style: Wc.microEyebrow(p.inkSoft),
                                ),
                                const SizedBox(height: 4),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    formatMealDateTime(_serving.readyAt, _now),
                                    key: const ValueKey('timing-ready-clock'),
                                    style: Wc.heroClock(
                                      isFeasible ? p.ink : statusColor,
                                      size: 40,
                                    ).copyWith(fontWeight: FontWeight.w400),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Container(
                                      width: 7,
                                      height: 7,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: statusColor,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        _statusHeadline(),
                                        key: const ValueKey('timing-status-text'),
                                        style: TextStyle(
                                          fontFamily: Wc.fontSans,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: statusColor,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          // 真实排程制作时长徽环
                          Container(
                            width: 82,
                            height: 82,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(
                                colors: [
                                  (isFeasible ? p.warm : statusColor).withValues(
                                    alpha: p.isDark ? 0.24 : 0.16,
                                  ),
                                  p.subtle,
                                ],
                              ),
                              border: Border.all(
                                color: (isFeasible ? p.warm : statusColor)
                                    .withValues(alpha: 0.35),
                                width: 1.2,
                              ),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  '${_serving.minutes}',
                                  key: const ValueKey('timing-duration-minutes'),
                                  style: TextStyle(
                                    fontFamily: Wc.fontSans,
                                    fontSize: 22,
                                    fontWeight: FontWeight.w700,
                                    color: p.ink,
                                    height: 1.05,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                Text(
                                  '分钟制作',
                                  style: TextStyle(
                                    fontFamily: Wc.fontSans,
                                    fontSize: 10.5,
                                    color: p.inkSoft,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 16),
                      Divider(height: 1, color: p.line),
                      const SizedBox(height: 14),

                      // 关键时间指标行（根据模式展示精确时间语义）
                      if (!_scheduled)
                        Row(
                          children: [
                            Expanded(
                              child: _TimeMetric(
                                label: '当前时间',
                                value: formatClockOnly(_now),
                              ),
                            ),
                            Expanded(
                              child: _TimeMetric(
                                label: '预计制作',
                                value: '约 ${_serving.minutes} 分钟',
                              ),
                            ),
                            Expanded(
                              child: _TimeMetric(
                                label: '预计开饭',
                                value: formatMealDateTime(
                                  _serving.readyAt,
                                  _now,
                                ),
                                highlight: true,
                              ),
                            ),
                          ],
                        )
                      else ...[
                        Row(
                          children: [
                            Expanded(
                              child: _TimeMetric(
                                label: '希望开饭',
                                value: formatMealDateTime(_targetServeAt, _now),
                                highlight: true,
                              ),
                            ),
                            Expanded(
                              child: _TimeMetric(
                                label: '建议开始',
                                value: formatMealDateTime(_serving.begin, _now),
                              ),
                            ),
                            Expanded(
                              child: _TimeMetric(
                                label: '预计完成',
                                value: formatMealDateTime(
                                  _serving.readyAt,
                                  _now,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        if (_fromDetectedTime)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(
                              '已按你的需求描述预填预约时间，可随时修改',
                              style: TextStyle(
                                fontFamily: Wc.fontSans,
                                fontSize: 12,
                                color: p.accent,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        OutlinedButton.icon(
                          key: const ValueKey('timing-pick-datetime'),
                          onPressed: _pickReservedDateTime,
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(44),
                          ),
                          icon: Icon(
                            Icons.calendar_month_outlined,
                            size: 18,
                            color: p.accent,
                          ),
                          label: Text(
                            '修改预约时间 · ${_targetServeAt.month}月${_targetServeAt.day}日 ${formatClockOnly(_targetServeAt)}',
                          ),
                        ),
                        const SizedBox(height: 10),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final (label, dt) in quickSlots)
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: ActionChip(
                                    label: Text(
                                      label,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    onPressed: () => _setQuickReserve(dt),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                // ========== 2. 无法按时完成时的真实诊断与可行恢复建议 ==========
                if (_scheduled &&
                    (_targetInPast ||
                        _serving.status != ServingStatus.feasible)) ...[
                  const SizedBox(height: 12),
                  WcCard(
                    radius: Wc.radius,
                    borderColor: statusColor.withValues(alpha: 0.35),
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          _targetInPast
                              ? '预约时间已过'
                              : _serving.status == ServingStatus.infeasible
                              ? '时间较紧，当前配置无法准点'
                              : '暂未找到更早的准点方案',
                          style: TextStyle(
                            fontFamily: Wc.fontSans,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: statusColor,
                          ),
                        ),
                        if (_serving.bottleneck.isNotEmpty) ...[
                          const SizedBox(height: 5),
                          Text(
                            _serving.bottleneck,
                            style: TextStyle(
                              fontFamily: Wc.fontSans,
                              fontSize: 12.5,
                              height: 1.45,
                              color: p.inkSoft,
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (_serving.readyAt.isAfter(_now))
                              ActionChip(
                                key: const ValueKey('timing-shift-to-ready'),
                                avatar: Icon(
                                  Icons.schedule_rounded,
                                  size: 15,
                                  color: p.accent,
                                ),
                                label: Text(
                                  '顺延至 ${formatMealDateTime(_serving.readyAt, _now)}',
                                ),
                                onPressed: () =>
                                    _setQuickReserve(_serving.readyAt),
                              ),
                            ActionChip(
                              avatar: Icon(
                                Icons.people_outline_rounded,
                                size: 15,
                                color: p.accent,
                              ),
                              label: const Text('调整备餐人'),
                              onPressed: _editCrew,
                            ),
                            ActionChip(
                              avatar: Icon(
                                Icons.kitchen_outlined,
                                size: 15,
                                color: p.accent,
                              ),
                              label: const Text('调整厨具'),
                              onPressed: _editEquipment,
                            ),
                            if (!_targetInPast)
                              ActionChip(
                                key: const ValueKey('timing-accept-delay-chip'),
                                label: const Text('接受延迟并开始'),
                                onPressed: () =>
                                    _startCooking(acceptDelay: true),
                              ),
                          ],
                        ),
                        if (_adjustments != null) ...[
                          const SizedBox(height: 10),
                          _buildAdjustmentSuggestions(p),
                        ],
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 14),

                // ========== 3. 备餐人、厨具与分工快速联动条 ==========
                WcCard(
                  radius: Wc.radius,
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${_brief.scene} · ${_brief.people} 人用餐 · ${_menu.length} 道菜',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: Wc.fontSans,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: p.ink,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          WcTag(
                            CrewRoster.modeLabel(_crew.length),
                            positive: true,
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ActionChip(
                            key: const ValueKey('timing-edit-crew'),
                            avatar: Icon(
                              Icons.people_outline_rounded,
                              size: 16,
                              color: p.accent,
                            ),
                            label: Text('备餐：${CrewRoster.summaryNames(_crew)}'),
                            onPressed: _editCrew,
                          ),
                          ActionChip(
                            key: const ValueKey('timing-edit-equipment'),
                            avatar: Icon(
                              Icons.local_fire_department_outlined,
                              size: 16,
                              color: p.warm,
                            ),
                            label: Text(
                              '${_equipment.burners} 灶 · ${_equipment.wok ? _equipment.wokCount : 0} 炒锅',
                            ),
                            onPressed: _editEquipment,
                          ),
                        ],
                      ),
                      if (_crew.length >= 2) ...[
                        const SizedBox(height: 12),
                        WcLiquidSegmented(
                          key: const ValueKey('timing-split-mode'),
                          options: const ['智能分工', '自主分工'],
                          index: _isManualSplit ? 1 : 0,
                          height: 36,
                          radius: 18,
                          accentActiveText: true,
                          onChanged: (i) => _setAssignmentMode(i == 1),
                        ),
                      ],
                      if (parallelPairs.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        for (final pair in parallelPairs.take(2))
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              '可并行：$pair',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: Wc.fontSans,
                                fontSize: 12,
                                color: p.inkSoft,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                      ],
                      for (final note in _serving.freshness)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            note,
                            style: TextStyle(fontSize: 12.5, color: p.brass),
                          ),
                        ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // ========== 4. 人员分工或首三步预览（始终展示真实备餐人姓名） ==========
                if (_crew.length > 1)
                  CookAssignments(
                    preview: true,
                    cooks: _brief.resources['cook']!,
                    displayName: (lane) {
                      final idx = int.tryParse(lane.substring(4));
                      return (idx == null ? null : _cookNames[idx]) ?? lane;
                    },
                    openStep: _openTimeline,
                    jobs: [
                      for (final step in _serving.steps)
                        CookJob(
                          id: step.id,
                          dish: step.dish,
                          action: cookingAction(
                            step.title,
                            _previewGraph.instructions[step.id],
                          ),
                          status: '开工',
                          window: (
                            start:
                                _serving.begin.millisecondsSinceEpoch +
                                step.start * minuteMs,
                            end:
                                _serving.begin.millisecondsSinceEpoch +
                                step.end * minuteMs,
                            lanes: step.resources,
                          ),
                        ),
                    ],
                  )
                else
                  for (final (index, step) in _serving.steps.take(3).indexed)
                    CookingStepRow(
                      key: ValueKey('meal-preview-${step.id}'),
                      number: index + 1,
                      label: cookingStepLabels[index],
                      step: _timingStepSummary(step, _serving.begin, _cookNames),
                      onTap: () => _openTimeline(step.id),
                    ),

                if (widget.modelReason != null &&
                    widget.modelReason!.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8, bottom: 4),
                    child: Text(
                      '推荐理由 · ${widget.modelReason}',
                      style: TextStyle(
                        fontFamily: Wc.fontSans,
                        fontSize: 13,
                        color: p.inkSoft,
                      ),
                    ),
                  ),

                if (widget.analyze && _serving.steps.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  FutureBuilder<String?>(
                    future: _advice,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Text('正在分析锅具占用和备菜顺序…');
                      }
                      final text = snapshot.data;
                      if (text != null && text.isNotEmpty) return Text(text);
                      return const SizedBox.shrink();
                    },
                  ),
                ],

                const SizedBox(height: 12),
                Text(
                  '本桌菜品',
                  style: Wc.serifTitle(
                    p.ink,
                    size: 18,
                  ).copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                WcGroup(
                  children: [
                    for (final (index, dish) in _menu.indexed)
                      _buildDishTimingRow(p, index, dish),
                  ],
                ),

                const SizedBox(height: 12),
                WcCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 2,
                  ),
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    shape: const Border(),
                    collapsedShape: const Border(),
                    title: Text(
                      '采购清单（${shopping.length} 项）',
                      style: TextStyle(
                        fontFamily: Wc.fontSans,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: p.ink,
                      ),
                    ),
                    children: [
                      for (final item in shopping)
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          title: Text(item.name),
                          subtitle: Text(_brief.hasFood(item.name) ? '已有' : '待采购'),
                          secondary: Text(item.amount),
                          value: _purchased.contains(item.name),
                          onChanged: (value) => setState(() {
                            if (value == true) {
                              _purchased.add(item.name);
                            } else {
                              _purchased.remove(item.name);
                            }
                          }),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        bottomNavigationBar: Container(
          decoration: BoxDecoration(
            color: p.glassStrong,
            border: Border(top: BorderSide(color: p.line)),
          ),
          child: SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(18, 10, 18, 14),
            child: Row(
              children: [
                OutlinedButton(
                  onPressed: _openTimeline,
                  child: const Text('查看做菜顺序'),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('timing-start-cooking'),
                    onPressed: _starting ? null : () => _startCooking(),
                    child: Text(_starting ? '正在进入厨房…' : '开始做饭'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDishTimingRow(WcPalette p, int index, Dish dish) {
    final dishTiming = _serving.dishes
        .where((d) => d.dish == dish.name)
        .firstOrNull;
    final assignedLane = _brief.dishOwners[dish.id];
    final ownerLabel = assignedLane != null ? _cookNames[assignedLane] : null;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      leading: RecipeThumbnail(dish: dish),
      onTap: () => openRecipe(
        context,
        dish,
        _brief.people,
        portionFactor: _portionFactors[dish.id] ?? 1,
      ),
      title: Text(
        dish.name,
        style: TextStyle(
          fontFamily: Wc.fontSans,
          fontWeight: FontWeight.w700,
          color: p.ink,
        ),
      ),
      subtitle: Text(
        [
          if (dishTiming != null)
            '${formatClockOnly(dishTiming.start)} 开做 → ${formatClockOnly(dishTiming.served)} 出菜'
          else
            '${dish.category} · 约 ${dish.estimatedMinutes} 分钟',
          if (ownerLabel != null) '负责：$ownerLabel',
        ].join(' · '),
        style: TextStyle(
          fontFamily: Wc.fontSans,
          fontSize: 12,
          color: p.inkSoft,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      trailing: _isManualSplit
          ? PopupMenuButton<int>(
              tooltip: '切换负责人',
              onSelected: (lane) {
                setState(() {
                  final next = Map<String, int>.of(_brief.dishOwners)
                    ..[dish.id] = lane;
                  _brief = _brief.copyWith(dishOwners: next);
                  _refreshPlan();
                });
              },
              itemBuilder: (_) => [
                for (var lane = 1; lane <= _crew.length; lane++)
                  PopupMenuItem(
                    value: lane,
                    child: Text(_cookNames[lane] ?? '备餐人 $lane'),
                  ),
              ],
              child: WcTag(ownerLabel ?? '指定', positive: true),
            )
          : _prepared.contains('${dish.id}-0')
          ? const Text('已备菜')
          : _brief.locked.contains(dish.id)
          ? const Text('已保留')
          : PopupMenuButton<String>(
              tooltip: '调整菜品',
              onSelected: (action) =>
                  _swapDish(index, methodOnly: action == 'method'),
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'swap', child: Text('换菜')),
                if (widget.candidates.any(
                  (other) => other != dish && other.family == dish.family,
                ))
                  const PopupMenuItem(value: 'method', child: Text('改做法')),
              ],
            ),
    );
  }

  Widget _buildAdjustmentSuggestions(WcPalette p) =>
      FutureBuilder<List<MenuAdjustment>>(
        future: _adjustments,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return Text(
              '正在查找更省时的做法与替换方案…',
              style: TextStyle(fontSize: 12.5, color: p.inkSoft),
            );
          }
          final options = snapshot.data ?? const [];
          if (options.isEmpty) return const SizedBox.shrink();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Divider(height: 16, color: p.line),
              Text(
                '可行调整建议',
                style: TextStyle(
                  fontFamily: Wc.fontSans,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: p.ink,
                ),
              ),
              const SizedBox(height: 4),
              for (final option in options)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    option.title,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    '预计 ${formatMealDateTime(option.plan.readyAt, _now)} 完成 · ${planOutcome(option.plan)}',
                  ),
                  trailing: TextButton(
                    onPressed: () => _applyAdjustment(option),
                    child: Text(
                      option.kind == AdjustmentKind.preparation ? '我已备好' : '采用',
                    ),
                  ),
                ),
            ],
          );
        },
      );

  List<(String, DateTime)> _smartClockPresets(DateTime now) {
    final result = <(String, DateTime)>[];
    for (final (label, hour, min) in const [
      ('今天 12:00', 12, 0),
      ('今天 18:30', 18, 30),
      ('今天 19:00', 19, 0),
      ('今天 20:00', 20, 0),
    ]) {
      final dt = DateTime(now.year, now.month, now.day, hour, min);
      if (dt.isAfter(now.add(const Duration(minutes: 20)))) {
        result.add((label, dt));
      }
    }
    if (result.length < 2) {
      result.add((
        '明天 12:00',
        DateTime(now.year, now.month, now.day + 1, 12, 0),
      ));
      result.add((
        '明天 18:30',
        DateTime(now.year, now.month, now.day + 1, 18, 30),
      ));
    }
    return result.take(3).toList();
  }

  CookingStepSummary _timingStepSummary(
    ScheduledStep step,
    DateTime begin,
    Map<int, String> cookNames,
  ) {
    final cook = step.resources
        .where((lane) => lane.startsWith('备餐人 '))
        .firstOrNull;
    final who = cook == null
        ? '等待 · 可腾手'
        : cookNames[int.tryParse(cook.substring(4))] ?? cook;
    return (
      id: step.id,
      title: {step.dish, cookingAction(step.title, _previewGraph.instructions[step.id])}
          .join(' · '),
      caption:
          '$who · ${formatClockOnly(begin.add(Duration(minutes: step.start)))} 开始 · ${step.minutes} 分钟',
      station: null,
      urgent: false,
    );
  }
}

class _TimeMetric extends StatelessWidget {
  const _TimeMetric({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontFamily: Wc.fontSans,
            fontSize: 11.5,
            color: p.faint,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: Wc.fontSans,
            fontSize: 14.5,
            fontWeight: highlight ? FontWeight.w700 : FontWeight.w600,
            color: highlight ? p.accent : p.ink,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
