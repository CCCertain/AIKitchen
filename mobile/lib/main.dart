import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart' show rootBundle, PlatformException;

import 'recipe_cover.dart'
    show installRecipeCovers, recipeCoverAsset, RecipeThumbnail;
import 'recipe_data.dart';
import 'wechef_brand.dart';

import 'package:material_ui/material_ui.dart';

import 'crew_roster.dart';
import 'kitchen_editing.dart';
import 'meal_config_pages.dart';
import 'meal_timing_page.dart';
import 'step_title_formatter.dart';
import 'wechef_atmosphere.dart';
import 'wechef_auth.dart';
import 'wechef_theme.dart';

import 'cooking_session.dart';
import 'cooking_step_list.dart';
import 'cook_assignments.dart';
import 'table_cooking.dart';
import 'kitchen_equipment.dart';
import 'kitchen_hub.dart';
import 'kitchen_notes.dart';
import 'meal_calendar.dart';
import 'recipe_catalog.dart';
import 'kitchen_store.dart';
import 'model_connection.dart';
import 'meal_planner.dart';
import 'menu_adjustments.dart';
import 'serving_plan.dart';
import 'taste_insights.dart';

export 'wechef_brand.dart' show appDisplayName;
part 'meal_team.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final assets = await Future.wait([
    rootBundle.loadString(recipeDataAsset),
    rootBundle.loadString(recipeLocalizationAsset),
    rootBundle.loadString(recipeCoverAsset),
    rootBundle.loadString('$desktopAssetDirectory/recipe_library.json'),
    rootBundle.loadString('$desktopAssetDirectory/recipe_localizations.json'),
    rootBundle.loadString('$desktopAssetDirectory/recipe_covers.json'),
  ]);
  final (legacy, published) = await compute(_loadCatalogs, assets);
  installRecipeData(legacy, published: published);
  installRecipeCovers(assets[2], published: assets[5]);
  await kitchen.load();
  wechefMood.hydrateFromStore();
  runApp(const MyApp());
}

