import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'api_settings.dart';
import 'cooking_session.dart';
import 'kitchen_equipment.dart';
import 'kitchen_notes.dart';
import 'kitchen_store.dart';
import 'kitchen_topics.dart';
import 'meal_calendar.dart';
import 'meal_planner.dart';
import 'meal_presets.dart';
import 'personal_kitchen.dart';
import 'recipe_catalog.dart';
import 'serving_plan.dart';
import 'table_cooking.dart';
import 'wechef_atmosphere.dart';
import 'wechef_auth.dart' show WechefAuthPage;
import 'wechef_brand.dart';
import 'wechef_icons.dart';
import 'wechef_profile.dart';
import 'wechef_theme.dart';

void _open(BuildContext context, Widget page) =>
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));

enum _KitchenShortcut {
  taste('自定义口味', Icons.tune_rounded, '偏好'),
  measure('家用量具', Icons.straighten_rounded, '量具');

  const _KitchenShortcut(this.title, this.icon, this.section);

  final String title;
  final IconData icon;
  final String section;

  void open(BuildContext context) =>
      _open(context, KitchenNotesPage(initialSection: section));
}

class KitchenHub extends StatefulWidget {
  const KitchenHub({
    super.key,
    this.onTeam,
    required this.onDesign,
    required this.onArrange,
    this.clock,
  });

  final void Function(BuildContext,List<String>)? onTeam;
  final void Function(BuildContext context, MealSlot slot) onDesign;
  final OpenArrangement onArrange;
  final DateTime Function()? clock;

  @override
  State<KitchenHub> createState() => _KitchenHubState();
}

class _KitchenHubState extends State<KitchenHub> {
  var _tab = 0;
  late MealSlot _pairingSlot = WechefContextCopy.defaultSlotFor(_now);