(List<Dish>, List<Dish>) _loadCatalogs(List<String> assets) => (
  readRecipeData(assets[0], localization: assets[1]),
  readRecipeData(assets[3], localization: assets[4]),
);

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: wechefMood,
    builder: (context, _) => MaterialApp(
      title: appDisplayName,
      debugShowCheckedModeBanner: false,
      theme: buildWechefTheme(Brightness.light),
      darkTheme: buildWechefTheme(Brightness.dark),
      themeMode: wechefMood.themeModeFor(DateTime.now()),
      home: WechefAuthGate(
        child: KitchenHub(
          onDesign: (page, slot) => Navigator.of(page).push<void>(
            MaterialPageRoute(builder: (_) => MealRequestPage(slot: slot)),
          ),
          onArrange: (page, ids, slot, {day, people}) => Navigator.of(page).push<void>(
            MaterialPageRoute(
              builder: (_) => MealRequestPage(
                forArrangement: true,
                initialDishes: ids,
                initialPeople: people,
                slot: slot,
                day: day,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class MealRequestPage extends StatefulWidget {
  const MealRequestPage({
    super.key,
    this.slot,
    this.day,
    this.forArrangement = false,
    this.initialDishes = const [],
    this.initialPeople,
    this.clock = DateTime.now,
  });
  final MealSlot? slot;
  final DateTime? day;
  final bool forArrangement;
  final List<String> initialDishes;
  final int? initialPeople;
  final DateTime Function() clock;

  @override
  State<MealRequestPage> createState() => _MealRequestPageState();
}

class _MealRequestPageState extends State<MealRequestPage> {
  final _request = TextEditingController();
  final _requestFocus = FocusNode();
  final _errorAnchor = GlobalKey();
  late List<String> _selectedDishes = List.of(widget.initialDishes);
  var _fillMenu = false;

  // 三项独立配置状态（手动修改后优先级高于自然语言解析）
  int? _manualPeople;
  String _inventoryText = '';
  String _avoidText = '';
  var _stapleChoice = StapleType.rice;
  var _stapleManuallySet = false;
  var _defaults = const KitchenEquipment();
  List<CookMember> _crew = [CrewRoster.defaultSelf()];
  bool _manualCrew = false;
  bool _manualBurners = false;
  bool _manualWok = false;

  var _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _requestFocus.addListener(() {
      if (mounted) setState(() {});
    });
    kitchen.load().then((_) {
      if (!mounted) return;
      final saved = widget.day != null && widget.slot != null
          ? calendarMeal(widget.day!, widget.slot!)
          : const <String, dynamic>{};
      final roster = CrewRoster.savedRoster();
      final savedIds = CrewRoster.savedSelectedIds(roster);
      var initialCrew = CrewRoster.resolveSelected(savedIds, roster);

      final savedEquipValue = saved['equipment'];
      final loadedEquip = savedEquipValue is Map
          ? KitchenEquipment.fromJson(
              Map<String, dynamic>.from(savedEquipValue),
            )
          : KitchenEquipment.saved();

      if (saved['cook_members'] is List) {
        final members = [
          for (final row in saved['cook_members'] as List)
            if (row is Map)
              CookMember.fromJson(Map<String, dynamic>.from(row)),
        ];
        if (members.isNotEmpty) {
          initialCrew = members;
        }
      } else if (saved['crew_ids'] is List) {
        final ids = (saved['crew_ids'] as List).whereType<String>().toList();
        if (ids.isNotEmpty) {
          initialCrew = CrewRoster.resolveSelected(ids, roster);
        }
      } else if ((savedEquipValue is Map || !CrewRoster.hasSavedSelection) &&
          loadedEquip.cooks > 0 &&
          loadedEquip.cooks != initialCrew.length) {
        initialCrew = CrewRoster.matchCount(
          initialCrew,
          roster,
          loadedEquip.cooks,
        );
      }

      // 将历史厨房配置里的技能档位合并到对应成员（若成员本身尚未设置）
      if (loadedEquip.cookTiers.isNotEmpty) {
        initialCrew = [
          for (var i = 0; i < initialCrew.length; i++)
            initialCrew[i].skillTiers.isNotEmpty
                ? initialCrew[i]
                : initialCrew[i].copyWith(
                    skillTiers:
                        loadedEquip.cookTiers['备餐人 ${i + 1}'] ?? const {},
                  ),
        ];
      }

      setState(() {
        if (saved['people'] case final int people when _manualPeople == null) {
          _manualPeople = people.clamp(1, 16);
        }
        _defaults = loadedEquip;
        _crew = initialCrew;
      });
    });
  }

  @override
  void dispose() {
    _request.dispose();
    _requestFocus.dispose();
    super.dispose();
  }

  int get _effectivePeople =>
      _manualPeople ??
      _mealContext(_request.text).people ??
      widget.initialPeople ??
      (widget.forArrangement && _request.text.trim().isEmpty ? 2 : 4);

  List<CookMember> get _effectiveCrew {
    if (_manualCrew) return _crew;
    final parsedCooks = kitchenCounts(_request.text).cooks;
    if (parsedCooks == null || parsedCooks == _crew.length) return _crew;
    return CrewRoster.matchCount(_crew, CrewRoster.savedRoster(), parsedCooks);
  }

  KitchenEquipment get _equipment {
    final parsed = kitchenCounts(_request.text);
    final pans = _manualWok ? null : parsed.woks;
    final activeCrew = _effectiveCrew;
    return _defaults.copyWith(
      cooks: activeCrew.length,
      burners: _manualBurners ? null : parsed.burners,
      wok: pans == null ? null : pans > 0,
      wokCount: pans == null ? null : math.max(1, pans),
      cookTiers: CrewRoster.laneTiers(activeCrew),
    );
  }

  DateTime? _calendarSlotServeAt() {
    if (widget.day == null) return null;
    final day = widget.day!;
    final hour = switch (widget.slot) {
      MealSlot.breakfast => 8,
      MealSlot.lunch => 12,
      MealSlot.dinner => 18,
      null => 18,
    };
    return DateTime(day.year, day.month, day.day, hour);
  }

  Future<void> _selectDishes() async {
    final result = await pickDishes(context, _selectedDishes);
    if (mounted && result != null) setState(() => _selectedDishes = result);
  }

  Future<void> _openDinersAndIngredients() async {
    FocusScope.of(context).unfocus();
    final updated = await Navigator.of(context).push<DinersIngredientsConfig>(
      MaterialPageRoute(
        builder: (_) => MealDinersIngredientsPage(
          initial: DinersIngredientsConfig(
            people: _effectivePeople,
            inventory: _inventoryText,
            avoid: _avoidText,
          ),
        ),
      ),
    );
    if (!mounted || updated == null) return;
    setState(() {
      _manualPeople = updated.people;
      _inventoryText = updated.inventory;
      _avoidText = updated.avoid;
    });
  }

  Future<void> _openEquipmentConfig() async {
    FocusScope.of(context).unfocus();
    final current = _equipment;
    final updated = await Navigator.of(context).push<KitchenEquipment>(
      MaterialPageRoute(
        builder: (_) => MealEquipmentPage(initial: current),
      ),
    );
    if (!mounted || updated == null) return;
    setState(() {
      _manualBurners = true;
      _manualWok = true;
      _defaults = updated.copyWith(cooks: _crew.length);
    });
  }

  Future<void> _openCrewConfig() async {
    FocusScope.of(context).unfocus();
    final picked = await Navigator.of(context).push<List<CookMember>>(
      MaterialPageRoute(
        builder: (_) => CrewManagementPage(
          initialSelectedIds: _effectiveCrew.map((m) => m.id).toList(),
        ),
      ),
    );
    if (!mounted || picked == null || picked.isEmpty) return;
    setState(() {
      _crew = picked;
      _manualCrew = true;
      _defaults = _defaults.copyWith(
        cooks: picked.length,
        cookTiers: CrewRoster.laneTiers(picked),
      );
    });
  }

  void _showError(String message) {
    setState(() => _error = message);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final anchor = _errorAnchor.currentContext;
      if (anchor != null) {
        Scrollable.ensureVisible(
          anchor,
          duration: const Duration(milliseconds: 220),
        );
      }
    });
  }

  Future<String?> _askMealDirection(String description) {
    final hasTaste = RegExp(r'清淡|清爽|少油|少盐|不辣|吃辣|酸甜|酸辣|下饭')
        .hasMatch(description);
    final options = hasTaste
        ? ['搭一点主食', '以家常炒菜为主', '做法尽量简单省时']
        : ['清爽家常', '想吃下饭的菜', '想吃酸甜口'];
    return showDialog<String>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: Text(hasTaste ? '这餐想怎么搭配？' : '今天更想吃哪种口味？'),
        children: [
          for (final option in options)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialog, option),
              child: Text(option),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialog, ''),
            child: const Text('还没想好，直接推荐'),
          ),
        ],
      ),
    );
  }

  Future<void> _arrange({required bool withModel}) async {
    if (_loading) return;
    FocusScope.of(context).unfocus();
    final description = _request.text.trim();
    final activeCrew = _effectiveCrew;
    final equipment = _equipment;
    final hasExtraInput =
        _manualPeople != null ||
        _inventoryText.trim().isNotEmpty ||
        _avoidText.trim().isNotEmpty;
    if (description.isEmpty && !hasExtraInput && _selectedDishes.isEmpty) {
      _showError('请先描述这顿饭，或直接挑选想做的菜品。');
      return;
    }
    final legacyIntent = recipeRequest(description);
    if (legacyIntent.unavailable && _selectedDishes.isEmpty) {
      _showError('菜谱库里暂时没有找到这道菜，试试换个菜名或用主要食材来找。');
      return;
    }
    final exact = _fillMenu && _selectedDishes.isNotEmpty
        ? const <Dish>[]
        : _selectedDishes.isNotEmpty
        ? _selectedDishes.map(recipeById).whereType<Dish>().toList()
        : legacyIntent.exact
        ? legacyIntent.dishes
        : const <Dish>[];
    final namedIds = {
      ..._selectedDishes,
      for (final d in (exact.isEmpty ? legacyIntent.dishes : exact)) d.id,
    };
    final legacyRequestedCount = legacyIntent.requestedCount;
    final single = exact.isEmpty
        ? (_selectedDishes.isEmpty && legacyIntent.single)
        : exact.length == 1;
    final prefs = kitchen.object('preferences');
    final completed = kitchen.rows('cooked');
    final recentMenus = kitchen.rows('menu_suggestions');
    final recentSuggestions = <String>{
      for (final record in recentMenus.take(2))
        if (record['dish_ids'] is List)
          ...(record['dish_ids'] as List).whereType<String>(),
    };
    final explicitAvoid = [
      _avoidText.trim(),
      '${prefs['忌口'] ?? ''}'.trim(),
    ].where((text) => text.isNotEmpty).join(' ');

    setState(() {
      _error = null;
      _loading = true;
    });
    try {
      RequirementIntent? parsed;
      String? requirementProblem;
      if (withModel && description.isNotEmpty) {
        try {
          parsed = await _parseRequirements(
            description,
            people: _manualPeople,
            avoid: explicitAvoid,
          );
        } on MealProblem catch (error) {
          requirementProblem = error.message;
        }
      }
      if (!mounted) return;
      final wantsDirection =
          exact.isEmpty &&
          (parsed != null ? parsed.mealIdeas : needsMealIdeas(description));
      final direction = wantsDirection
          ? await _askMealDirection(description)
          : '';
      if (!mounted || direction == null) return;
      final intent = parsed != null && direction.isNotEmpty
          ? parsed.applyDirection(direction)
          : parsed;
      final requestedCount =
          intent?.dishCount ?? (parsed == null ? legacyRequestedCount : null);
      if (requestedCount != null &&
          (requestedCount < 1 || requestedCount > 8)) {
        _showError('一餐可安排 1 到 8 道，请调整菜数。');
        return;
      }

      final now = widget.clock();
      final calendarTarget = _calendarSlotServeAt();
      final detectedServeAt =
          calendarTarget ??
          (intent?.serveInMinutes != null
              ? now.add(Duration(minutes: intent!.serveInMinutes!))
              : parseRequestedServeTime(description, now));

      // 初次排程基准时刻：若有明确识别或日历预约时间则用之，否则使用“现在起约2小时”作为宽松基准，
      // 最终准确时间在任务 08 的开饭时间确认页由用户确认（「现在开始」或「预约开饭」）。
      final planningTarget =
          detectedServeAt != null && detectedServeAt.isAfter(now)
          ? detectedServeAt
          : now.add(const Duration(minutes: 120));

      final inferred = _mealContext(description);
      // 原则：用户明确手动设置的人数优先于自然语言解析结果。
      final people =
          _manualPeople ??
          intent?.people ??
          (parsed == null ? inferred.people : null) ??
          widget.initialPeople ??
          (widget.forArrangement && description.isEmpty ? 2 : 4);
      final scene = intent?.scene ?? (parsed == null ? inferred.scene : '家常');
      final historyRequest = parsed == null
          ? description
          : parsed.mealIdeas
          ? '不知道吃什么'
          : '';
      final cookingHistory = exact.isEmpty
          ? cookingHistoryFor(historyRequest, completed)
          : const <CookedDish>[];
      final historyTastes = exact.isEmpty
          ? cookingTasteClues(completed)
          : const <String, int>{};
      // 主食选择优先级（方案 3）：手动点过选择器则以按钮为准；否则跟随文本识别，无识别结果用当前选项（默认米饭）。
      var resolvedStaple = _stapleManuallySet
          ? _stapleChoice
          : (parseStapleTypeFromText(description) ?? _stapleChoice);
      if (!_stapleManuallySet && intent?.skipStaple == true) {
        resolvedStaple = StapleType.none;
      }
      final useStaplePlan = exact.isEmpty && !single;

      MealBrief briefFor(int count) => MealBrief(
        scene: scene,
        people: people,
        count: count,
        stapleType: useStaplePlan ? resolvedStaple : null,
        serveAt: planningTarget,
        request: [
          if (widget.slot != null) widget.slot!.label,
          description,
          if (direction.isNotEmpty) direction,
        ].join(' '),
        historyTastes: historyTastes,
        recentSuggestions: recentSuggestions,
        savedTaste: [
          if (prefs['咸淡'] case final String salt) salt == '偏淡' ? '清淡' : salt,
          '${prefs['辣度'] ?? ''}',
          '${prefs['自定义口味'] ?? ''}',
        ].join(' '),
        avoid: explicitAvoid,
        cooks: activeCrew.length,
        burners: equipment.burners,
        hasWok: equipment.wok,
        hasSteamer: equipment.steamer,
        hasRiceCooker: equipment.riceCooker,
        hasOven: equipment.oven,
        hasMicrowave: equipment.microwave,
        toolQuantities: equipment.toolQuantities,
        cookSkills: CrewRoster.laneSkills(activeCrew),
        inventory: {
          ...ingredientNames(_inventoryText),
          ...parseInventoryFromText(description),
        },
        locked: namedIds,
        favorites: kitchen.favorites,
        lessLiked: kitchen.lessLiked,
        cookingHistory: cookingHistory,
        completedRecipeCounts: completedRecipeCounts(completed),
        goal: intent?.goal ?? prefs['饮食目标']?.toString() ?? '',
        skill: intent?.skill ?? prefs['难度']?.toString() ?? '',
        intent: intent,
      );

      await rememberTasteClues(description);
      if (!mounted) return;
      final fixedCount = single ? 1 : requestedCount;
      final namedNonStapleCount = namedIds
          .where((id) => recipeById(id)?.tableRole != TableRole.staple)
          .length;
      final lockedForCountCheck = useStaplePlan
          ? namedNonStapleCount
          : namedIds.length;
      if (_fillMenu &&
          _selectedDishes.isNotEmpty &&
          fixedCount != null &&
          fixedCount <= lockedForCountCheck) {
        throw const MealProblem('已选菜已达到要求的菜数，请增加菜数或选择只做选好的。');
      }
      final constraints = briefFor(fixedCount ?? 1);
      final candidates = constraints.candidates();

      if (single && exact.length == 1) {
        final dish = exact.single;
        if (!constraints.allowsIngredients(dish)) {
          throw const MealProblem('这道菜和你本次填写的忌口有冲突，请先核对食材。');
        }
        await _showSingleRecipe(
          dish,
          constraints,
          candidates,
          crew: activeCrew,
          equipment: equipment,
          detectedServeAt: detectedServeAt,
          analyze: widget.forArrangement && withModel,
        );
        return;
      }
      if (candidates.isEmpty) {
        throw const MealProblem('目前的忌口和厨具条件下没有可用的菜谱。');
      }
      if (!candidates
          .map((dish) => dish.id)
          .toSet()
          .containsAll(constraints.locked)) {
        throw const MealProblem('指定的菜品与当前忌口或厨具条件有冲突，请检查后重试。');
      }

      ModelMenu? model;
      List<Dish>? proposed;
      String? modelProblem;
      if (withModel && exact.isEmpty) {
        try {
          final recommendation = await _proposeWithModel(
            constraints,
            candidates,
            fixedCount: fixedCount,
          );
          proposed = _checkProposal(
            constraints,
            candidates,
            recommendation.ids,
            fixedCount: fixedCount,
          );
          model = recommendation;
        } on MealProblem catch (error) {
          modelProblem = error.message;
        }
      }
      if (!mounted) return;
      var menu = exact.isNotEmpty
          ? exact
          : proposed ??
                (fixedCount != null
                    ? chooseMenu(constraints, candidates)
                    : _offlineMenu(constraints, candidates, briefFor));
      // 模型已结合自由描述选菜，不能用本地搭配分覆盖标签外偏好。
      void rememberSuggestion() {
        if (exact.isNotEmpty) return;
        unawaited(
          kitchen
              .put('menu_suggestions', [
                {'dish_ids': menu.map((dish) => dish.id).toList()},
                ...recentMenus.take(1),
              ])
              .onError<PlatformException>((_, _) {}),
        );
      }

      var brief = briefFor(
        useStaplePlan
            ? menu.where((d) => d.tableRole != TableRole.staple).length
            : menu.length,
      );
      if (!mounted) return;
      if (single || menu.length == 1) {
        rememberSuggestion();
        await _showSingleRecipe(
          menu.first,
          brief,
          candidates,
          crew: activeCrew,
          equipment: equipment,
          detectedServeAt: detectedServeAt,
          analyze: widget.forArrangement && withModel,
        );
        return;
      }

      final checkedAt = widget.clock();
      ServingPlan previewMenu(List<Dish> selection, MealBrief request) =>
          planMealPreview(
            request,
            selection,
            availableFrom: checkedAt,
            scheduledAt: detectedServeAt,
            portionBases: kitchen.recipePortionBases,
          );
      var preview = previewMenu(menu, brief);
      final hasDeadline =
          detectedServeAt != null && detectedServeAt.isAfter(checkedAt);
      if (model != null &&
          hasDeadline &&
          preview.status != ServingStatus.feasible) {
        try {
          final fallback = fixedCount == null
              ? _offlineMenu(constraints, candidates, briefFor)
              : chooseMenu(constraints, candidates);
          final fallbackBrief = briefFor(
            useStaplePlan
                ? fallback.where((d) => d.tableRole != TableRole.staple).length
                : fallback.length,
          );
          final candidate = previewMenu(fallback, fallbackBrief);
          if (candidate.status == ServingStatus.feasible) {
            menu = fallback;
            brief = fallbackBrief;
            preview = candidate;
            model = null;
            modelProblem = '已按厨具与耗时重新搭配。';
          }
        } on MealProblem {
          // 保留有效菜单，展示真实排程结果。
        }
      }
      if (exact.isEmpty &&
          hasDeadline &&
          preview.status != ServingStatus.feasible) {
        final swap = feasibleMenuSwap(
          tableAdjustments((
            (
              brief: brief,
              menu: menu,
              candidates: shortlistRecipes(brief, candidates, 24),
              availableFrom: checkedAt,
              prepared: const <String>{},
              baseline: preview,
            ),
            kitchen.recipePortionBases,
            const <String, double>{},
          )),
        );
        if (swap != null) {
          final checked = previewMenu(swap.menu, brief);
          if (checked.status == ServingStatus.feasible) {
            menu = swap.menu;
            preview = checked;
            if (model != null) {
              model = null;
              modelProblem = '已按目标时间调整做法或菜品。';
            }
          }
        }
      }
      if (exact.isEmpty &&
          hasDeadline &&
          model == null &&
          preview.status != ServingStatus.feasible &&
          menu.length >= 3 &&
          menu.length - brief.locked.length >= 2) {
        final ids = await compute(findTimedPair, (
          brief: brief,
          menu: menu,
          candidates: timedCandidates(brief, candidates),
          availableFrom: checkedAt,
          portionBases: kitchen.recipePortionBases,
        ));
        if (!mounted) return;
        if (ids != null) {
          final revised = _checkProposal(
            brief,
            candidates,
            ids,
            fixedCount: brief.stapleType != null ? brief.count : menu.length,
          );
          final verified = previewMenu(revised, brief);
          if (verified.status == ServingStatus.feasible) {
            menu = revised;
            preview = verified;
          }
        }
      }
      // 在线方案已在服务端校验，端侧去重会破坏明确的重复主料偏好和推荐理由。
      if (model == null && exact.isEmpty && menu.length >= 2) {
        final varied = enforceMainIngredientVariety(brief, menu, candidates);
        menu = varied;
        preview = previewMenu(menu, brief);
      }
      rememberSuggestion();
      final summary = exact.isNotEmpty
          ? '按你指定的菜品整理'
          : model != null
          ? '${requirementProblem == null ? '推荐理由' : '本机理解需求后的推荐'} · ${model.reason}'
          : modelProblem != null
          ? '已用本机菜谱搭配。${_friendlyModelProblem(modelProblem)}'
          : requirementProblem != null
          ? '本机规划完成。$requirementProblem'
          : '离线菜谱推荐';

      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => _MealRecipesPage(
            brief: brief,
            menu: menu,
            crew: activeCrew,
            summary: summary,
            preview: preview,
            checkedAt: checkedAt,
            clock: widget.clock,
            equipment: equipment,
            mealSlot: widget.slot,
            candidates: candidates,
            detectedServeAt: detectedServeAt,
            initialScheduled: calendarTarget != null,
            modelReason: model?.reason,
            analyze:
                widget.forArrangement && withModel && modelProblem == null,
          ),
        ),
      );
    } on MealProblem catch (error) {
      if (mounted) _showError(error.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _showSingleRecipe(
    Dish dish,
    MealBrief brief,
    List<Dish> candidates, {
    required List<CookMember> crew,
    required KitchenEquipment equipment,
    required DateTime? detectedServeAt,
    required bool analyze,
  }) => openRecipe(
    context,
    dish,
    brief.people,
    onPlan: !candidates.contains(dish)
        ? null
        : (page, people) {
            final adjusted = brief.withPeople(people);
            final options = adjusted.candidates();
            if (!options.contains(dish)) {
              ScaffoldMessenger.of(page).showSnackBar(
                const SnackBar(content: Text('这道菜与当前厨具或忌口条件不匹配。')),
              );
              return;
            }
            Navigator.of(page).push(
              MaterialPageRoute<void>(
                builder: (_) => MealTimingPage(
                  brief: adjusted,
                  clock: widget.clock,
                  candidates: options,
                  menu: [dish],
                  crew: crew,
                  equipment: equipment,
                  detectedServeAt: detectedServeAt,
                  analyze: analyze,
                  onOpenTimeline: _pushTimelinePage,
                ),
              ),
            );
          },
  );

  Future<void> _swapSelectedDish(int index) async {
    final currentId = _selectedDishes[index];
    final current = recipeById(currentId);
    final keptIds = Set<String>.of(_selectedDishes)..remove(currentId);
    final options = dishes
        .where((dish) => !keptIds.contains(dish.id) && dish.id != currentId)
        .take(24)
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
                current == null ? '换一道菜' : '替换「${current.name}」',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            for (final item in options)
              ListTile(
                leading: RecipeThumbnail(dish: item),
                title: Text(item.name),
                subtitle: Text('${item.category} · 约 ${_dishMinutes(item)} 分钟'),
                onTap: () => Navigator.pop(sheet, item),
              ),
          ],
        ),
      ),
    );
    if (choice != null && mounted) {
      setState(() => _selectedDishes[index] = choice.id);
    }
  }

  String _dinersSummary() {
    final invCount = ingredientNames(_inventoryText).length;
    final avoidCount = _avoidText
        .split(RegExp(r'[、，,；;\s]+'))
        .where((e) => e.trim().isNotEmpty)
        .length;
    final parts = <String>[
      '$_effectivePeople 人用餐',
      if (invCount > 0) '已有 $invCount 种食材',
      if (avoidCount > 0) '忌口 $avoidCount 项',
    ];
    return parts.join(' · ');
  }

  String _equipmentSummary(KitchenEquipment eq) {
    final parts = <String>[
      '${eq.burners} 个灶口',
      if (eq.wok) '${eq.wokCount} 口炒锅',
      if (eq.steamer) '${eq.steamerCount} 口蒸锅',
      if (eq.riceCooker) '电饭锅',
      if (eq.oven) '烤箱',
      if (eq.microwave) '微波炉',
    ];
    return parts.take(3).join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final equipment = _equipment;
    final activeCrew = _effectiveCrew;
    final describedPeople = _mealContext(_request.text).people;
    final detectedTime = parseRequestedServeTime(_request.text, widget.clock());
    final selectedObjects = [
      for (final id in _selectedDishes) ?recipeById(id),
    ];
    final focused = _requestFocus.hasFocus;

    return WechefAtmosphereBackdrop(
      isNight: p.isDark,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          title: Text(
            widget.slot != null ? '定制${widget.slot!.label}' : '定制一桌菜',
            style: Wc.serifTitle(p.ink, size: 20),
          ),
        ),
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // ========== 1. 页面主视觉焦点：需求输入 ==========
                  AnimatedContainer(
                    duration: Wc.fast,
                    curve: Wc.curve,
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                    decoration: BoxDecoration(
                      color: p.surface,
                      borderRadius: BorderRadius.circular(Wc.radiusLg),
                      border: Border.all(
                        color: focused
                            ? p.accent.withValues(alpha: 0.58)
                            : p.glassEdge,
                        width: focused ? 1.4 : 0.9,
                      ),
                      boxShadow: focused
                          ? [
                              BoxShadow(
                                color: p.accent.withValues(
                                  alpha: p.isDark ? 0.16 : 0.10,
                                ),
                                blurRadius: 24,
                                offset: const Offset(0, 8),
                              ),
                            ]
                          : Wc.cardShadow,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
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
                            Text(
                              '需求输入',
                              key: const ValueKey('meal-request-heading'),
                              style: Wc.serifTitle(
                                p.ink,
                                size: 19,
                              ).copyWith(fontWeight: FontWeight.w700),
                            ),
                            const Spacer(),
                            if (_request.text.isNotEmpty)
                              TextButton(
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(0, 30),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  foregroundColor: p.faint,
                                ),
                                onPressed: () {
                                  _request.clear();
                                  setState(() {
                                    if (!_stapleManuallySet) {
                                      _stapleChoice = StapleType.rice;
                                    }
                                  });
                                },
                                child: const Text(
                                  '清空',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          key: const Key('meal-description'),
                          controller: _request,
                          focusNode: _requestFocus,
                          cursorHeight: kitchenCaretHeight(context),
                          onChanged: (value) => setState(() {
                            if (!_stapleManuallySet) {
                              _stapleChoice =
                                  parseStapleTypeFromText(value) ??
                                  StapleType.rice;
                            }
                          }),
                          minLines: 3,
                          maxLines: 5,
                          maxLength: 800,
                          style: TextStyle(
                            fontFamily: Wc.fontSans,
                            fontSize: 15.5,
                            height: 1.52,
                            color: p.ink,
                          ),
                          decoration: InputDecoration(
                            filled: true,
                            fillColor: p.subtle,
                            counterText: _request.text.length > 600 ? null : '',
                            hintStyle: TextStyle(
                              fontFamily: Wc.fontSans,
                              fontSize: 14,
                              height: 1.5,
                              color: p.faint,
                            ),
                            hintText: selectedObjects.isEmpty
                                ? '说说今天想吃什么，例如：三个人吃，有鸡蛋和西红柿，想做三菜一汤'
                                : '已选好菜品，也可补充口味偏好或忌口（选填）',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(18),
                              borderSide: BorderSide.none,
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(18),
                              borderSide: BorderSide.none,
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(18),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                        if (describedPeople != null && _manualPeople == null ||
                            detectedTime != null) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              if (describedPeople != null &&
                                  _manualPeople == null)
                                WcTag(
                                  '从描述识别到 $describedPeople 人',
                                  positive: true,
                                ),
                              if (detectedTime != null)
                                WcTag(
                                  '识别到 ${formatMealDateTime(detectedTime, widget.clock())} 开饭',
                                  tone: p.warm,
                                ),
                            ],
                          ),
                        ],
                        if (_request.text.isEmpty &&
                            selectedObjects.isEmpty) ...[
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 7,
                            children: [
                              for (final quick in const [
                                '三个人吃，有鸡蛋和西红柿，想做三菜一汤',
                                '今天想吃清淡一点，不吃香菜',
                                '冰箱里有牛肉和土豆，搭配一桌家常菜',
                              ])
                                ActionChip(
                                  label: Text(
                                    quick,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: p.inkSoft,
                                    ),
                                  ),
                                  onPressed: () {
                                    _request.text = quick;
                                    setState(() {
                                      if (!_stapleManuallySet) {
                                        _stapleChoice =
                                            parseStapleTypeFromText(quick) ??
                                            StapleType.rice;
                                      }
                                    });
                                  },
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),

                  const SizedBox(height: 14),
                  _buildStapleSelector(context),
                  const SizedBox(height: 16),

                  // ========== 2. 已选菜品区（自然轻量，支持直接用已选菜规划） ==========
                  if (selectedObjects.isEmpty)
                    InkWell(
                      key: const ValueKey('meal-pick-dishes'),
                      onTap: _selectDishes,
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: p.glass,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: p.glassEdge, width: 0.9),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: p.accentSoft,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(
                                Icons.restaurant_menu_rounded,
                                size: 18,
                                color: p.accent,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '自主选择菜品',
                                    style: TextStyle(
                                      fontFamily: Wc.fontSans,
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                      color: p.ink,
                                    ),
                                  ),
                                  Text(
                                    '从菜谱库直接挑好要做的菜，无需文字输入',
                                    style: TextStyle(
                                      fontFamily: Wc.fontSans,
                                      fontSize: 12,
                                      color: p.inkSoft,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(Icons.add_rounded, color: p.accent, size: 22),
                          ],
                        ),
                      ),
                    )
                  else
                    WcCard(
                      radius: Wc.radiusLg,
                      padding: const EdgeInsets.fromLTRB(16, 14, 14, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '已选 ${selectedObjects.length} 道菜',
                                  style: TextStyle(
                                    fontFamily: Wc.fontSans,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: p.ink,
                                  ),
                                ),
                              ),
                              TextButton.icon(
                                key: const ValueKey('meal-pick-dishes'),
                                onPressed: _selectDishes,
                                icon: const Icon(
                                  Icons.playlist_add_rounded,
                                  size: 18,
                                ),
                                label: const Text('增减菜品'),
                                style: TextButton.styleFrom(
                                  foregroundColor: p.accent,
                                  minimumSize: const Size(0, 34),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            children: [
                              ChoiceChip(
                                label: const Text('只做选好的'),
                                selected: !_fillMenu,
                                showCheckmark: false,
                                onSelected: (_) =>
                                    setState(() => _fillMenu = false),
                              ),
                              ChoiceChip(
                                label: const Text('保留并配齐'),
                                selected: _fillMenu,
                                showCheckmark: false,
                                onSelected: (_) =>
                                    setState(() => _fillMenu = true),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          for (final (index, dish) in selectedObjects.indexed) ...[
                            if (index > 0) Divider(height: 1, color: p.line),
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 7),
                              child: Row(
                                children: [
                                  RecipeThumbnail(dish: dish),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          dish.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: Wc.fontSans,
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w600,
                                            color: p.ink,
                                          ),
                                        ),
                                        Text(
                                          '${dish.category} · 约 ${_dishMinutes(dish)} 分钟',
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
                                    onPressed: () => _swapSelectedDish(index),
                                    style: TextButton.styleFrom(
                                      foregroundColor: p.inkSoft,
                                      minimumSize: const Size(0, 32),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                      ),
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    child: const Text('换菜'),
                                  ),
                                  IconButton(
                                    tooltip: '移除${dish.name}',
                                    visualDensity: VisualDensity.compact,
                                    icon: Icon(
                                      Icons.close_rounded,
                                      size: 18,
                                      color: p.faint,
                                    ),
                                    onPressed: () => setState(
                                      () => _selectedDishes.removeAt(index),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),

                  const SizedBox(height: 16),

                  // ========== 3. 三项独立配置摘要入口（替代原有 ExpansionTile 表单） ==========
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                    child: Text(
                      '本餐条件',
                      style: Wc.microEyebrow(p.inkSoft),
                    ),
                  ),
                  WcGroup(
                    children: [
                      _ConfigSummaryRow(
                        key: const ValueKey('config-diners-row'),
                        icon: Icons.dining_outlined,
                        tone: p.accent,
                        title: '用餐人数与食材',
                        summary: _dinersSummary(),
                        onTap: _openDinersAndIngredients,
                      ),
                      _ConfigSummaryRow(
                        key: const ValueKey('config-equipment-row'),
                        icon: Icons.local_fire_department_outlined,
                        tone: p.warm,
                        title: '本餐厨具',
                        summary: _equipmentSummary(equipment),
                        onTap: _openEquipmentConfig,
                      ),
                      _ConfigSummaryRow(
                        key: const ValueKey('config-crew-row'),
                        icon: Icons.people_outline_rounded,
                        tone: p.slate,
                        title: '备餐人员',
                        summary:
                            '${activeCrew.length} 人 · ${CrewRoster.summaryNames(activeCrew)}',
                        trailingAvatars: activeCrew.take(3).toList(),
                        onTap: _openCrewConfig,
                      ),
                    ],
                  ),

                  if (_error != null) ...[
                    const SizedBox(height: 14),
                    Container(
                      key: _errorAnchor,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: p.dangerSoft,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: p.danger.withValues(alpha: 0.32),
                        ),
                      ),
                      child: Text(
                        _error!,
                        style: TextStyle(
                          color: p.danger,
                          fontWeight: FontWeight.w600,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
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
                  key: const ValueKey('meal-offline-plan-btn'),
                  onPressed: _loading ? null : () => _arrange(withModel: false),
                  child: Text(widget.forArrangement ? '本机规划' : '离线搭配'),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('meal-generate-plan-btn'),
                    onPressed: _loading
                        ? null
                        : () => _arrange(withModel: true),
                    child: Text(
                      _loading
                          ? '正在生成方案…'
                          : _selectedDishes.isNotEmpty && !_fillMenu
                          ? '生成整桌方案'
                          : '生成整桌方案',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
  Widget _buildStapleSelector(BuildContext context) {
    final p = WcPalette.of(context);
    return WcCard(
      key: const ValueKey('meal-staple-selector'),
      radius: Wc.radiusLg,
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                '本餐主食',
                style: Wc.serifTitle(p.ink, size: 15.5).copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _stapleChoice == StapleType.none
                      ? '不额外配主食'
                      : '独立配 1 份，不占菜数',
                  style: TextStyle(
                    fontFamily: Wc.fontSans,
                    fontSize: 12,
                    color: p.inkSoft,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final type in stapleSelectorOptions) ...[
                  ChoiceChip(
                    key: ValueKey('staple-chip-${type.wire}'),
                    label: Text(type.label),
                    selected: _stapleChoice == type,
                    showCheckmark: false,
                    onSelected: (_) => setState(() {
                      _stapleChoice = type;
                      _stapleManuallySet = true;
                    }),
                  ),
                  if (type != stapleSelectorOptions.last) const SizedBox(width: 6),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ConfigSummaryRow extends StatelessWidget {
  const _ConfigSummaryRow({
    super.key,
    required this.icon,
    required this.tone,
    required this.title,
    required this.summary,
    required this.onTap,
    this.trailingAvatars = const [],
  });

  final IconData icon;
  final Color tone;
  final String title;
  final String summary;
  final VoidCallback onTap;
  final List<CookMember> trailingAvatars;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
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
              child: Icon(icon, size: 19, color: tone),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontFamily: Wc.fontSans,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: p.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    summary,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: Wc.fontSans,
                      fontSize: 12.5,
                      color: p.inkSoft,
                    ),
                  ),
                ],
              ),
            ),
            if (trailingAvatars.isNotEmpty) ...[
              const SizedBox(width: 6),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (i, member) in trailingAvatars.indexed)
                    Transform.translate(
                      offset: Offset(-i * 5.0, 0),
                      child: CookAvatarBadge(member: member, size: 24),
                    ),
                ],
              ),
            ],
            Icon(Icons.chevron_right_rounded, color: p.faint),
          ],
        ),
      ),
    );
  }
}

({String scene, int? people}) _mealContext(String description) {
  final scene = RegExp(r'正式|招待|领导|宴请').hasMatch(description)
      ? '正式招待'
      : RegExp(r'朋友|下酒|小聚').hasMatch(description)
      ? '朋友小聚'
      : '家常';
  const diners = r'(?<!\d)([0-9]{1,2}|十[一二三四五六]?|[一二两三四五六七八九])';
  final match =
      RegExp(
        '(?:一家|全家)\\s*$diners\\s*(?:口|个人|人)|$diners\\s*口之家|$diners\\s*(?:个大人|个人|人份|人|位)',
      ).allMatches(description).where((m) {
        final tail = description.substring(m.end).trimLeft();
        return !RegExp(r'^(?:可以|能够|可|能|一起|同时|来|负责){0,3}(?:下厨|做饭|掌勺|做菜|备餐|厨师)')
            .hasMatch(tail);
      }).firstOrNull;
  final term = match?[1] ?? match?[2] ?? match?[3] ?? '';
  const chinese = ['', '一', '二', '三', '四', '五', '六', '七', '八', '九'];
  final int? number =
      int.tryParse(term) ??
      switch (term) {
        '' => null,
        '两' => 2,
        '十' => 10,
        _ when term.startsWith('十') => 10 + chinese.indexOf(term.substring(1)),
        _ => chinese.indexOf(term),
      };
  return (scene: scene, people: number?.clamp(1, 16));
}