  DateTime get _now => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    returnToTable.addListener(_showTable);
    kitchen.load().then((_) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) wechefMood.hydrateFromStore();
      });
    });
  }

  void _showTable() => _change(0);

  @override
  void dispose() {
    returnToTable.removeListener(_showTable);
    super.dispose();
  }

  void _change(int index) => setState(() => _tab = index);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([wechefMood, kitchen, wechefProfileRevision]),
    builder: (context, _) {
      final isNight = Theme.of(context).brightness == Brightness.dark;
      final activeMeal = kitchen.object('active_meal');
      final isCooking = activeMeal.isNotEmpty;
      final p = WcPalette.of(context);

      return WechefAtmosphereBackdrop(
        isNight: isNight,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          extendBody: true,
          body: SafeArea(
            top: _tab != 3,
            bottom: false,
            child: Column(
              children: [
                if (_tab != 3)
                  _EditorialMasthead(
                    tabIndex: _tab,
                    pairingSlot: _pairingSlot,
                    isNight: isNight,
                    isCooking: isCooking,
                    onToggleMood: () => wechefMood.toggleDayNight(_now),
                    onOpenTopics: () => _open(
                      context,
                      WechefAtmosphereBackdrop(
                        isNight: isNight,
                        child: Scaffold(
                          backgroundColor: Colors.transparent,
                          appBar: AppBar(title: const Text('厨房动态')),
                          body: const KitchenTopicsPage(),
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 640),
                      child: IndexedStack(
                        index: _tab,
                        children: [
                          _TableHomeStage(
                            onTeam: widget.onTeam,
                            clock: _now,
                            isNight: isNight,
                            isCooking: isCooking,
                            activeMeal: activeMeal,
                            onArrange: (page, ids, slot) =>
                                widget.onArrange(page, ids, slot),
                            onCalendar: () => _open(
                              context,
                              MealCalendarPage(onArrange: widget.onArrange),
                            ),
                            onOpenCatalog: () => _open(
                              context,
                              RecipeCatalogPage(
                                onPlan: (page, ids) =>
                                    widget.onArrange(page, ids, null),
                              ),
                            ),
                            onOpenKitchen: () => _change(2),
                          ),
                          _MealDesignStage(
                            slot: _pairingSlot,
                            onSlotChanged: (next) =>
                                setState(() => _pairingSlot = next),
                            clock: _now,
                            isNight: isNight,
                            onCustom: widget.onDesign,
                            onArrange: widget.onArrange,
                            onOpenCatalog: () => _open(
                              context,
                              RecipeCatalogPage(
                                onPlan: (page, ids) =>
                                    widget.onArrange(page, ids, null),
                              ),
                            ),
                          ),
                          const PersonalKitchenPage(),
                          _ProfileStage(
                            isNight: isNight,
                            onArrange: widget.onArrange,
                            onOpenKitchen: () => _change(2),
                            onOpenTopics: () => _open(
                              context,
                              WechefAtmosphereBackdrop(
                                isNight: isNight,
                                child: Scaffold(
                                  backgroundColor: Colors.transparent,
                                  appBar: AppBar(title: const Text('厨房动态')),
                                  body: const KitchenTopicsPage(),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Wechef 液态玻璃 2.0 统一 4 项悬浮全药丸底栏（锁定不动）
          bottomNavigationBar: WcLiquidNavBar(
            items: const [
              WcLiquidNavItem(icon: WechefIconKind.table, label: '餐桌'),
              WcLiquidNavItem(icon: WechefIconKind.pairing, label: '搭配'),
              WcLiquidNavItem(icon: WechefIconKind.stove3d, label: '个性化厨房'),
              WcLiquidNavItem(icon: WechefIconKind.archive, label: '我的'),
            ],
            selectedIndex: _tab,
            palette: p,
            onSelect: _change,
          ),
        ),
      );
    },
  );
}

class _EditorialMasthead extends StatelessWidget {
  const _EditorialMasthead({
    required this.tabIndex,
    required this.pairingSlot,
    required this.isNight,
    required this.isCooking,
    required this.onToggleMood,
    required this.onOpenTopics,
  });

  final int tabIndex;
  final MealSlot pairingSlot;
  final bool isNight;
  final bool isCooking;
  final VoidCallback onToggleMood;
  final VoidCallback onOpenTopics;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final title = switch (tabIndex) {
      1 => '${pairingSlot.label}搭配',
      2 => '个性化厨房',
      3 => '我的',
      _ => appDisplayName,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 18, 6),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                if (tabIndex == 1) ...[
                  WechefMealEmblem(
                    key: ValueKey('masthead-emblem-${pairingSlot.name}'),
                    slot: pairingSlot,
                    size: 21,
                    color: p.accent,
                  ),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      title,
                      key: tabIndex == 1
                          ? ValueKey('pairing-title-${pairingSlot.name}')
                          : null,
                      maxLines: 1,
                      style:
                          Wc.serifDisplay(
                            p.ink,
                            size: tabIndex == 0 ? 22 : 20,
                          ).copyWith(
                            fontWeight: FontWeight.w500,
                            letterSpacing: tabIndex == 0 ? 0.8 : 0.3,
                          ),
                    ),
                  ),
                ),
                if (tabIndex == 0 && isCooking) ...[
                  const SizedBox(width: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3.5,
                    ),
                    decoration: BoxDecoration(
                      color: p.glass,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: p.accent.withValues(alpha: 0.30),
                        width: 0.8,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: p.accent,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          '做饭中',
                          style: TextStyle(
                            fontFamily: Wc.fontSans,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: p.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Semantics(
            button: true,
            label: '厨房动态',
            child: InkWell(
              key: const ValueKey('wechef-topics-shortcut'),
              onTap: onOpenTopics,
              borderRadius: BorderRadius.circular(20),
              child: Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: p.glass,
                  shape: BoxShape.circle,
                  border: Border.all(color: p.glassEdge, width: 0.9),
                ),
                child: WechefIcon(
                  WechefIconKind.topics,
                  size: 16,
                  color: p.inkSoft,
                ),
              ),
            ),
          ),
          if (tabIndex == 0) ...[
            const SizedBox(width: 8),
            Semantics(
              button: true,
              label: isNight ? '切换为日间丝瓷模式' : '切换为夜间暮色模式',
              child: InkWell(
                key: const ValueKey('wechef-mood-toggle'),
                onTap: onToggleMood,
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: p.glass,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: p.glassEdge, width: 0.9),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      WechefIcon(
                        isNight ? WechefIconKind.night : WechefIconKind.day,
                        size: 14,
                        color: isNight ? p.accent : p.inkSoft,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        isNight ? '夜间' : '日间',
                        style: TextStyle(
                          fontFamily: Wc.fontSans,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: p.ink,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

typedef _RealTableSummary = ({
  DateTime? readyAt,
  int? minutes,
  String? problem,
});

class _TableHomeStage extends StatefulWidget {
  const _TableHomeStage({
    this.onTeam,
    required this.clock,
    required this.isNight,
    required this.isCooking,
    required this.activeMeal,
    required this.onArrange,
    required this.onCalendar,
    required this.onOpenCatalog,
    required this.onOpenKitchen,
  });

  final void Function(BuildContext,List<String>)? onTeam;
  final DateTime clock;
  final bool isNight;
  final bool isCooking;
  final Map<String, dynamic> activeMeal;
  final void Function(BuildContext, List<String>, MealSlot?) onArrange;
  final VoidCallback onCalendar;
  final VoidCallback onOpenCatalog;
  final VoidCallback onOpenKitchen;

  @override
  State<_TableHomeStage> createState() => _TableHomeStageState();
}

class _TableHomeStageState extends State<_TableHomeStage> {
  final _scrollCtrl = ScrollController();
  final List<String> _selectedTableDishIds = [];

  String? _cachedPlanKey;
  _RealTableSummary? _cachedPlan;

  static const _fallbackQuickIds = ['egg', 'broccoli', 'shrimp', 'rice'];

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  String _formatClock(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

  List<Dish> _galleryDishes() {
    final resolved = featuredRecipes
        .map(recipeById)
        .whereType<Dish>()
        .toList();
    if (resolved.length >= 4) return resolved.take(4).toList();
    final fallback = <Dish>[...resolved];
    for (final id in _fallbackQuickIds) {
      if (fallback.length >= 4) break;
      final d = recipeById(id);
      if (d != null && !fallback.any((x) => x.id == d.id)) {
        fallback.add(d);
      }
    }
    return fallback;
  }

  void _toggleDish(String id) {
    setState(() {
      if (_selectedTableDishIds.contains(id)) {
        _selectedTableDishIds.remove(id);
      } else if (_selectedTableDishIds.length < 8) {
        _selectedTableDishIds.add(id);
      }
    });
  }

  Future<void> _pickTableDishes() async {
    final picked = await pickDishes(context, _selectedTableDishIds);
    if (!mounted || picked == null) return;
    setState(() {
      _selectedTableDishIds
        ..clear()
        ..addAll(picked.take(8));
    });
  }

  _RealTableSummary _computeRealTableSummary(
    List<Dish> selected,
    KitchenEquipment equipment,
    DateTime now,
  ) {
    if (selected.isEmpty) {
      return (readyAt: null, minutes: null, problem: null);
    }
    final minuteStamp = now.millisecondsSinceEpoch ~/ minuteMs;
    final key =
        '${selected.map((d) => d.id).join(',')}|'
        '${equipment.cooks}:${equipment.burners}:${equipment.wok}:${equipment.wokCount}:'
        '${equipment.steamer}:${equipment.steamerCount}:${equipment.riceCooker}:${equipment.riceCookerCount}:'
        '${equipment.oven}:${equipment.microwave}|$minuteStamp';
    if (_cachedPlanKey == key && _cachedPlan != null) {
      return _cachedPlan!;
    }

    final brief = MealBrief(
      scene: '家常',
      people: 2,
      count: selected.length,
      budgetCents: 0,
      serveAt: now,
      request: '',
      avoid: '',
      cooks: equipment.cooks,
      burners: equipment.burners,
      hasWok: equipment.wok,
      hasSteamer: equipment.steamer,
      hasRiceCooker: equipment.riceCooker,
      hasOven: equipment.oven,
      hasMicrowave: equipment.microwave,
      toolQuantities: equipment.toolQuantities,
    );

    _RealTableSummary summary;
    try {
      final plan = planTableForServing(
        brief,
        selected,
        availableFrom: now,
        thorough: false,
      );
      summary = (readyAt: plan.readyAt, minutes: plan.minutes, problem: null);
    } on MealProblem catch (e) {
      summary = (readyAt: null, minutes: null, problem: e.message);
    }
    _cachedPlanKey = key;
    _cachedPlan = summary;
    return summary;
  }

  Future<void> _handleCancelActiveMeal() async {
    final snapshot = Map<String, dynamic>.of(widget.activeMeal);
    if (snapshot.isEmpty) return;
    final hasRunning = activeMealHasRunningSteps(snapshot);
    final hasStarted = activeMealHasStartedSteps(snapshot);
    final hasHeat = activeMealHasRunningHeat(snapshot);

    if (hasRunning || hasStarted) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) {
          final p = WcPalette.of(dialog);
          return AlertDialog(
            title: Text(
              '取消当前这一餐？',
              style: Wc.serifTitle(p.ink, size: 20),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '取消后将清除本餐进度与倒计时，不会记入已完成记录，也不会影响收藏和膳食计划。',
                  style: TextStyle(
                    fontFamily: Wc.fontSans,
                    fontSize: 14,
                    height: 1.5,
                    color: p.inkSoft,
                  ),
                ),
                if (hasHeat) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: p.warmSoft,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: p.warm.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.local_fire_department_rounded,
                          size: 18,
                          color: p.warm,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '当前有运行中的灶具或加热步骤，取消后请及时检查实际火源与厨具。',
                            style: TextStyle(
                              fontFamily: Wc.fontSans,
                              fontSize: 12.5,
                              height: 1.45,
                              fontWeight: FontWeight.w600,
                              color: p.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('继续保留'),
              ),
              FilledButton(
                key: const ValueKey('confirm-cancel-active-meal'),
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text('确认取消'),
              ),
            ],
          );
        },
      );
      if (confirmed != true || !mounted) return;
      final token = await cancelActiveMeal(snapshot);
      if (token == null || !mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('已取消本餐，计时与排程已清除')),
        );
      return;
    }

    final token = await cancelActiveMeal(snapshot);
    if (token == null || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('已取消本餐'),
          action: SnackBarAction(
            label: '撤销',
            onPressed: () async {
              final restored = await restoreCancelledMeal(
                snapshot,
                token: token,
              );
              if (!restored && mounted) {
                showWcToast(context, '已有新的进行中餐次，无法恢复上一餐');
              }
            },
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final equipment = KitchenEquipment.saved();
    final compact = MediaQuery.sizeOf(context).width < 360;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);

    final activeIds = (widget.activeMeal['dish_ids'] as List? ?? const [])
        .whereType<String>()
        .toList();
    final factsMap = widget.activeMeal['facts'] as Map?;
    int? realActiveStations;
    if (widget.isCooking && factsMap != null) {
      final activeLanes = <String>{};
      for (final value in factsMap.values) {
        if (value is Map &&
            (value['status'] == 'running' || value['status'] == 'paused')) {
          final lanes = value['lanes'] as List?;
          if (lanes != null) {
            activeLanes.addAll(lanes.whereType<String>());
          }
        }
      }
      if (activeLanes.isNotEmpty) realActiveStations = activeLanes.length;
    }

    final copy = WechefContextCopy.resolve(
      now: widget.clock,
      isCooking: widget.isCooking,
      activeTaskTitle: widget.isCooking && activeIds.isNotEmpty
          ? '本餐共 ${activeIds.length} 道菜'
          : null,
      activeStationsCount: realActiveStations,
      isNightTheme: widget.isNight,
    );

    final selectedDishes = _selectedTableDishIds
        .map(recipeById)
        .whereType<Dish>()
        .toList();
    final summary = _computeRealTableSummary(
      selectedDishes,
      equipment,
      widget.clock,
    );
    final gallery = _galleryDishes();
    final todayTag = dayLabel(widget.clock.toIso8601String());
    final todayMealCount = kitchen
        .rows('meal_calendar')
        .where((row) => row['date'] == todayTag)
        .length;

    final periodEyebrow = WechefAuthPage.periodLabelFor(widget.clock);
    final bottomSafe = MediaQuery.paddingOf(context).bottom;

    return LayoutBuilder(
      builder: (context, constraints) {
        final tightH = constraints.maxHeight < 660;
        final dense = compact || tightH || textScale > 1.2;

        return SingleChildScrollView(
          controller: _scrollCtrl,
          padding: EdgeInsets.fromLTRB(20, 4, 20, 118 + bottomSafe),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ========== 首屏核心舞台：正在做饭优先恢复，空闲时主角为「定制一桌菜」与可编辑一桌 ==========
              SizedBox(
                height: widget.isCooking
                    ? (dense ? 6 : 10)
                    : (dense ? 12 : 26),
              ),
              if (widget.isCooking) ...[
                _ActiveMealCard(
                  dishCount: activeIds.length,
                  activeStations: realActiveStations,
                  cookNames: () {
                    final raw = kitchen.object('active_meal')['cook_names'];
                    if (raw is! Map || raw.isEmpty) return const <String>[];
                    final entries = raw.entries.toList()
                      ..sort(
                        (a, b) => (int.tryParse('${a.key}') ?? 0).compareTo(
                          int.tryParse('${b.key}') ?? 0,
                        ),
                      );
                    return entries
                        .map((e) => '${e.value}'.trim())
                        .where((s) => s.isNotEmpty)
                        .toList();
                  }(),
                  onOpen3D: () =>
                      openCooking(context, useKitchenView: true),
                  onOpenSteps: () => openCooking(context),
                  onCancel: _handleCancelActiveMeal,
                ),
                SizedBox(height: dense ? 14 : 18),
              ],
              const SavedMeals(),

              Text(
                periodEyebrow,
                textAlign: TextAlign.left,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Wc.microEyebrow(
                  widget.isNight ? p.accent : p.inkSoft,
                ).copyWith(letterSpacing: 1.3),
              ),
              SizedBox(height: dense ? 4 : 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        selectedDishes.isEmpty
                            ? '吃点什么呢'
                            : '这桌 ${selectedDishes.length} 道菜',
                        maxLines: 1,
                        style: Wc.serifDisplay(
                          p.ink,
                          size: tightH
                              ? 24
                              : compact
                              ? 25
                              : 28,
                        ).copyWith(
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0.6,
                          height: 1.22,
                        ),
                      ),
                    ),
                  ),
                  if (selectedDishes.isEmpty) ...[
                    const SizedBox(width: 10),
                    _RisingSimmerBubbles(
                      key: const ValueKey('home-rising-bubbles'),
                      isNight: widget.isNight,
                      accent: p.accent,
                      height: tightH ? 34 : 40,
                    ),
                  ],
                ],
              ),
              SizedBox(height: dense ? 12 : 16),

              // 可编辑「一桌」视觉构成（零虚构数字、零假菜单、零重复大钟）
              _InteractiveTableComposition(
                selectedDishes: selectedDishes,
                quickDishes: gallery,
                equipment: equipment,
                summary: summary,
                formatClock: _formatClock,
                onToggleDish: _toggleDish,
                onPickDishes: _pickTableDishes,
                onClear: () => setState(_selectedTableDishIds.clear),
              ),

              SizedBox(height: dense ? 14 : 18),

              // 首屏唯一视觉主角：定制一桌菜（统一单人/双人/三人协同排程入口）
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(28),
                  boxShadow: [
                    BoxShadow(
                      color: p.accent.withValues(
                        alpha: p.isDark ? 0.24 : 0.26,
                      ),
                      blurRadius: 24,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: FilledButton(
                  key: const ValueKey('home-custom-arrange-cta'),
                  style: FilledButton.styleFrom(
                    backgroundColor: p.accent,
                    foregroundColor: p.onAccent,
                    minimumSize: Size.fromHeight(tightH ? 50 : 54),
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                  ),
                  onPressed: () => widget.onArrange(
                    context,
                    List.of(_selectedTableDishIds),
                    copy.suggestedSlot,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        WechefIcon(
                          WechefIconKind.tableArrange,
                          size: 20,
                          color: p.onAccent,
                        ),
                        const SizedBox(width: 9),
                        const Text(
                          '定制一桌菜',
                          maxLines: 1,
                          style: TextStyle(
                            fontFamily: Wc.fontSans,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // ========== 折屏下方：快捷工具 + 美食图库 + 次级快搭 ==========
              SizedBox(height: dense ? 22 : 28),

              WcScrollParallax(
                controller: _scrollCtrl,
                maxOffset: 5,
                scaleDelta: 0.006,
                child: Row(
                  children: [
                    Expanded(
                      child: _UtilityTile(
                        icon: WechefIconKind.calendar,
                        tone: p.accent,
                        title: '膳食日历',
                        subtitle: todayMealCount > 0
                            ? '今天 $todayMealCount 餐'
                            : '按天排期',
                        onTap: widget.onCalendar,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _UtilityTile(
                        icon: WechefIconKind.stove3d,
                        tone: p.brass,
                        title: '3D 厨房',
                        subtitle: '${equipment.burners} 灶 · ${equipment.cooks} 人',
                        onTap: widget.onOpenKitchen,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 28),

              WcSectionTitle(
                '菜谱精选',
                action: '全部菜谱',
                onTap: widget.onOpenCatalog,
              ),
              LayoutBuilder(
                builder: (context, gridConstraints) {
                  const gap = 12.0;
                  final itemW = (gridConstraints.maxWidth - gap) / 2;
                  return Wrap(
                    spacing: gap,
                    runSpacing: 12,
                    children: [
                      for (final dish in gallery)
                        SizedBox(
                          width: itemW,
                          child: _MagazineDishCard(
                            dish: dish,
                            inTable: _selectedTableDishIds.contains(dish.id),
                            onToggleTable: () => _toggleDish(dish.id),
                            onTap: () => openRecipe(context, dish, 2),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 首页标题右侧轻透冒泡泡上升动效（如文火慢煨的温润光泡，随微风摇曳上浮并消散）
class _RisingSimmerBubbles extends StatefulWidget {
  const _RisingSimmerBubbles({
    super.key,
    required this.isNight,
    required this.accent,
    this.height = 40,
  });

  final bool isNight;
  final Color accent;
  final double height;

  @override
  State<_RisingSimmerBubbles> createState() => _RisingSimmerBubblesState();
}

class _RisingSimmerBubblesState extends State<_RisingSimmerBubbles>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3600),
    );
    wechefMood.addListener(_sync);
    _sync();
  }

  void _sync() {
    if (!mounted) return;
    final isTestBinding = WidgetsBinding.instance.runtimeType
        .toString()
        .contains('Test');
    if (!wechefMood.reduceMotion && !isTestBinding) {
      if (!_ctrl.isAnimating) _ctrl.repeat();
    } else {
      _ctrl.stop();
      _ctrl.value = 0.38;
    }
  }

  @override
  void dispose() {
    wechefMood.removeListener(_sync);
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      width: 64,
      height: widget.height,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (_, _) => CustomPaint(
          painter: _RisingBubblesPainter(
            progress: _ctrl.value,
            isNight: widget.isNight,
            accent: widget.accent,
          ),
        ),
      ),
    ),
  );
}

class _RisingBubblesPainter extends CustomPainter {
  const _RisingBubblesPainter({
    required this.progress,
    required this.isNight,
    required this.accent,
  });

  final double progress;
  final bool isNight;
  final Color accent;

  static const _specs = [
    // (xFrac, phaseOffset, baseRadius, swayAmp, speedMult)
    (0.18, 0.00, 4.6, 3.2, 1.0),
    (0.46, 0.24, 3.4, 2.5, 1.0),
    (0.72, 0.52, 5.4, 3.6, 1.0),
    (0.32, 0.74, 2.8, 2.2, 1.0),
    (0.86, 0.14, 3.1, 2.0, 1.0),
    (0.58, 0.86, 4.0, 3.0, 1.0),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < _specs.length; i++) {
      final (xFrac, offset, baseR, swayAmp, _) = _specs[i];
      final t = (progress + offset) % 1.0;
      // Smooth fade-in at bottom, luminous peak mid-rise, graceful dissolve near top
      final alphaCurve = t < 0.18
          ? (t / 0.18)
          : t > 0.76
          ? ((1.0 - t) / 0.24)
          : 1.0;
      final alpha = alphaCurve.clamp(0.0, 1.0);
      if (alpha <= 0.01) continue;

      final y = size.height * (0.94 - t * 0.86);
      final x =
          size.width * xFrac +
          math.sin(t * math.pi * 2.0 + i * 1.3) * swayAmp;
      final r = baseR * (0.72 + 0.38 * math.sin(t * math.pi * 0.85));
      final center = Offset(x, y);

      // Soft liquid-glass bubble body
      final fillPaint = Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.35),
          radius: 0.95,
          colors: [
            Colors.white.withValues(alpha: (isNight ? 0.42 : 0.78) * alpha),
            accent.withValues(alpha: (isNight ? 0.30 : 0.22) * alpha),
            accent.withValues(alpha: (isNight ? 0.08 : 0.06) * alpha),
          ],
          stops: const [0.0, 0.62, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: r));
      canvas.drawCircle(center, r, fillPaint);

      // Crisp pearlescent outer rim
      final rimPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85
        ..color = (isNight ? accent : Colors.white).withValues(
          alpha: (isNight ? 0.56 : 0.82) * alpha,
        );
      canvas.drawCircle(center, r, rimPaint);

      // Tiny top-left specular glisten dot
      canvas.drawCircle(
        Offset(x - r * 0.34, y - r * 0.34),
        math.max(0.9, r * 0.24),
        Paint()..color = Colors.white.withValues(alpha: 0.88 * alpha),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RisingBubblesPainter old) =>
      old.progress != progress || old.isNight != isNight || old.accent != accent;
}

/// 首页可编辑「一桌」视觉台面：空选时诚实邀请选菜，已选时展示真实菜品器皿与真实排程上桌时间
class _InteractiveTableComposition extends StatelessWidget {
  const _InteractiveTableComposition({
    required this.selectedDishes,
    required this.quickDishes,
    required this.equipment,
    required this.summary,
    required this.formatClock,
    required this.onToggleDish,
    required this.onPickDishes,
    required this.onClear,
  });

  final List<Dish> selectedDishes;
  final List<Dish> quickDishes;
  final KitchenEquipment equipment;
  final _RealTableSummary summary;
  final String Function(DateTime) formatClock;
  final ValueChanged<String> onToggleDish;
  final VoidCallback onPickDishes;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final isEmpty = selectedDishes.isEmpty;

    return WcCard(
      radius: Wc.radiusLg,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isEmpty) ...[
            // 空桌诚实状态：轻盈瓷盘轮廓 + 直接选菜入口
            Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: p.accentSoft,
                    border: Border.all(
                      color: p.accent.withValues(alpha: 0.25),
                      width: 1,
                    ),
                  ),
                  child: WechefIcon(
                    WechefIconKind.tableArrange,
                    size: 22,
                    color: p.accent,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '还没选菜',
                        style: TextStyle(
                          fontFamily: Wc.fontSans,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: p.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${equipment.burners} 灶口 · ${equipment.cooks} 人',
                        style: TextStyle(
                          fontFamily: Wc.fontSans,
                          fontSize: 12,
                          color: p.inkSoft,
                        ),
                      ),
                    ],
                  ),
                ),
                OutlinedButton.icon(
                  key: const ValueKey('home-pick-dishes-btn'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 6,
                    ),
                    side: BorderSide(color: p.accent.withValues(alpha: 0.45)),
                    foregroundColor: p.accent,
                  ),
                  onPressed: onPickDishes,
                  icon: const Icon(Icons.add_rounded, size: 17),
                  label: const Text(
                    '选菜',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            if (quickDishes.isNotEmpty) ...[
              const SizedBox(height: 14),
              Divider(height: 1, thickness: 0.6, color: p.line),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (var i = 0; i < quickDishes.length; i++) ...[
                      if (i > 0) const SizedBox(width: 10),
                      _TablePlateChip(
                        key: ValueKey('home-quick-dish-$i'),
                        dish: quickDishes[i],
                        selected: false,
                        onTap: () => onToggleDish(quickDishes[i].id),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ] else ...[
            // 已选菜：真实成菜器皿构图 + 可随时增删
            Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final dish in selectedDishes)
                  _TablePlateChip(
                    dish: dish,
                    selected: true,
                    onTap: () => onToggleDish(dish.id),
                  ),
                if (selectedDishes.length < 8)
                  InkWell(
                    key: const ValueKey('home-add-more-dishes-btn'),
                    onTap: onPickDishes,
                    borderRadius: BorderRadius.circular(18),
                    child: Container(
                      width: 64,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: p.subtle,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: p.accent.withValues(alpha: 0.32),
                          width: 0.9,
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 42,
                            height: 42,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: p.accentSoft,
                            ),
                            child: Icon(
                              Icons.add_rounded,
                              size: 20,
                              color: p.accent,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            '加菜',
                            maxLines: 1,
                            style: TextStyle(
                              fontFamily: Wc.fontSans,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: p.accent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Divider(height: 1, thickness: 0.6, color: p.line),
            const SizedBox(height: 11),
            // 真实排程结果行：来自 planTableForServing，严禁虚构用时
            Row(
              children: [
                Expanded(
                  child: summary.problem != null
                      ? Text(
                          summary.problem!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: Wc.fontSans,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: p.danger,
                          ),
                        )
                      : Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 2,
                          children: [
                            Text(
                              '预计 ${formatClock(summary.readyAt!)} 上桌',
                              key: const ValueKey('home-real-serve-time'),
                              style: TextStyle(
                                fontFamily: Wc.fontSans,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: p.ink,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            Text(
                              '约 ${summary.minutes} 分钟 · ${equipment.burners} 灶 ${equipment.cooks} 人',
                              style: TextStyle(
                                fontFamily: Wc.fontSans,
                                fontSize: 12,
                                color: p.inkSoft,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(44, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    foregroundColor: p.faint,
                  ),
                  onPressed: onClear,
                  child: const Text('清空', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _TablePlateChip extends StatelessWidget {
  const _TablePlateChip({
    super.key,
    required this.dish,
    required this.selected,
    required this.onTap,
  });

  final Dish dish;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: selected ? '移出${dish.name}' : '加入${dish.name}',
      child: InkWell(
        key: ValueKey('home-table-dish-${dish.id}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          width: 74,
          padding: const EdgeInsets.fromLTRB(6, 7, 6, 6),
          decoration: BoxDecoration(
            color: selected ? p.accentSoft : p.subtle,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? p.accent.withValues(alpha: 0.45) : p.line,
              width: 0.9,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: p.isDark
                          ? const Color(0xFF2B2329)
                          : Colors.white,
                      border: Border.all(
                        color: selected
                            ? p.accent.withValues(alpha: 0.5)
                            : p.line,
                        width: 1,
                      ),
                    ),
                    child: ClipOval(child: RecipePhoto(dish: dish)),
                  ),
                  Positioned(
                    right: -3,
                    top: -3,
                    child: Container(
                      width: 18,
                      height: 18,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: selected ? p.ink : p.accent,
                      ),
                      child: Icon(
                        selected ? Icons.close_rounded : Icons.add_rounded,
                        size: 12,
                        color: selected
                            ? (p.isDark
                                  ? const Color(0xFF0A1021)
                                  : Colors.white)
                            : Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                dish.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: Wc.fontSans,
                  fontSize: 11.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: p.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UtilityTile extends StatelessWidget {
  const _UtilityTile({
    required this.icon,
    required this.tone,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final WechefIconKind icon;
  final Color tone;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return WcCard(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 13),
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: tone.withValues(alpha: p.isDark ? 0.18 : 0.10),
              borderRadius: BorderRadius.circular(11),
            ),
            child: WechefIcon(icon, size: 18, color: tone),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: Wc.fontSans,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: p.ink,
                  ),
                ),
                const SizedBox(height: 1.5),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: Wc.fontSans,
                    fontSize: 11.5,
                    color: p.inkSoft,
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

/// 全出血美食杂志摄影卡：支持右上角直接勾选加入/移出首页餐桌
class _MagazineDishCard extends StatelessWidget {
  const _MagazineDishCard({
    required this.dish,
    required this.inTable,
    required this.onToggleTable,
    required this.onTap,
  });

  final Dish dish;
  final bool inTable;
  final VoidCallback onToggleTable;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return WcPressable(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(Wc.radius),
          border: Border.all(
            color: inTable
                ? p.accent.withValues(alpha: 0.6)
                : (p.isDark ? p.line : Colors.black.withValues(alpha: 0.05)),
            width: inTable ? 1.4 : 0.8,
          ),
          boxShadow: p.isDark ? null : Wc.cardShadow,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(Wc.radius - 0.5),
          child: AspectRatio(
            aspectRatio: 0.92,
            child: Stack(
              fit: StackFit.expand,
              children: [
                RecipePhoto(dish: dish),
                const IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0x14141210),
                          Colors.transparent,
                          Color(0x52141210),
                          Color(0xDF141210),
                        ],
                        stops: [0.0, 0.36, 0.66, 1.0],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 10,
                  left: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3.5,
                    ),
                    decoration: BoxDecoration(
                      color: Wc.obsidian.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: const Color(0x2CE6EEF8),
                        width: 0.7,
                      ),
                    ),
                    child: Text(
                      '${dish.estimatedMinutes} 分',
                      style: const TextStyle(
                        fontFamily: Wc.fontSans,
                        color: Color(0xFFF9F5F0),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: Semantics(
                    button: true,
                    selected: inTable,
                    label: inTable ? '移出本桌${dish.name}' : '加入本桌${dish.name}',
                    child: GestureDetector(
                      onTap: onToggleTable,
                      child: Container(
                        width: 30,
                        height: 30,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: inTable
                              ? p.accent
                              : Wc.obsidian.withValues(alpha: 0.68),
                          border: Border.all(
                            color: const Color(0x38E6EEF8),
                            width: 0.8,
                          ),
                        ),
                        child: Icon(
                          inTable ? Icons.check_rounded : Icons.add_rounded,
                          size: 16,
                          color: inTable ? p.onAccent : Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 12,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        dish.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: Wc.fontSans,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 2.5),
                      Text(
                        dish.category,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: Wc.fontSans,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: Color(0xFFD6CEC6),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ActiveMealCard extends StatelessWidget {
  const _ActiveMealCard({
    required this.dishCount,
    required this.activeStations,
    this.cookNames = const [],
    required this.onOpen3D,
    required this.onOpenSteps,
    required this.onCancel,
  });

  final int dishCount;
  final int? activeStations;
  final List<String> cookNames;
  final VoidCallback onOpen3D;
  final VoidCallback onOpenSteps;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final metaParts = <String>[
      if (activeStations != null && activeStations! > 0)
        '$activeStations 个进行中工位',
      if (cookNames.isNotEmpty) '备餐：${cookNames.join('、')}',
    ];
    return WcCard(
      key: const ValueKey('home-active-meal-card'),
      padding: const EdgeInsets.fromLTRB(15, 10, 8, 15),
      radius: 22,
      borderColor: p.accent.withValues(alpha: 0.35),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: p.accent,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      dishCount > 0 ? '继续本餐 · $dishCount 道菜' : '继续本餐',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: Wc.fontSans,
                        color: p.ink,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (metaParts.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        metaParts.join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: Wc.fontSans,
                          color: p.inkSoft,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Semantics(
                button: true,
                label: '取消本餐',
                child: InkWell(
                  key: const ValueKey('home-cancel-active-meal'),
                  onTap: onCancel,
                  borderRadius: BorderRadius.circular(22),
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Center(
                      child: Container(
                        width: 28,
                        height: 28,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: p.subtle,
                          border: Border.all(
                            color: p.line,
                            width: 0.8,
                          ),
                        ),
                        child: Icon(
                          Icons.close_rounded,
                          size: 16,
                          color: p.inkSoft,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(right: 7),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: p.accent,
                      foregroundColor: p.onAccent,
                      minimumSize: const Size(0, 42),
                    ),
                    onPressed: onOpenSteps,
                    child: const Text('继续做菜'),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: p.ink,
                    side: BorderSide(color: p.glassEdge),
                    minimumSize: const Size(0, 42),
                  ),
                  onPressed: onOpen3D,
                  child: const Text('3D 灶台'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MealDesignStage extends StatefulWidget {
  const _MealDesignStage({
    required this.slot,
    required this.onSlotChanged,
    required this.clock,
    required this.isNight,
    required this.onCustom,
    required this.onArrange,
    required this.onOpenCatalog,
  });

  final MealSlot slot;
  final ValueChanged<MealSlot> onSlotChanged;
  final DateTime clock;
  final bool isNight;
  final void Function(BuildContext, MealSlot) onCustom;
  final OpenArrangement onArrange;
  final VoidCallback onOpenCatalog;

  @override
  State<_MealDesignStage> createState() => _MealDesignStageState();
}

class _MealDesignStageState extends State<_MealDesignStage> {
  final _selected = <MealSlot, int>{};
  final _edits = <String, List<String>>{};

  List<String> _idsFor(MealPreset preset) => _edits[preset.title] ?? preset.ids;

  Future<void> _editDishes(MealPreset preset) async {
    final picked = await pickDishes(context, List.of(_idsFor(preset)));
    if (!mounted || picked == null) return;
    setState(() => _edits[preset.title] = picked.take(8).toList());
  }

  void _removeDish(MealPreset preset, String dishId) {
    setState(() {
      _edits[preset.title] = List.of(_idsFor(preset))..remove(dishId);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final slot = widget.slot;
    final options = availablePresets(slot);
    final index = (_selected[slot] ?? 0).clamp(0, options.length - 1);
    final spec = options[index];
    final currentIds = _idsFor(spec);
    final example = currentIds.map(recipeById).whereType<Dish>().toList();
    final flavor = presetFlavor(example);
    final isEdited = _edits.containsKey(spec.title);
    void arrange() => widget.onArrange(
      context, List.of(currentIds), slot, people: spec.people,
    );
    final heroDish = isEdited
        ? example.firstOrNull
        : (recipeById(spec.heroId) ?? example.firstOrNull);
    final coverTitle = isEdited
        ? (example.isEmpty ? '${slot.label}未选菜' : '${slot.label} · ${example.length} 道菜')
        : spec.title;
    final bottomSafe = MediaQuery.paddingOf(context).bottom;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 8),
          child: WcLiquidSegmented(
          key: const ValueKey('pairing-slot-segmented'),
          options: [for (final s in MealSlot.values) s.label],
          index: MealSlot.values.indexOf(slot),
          height: 40,
          radius: 22,
          accentActiveText: true,
            onChanged: (i) => widget.onSlotChanged(MealSlot.values[i]),
          ),
        ),
        Expanded(
          child: ListView(
            key: ValueKey('pairing-body-${slot.name}'),
            padding: EdgeInsets.fromLTRB(20, 6, 20, 118 + bottomSafe),
            children: [
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                key: ValueKey('pairing-custom-cta-${slot.name}'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                onPressed: () => widget.onCustom(context, slot),
                icon: const Icon(Icons.tune_rounded, size: 18),
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('定制${slot.label}', maxLines: 1),
                ),
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 48),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              onPressed: widget.onOpenCatalog,
              icon: const Icon(Icons.search_rounded, size: 18),
              label: const FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('找菜谱', maxLines: 1),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),

        Row(
          children: [
            Expanded(child: Text('整桌套餐', style: Wc.serifTitle(p.ink, size: 18))),
            Text('${index + 1} / ${options.length}',
              style: TextStyle(color: p.inkSoft, fontSize: 13)),
          ],
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          key: PageStorageKey('pairing-sets-${slot.name}'),
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (i, option) in options.indexed)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Semantics(
                    selected: i == index,
                    button: true,
                    child: WcCard(
                      key: ValueKey('pairing-set-${slot.name}-$i'),
                      radius: 16,
                      elevated: false,
                      padding: const EdgeInsets.fromLTRB(10, 9, 14, 9),
                      color: i == index ? p.accentSoft : p.glass,
                      borderColor: i == index ? p.accent : p.glassEdge,
                      onTap: () => setState(() => _selected[slot] = i),
                      child: Row(
                        children: [
                          if (recipeById(option.heroId) case final cover?) ...[
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: SizedBox.square(dimension: 42,
                                child: RecipePhoto(dish: cover)),
                            ),
                            const SizedBox(width: 9),
                          ],
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(option.scene, style: TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 14,
                                color: i == index ? p.accent : p.ink)),
                              const SizedBox(height: 3),
                              Text('${option.people} 人 · ${_idsFor(option).length} 道菜',
                                style: TextStyle(fontSize: 12, color: p.inkSoft)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        // 餐次专属套餐卡：左上仅放置独特餐次纹章轮廓（零重复标题、零固定角标）
        WcCard(
          padding: EdgeInsets.zero,
          radius: Wc.radiusLg,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(Wc.radiusLg - 0.5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (heroDish != null)
                  SizedBox(
                    height: 184,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        RecipePhoto(dish: heroDish),
                        const IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Color(0x28141210),
                                  Colors.transparent,
                                  Color(0xDC141210),
                                ],
                                stops: [0.0, 0.4, 1.0],
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          top: 10,
                          right: 12,
                          child: FilledButton.icon(
                            key: const ValueKey('pairing-load-set'),
                            onPressed: arrange,
                            icon: const Icon(Icons.restaurant_menu, size: 17),
                            label: const Text('用这套'),
                          ),
                        ),
                        // 封面左上独特餐次纹章轮廓（仅图形，不重复打印标题）
                        Positioned(
                          top: 12,
                          left: 12,
                          child: Container(
                            key: ValueKey('pairing-cover-emblem-${slot.name}'),
                            width: 38,
                            height: 38,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: Wc.obsidian.withValues(alpha: 0.72),
                              borderRadius: BorderRadius.circular(13),
                              border: Border.all(
                                color: const Color(0x3DFFEAD6),
                                width: 0.8,
                              ),
                            ),
                            child: WechefMealEmblem(
                              slot: slot,
                              size: 21,
                              color: const Color(0xFFFBF5F0),
                              semanticLabel: '${slot.label}标识',
                            ),
                          ),
                        ),
                        Positioned(
                          left: 16,
                          right: 16,
                          bottom: 14,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(coverTitle, maxLines: 2, overflow: TextOverflow.ellipsis,
                                style: Wc.serifTitle(Colors.white, size: 21)
                                  .copyWith(fontWeight: FontWeight.w700)),
                              const SizedBox(height: 3),
                              Text(['${spec.people} 人用餐', if (flavor.isNotEmpty) flavor].join(' · '),
                                maxLines: 1, overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white, fontSize: 13)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            '${example.length} 道菜',
                            style: TextStyle(
                              fontFamily: Wc.fontSans,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: p.inkSoft,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const Spacer(),
                          if (isEdited)
                            TextButton(
                              style: TextButton.styleFrom(
                                minimumSize: const Size(0, 32),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                foregroundColor: p.faint,
                              ),
                              onPressed: () => setState(() => _edits.remove(spec.title)),
                              child: const Text(
                                '恢复默认',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                          TextButton.icon(
                            key: ValueKey('pairing-edit-dishes-${slot.name}'),
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 32),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              foregroundColor: p.accent,
                            ),
                            onPressed: () => _editDishes(spec),
                            icon: const Icon(Icons.edit_outlined, size: 15),
                            label: const Text(
                              '增减菜品',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      if (example.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Center(
                            child: Text(
                              '还没选${slot.label}菜品',
                              style: TextStyle(
                                fontFamily: Wc.fontSans,
                                fontSize: 13.5,
                                color: p.faint,
                              ),
                            ),
                          ),
                        )
                      else
                        for (var i = 0; i < example.length; i++) ...[
                          if (i > 0)
                            Divider(
                              height: 1,
                              thickness: 0.6,
                              color: p.line,
                            ),
                          ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: 2,
                            ),
                            visualDensity: VisualDensity.compact,
                            leading: ClipRRect(
                              borderRadius: BorderRadius.circular(11),
                              child: SizedBox(
                                width: 44,
                                height: 44,
                                child: RecipePhoto(dish: example[i]),
                              ),
                            ),
                            title: Text(
                              example[i].name,
                              style: TextStyle(
                                fontFamily: Wc.fontSans,
                                fontWeight: FontWeight.w700,
                                color: p.ink,
                              ),
                            ),
                            subtitle: Text(
                              '${example[i].kind} · 约 ${example[i].estimatedMinutes} 分钟',
                              style: TextStyle(
                                fontFamily: Wc.fontSans,
                                fontSize: 12,
                                color: p.inkSoft,
                              ),
                            ),
                            trailing: IconButton(
                              tooltip: '移出${example[i].name}',
                              visualDensity: VisualDensity.compact,
                              icon: Icon(
                                Icons.close_rounded,
                                size: 18,
                                color: p.faint,
                              ),
                              onPressed: () =>
                                  _removeDish(spec, example[i].id),
                            ),
                            onTap: () => openRecipe(context, example[i], spec.people),
                          ),
                        ],
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton(
                              style: FilledButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                              ),
                              onPressed: currentIds.isEmpty ? null : arrange,
                              child: const FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text('安排这餐', maxLines: 1),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                            ),
                            onPressed: currentIds.isEmpty
                                ? null
                                : () => addToMealCalendar(
                                      context,
                                      List.of(currentIds),
                                      slot: slot,
                                      people: spec.people,
                                    ),
                            child: const FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text('加入膳食计划', maxLines: 1),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ProfileStage extends StatefulWidget {
  const _ProfileStage({
    required this.isNight,
    required this.onArrange,
    required this.onOpenKitchen,
    required this.onOpenTopics,
  });

  final bool isNight;
  final OpenArrangement onArrange;
  final VoidCallback onOpenKitchen;
  final VoidCallback onOpenTopics;

  @override
  State<_ProfileStage> createState() => _ProfileStageState();
}

class _ProfileStageState extends State<_ProfileStage> {
  int _contentTab = 0; // 0: 收藏, 1: 做过, 2: 排期

  void _openNotes(BuildContext context, String section) => _open(
    context,
    KitchenNotesPage(
      initialSection: section,
      onRecreate: (ids) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) widget.onArrange(context, ids, null);
        });
      },
    ),
  );

  void _openAccountAuth(BuildContext context) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (routeContext) => WechefAuthPage(
          initialShowAuthForm: true,
          onEntered: () {
            if (routeContext.mounted) Navigator.of(routeContext).pop();
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final equipment = KitchenEquipment.saved();
    final profile = WechefProfile.saved();
    final topSafe = MediaQuery.paddingOf(context).top;
    final bottomSafe = MediaQuery.paddingOf(context).bottom;

    final favRows = kitchen.rows('favorites');
    final cookedRows = kitchen.rows('cooked');
    final calRows = kitchen.rows('meal_calendar');

    final settings = [
      (
        Icons.edit_outlined,
        p.accent,
        '编辑个人主页',
        '头像、签名与主页背景',
        () => showProfileEditorSheet(context, initial: profile),
      ),
      (
        Icons.person_outline_rounded,
        p.brass,
        profile.signedIn ? '账号与资料' : '登录 / 注册账号',
        profile.signedIn && profile.accountLabel.isNotEmpty
            ? '已登录 · ${profile.accountLabel}'
            : '设置用户名、头像与个性签名',
        () => _openAccountAuth(context),
      ),
      (
        Icons.cloud_outlined,
        p.slate,
        'API 配置',
        '推荐服务与模型连接',
        () => _open(context, const ApiSettingsPage()),
      ),
      for (final shortcut in _KitchenShortcut.values)
        (
          shortcut.icon,
          p.accent,
          shortcut.title,
          shortcut == _KitchenShortcut.taste ? '口味忌口与辣度偏好' : '常用克重与勺杯换算',
          () => shortcut.open(context),
        ),
    ];

    final coverHeight = 236.0 + topSafe;
    final lightHeaderText =
        widget.isNight || profile.usesDarkCoverTextBackdrop;
    final headerInk = lightHeaderText ? const Color(0xFFFFFBF7) : p.ink;
    final headerSubInk = lightHeaderText
        ? const Color(0xDEFFF6EE)
        : p.inkSoft;
    final headerShadow = lightHeaderText
        ? const [
            Shadow(
              color: Color(0x66000000),
              blurRadius: 10,
              offset: Offset(0, 1),
            ),
          ]
        : null;

    return ListView(
      padding: EdgeInsets.only(bottom: 156 + bottomSafe),
      children: [
        // ========== 1. 全幅羽化个人主页封面 + 悬浮玻璃顶栏 + 头像身份区 ==========
        Stack(
          children: [
            // 底部柔和羽化融入流动渐变背景
            GestureDetector(
              onTap: () => showProfileEditorSheet(context, initial: profile),
              child: WechefCoverCanvas(
                key: const ValueKey('profile-cover-canvas'),
                profile: profile,
                isNight: widget.isNight,
                height: coverHeight,
              ),
            ),
            // 顶栏编辑入口
            Positioned(
              top: topSafe + 10,
              left: 18,
              right: 18,
              child: Row(
                children: [
                  _ProfileGlassPill(
                    key: const ValueKey('profile-edit-btn'),
                    icon: Icons.edit_outlined,
                    label: '编辑主页',
                    onTap: () =>
                        showProfileEditorSheet(context, initial: profile),
                  ),
                ],
              ),
            ),
            // 头像 + 昵称 + 微厨号 + 签名 + 标签（自然坐落于羽化封面过渡带上）
            Padding(
              padding: EdgeInsets.fromLTRB(18, topSafe + 82, 18, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      WechefAvatar(
                        key: const ValueKey('profile-avatar'),
                        profile: profile,
                        size: 76,
                        showEditBadge: true,
                        onTap: () =>
                            showProfileEditorSheet(context, initial: profile),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              profile.nickname,
                              key: const ValueKey('profile-nickname'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Wc.serifDisplay(headerInk, size: 23)
                                  .copyWith(
                                    fontWeight: FontWeight.w600,
                                    height: 1.18,
                                    shadows: headerShadow,
                                  ),
                            ),
                            const SizedBox(height: 5),
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  '微厨号 · ${profile.handle}',
                                  style: TextStyle(
                                    fontFamily: Wc.fontSans,
                                    fontSize: 11.5,
                                    color: headerSubInk,
                                    shadows: headerShadow,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                GestureDetector(
                                  key: const ValueKey('profile-auth-chip'),
                                  onTap: () => _openAccountAuth(context),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: p.isDark
                                          ? const Color(0xA6191522)
                                          : const Color(0xDCFFFFFF),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: p.glassEdge,
                                        width: 0.8,
                                      ),
                                    ),
                                    child: Text(
                                      profile.signedIn ? '已登录' : '登录 / 注册',
                                      style: TextStyle(
                                        fontFamily: Wc.fontSans,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        color: p.accent,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Semantics(
                    button: true,
                    label: profile.hasSignature ? '编辑个性签名' : '添加个性签名',
                    child: InkWell(
                      key: const ValueKey('profile-signature-row'),
                      borderRadius: BorderRadius.circular(12),
                      onTap: () =>
                          showSignatureEditorSheet(context, initial: profile),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: 4,
                          horizontal: 2,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Flexible(
                              child: Text(
                                profile.hasSignature
                                    ? profile.signature
                                    : WechefProfile.signaturePlaceholder,
                                key: const ValueKey('profile-signature'),
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: Wc.fontSans,
                                  fontSize: 13.5,
                                  height: 1.48,
                                  color: profile.hasSignature
                                      ? p.ink.withValues(alpha: 0.88)
                                      : p.faint,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(
                              Icons.edit_outlined,
                              key: const ValueKey('profile-signature-edit-icon'),
                              size: 14.5,
                              color: profile.hasSignature ? p.inkSoft : p.faint,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 7,
                    runSpacing: 6,
                    children: [
                      _ProfileTagPill(
                        text:
                            '${equipment.cooks} 人 · ${equipment.burners} 灶 · ${equipment.stove.label}',
                        onTap: widget.onOpenKitchen,
                      ),
                      _ProfileTagPill(
                        text: equipment.skin.label,
                        onTap: widget.onOpenKitchen,
                      ),
                      for (final tag in profile.tags)
                        _ProfileTagPill(
                          text: tag,
                          onTap: () =>
                              showProfileEditorSheet(context, initial: profile),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),

        const SizedBox(height: 16),

        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
          child: WcCard(
            key: const ValueKey('wechef-topics-btn'),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            onTap: widget.onOpenTopics,
            child: Row(
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: p.accentSoft,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: WechefIcon(WechefIconKind.topics, size: 26, color: p.accent),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('厨房动态', style: Wc.serifTitle(p.ink, size: 19)),
                      const SizedBox(height: 3),
                      Text('晒一桌好菜，聊聊做饭心得', style: TextStyle(color: p.inkSoft, fontSize: 13)),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: p.accent),
              ],
            ),
          ),
        ),

        // ========== 2. 真实数据栏 + 4 格液态玻璃快捷功能坞 ==========
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              WcCard(
                radius: Wc.radiusLg,
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                child: Column(
                  children: [
                    Row(
                      children: [
                        _HeroStat(
                          value: '${favRows.length}',
                          label: '收藏菜谱',
                          onTap: () => setState(() => _contentTab = 0),
                        ),
                        _HeroStat(
                          value: '${cookedRows.length}',
                          label: '已完成',
                          onTap: () => setState(() => _contentTab = 1),
                        ),
                        _HeroStat(
                          value: '${calRows.length}',
                          label: '膳食排期',
                          onTap: () => setState(() => _contentTab = 2),
                        ),
                        _HeroStat(
                          value: '${equipment.burners}',
                          label: '厨房灶口',
                          onTap: widget.onOpenKitchen,
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Divider(
                        height: 1,
                        thickness: 0.6,
                        color: p.line,
                      ),
                    ),
                    Row(
                      children: [
                        _QuickProfileAction(
                          icon: Icons.calendar_month_outlined,
                          label: '膳食计划',
                          tone: p.accent,
                          onTap: () => _open(
                            context,
                            MealCalendarPage(onArrange: widget.onArrange),
                          ),
                        ),
                        _QuickProfileAction(
                          icon: Icons.photo_library_outlined,
                          label: '美食相册',
                          tone: p.brass,
                          onTap: () => _openNotes(context, '相册'),
                        ),
                        _QuickProfileAction(
                          icon: Icons.bookmark_outline_rounded,
                          label: '做饭记录',
                          tone: p.accent,
                          onTap: () => _openNotes(context, '记录'),
                        ),
                        _QuickProfileAction(
                          icon: Icons.kitchen_outlined,
                          label: '我的厨房',
                          tone: p.slate,
                          onTap: widget.onOpenKitchen,
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 14),

              // ========== 3. 主页内容分栏预览（收藏 / 做过 / 排期，100% 真实本地数据） ==========
              WcCard(
                radius: Wc.radiusLg,
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    WcLiquidSegmented(
                      key: const ValueKey('profile-content-tabs'),
                      options: const ['收藏菜谱', '做饭记录', '膳食排期'],
                      index: _contentTab,
                      height: 36,
                      radius: 18,
                      accentActiveText: true,
                      onChanged: (i) => setState(() => _contentTab = i),
                    ),
                    const SizedBox(height: 12),
                    _ProfileContentPreview(
                      tab: _contentTab,
                      favorites: favRows,
                      cooked: cookedRows,
                      calendar: calRows,
                      onOpenNotes: (sec) => _openNotes(context, sec),
                      onOpenCalendar: () => _open(
                        context,
                        MealCalendarPage(onArrange: widget.onArrange),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 14),

              // ========== 4. 厨房与账号设置（清透微信式分组列表） ==========
              WcGroup(
                children: [
                  for (final (icon, tone, title, subtitle, action) in settings)
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 4,
                      ),
                      leading: Container(
                        width: 36,
                        height: 36,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: tone.withValues(alpha: p.isDark ? 0.18 : 0.10),
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Icon(icon, size: 19, color: tone),
                      ),
                      title: Text(
                        title,
                        style: TextStyle(
                          fontFamily: Wc.fontSans,
                          fontWeight: FontWeight.w600,
                          color: p.ink,
                        ),
                      ),
                      subtitle: Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: Wc.fontSans,
                          fontSize: 11.5,
                          color: p.faint,
                        ),
                      ),
                      trailing: Icon(
                        Icons.chevron_right_rounded,
                        color: p.faint,
                      ),
                      onTap: action,
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ProfileGlassPill extends StatelessWidget {
  const _ProfileGlassPill({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            color: p.isDark
                ? const Color(0x9E191522)
                : const Color(0xCCFFFFFF),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: p.glassEdge, width: 0.9),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: p.ink),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontFamily: Wc.fontSans,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: p.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileTagPill extends StatelessWidget {
  const _ProfileTagPill({required this.text, this.onTap});

  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
        decoration: BoxDecoration(
          color: p.glass,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: p.glassEdge, width: 0.75),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontFamily: Wc.fontSans,
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            color: p.inkSoft,
          ),
        ),
      ),
    );
  }
}

class _QuickProfileAction extends StatelessWidget {
  const _QuickProfileAction({
    required this.icon,
    required this.label,
    required this.tone,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: tone.withValues(alpha: p.isDark ? 0.18 : 0.11),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, size: 19, color: tone),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: Wc.fontSans,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: p.inkSoft,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileContentPreview extends StatelessWidget {
  const _ProfileContentPreview({
    required this.tab,
    required this.favorites,
    required this.cooked,
    required this.calendar,
    required this.onOpenNotes,
    required this.onOpenCalendar,
  });

  final int tab;
  final List<Map<String, dynamic>> favorites;
  final List<Map<String, dynamic>> cooked;
  final List<Map<String, dynamic>> calendar;
  final ValueChanged<String> onOpenNotes;
  final VoidCallback onOpenCalendar;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    if (tab == 0) {
      final dishes = favorites
          .map((r) => recipeById(r['id'] as String? ?? ''))
          .whereType<Dish>()
          .take(4)
          .toList();
      if (dishes.isEmpty) {
        return _EmptyProfilePanel(
          icon: Icons.bookmark_border_rounded,
          title: '还没有收藏的菜谱',
          actionLabel: '查看全部记录',
          onTap: () => onOpenNotes('收藏'),
        );
      }
      return Column(
        children: [
          for (final dish in dishes)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 40,
                  height: 40,
                  child: RecipePhoto(dish: dish),
                ),
              ),
              title: Text(
                dish.name,
                style: TextStyle(
                  fontFamily: Wc.fontSans,
                  fontWeight: FontWeight.w600,
                  color: p.ink,
                ),
              ),
              subtitle: Text(
                '${dish.category} · 约 ${dish.estimatedMinutes} 分钟',
                style: TextStyle(fontSize: 11.5, color: p.inkSoft),
              ),
              trailing: Icon(Icons.chevron_right_rounded, color: p.faint),
              onTap: () => openRecipe(context, dish, 2),
            ),
        ],
      );
    }

    if (tab == 1) {
      if (cooked.isEmpty) {
        return _EmptyProfilePanel(
          icon: Icons.restaurant_outlined,
          title: '完成一桌菜后，会自动留在下厨足迹里',
          actionLabel: '打开做饭记录',
          onTap: () => onOpenNotes('记录'),
        );
      }
      return Column(
        children: [
          for (final row in cooked.take(3))
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.check_circle_outline_rounded, color: p.accent),
              title: Text(
                (row['title'] as String?) ?? '完成了一餐',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: Wc.fontSans,
                  fontWeight: FontWeight.w600,
                  color: p.ink,
                ),
              ),
              subtitle: Text(
                [
                  dayLabel((row['at'] as String?) ?? (row['date'] as String?) ?? ''),
                  if (row['cook_names'] is Map &&
                      (row['cook_names'] as Map).isNotEmpty)
                    ((row['cook_names'] as Map).entries.toList()
                          ..sort(
                            (a, b) => (int.tryParse('${a.key}') ?? 0).compareTo(
                              int.tryParse('${b.key}') ?? 0,
                            ),
                          ))
                        .map((e) => '${e.value}')
                        .join('、'),
                ].where((s) => s.isNotEmpty).join(' · '),
                style: TextStyle(fontSize: 11.5, color: p.inkSoft),
              ),
              onTap: () => onOpenNotes('记录'),
            ),
        ],
      );
    }

    if (calendar.isEmpty) {
      return _EmptyProfilePanel(
        icon: Icons.calendar_today_outlined,
        title: '还没有排好的膳食计划',
        actionLabel: '去排一餐',
        onTap: onOpenCalendar,
      );
    }
    return Column(
      children: [
        for (final row in calendar.take(3))
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.event_note_outlined, color: p.brass),
            title: Text(
              (row['title'] as String?) ?? '膳食计划',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: Wc.fontSans,
                fontWeight: FontWeight.w600,
                color: p.ink,
              ),
            ),
            subtitle: Text(
              '${row['date'] ?? ''} · ${row['slot'] ?? ''}',
              style: TextStyle(fontSize: 11.5, color: p.inkSoft),
            ),
            onTap: onOpenCalendar,
          ),
      ],
    );
  }
}

class _EmptyProfilePanel extends StatelessWidget {
  const _EmptyProfilePanel({
    required this.icon,
    required this.title,
    required this.actionLabel,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String actionLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Column(
        children: [
          Icon(icon, size: 24, color: p.faint),
          const SizedBox(height: 6),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: Wc.fontSans,
              fontSize: 12.5,
              color: p.inkSoft,
            ),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: onTap,
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              actionLabel,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: p.accent,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroStat extends StatelessWidget {
  const _HeroStat({required this.value, required this.label, this.onTap});

  final String value;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                value,
                style: TextStyle(
                  fontFamily: Wc.fontSans,
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                  color: p.ink,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: Wc.fontSans,
                  fontSize: 11,
                  color: p.inkSoft,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