List<Dish> _offlineMenu(
  MealBrief brief,
  List<Dish> candidates,
  MealBrief Function(int) atCount,
) {
  final bonus = switch (brief.scene) {
    '正式招待' => 2,
    '朋友小聚' => 1,
    _ => 0,
  };
  final preferred = (brief.people + 1 + bonus).clamp(1, 8);
  final lockedNonStaples = brief.locked
      .where((id) => recipeById(id)?.tableRole != TableRole.staple)
      .length;
  final minimum = brief.stapleType != null
      ? math.max(1, lockedNonStaples)
      : math.max(1, brief.locked.length);
  final most = math.min(candidates.length, math.max(preferred, minimum));
  for (var count = most; count >= minimum; count--) {
    try {
      return chooseMenu(atCount(count), candidates);
    } on MealProblem {
      // 下一个较小的菜数可能更适合当前厨房条件。
    }
  }
  throw const MealProblem('当前条件下无法搭配菜单，请检查忌口或厨房条件。');
}

String _friendlyModelProblem(String problem) {
  if (problem.contains('预算') || problem.contains('候选菜谱条件')) {
    return '智能推荐服务暂不可用，已自动均衡本地菜品，可稍后点「换一桌」重试。';
  }
  if (problem.contains('连不上') || problem.contains('超时')) {
    return '智能推荐响应较慢，已先用本机均衡搭配，可稍后点「换一桌」重试。';
  }
  return problem;
}

List<Dish> _checkProposal(
  MealBrief brief,
  List<Dish> candidates,
  List<String> ids, {
  required int? fixedCount,
}) {
  final byId = {
    for (final dish in dishes) dish.id: dish,
    for (final dish in candidates) dish.id: dish,
  };
  const invalid = MealProblem('这份推荐未通过菜谱条件检查，请重试或离线试用。');
  if (ids.isEmpty ||
      ids.toSet().length != ids.length ||
      !ids.every(byId.containsKey) ||
      !ids.toSet().containsAll(brief.locked)) {
    throw invalid;
  }
  final result = [for (final id in ids) byId[id]!];
  if (result.map((dish) => dish.family).toSet().length != result.length) {
    throw invalid;
  }
  if (brief.stapleType != null) {
    // 启用主食槽时 fixedCount 表示非主食的菜/汤目标道数；主食独立占 1 份。
    if (!isValidStaplePlanMenu(
      brief,
      result,
      fixedNonStapleCount: fixedCount,
    )) {
      throw invalid;
    }
  } else if (ids.length > 8 || (fixedCount != null && ids.length != fixedCount)) {
    throw invalid;
  }
  return result;
}

typedef ModelMenu = ({List<String> ids, String reason});

/// 构造移动端需求解析请求体，保留原话供模型判断经济偏好。
Map<String, Object> buildRequirementParseBody(
  String description, {
  required int? people,
  required String avoid,
}) => {
  'request': description,
  'budget_mode': 'soft',
  'form': {
    'people': ?people,
    if (avoid.isNotEmpty) 'avoid': avoid,
  },
};

/// 清洗需求解析响应：即便旧后端返回了 `budget_cents` 或预算 `evidence`，移动端也强制剥离。
RequirementIntent parseRequirementResponse(Map data) {
  final raw = data['intent'];
  if ((data['source'] != 'deepseek' && data['source'] != 'form') ||
      raw is! Map) {
    throw const MealProblem('没有收到有效的需求解析结果。');
  }
  try {
    return RequirementIntent.fromJson(
      raw.map<String, dynamic>((key, value) => MapEntry(key.toString(), value)),
    ).withoutBudget();
  } on Object {
    throw const MealProblem('没有收到有效的需求解析结果。');
  }
}

Map<String, Object> _lockedCandidateSummary(Dish dish) => {
  'id': dish.id,
  'name': dish.name,
  'kind': dish.category,
  'category': dish.category,
  'course': dish.mealCourse.label,
  'table_role': dish.tableRole.label,
  'animal_flesh': dish.containsAnimalFlesh || dish.usesUnverifiedStock,
  'egg_dairy': dish.containsEggOrDairy,
  'family': dish.family,
  'estimated_minutes': dish.estimatedMinutes,
  'tags': dish.recommendationTags.take(8).toList(),
  'tastes': recipeTastes(dish).take(5).toList(),
  'ingredient_names': dish.amounts
      .where((item) => !item.seasoning)
      .map((item) => item.displayName)
      .take(6)
      .toList(),
  'main_ingredients': mainIngredientsOf(dish),
  'primary_ingredient': primaryIngredientOf(dish),
  if (dish.stapleType != null) 'staple_type': dish.stapleType!.wire,
  'required_resources': {
    for (final step in dish.steps)
      for (final need in step.needs)
        if (need != 'cook' && !need.startsWith('owner_')) need,
  }.toList(),
  'search_text': [
    dish.name,
    dish.category,
    ...dish.tags,
    ...dish.amounts.map((item) => item.name),
    ...dish.amounts.map((item) => item.displayName),
    ...mainIngredientsOf(dish),
  ].join(' ').toLowerCase(),
};

/// 构造移动端推荐菜单请求体：手机只传用餐条件与锁定菜摘要，候选检索交给服务端全库完成。
/// `meal`、`meal.intent` 与 `locked_candidates` 均不含预算或价格字段。
Map<String, Object> buildMenuProposalBody(
  MealBrief brief,
  List<Dish> candidates, {
  required int? fixedCount,
  DateTime? now,
}) {
  final cleanBrief = brief.intent == null
      ? brief
      : brief.copyWith(intent: brief.intent!.withoutBudget());
  final lockedDishes = [
    for (final dish in candidates)
      if (brief.locked.contains(dish.id)) dish,
  ];
  final meal = <String, Object>{
    ...cleanBrief.toJson(
      includeDishCount: fixedCount != null,
      includeFeedback: false,
    ),
    'available_minutes': math.max(
      0,
      cleanBrief.serveAt.difference(now ?? DateTime.now()).inMinutes,
    ),
  };
  return <String, Object>{
    'mode': 'catalog',
    'meal': meal,
    if (lockedDishes.isNotEmpty)
      'locked_candidates': [
        for (final dish in lockedDishes) _lockedCandidateSummary(dish),
      ],
  };
}

Future<ModelMenu> _proposeWithModel(
  MealBrief brief,
  List<Dish> candidates, {
  required int? fixedCount,
}) async {
  final connection = await ModelConnection.current();
  final payload = buildMenuProposalBody(
    brief,
    candidates,
    fixedCount: fixedCount,
  );
  final data = await connection.request(
    '/demo/menu/propose',
    body: payload,
    responseTimeout: const Duration(seconds: 40),
  );
  final ids = data['dish_ids'];
  final reason = data['reason'];
  if (data['source'] != 'deepseek' ||
      ids is! List ||
      !ids.every((id) => id is String) ||
      reason is! String ||
      reason.trim().isEmpty) {
    throw const MealProblem('没有收到模型的有效结果。');
  }
  final reasonPeople = _mealContext(reason).people;
  return (
    ids: ids.cast<String>().toList(),
    reason: reasonPeople != null && reasonPeople != brief.people
        ? '按本餐需求从候选菜谱搭配。'
        : reason,
  );
}

Future<RequirementIntent> _parseRequirements(
  String description, {
  required int? people,
  required String avoid,
}) async {
  final connection = await ModelConnection.current();
  final data = await connection.request(
    '/demo/requirement/parse',
    body: buildRequirementParseBody(
      description,
      people: people,
      avoid: avoid,
    ),
    responseTimeout: const Duration(seconds: 15),
  );
  return parseRequirementResponse(data);
}

void _pushTimelinePage(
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
}) {
  Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => _PlanPage(
        steps: plan.steps,
        begin: plan.begin,
        target: brief.serveAt,
        brief: brief,
        portionFactors: portionFactors,
        menu: menu,
        prepared: prepared,
        preparedAt: preparedAt,
        cookNames: cookNames,
        cookMembers: cookMembers,
        initialStep: initialStep,
      ),
    ),
  );
}

class _MealRecipesPage extends StatefulWidget {
  const _MealRecipesPage({
    required this.brief,
    required this.menu,
    required this.crew,
    required this.summary,
    required this.preview,
    required this.checkedAt,
    required this.clock,
    required this.equipment,
    this.mealSlot,
    required this.candidates,
    this.detectedServeAt,
    this.initialScheduled = false,
    this.modelReason,
    this.analyze = false,
  });

  final List<Dish> candidates;
  final MealBrief brief;
  final List<Dish> menu;
  final List<CookMember> crew;
  final String summary;
  final ServingPlan preview;
  final DateTime checkedAt;
  final DateTime Function() clock;
  final KitchenEquipment equipment;
  final MealSlot? mealSlot;
  final DateTime? detectedServeAt;
  final bool initialScheduled;
  final String? modelReason;
  final bool analyze;

  @override
  State<_MealRecipesPage> createState() => _MealRecipesState();
}

class _MealRecipesState extends State<_MealRecipesPage> with _MealEditing {
  String get summary => edited ? '已按你的选择更新菜单' : widget.summary;
  MealSlot? get mealSlot => widget.mealSlot;

  void _openTiming() {
    refreshPreviewIfNeeded();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MealTimingPage(
          brief: brief,
          candidates: widget.candidates,
          menu: List.of(menu),
          crew: List.of(crew),
          equipment: currentEquipment,
          modelReason: edited ? null : widget.modelReason,
          initialPlan: (plan: preview, checkedAt: checkedAt),
          clock: widget.clock,
          initialScheduled: widget.initialScheduled,
          detectedServeAt: widget.detectedServeAt,
          analyze: widget.analyze,
          onOpenTimeline: _pushTimelinePage,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: kitchen,
    builder: (context, _) => _buildMenu(context),
  );

  Widget _buildMenu(BuildContext context) {
    final p = WcPalette.of(context);
    final portions = mealPortionFactors(
      menu,
      brief.people,
      portionBases: kitchen.recipePortionBases,
    );
    final courses = menu.map((dish) => dish.mealCourse).toSet();
    return WechefAtmosphereBackdrop(
      isNight: p.isDark,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          title: Text('这桌菜单', style: Wc.serifTitle(p.ink, size: 20)),
        ),
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
              children: [
                WcHeroSurface(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(summary, style: Wc.microEyebrow(p.heroAccent)),
                      const SizedBox(height: 6),
                      Text(
                        '${brief.scene} · ${brief.people} 人 · ${menu.length} 道',
                        style: Wc.serifDisplay(p.heroInk, size: 23),
                      ),
                      if (brief.stapleType != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            brief.stapleType == StapleType.none
                                ? '无主食 · 共 ${menu.length} 道菜/汤'
                                : '菜汤 ${menu.where((d) => d.tableRole != TableRole.staple).length} 道 + ${brief.stapleType!.label}主食',
                            key: const Key('menu-staple-plan-note'),
                            style: TextStyle(
                              fontFamily: Wc.fontSans,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: p.heroAccent,
                            ),
                          ),
                        ),
                      const SizedBox(height: 6),
                      Text(
                        '${CrewRoster.modeLabel(crew.length)}（${CrewRoster.summaryNames(crew)}）· 预计制作约 ${preview.minutes} 分钟',
                        style: TextStyle(
                          fontSize: 13.5,
                          color: p.heroMuted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        previewLabel,
                        key: const Key('menu-feasibility'),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          color: p.heroAccent,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                editor(),
                const SizedBox(height: 12),
                crewDivisionSection(),
                const SizedBox(height: 12),
                WcCard(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '搭配 · ${courses.map((course) => course.label).join('、')}',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          color: p.ink,
                        ),
                      ),
                      if (mealCoreCourses.difference(courses) case final missing
                          when missing.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            '本菜单未单列${missing.map((course) => course.label).join('、')}，可按需要补充。',
                            style: TextStyle(fontSize: 13, color: p.inkSoft),
                          ),
                        ),
                      const SizedBox(height: 4),
                      Text(
                        '按 ${brief.people} 人共享换算',
                        style: TextStyle(fontSize: 12.5, color: p.inkSoft),
                      ),
                      const SizedBox(height: 6),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () => addToMealCalendar(
                            context,
                            menu.map((dish) => dish.id).toList(),
                            slot: mealSlot,
                            people: brief.people,
                            equipment: currentEquipment.toJson(),
                            cookNames: CrewRoster.laneNames(crew),
                            cookMembers: CrewRoster.mealSnapshot(crew),
                          ),
                          icon: const Icon(
                            Icons.calendar_month_outlined,
                            size: 18,
                          ),
                          label: const Text('加入膳食计划'),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                const _Heading('各道菜的做法'),
                for (final (index, dish) in menu.indexed)
                  WcCard(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 4,
                    ),
                    child: ExpansionTile(
                      key: PageStorageKey(dish.id),
                      shape: const Border(),
                      collapsedShape: const Border(),
                      tilePadding: EdgeInsets.zero,
                      childrenPadding: const EdgeInsets.only(bottom: 12),
                      initiallyExpanded: index == 0,
                      leading: RecipeThumbnail(dish: dish),
                      subtitle: Text(
                        [
                          if (dish.profile?.originLabel
                              case final String origin)
                            origin,
                          dish.mealCourse.label,
                          mealPortionLabel(
                            dish,
                            brief.people,
                            portions[dish.id] ?? 1,
                            kitchen.recipePortionBases,
                          ),
                        ].join(' · '),
                      ),
                      title: Text(
                        dish.name,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: p.ink,
                        ),
                      ),
                      children: [
                        RecipeDetails(
                          dish: dish,
                          people: brief.people,
                          portionFactor: portions[dish.id] ?? 1,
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
            minimum: const EdgeInsets.fromLTRB(16, 10, 16, 14),
            child: FilledButton(
              key: const ValueKey('menu-confirm-timing-btn'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
              ),
              onPressed: _openTiming,
              child: const Text('确认开饭时间'),
            ),
          ),
        ),
      ),
    );
  }
}

class _PlanPage extends StatefulWidget {
  const _PlanPage({
    required this.steps,
    required this.begin,
    required this.target,
    required this.brief,
    required this.menu,
    required this.portionFactors,
    required this.prepared,
    required this.preparedAt,
    this.cookNames = const {},
    this.cookMembers = const [],
    this.initialStep,
  });
  final MealBrief brief;
  final List<Dish> menu;
  final Map<String, double> portionFactors;
  final Set<String> prepared;
  final int? preparedAt;
  final Map<int, String> cookNames;
  final List<Map<String, Object?>> cookMembers;
  final List<ScheduledStep> steps;
  final DateTime begin;
  final DateTime target;
  final String? initialStep;

  @override
  State<_PlanPage> createState() => _PlanPageState();
}

class _PlanPageState extends State<_PlanPage> {
  var _running = false;
  late String? _focusedStep = widget.initialStep;
  String? _selectedCook;
  final _done = <String>{};
  final _active = <String>{};
  final _extra = <String, int>{};
  late final _graph = buildTableCooking(
    widget.brief,
    widget.menu,
    widget.prepared,
    portionBases: kitchen.recipePortionBases,
    portionFactors: widget.portionFactors,
  );

  @override
  Widget build(BuildContext context) {
    final windows = forecastSteps(widget.steps, _extra);
    final servingSteps = _graph.tasks.where(
      (task) => task.servingWindow != null,
    );
    final end = servingSteps.fold(
      0,
      (latest, task) => math.max(latest, windows[task.id]?.end ?? 0),
    );
    final estimated = widget.begin.add(Duration(minutes: end));
    final served = estimated.isBefore(widget.target)
        ? widget.target
        : estimated;
    final lateBy = served.difference(widget.target);
    final earlyDishes = [
      for (final task in servingSteps)
        if (served
                .difference(
                  widget.begin.add(
                    Duration(minutes: windows[task.id]?.end ?? end),
                  ),
                )
                .inMilliseconds >
            task.servingWindow! * minuteMs)
          task.dish,
    ];
    int phase(ScheduledStep step) => _active.contains(step.id)
        ? 0
        : _done.containsAll(step.dependencies)
        ? 1
        : 2;
    final plannedOrder = {
      for (final (index, step) in widget.steps.indexed) step.id: index,
    };
    final ordered =
        widget.steps.where((step) => !_done.contains(step.id)).toList()
          ..sort((a, b) {
            if (_running) {
              final order = phase(a).compareTo(phase(b));
              if (order != 0) return order;
            }
            final start = windows[a.id]!.start.compareTo(windows[b.id]!.start);
            return start == 0
                ? plannedOrder[a.id]!.compareTo(plannedOrder[b.id]!)
                : start;
          });
    final focused = widget.steps
        .where((step) => step.id == _focusedStep)
        .firstOrNull;
    final multi = widget.brief.cooks > 1;
    final visible = ordered
        .where((s) => matchesCook(s.resources, _selectedCook))
        .toList();
    Widget row(ScheduledStep step, int index) => CookingStepRow(
      key: ValueKey('planned-step-${step.id}'),
      number: index + 1,
      label: !multi && index < 3 ? cookingStepLabels[index] : null,
      step: _scheduledSummary(
        step,
        widget.begin,
        windows[step.id]!,
        cookNames: widget.cookNames,
        guide: _graph.instructions[step.id],
        status: !_running
            ? null
            : switch (phase(step)) {
                0 => '进行中',
                1 => '可开始',
                _ => '待前置工序',
              },
      ),
      onTap: () => setState(() => _focusedStep = step.id),
    );
    return PopScope(
      canPop: focused == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _focusedStep != null) {
          setState(() => _focusedStep = null);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: focused == null
              ? null
              : BackButton(
                  onPressed: () => setState(() => _focusedStep = null),
                ),
          title: Text(_running ? '下厨演练' : '整桌时间线'),
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: WcHeroSurface(
                padding: const EdgeInsets.all(16),
                radius: 22,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _running ? '手动排程演练' : '整桌开饭预测',
                      style: Wc.microEyebrow(WcPalette.of(context).heroAccent),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '预计上桌  ${_clock(served)}',
                      style: Wc.heroClock(
                        WcPalette.of(context).heroInk,
                        size: 26,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      lateBy.inSeconds > 0
                          ? '比目标晚 ${(lateBy.inSeconds / 60).ceil()} 分钟 · 可减少菜数或延后开饭'
                          : '目标 ${_clock(widget.target)} · ${earlyDishes.isEmpty ? '预计可按时上桌' : '部分菜品出锅偏早'}',
                      style: TextStyle(
                        fontSize: 13,
                        color: lateBy.inSeconds > 0
                            ? const Color(0xFFFF8D75)
                            : WcPalette.of(context).heroMuted,
                      ),
                    ),
                    if (_running)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          '完成 ${_done.length} / ${widget.steps.length} 步 · 手动演练',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: WcPalette.of(context).heroAccent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    if (earlyDishes.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          '偏早出菜 · ${earlyDishes.join('、')}',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: WcPalette.of(context).heroMuted,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: ListView(
                key: ValueKey(focused?.id ?? 'planned-step-list'),
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                children: [
                  if (focused != null)
                    _stepDetail(focused, windows[focused.id]!)
                  else if (multi) ...[
                    if (!_running)
                      CookFilter(
                        cooks: widget.brief.resources['cook']!,
                        displayName: _resourceLabel,
                        selected: _selectedCook,
                        hasWaits: ordered.any(
                          (s) => matchesCook(s.resources, ''),
                        ),
                        onSelected: (value) =>
                            setState(() => _selectedCook = value),
                      ),
                    const SizedBox(height: 8),
                    if (visible.isEmpty) const ListTile(title: Text('暂无待做工序')),
                    for (final (index, step) in visible.indexed)
                      row(step, index),
                  ] else ...[
                    for (final (index, step) in ordered.take(3).indexed)
                      row(step, index),
                    if (ordered.isEmpty) const ListTile(title: Text('本轮演练已完成')),
                    if (ordered.length > 3)
                      ExpansionTile(
                        title: Text('其余 ${ordered.length - 3} 步'),
                        children: [
                          for (final (index, step) in ordered.skip(3).indexed)
                            row(step, index + 3),
                        ],
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: _running
            ? null
            : SafeArea(
                top: false,
                minimum: const EdgeInsets.fromLTRB(20, 8, 20, 14),
                child: Row(
                  children: [
                    OutlinedButton(
                      onPressed: () => setState(() {
                        _running = true;
                        _selectedCook = null;
                        _focusedStep = null;
                      }),
                      child: const Text('开始下厨演练'),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => openCooking(
                          context,
                          brief: widget.brief,
                          menu: widget.menu,
                          portionFactors: widget.portionFactors,
                          prepared: widget.prepared,
                          preparedAt: widget.preparedAt,
                          cookSkills: widget.brief.cookSkills,
                          preview: widget.steps,
                          previewBegin: widget.begin,
                          cookNames: widget.cookNames,
                          cookMembers: widget.cookMembers,
                        ),
                        child: const Text('开始实际计时'),
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  String _resourceLabel(String lane) {
    if (lane.startsWith('备餐人 ')) {
      final cook = int.tryParse(lane.substring(4));
      final alias = cook == null ? null : widget.cookNames[cook];
      if (alias != null && alias.isNotEmpty) return alias;
    }
    return lane;
  }

  Widget _stepDetail(ScheduledStep step, ({int start, int end}) window) {
    final p = WcPalette.of(context);
    final canStart = _done.containsAll(step.dependencies);
    final active = _active.contains(step.id);
    final done = _done.contains(step.id);
    String time(int minutes) =>
        _clock(widget.begin.add(Duration(minutes: minutes)));
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${time(window.start)} – ${time(window.end)}',
              style: TextStyle(
                color: p.accent,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '${step.dish} · ${formatStepTitle(step.title)}',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: p.ink,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '预计用时 ${window.end - window.start} 分钟 · ${step.resources.isEmpty ? '等待期间可做其他步骤' : step.resources.map(_resourceLabel).join('、')}',
              style: TextStyle(color: p.success, fontWeight: FontWeight.w600),
            ),
            if (_graph.instructions[step.id] case final guide?
                when guide.isNotEmpty)
              CookingDirections(
                key: ValueKey(step.id),
                id: step.id,
                guide: guide,
              ),
            if (_running)
              if (done)
                const Text('已完成')
              else if (active)
                Wrap(
                  spacing: 8,
                  children: [
                    TextButton(
                      onPressed: () => setState(() {
                        _active.remove(step.id);
                        _done.add(step.id);
                        _focusedStep = null;
                      }),
                      child: const Text('确认完成'),
                    ),
                    OutlinedButton(
                      onPressed: () => setState(
                        () => _extra.update(
                          step.id,
                          (minutes) => minutes + 5,
                          ifAbsent: () => 5,
                        ),
                      ),
                      child: const Text('延误 5 分钟'),
                    ),
                  ],
                )
              else if (canStart)
                TextButton(
                  onPressed: () => setState(() => _active.add(step.id)),
                  child: const Text('开始'),
                )
              else
                const Text('等待前置步骤或厨具'),
          ],
        ),
      ),
    );
  }
}

CookingStepSummary _scheduledSummary(
  ScheduledStep step,
  DateTime begin,
  ({int start, int end}) window, {
  String? status,
  List<CookingInstruction>? guide,
  Map<int, String> cookNames = const {},
}) {
  final cook = step.resources
      .where((lane) => lane.startsWith('备餐人 '))
      .firstOrNull;
  final who = cook == null
      ? '等待 · 可腾手'
      : cookNames[int.tryParse(cook.substring(4))] ?? cook;
  return (
    id: step.id,
    title: {step.dish, cookingAction(step.title, guide)}.join(' · '),
    caption:
        '$who · ${status ?? '${_clock(begin.add(Duration(minutes: window.start)))} 开始'} · ${window.end - window.start} 分钟',
    station: null,
    urgent: false,
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      title,
      style: TextStyle(
        fontFamily: Wc.fontSans,
        fontSize: 17,
        fontWeight: FontWeight.w700,
        color: WcPalette.of(context).ink,
        letterSpacing: -0.2,
      ),
    ),
  );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.surface,
        border: Border.all(color: p.line),
        borderRadius: BorderRadius.circular(Wc.radius),
        boxShadow: p.isDark
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.28),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ]
            : Wc.cardShadow,
      ),
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    );
  }
}

int _dishMinutes(Dish dish) =>
    dish.steps.fold(0, (sum, step) => sum + step.minutes);
String _clock(DateTime time) =>
    '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
