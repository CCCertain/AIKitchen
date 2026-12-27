import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart' show rootBundle, PlatformException;

import 'recipe_cover.dart'
    show installRecipeCovers, recipeCoverAsset, RecipeThumbnail;
import 'recipe_data.dart';
import 'wechef_brand.dart';

import 'package:material_ui/material_ui.dart';

import 'kitchen_editing.dart';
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
import 'meal_assistant_sheet.dart';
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
          onTeam:(page,ids)=>Navigator.of(page).push<void>(MaterialPageRoute(builder:(_)=>MealRequestPage(team:true,initialDishes:ids))),
          onDesign: (page, slot) => Navigator.of(page).push<void>(
            MaterialPageRoute(builder: (_) => MealRequestPage(slot: slot)),
          ),
          onArrange: (page, ids, slot, {day}) => Navigator.of(page).push<void>(
            MaterialPageRoute(
              builder: (_) => MealRequestPage(
                forArrangement: true,
                initialDishes: ids,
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
    this.team=false,
    this.forArrangement = false,
    this.initialDishes = const [],
  });
  final MealSlot? slot;
  final DateTime? day;
  final bool team;
  final bool forArrangement;
  final List<String> initialDishes;

  @override
  State<MealRequestPage> createState() => _MealRequestPageState();
}

class _MealRequestPageState extends State<MealRequestPage> {
  final _form = GlobalKey<FormState>();
  final _request = TextEditingController();
  final _avoid = TextEditingController();
  final _inventory = TextEditingController();
  late List<String> _selectedDishes = List.of(widget.initialDishes);
  late bool _fillMenu=widget.team && widget.initialDishes.length==1;
  final _budget = TextEditingController();
  final _people = TextEditingController();
  final _errorAnchor = GlobalKey();
  late DateTime _serveAt = _defaultServeAt();
  var _defaults = const KitchenEquipment();
  bool _manualCooks = false, _manualBurners = false, _manualWok = false;

  KitchenEquipment get _equipment {
    final parsed = kitchenCounts(_request.text);
    final pans = _manualWok ? null : parsed.woks;
    return _defaults.copyWith(
      cooks: _manualCooks ? null : parsed.cooks,
      burners: _manualBurners ? null : parsed.burners,
      wok: pans == null ? null : pans > 0,
      wokCount: pans == null ? null : math.max(1, pans),
    );
  }

  void _editEquipment(KitchenEquipment next) {
    final before = _equipment;
    setState(() {
      _manualCooks |= before.cooks != next.cooks;
      _manualBurners |= before.burners != next.burners;
      _manualWok |= before.wok != next.wok || before.wokCount != next.wokCount;
      _defaults = next.copyWith(
        cooks: _manualCooks ? next.cooks : _defaults.cooks,
        burners: _manualBurners ? next.burners : _defaults.burners,
        wok: _manualWok ? next.wok : _defaults.wok,
        wokCount: _manualWok ? next.wokCount : _defaults.wokCount,
      );
    });
  }

  var _loading = false;
  var _hasChosenTime = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if(widget.team){_manualCooks=true;_defaults=_defaults.copyWith(cooks:2);}
    kitchen.load().then((_) {
      if (!mounted) return;
      final saved = widget.day != null && widget.slot != null
          ? calendarMeal(widget.day!, widget.slot!)
          : const <String, dynamic>{};
      setState(() {
        if (saved['people'] case final int people when _people.text.isEmpty) {
          _people.text = people.toString();
        }
        final value = saved['equipment'];
        _defaults = value is Map
            ? KitchenEquipment.fromJson(Map<String, dynamic>.from(value))
            : KitchenEquipment.saved();
        if(widget.team)_defaults=_defaults.copyWith(cooks:2);
      });
    });
  }

  DateTime _defaultServeAt() {
    final now = DateTime.now();
    final day = widget.day ?? now;
    final hour = switch (widget.slot) {
      MealSlot.breakfast => 8,
      MealSlot.lunch => 12,
      MealSlot.dinner => 18,
      null => 18,
    };
    final defaultTime = DateTime(day.year, day.month, day.day, hour);
    if (widget.slot != null && defaultTime.isAfter(now)) return defaultTime;
    return DateTime.fromMillisecondsSinceEpoch(
      (now.millisecondsSinceEpoch ~/ minuteMs + 120) * minuteMs,
    );
  }

  Future<void> _selectDishes() async {
    final result = await pickDishes(context, _selectedDishes);
    if (mounted && result != null) setState(() => _selectedDishes = result);
  }

  @override
  void dispose() {
    for (final controller in [_request, _avoid, _budget, _inventory, _people]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _chooseTime() async {
    final now = DateTime.now();
    final initial = _serveAt.isAfter(now) ? _serveAt : now;
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365)),
      helpText: '开饭日期',
      cancelText: '取消',
      confirmText: '下一步',
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
      helpText: '开饭时间',
      cancelText: '取消',
      confirmText: '确定',
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (time == null || !mounted) return;
    setState(() {
      _hasChosenTime = true;
      _serveAt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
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

  Future<bool?> _choosePricePolicy(int priced, int total, int cents) =>
      showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('部分菜品没有价格'),
          content: Text(
            '预算 ${_money(cents)}。符合当前条件的 $total 道菜中，只有 $priced 道有参考价。'
            '若包含缺价菜，只能核对已知小计，整桌可能超出预算。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('返回修改'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('允许缺价菜'),
            ),
            FilledButton(
              onPressed: priced == 0 ? null : () => Navigator.pop(dialog, true),
              child: const Text('只用有价菜'),
            ),
          ],
        ),
      );

  Future<void> _arrange({required bool withModel}) async {
    if (_loading) return;
    FocusScope.of(context).unfocus();
    if (!_form.currentState!.validate()) {
      _showError('请核对人数和预算后再生成安排。');
      return;
    }
    final description = _request.text.trim();
    final equipment = _equipment;
    final hasExtraInput = [
      _people,
      _budget,
      _inventory,
      _avoid,
    ].any((field) => field.text.trim().isNotEmpty);
    if(widget.team && !_fillMenu && _selectedDishes.length==1){
      _showError('双人分工至少需要两道菜，请加菜或选择保留并配齐。');
      return;
    }
    if (description.isEmpty && !hasExtraInput && _selectedDishes.isEmpty) {
      _showError('请先描述这顿饭，或填写一项用餐条件。');
      return;
    }
    final legacyIntent = recipeRequest(description);
    if (legacyIntent.unavailable && _selectedDishes.isEmpty) {
      _showError('菜谱库里暂时没有找到这道菜，试试换个菜名或用主要食材来找。');
      return;
    }
    final exact = _fillMenu && _selectedDishes.isNotEmpty ? const <Dish>[] : _selectedDishes.isNotEmpty
        ? _selectedDishes.map(recipeById).whereType<Dish>().toList()
        : legacyIntent.exact
        ? legacyIntent.dishes
        : const <Dish>[];
    final namedIds = {..._selectedDishes, for(final d in (exact.isEmpty ? legacyIntent.dishes : exact)) d.id};
    final legacyRequestedCount = legacyIntent.requestedCount;
    final single = exact.isEmpty ? (_selectedDishes.isEmpty && legacyIntent.single) : exact.length == 1;
    final prefs = kitchen.object('preferences');
    final completed = kitchen.rows('cooked');
    final recentMenus = kitchen.rows('menu_suggestions');
    final recentSuggestions = <String>{
      for (final record in recentMenus.take(2))
        if (record['dish_ids'] is List)
          ...(record['dish_ids'] as List).whereType<String>(),
    };
    final formPeople = int.tryParse(_people.text.trim());
    final formBudget = double.tryParse(_budget.text.trim());
    final formBudgetCents = formBudget == null
        ? null
        : (formBudget * 100).round();
    final explicitAvoid = [
      _avoid.text.trim(),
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
            people: formPeople,
            budgetCents: formBudgetCents,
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
      DateTime? suggestedServeAt() {
        if (_hasChosenTime || widget.day != null) return null;
        if (intent?.serveInMinutes != null) {
          return DateTime.now().add(Duration(minutes: intent!.serveInMinutes!));
        }
        if (parsed == null) return _suggestedServeAt(description);
        return null;
      }

      final target = suggestedServeAt() ?? _serveAt;
      if (!target.isAfter(DateTime.now()) && !single) {
        _showError('请选择晚于现在的开饭时间。');
        return;
      }
      final inferred = _mealContext(description);
      final people =
          formPeople ??
          intent?.people ??
          (parsed == null ? inferred.people : null) ??
          (widget.forArrangement && description.isEmpty ? 2 : 4);
      final inferredBudget =
          formBudgetCents ?? intent?.budgetCents ?? inferred.budgetCents;
      final cents =
          inferredBudget ??
          math.max(
            people * 4000,
            exact.fold(0, (sum, dish) => sum + dish.costCents(people)),
          );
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
      MealBrief briefFor(int count) => MealBrief(
        scene: scene,
        people: people,
        count: count,
        budgetCents: cents,
        usesDefaultBudget: inferredBudget == null,
        serveAt: target,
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
        cooks: equipment.cooks,
        burners: equipment.burners,
        hasWok: equipment.wok,
        hasSteamer: equipment.steamer,
        hasRiceCooker: equipment.riceCooker,
        hasOven: equipment.oven,
        hasMicrowave: equipment.microwave,
        toolQuantities: equipment.toolQuantities,
        cookSkills: equipment.cookSkills,
        inventory: ingredientNames(_inventory.text),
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
      if(_fillMenu && _selectedDishes.isNotEmpty && fixedCount!=null && fixedCount<=namedIds.length){
        throw const MealProblem('已选菜已达到要求的菜数，请增加菜数或选择只做选好的。');
      }
      final constraints = briefFor(fixedCount ?? 1);
      var candidates = constraints.candidates();
      var requirePrices = inferredBudget != null;
      if (requirePrices) {
        if (exact.fold<int>(0, (sum, dish) => sum + dish.costCents(people)) >
            cents) {
          throw const MealProblem('指定菜的已知价格超过本餐预算，请调整人数或预算。');
        }
        final relevant = exact.isEmpty ? candidates : exact;
        final priced = relevant.where((dish) => dish.hasPrice).length;
        if (priced < relevant.length) {
          final strict = await _choosePricePolicy(
            priced,
            relevant.length,
            cents,
          );
          if (!mounted || strict == null) return;
          requirePrices = strict;
        }
        if (requirePrices) {
          candidates = candidates.where((dish) => dish.hasPrice).toList();
          if (namedIds.any((id) => recipeById(id)?.hasPrice == false)) {
            throw const MealProblem('指定菜缺少参考价，请调整选菜或允许缺价菜。');
          }
          if (exact.isEmpty &&
              fixedCount != null &&
              candidates.length < fixedCount) {
            throw MealProblem(
              '预算内只有 ${candidates.length} 道有价菜，无法搭配 $fixedCount 道。请减少菜数或允许缺价菜。',
            );
          }
        }
      }
      if (single && exact.length == 1) {
        final dish = exact.single;
        if (!constraints.allowsIngredients(dish)) {
          throw const MealProblem('这道菜和你本次填写的忌口有冲突，请先核对食材。');
        }
        await _showSingleRecipe(
          dish,
          constraints,
          candidates,
          requirePrices: requirePrices,
          analyze: widget.forArrangement && withModel,
        );
        return;
      }
      if (candidates.isEmpty) throw const MealProblem('目前的预算、忌口和厨具条件下没有可用的菜谱。');
      if (!candidates
          .map((dish) => dish.id)
          .toSet()
          .containsAll(constraints.locked)) {
        throw const MealProblem('指定的菜品与当前预算、忌口或厨具条件有冲突，请检查后重试。');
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
      if (model != null && menu.length >= 2) {
        final balanced = improveMenuBalance(
          briefFor(menu.length),
          menu,
          candidates,
          availableMinutes: constraints.serveAt
              .difference(DateTime.now())
              .inMinutes,
        );
        if (balanced != menu) {
          menu = balanced;
          model = (
            ids: menu.map((dish) => dish.id).toList(),
            reason: '已按这餐的饮食要求和厨具调整菜品搭配。',
          );
        }
      }
      if (menu.fold(0, (sum, dish) => sum + dish.costCents(people)) > cents) {
        throw const MealProblem('这组菜超过了本餐预算，请调整菜品或预算。');
      }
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

      var brief = briefFor(menu.length);
      if (!mounted) return;
      if (single || menu.length == 1) {
        rememberSuggestion();
        await _showSingleRecipe(
          menu.first,
          brief,
          candidates,
          requirePrices: requirePrices,
          analyze: widget.forArrangement && withModel,
        );
        return;
      }
      final checkedAt = DateTime.now();
      ServingPlan previewMenu(List<Dish> selection, MealBrief request) =>
          planTableForServing(
            request,
            selection,
            availableFrom: checkedAt,
            portionBases: kitchen.recipePortionBases,
          );
      var preview = previewMenu(menu, brief);
      final mix = menuMixPenalty(brief, menu);
      if (model != null &&
          (preview.status != ServingStatus.feasible || mix > 0)) {
        try {
          final fallback = fixedCount == null
              ? _offlineMenu(constraints, candidates, briefFor)
              : chooseMenu(constraints, candidates);
          final fallbackBrief = briefFor(fallback.length);
          final candidate = previewMenu(fallback, fallbackBrief);
          final fallbackMix = menuMixPenalty(fallbackBrief, fallback);
          final betterTiming =
              (preview.status != ServingStatus.feasible &&
                  candidate.status == ServingStatus.feasible) ||
              candidate.lateMinutes < preview.lateMinutes ||
              (candidate.lateMinutes == preview.lateMinutes &&
                  candidate.freshnessPenalty < preview.freshnessPenalty);
          final sameTiming =
              candidate.status == preview.status &&
              candidate.lateMinutes == preview.lateMinutes &&
              candidate.freshnessPenalty == preview.freshnessPenalty;
          if (fallbackMix <= mix &&
              (betterTiming || (sameTiming && fallbackMix < mix))) {
            menu = fallback;
            brief = fallbackBrief;
            preview = candidate;
            model = null;
            modelProblem = '已按开饭时间重新搭配。';
          }
        } on MealProblem {
          // Keep the valid menu and show its actual timing issues.
        }
      }
      if (exact.isEmpty && preview.status != ServingStatus.feasible) {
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
              model = (
                ids: menu.map((dish) => dish.id).toList(),
                reason: '已按这餐的开饭时间调整做法或菜品，保留原有饮食要求和指定菜品。',
              );
            }
          }
        }
      }
      if (exact.isEmpty &&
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
            fixedCount: menu.length,
          );
          final verified = previewMenu(revised, brief);
          if (verified.status == ServingStatus.feasible) {
            menu = revised;
            preview = verified;
          }
        }
      }
      rememberSuggestion();
      final summary = exact.isNotEmpty
          ? '按你指定的菜品整理'
          : model != null
          ? menu.any((dish) => !dish.hasPrice)
              ? '模型推荐 · 含缺价菜，请自行核对采购费用。'
              : '${requirementProblem == null ? '推荐理由' : '本机理解需求后的推荐'} · ${model.reason}'
          : modelProblem != null
          ? '已用本机菜谱搭配。$modelProblem'
          : requirementProblem != null
          ? '本机规划完成。$requirementProblem'
          : '离线菜谱推荐';
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => _MealRecipesPage(
            brief: brief,
            menu: menu,
            summary: summary,
            preview: preview,
            equipment: equipment,
            mealSlot: widget.slot,
            candidates:candidates,
            scheduled:_hasChosenTime||widget.day!=null||suggestedServeAt()!=null,
            onPlan: (page,brief,menu,preview,edited) => Navigator.of(page).push(
              MaterialPageRoute<void>(
                builder: (_) => _MenuPage(
                  brief: brief,
                  candidates: candidates,
                  menu: menu,
                  model: edited?null:model,
                  initialPlan: (plan: preview, checkedAt: DateTime.now()),
                  analyze:
                      widget.forArrangement &&
                      withModel &&
                      modelProblem == null,
                ),
              ),
            ),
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
    required bool analyze,
    required bool requirePrices,
  }) => openRecipe(
    context,
    dish,
    brief.people,
    onPlan: !candidates.contains(dish)
        ? null
        : (page, people) {
            final adjusted = brief.withPeople(people);
            if (!adjusted.serveAt.isAfter(DateTime.now())) {
              ScaffoldMessenger.of(page)
                  .showSnackBar(const SnackBar(content: Text('开饭时间已过，请返回调整。')));
              return;
            }
            final options = adjusted.candidates(requirePrices: requirePrices);
            if (!options.contains(dish)) {
              ScaffoldMessenger.of(page).showSnackBar(
                const SnackBar(content: Text('该份量超过当前预算，或厨具条件不匹配。')),
              );
              return;
            }
            Navigator.of(page).push(
              MaterialPageRoute<void>(
                builder: (_) => _MenuPage(
                  brief: adjusted,
                  candidates: options,
                  menu: [dish],
                  model: null,
                  analyze: analyze,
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
                subtitle: Text('${item.kind} · 约 ${_dishMinutes(item)} 分钟'),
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

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final equipment = _equipment;
    final inferredTime = _suggestedServeAt(_request.text);
    final describedPeople = _mealContext(_request.text).people;
    final selectedObjects = [
      for (final id in _selectedDishes) ?recipeById(id),
    ];
    return WechefAtmosphereBackdrop(
      isNight: p.isDark,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          title: Text(
            widget.team?'双人做饭':widget.forArrangement ? '自定义整桌排程' : '定制${widget.slot?.label ?? '菜单'}',
            style: Wc.serifTitle(p.ink, size: 20),
          ),
        ),
        body: Form(
          key: _form,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ...[
                  WcCard(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _selectedDishes.isEmpty
                                    ? '先选必做菜'
                                    : '已选 ${selectedObjects.length} 道菜',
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
                              icon: Icon(
                                _selectedDishes.isEmpty
                                    ? Icons.add_rounded
                                    : Icons.playlist_add_rounded,
                                size: 18,
                              ),
                              label: Text(
                                _selectedDishes.isEmpty ? '选择菜品' : '增减菜品',
                              ),
                              style: TextButton.styleFrom(
                                foregroundColor: p.accent,
                                minimumSize: const Size(0, 34),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                            ),
                          ],
                        ),
                        if (selectedObjects.isEmpty) ...[
                          const SizedBox(height: 6),
                          OutlinedButton.icon(
                            onPressed: _selectDishes,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: p.ink,
                              side: BorderSide(color: p.glassEdge),
                              minimumSize: const Size.fromHeight(44),
                            ),
                            icon: Icon(
                              Icons.restaurant_menu_rounded,
                              size: 18,
                              color: p.accent,
                            ),
                            label: const Text('选择这餐要做的菜'),
                          ),
                        ] else ...[
                          const SizedBox(height: 6),
                          Wrap(spacing:6,children:[
                            ChoiceChip(label:const Text('只做选好的'),selected:!_fillMenu,onSelected:(_)=>setState(()=>_fillMenu=false)),
                            ChoiceChip(label:const Text('保留并配齐'),selected:_fillMenu,onSelected:(_)=>setState(()=>_fillMenu=true)),
                          ]),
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
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                WcCard(
                  padding: const EdgeInsets.all(15),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '开饭时刻',
                                  style: TextStyle(
                                    fontFamily: Wc.fontSans,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: p.inkSoft,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _clock(inferredTime ?? _serveAt),
                                  style: Wc.heroClock(p.ink, size: 30),
                                ),
                              ],
                            ),
                          ),
                          WcTag(
                            '${equipment.cooks}人 · ${equipment.burners}灶',
                            positive: true,
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: _chooseTime,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.ink,
                          backgroundColor: p.glass,
                          side: BorderSide(color: p.glassEdge),
                          minimumSize: const Size(0, 42),
                        ),
                        icon: Icon(
                          Icons.schedule_outlined,
                          size: 17,
                          color: p.accent,
                        ),
                        label: Text(
                          inferredTime == null
                              ? '开饭 · ${_serveAt.month}月${_serveAt.day}日 ${_clock(_serveAt)}'
                              : '开饭 · ${_clock(inferredTime)}（按描述估算）',
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                WcCard(
                  padding: const EdgeInsets.all(15),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        cursorHeight: kitchenCaretHeight(context),
                        key: const Key('meal-description'),
                        controller: _request,
                        onChanged: (_) => setState(() {}),
                        minLines: 2,
                        maxLines: 4,
                        maxLength: 800,
                        decoration: InputDecoration(
                          fillColor: p.subtle,
                          counterText: _request.text.length > 600 ? null : '',
                          hintStyle: TextStyle(fontSize: 14, color: p.faint),
                          helperText: describedPeople != null
                              ? '从描述识别到 $describedPeople 人，可在下方修改'
                              : null,
                          hintText: widget.forArrangement
                              ? '可补充口味或人数（例如：三人，不吃辣）'
                              : '例如：两人清淡家常，预算 50 元',
                        ),
                      ),
                      if (!widget.forArrangement) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final quick in const [
                              '两人30分钟快手两菜一汤',
                              '三人清淡少油家常餐',
                              '四人家宴，不吃辣',
                            ])
                              ActionChip(
                                label: Text(
                                  quick,
                                  style: TextStyle(fontSize: 12, color: p.ink),
                                ),
                                onPressed: () {
                                  _request.text = quick;
                                  setState(() {});
                                },
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                WcCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ExpansionTile(
                        shape: const Border(),
                        collapsedShape: const Border(),
                        title: Text(
                          '补充人数、预算和食材',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: p.ink,
                          ),
                        ),
                        maintainState: true,
                        tilePadding: EdgeInsets.zero,
                        childrenPadding: const EdgeInsets.only(
                          top: 6,
                          bottom: 8,
                        ),
                        children: [
                          TextFormField(
                            cursorHeight: kitchenCaretHeight(context),
                            controller: _people,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: '用餐人数（选填）',
                            ),
                            validator: (value) {
                              final text = value?.trim() ?? '';
                              if (text.isEmpty) return null;
                              final people = int.tryParse(text) ?? 0;
                              return people >= 1 && people <= 16
                                  ? null
                                  : '请输入 1 到 16 人';
                            },
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            cursorHeight: kitchenCaretHeight(context),
                            controller: _budget,
                            key: const Key('budget'),
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: '总预算（元，选填）',
                              prefixText: '¥ ',
                            ),
                            validator: (value) {
                              final text = value?.trim() ?? '';
                              if (text.isEmpty) return null;
                              if (!RegExp(
                                    r'^\d{1,6}(\.\d{1,2})?$',
                                  ).hasMatch(text) ||
                                  (double.tryParse(text) ?? 0) <= 0) {
                                return '请输入大于 0 的金额，最多两位小数';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            cursorHeight: kitchenCaretHeight(context),
                            controller: _inventory,
                            maxLength: 100,
                            decoration: const InputDecoration(
                              labelText: '家里已有食材',
                              hintText: '例如：西红柿、鸡蛋、大米',
                            ),
                          ),
                          TextField(
                            cursorHeight: kitchenCaretHeight(context),
                            controller: _avoid,
                            maxLength: 80,
                            decoration: const InputDecoration(
                              labelText: '排除食材',
                              hintText: '例如：葱、花生',
                            ),
                          ),
                        ],
                      ),
                      Divider(height: 1, color: p.line),
                      ExpansionTile(
                        shape: const Border(),
                        collapsedShape: const Border(),
                        tilePadding: EdgeInsets.zero,
                        title: Text(
                          '本餐厨具和人手',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: p.ink,
                          ),
                        ),
                        subtitle: Text(
                          '${equipment.cooks} 人下厨 · ${equipment.burners} 个灶口 · ${equipment.wok ? equipment.wokCount : 0} 口炒锅',
                          style: TextStyle(color: p.inkSoft),
                        ),
                        children: [
                          KitchenEquipmentFields(
                            value: equipment,
                            onChange: _editEquipment,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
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
        bottomNavigationBar: Container(
          decoration: BoxDecoration(
            color: p.glassStrong,
            border: Border(top: BorderSide(color: p.line)),
          ),
          child: SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(16, 10, 16, 14),
            child: Row(
              children: [
                OutlinedButton(
                  onPressed: _loading ? null : () => _arrange(withModel: false),
                  child: Text(widget.forArrangement ? '本机规划' : '离线搭配'),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: _loading
                        ? null
                        : () => _arrange(withModel: true),
                    child: Text(
                      _loading
                          ? '正在分析菜单…'
                          : widget.forArrangement
                          ? '生成整桌计划'
                          : '推荐菜单',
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

  DateTime? _suggestedServeAt(String request) {
    if (_hasChosenTime || widget.day != null) return null;
    final minutes = RegExp(r'(\d{1,3})\s*分钟(?:之?内|后|上桌|开饭)')
        .firstMatch(request);
    final value = RegExp(r'半小时(?:之?内|后|上桌|开饭)').hasMatch(request)
        ? 30
        : int.tryParse(minutes?.group(1) ?? '');
    if (value == null || value < 5 || value > 480) return null;
    return DateTime.now().add(Duration(minutes: value));
  }
}

({String scene, int? people, int? budgetCents}) _mealContext(
  String description,
) {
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
  final money = RegExp(
    r'(?:预算\s*(?:为|是|不超过|不超|以内)?\s*|[¥￥]\s*)(\d{1,6}(?:\.\d{1,2})?)\s*(?:元|块)?',
  ).firstMatch(description);
  final yuan = double.tryParse(money?.group(1) ?? '');
  return (
    scene: scene,
    people: number?.clamp(1, 16),
    budgetCents: yuan != null && yuan > 0 ? (yuan * 100).round() : null,
  );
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
  final minimum = math.max(1, brief.locked.length);
  final most = math.min(candidates.length, math.max(preferred, minimum));
  for (var count = most; count >= minimum; count--) {
    try {
      return chooseMenu(atCount(count), candidates);
    } on MealProblem {
      // The next smaller count may fit this kitchen and budget.
    }
  }
  throw const MealProblem('当前条件下无法搭配菜单，请检查预算、忌口或厨房条件。');
}

List<Dish> _checkProposal(
  MealBrief brief,
  List<Dish> candidates,
  List<String> ids, {
  required int? fixedCount,
}) {
  final byId = {for (final dish in candidates) dish.id: dish};
  const invalid = MealProblem('这份推荐未通过菜谱或预算检查，请重试或离线试用。');
  if (ids.isEmpty ||
      ids.length > 8 ||
      (fixedCount != null && ids.length != fixedCount) ||
      ids.toSet().length != ids.length ||
      !ids.every(byId.containsKey) ||
      !ids.toSet().containsAll(brief.locked)) {
    throw invalid;
  }
  final result = [for (final id in ids) byId[id]!];
  if (result.map((dish) => dish.family).toSet().length != result.length ||
      result.fold(0, (sum, dish) => sum + dish.costCents(brief.people)) >
          brief.budgetCents) {
    throw invalid;
  }
  return result;
}

typedef ModelMenu = ({List<String> ids, String reason});

Future<ModelMenu> _proposeWithModel(
  MealBrief brief,
  List<Dish> candidates, {
  required int? fixedCount,
}) async {
  final connection = await ModelConnection.current();
  final payload = <String, Object>{
    'meal': {
      ...brief.toJson(
        includeDishCount: fixedCount != null,
        includeFeedback: false,
      ),
      'available_minutes': brief.serveAt.difference(DateTime.now()).inMinutes,
    },
    'candidates': [
      for (final dish in shortlistRecipes(brief, candidates, 26))
        {
          'id': dish.id,
          'name': dish.name,
          'kind': dish.category,
          'course': dish.mealCourse.label,
          'table_role': dish.tableRole.label,
          'animal_flesh': dish.containsAnimalFlesh || dish.usesUnverifiedStock,
          'egg_dairy': dish.containsEggOrDairy,
          'family': dish.family,
          'estimated_minutes': dish.steps.fold(
            0,
            (sum, step) => sum + step.minutes,
          ),
          'tags': dish.recommendationTags,
          'tastes': recipeTastes(dish).toList(),
          'ingredient_names': dish.amounts
              .map((amount) => amount.displayName)
              .take(9)
              .map((name) => name.length > 26 ? name.substring(0, 26) : name)
              .toList(),
          'total_cents': dish.costCents(brief.people),
          'price_known': dish.hasPrice,
        },
    ],
  };
  final submitted = (payload['candidates'] as List).cast<Map<String, Object>>();
  while (utf8.encode(jsonEncode(payload)).length > 23500) {
    final remove = submitted.lastIndexWhere(
      (dish) => !brief.locked.contains(dish['id']),
    );
    if (remove < 0 || submitted.length <= 1) {
      throw const MealProblem('这次描述过长，请减少细节后重试。');
    }
    submitted.removeAt(remove);
  }
  final data = await connection.request(
    '/demo/menu/propose',
    body: payload,
    responseTimeout: const Duration(seconds: 12),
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
  required int? budgetCents,
  required String avoid,
}) async {
  final connection = await ModelConnection.current();
  final data = await connection.request(
    '/demo/requirement/parse',
    body: {
      'request': description,
      'form': {
        'people': ?people,
        'budget_cents': ?budgetCents,
        if (avoid.isNotEmpty) 'avoid': avoid,
      },
    },
    responseTimeout: const Duration(seconds: 15),
  );
  final raw = data['intent'];
  if ((data['source'] != 'deepseek' && data['source'] != 'form') ||
      raw is! Map) {
    throw const MealProblem('没有收到有效的需求解析结果。');
  }
  try {
    return RequirementIntent.fromJson(
      raw.map<String, dynamic>((key, value) => MapEntry(key.toString(), value)),
    );
  } on Object {
    throw const MealProblem('没有收到有效的需求解析结果。');
  }
}

class _MealRecipesPage extends StatefulWidget {
  const _MealRecipesPage({
    required this.brief,
    required this.menu,
    required this.summary,
    required this.preview,
    required this.equipment,
    this.mealSlot,
    required this.onPlan,
    required this.candidates,required this.scheduled,
  });
  final List<Dish> candidates;
  final bool scheduled;
  final MealBrief brief;
  final List<Dish> menu;
  final String summary;
  final ServingPlan preview;
  final KitchenEquipment equipment;
  final MealSlot? mealSlot;
  final void Function(BuildContext,MealBrief,List<Dish>,ServingPlan,bool) onPlan;
  @override State<_MealRecipesPage> createState()=>_MealRecipesState();
}
class _MealRecipesState extends State<_MealRecipesPage> with _MealEditing{
  String get summary=>edited?'已按你的选择更新菜单':widget.summary;
  KitchenEquipment get equipment=>widget.equipment;
  MealSlot? get mealSlot=>widget.mealSlot;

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
    return Scaffold(
      appBar: AppBar(title: const Text('这桌菜单')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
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
                const SizedBox(height: 6),
                Text(
                  menuPriceSummary(menu, brief),
                  style: TextStyle(
                    fontSize: 13.5,
                    color: p.heroMuted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  planOutcome(preview),
                  key: const Key('menu-feasibility'),
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: preview.status == ServingStatus.feasible
                        ? p.heroAccent
                        : const Color(0xFFFF8D75),
                  ),
                ),
                if (preview.status != ServingStatus.feasible &&
                    preview.bottleneck.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      preview.bottleneck,
                      style: TextStyle(fontSize: 12.5, color: p.heroMuted),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          editor(),
          const SizedBox(height:12),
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
                      equipment: equipment.toJson(),
                    ),
                    icon: const Icon(Icons.calendar_month_outlined, size: 18),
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
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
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
                    if (dish.profile?.originLabel case final String origin)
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
                  style: TextStyle(fontWeight: FontWeight.w700, color: p.ink),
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
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: p.glassStrong,
          border: Border(top: BorderSide(color: p.line)),
        ),
        child: SafeArea(
          minimum: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          child:Row(children:[
          Expanded(child:TextButton(onPressed:()=>widget.onPlan(context,brief,menu,preview,edited),child:const Text('查看整桌排程'))),
          Expanded(child:FilledButton(onPressed:menu.length<2?null:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>_TeamOwners(brief:brief,menu:menu,scheduled:widget.scheduled))),child:const Text('双人分工'))),
          ]),
        ),
      ),
    );
  }
}

class _MenuPage extends StatefulWidget {
  const _MenuPage({
    required this.brief,
    required this.candidates,
    required this.menu,
    required this.model,
    this.initialPlan,
    this.analyze = false,
  });
  final MealBrief brief;
  final List<Dish> candidates;
  final List<Dish> menu;
  final ModelMenu? model;
  final ({ServingPlan plan, DateTime checkedAt})? initialPlan;
  final bool analyze;

  @override
  State<_MenuPage> createState() => _MenuPageState();
}

class _MenuPageState extends State<_MenuPage> {
  late final _menu = List<Dish>.of(widget.menu);
  late var _portionFactors = _calculatePortions(_menu);
  late var _brief = widget.brief;
  final _cookNames = <int, String>{};
  var _prepared = <String>{};
  int? _preparedAt;
  late ServingPlan _serving;
  late TableCooking _previewGraph;
  late DateTime _checkedAt;
  Future<List<MenuAdjustment>>? _adjustments;
  Future<String>? _advice;

  Future<String> _analyzePlan() async {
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
    final connection = await ModelConnection.current();
    final response = await connection.request(
      '/demo/plan/analyze',
      body: payload,
    );
    final advice = response['advice'];
    if (response['source'] != 'deepseek' ||
        advice is! String ||
        advice.trim().isEmpty) {
      throw const MealProblem('这次没有收到可用的排程分析。');
    }
    return advice;
  }

  @override
  void initState() {
    super.initState();
    _refreshPlan(initial: widget.initialPlan);
    if (widget.analyze && _serving.steps.isNotEmpty) _advice = _analyzePlan();
  }

  void _refreshPlan({
    bool clearAdvice = true,
    ({ServingPlan plan, DateTime checkedAt})? initial,
  }) {
    final now = DateTime.now();
    final minute = now.millisecondsSinceEpoch ~/ minuteMs;
    if (!clearAdvice &&
        _checkedAt.millisecondsSinceEpoch ~/ minuteMs == minute) {
      return;
    }
    if (clearAdvice) _advice = null;
    _checkedAt = now;
    _previewGraph = buildTableCooking(
      _brief,
      _menu,
      _prepared,
      portionBases: kitchen.recipePortionBases,
      portionFactors: _portionFactors,
    );
    _serving =
        initial != null &&
            initial.checkedAt.millisecondsSinceEpoch ~/ minuteMs == minute
        ? initial.plan
        : planTableForServing(
            _brief,
            _menu,
            availableFrom: now,
            prepared: _prepared,
            portionBases: kitchen.recipePortionBases,
            portionFactors: _portionFactors,
          );
    _adjustments = _serving.status == ServingStatus.feasible
        ? null
        : compute(tableAdjustments, (
            (
              brief: _brief,
              menu: List.of(_menu),
              candidates: widget.candidates,
              availableFrom: now,
              prepared: Set.of(_prepared),
              baseline: _serving,
            ),
            kitchen.recipePortionBases,
            _portionFactors,
          ));
  }

  int get _cost =>
      _menu.fold(0, (sum, dish) => sum + dish.costCents(_brief.people));
  final _purchased = <String>{};

  String _cookLabel(int cook) => _cookNames[cook] ?? '备餐人 $cook';

  Future<void> _openPlan([String? stepId]) async {
    setState(() => _refreshPlan(clearAdvice: false));
    await kitchen.upsert('planned', {
      'id': newKitchenId(),
      'title': '${_brief.scene} · ${_menu.length} 道',
      'date': DateTime.now().toIso8601String(),
      'dish_ids': _menu.map((dish) => dish.id).toList(),
    });
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => _PlanPage(
          steps: _serving.steps,
          begin: _serving.begin,
          target: _brief.serveAt,
          brief: _brief,
          portionFactors: _portionFactors,
          menu: List.of(_menu),
          prepared: Set.of(_prepared),
          preparedAt: _preparedAt,
          cookNames: Map.of(_cookNames),
          initialStep: stepId,
        ),
      ),
    );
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
          cookNames: Map.of(_cookNames),
          availableFrom: DateTime.now(),
          onChanged: (brief, menu, cookNames) {
            if (!mounted) return;
            setState(() {
              _brief = brief;
              _cookNames
                ..clear()
                ..addAll(cookNames);
              _replaceMenu(menu);
              _refreshPlan();
            });
          },
        ),
      ),
    );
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
                .map((task) => '${task.dish} · ${task.recipe.title}')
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
      _preparedAt = DateTime.now().millisecondsSinceEpoch;
    }
    setState(() {
      _replaceMenu(option.menu);
      _prepared = Set.of(option.prepared);
      _refreshPlan();
    });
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

  void _replaceMenu(List<Dish> menu) {
    _portionFactors = _calculatePortions(
      menu,
      fixed: {
        for (final dish in menu)
          if (_portionFactors.containsKey(dish.id) &&
              (_prepared.contains('${dish.id}-0') || _purchased.isNotEmpty))
            dish.id: _portionFactors[dish.id]!,
      },
    );
    _menu
      ..clear()
      ..addAll(menu);
  }

  Widget _adjustmentList() => FutureBuilder<List<MenuAdjustment>>(
    future: _adjustments,
    builder: (context, snapshot) {
      if (snapshot.hasError) return const Text('暂时无法生成替代方案，可手动换菜或调整开饭时间。');
      if (snapshot.connectionState != ConnectionState.done) {
        return const Text('正在比较换菜、改做法和提前备菜…');
      }
      final options = snapshot.data ?? [];
      if (options.isEmpty) {
        return const Text('目前未找到有效的单菜替换或提前备菜方案，可返回调整开饭时间或增加人手。');
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Heading('调整方案'),
          for (final option in options)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(option.title),
              subtitle: Text(
                [
                  if (option.kind == AdjustmentKind.preparation)
                    ...mealTasks(_menu)
                        .where(
                          (task) =>
                              option.prepared.contains(task.id) &&
                              !_prepared.contains(task.id),
                        )
                        .map(
                          (task) =>
                              '${task.dish} · ${task.recipe.title}（约 ${task.recipe.minutes} 分钟）',
                        ),
                  '${planOutcome(option.plan)} · 预计上桌 ${_clock(option.plan.readyAt)}',
                  if (_serving.minutes > option.plan.minutes)
                    '剩余备餐预计少 ${_serving.minutes - option.plan.minutes} 分钟',
                ].join('\n'),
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

  Future<void> _swap(int index, {bool methodOnly = false}) async {
    final current = _menu[index];
    final remaining =
        _brief.budgetCents - _cost + current.costCents(_brief.people);
    final options = widget.candidates
        .where(
          (dish) =>
              dish != current &&
              (!methodOnly || dish.family == current.family) &&
              !_menu.any(
                (other) => other != current && other.family == dish.family,
              ) &&
              dish.costCents(_brief.people) <= remaining,
        )
        .toList();
    final choice = await showModalBottomSheet<Dish>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(title: Text(methodOnly ? '换一种做法' : '换一道菜')),
            if (options.isEmpty) const ListTile(title: Text('剩余预算内没有可替换的候选菜。')),
            for (final item in options)
              ListTile(
                title: Text(item.name),
                subtitle: Text(
                  item.family == current.family ? '同食材 · 换做法' : item.kind,
                ),
                trailing: Text(_dishPrice(item, _brief.people)),
                onTap: () => Navigator.pop(context, item),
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

  Future<void> _adjustServeTime() async {
    final now = DateTime.now();
    final initial = _brief.serveAt.isAfter(now) ? _brief.serveAt : now;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
      helpText: '调整开饭时间',
      cancelText: '取消',
      confirmText: '确定',
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (time == null || !mounted) return;
    final next = DateTime(
      initial.year,
      initial.month,
      initial.day,
      time.hour,
      time.minute,
    );
    if (!next.isAfter(now)) return;
    setState(() {
      _brief = _brief.copyWith(serveAt: next);
      _refreshPlan();
    });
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
          final pairKey = [a.dish, b.dish]..sort();
          final signature = pairKey.join('|');
          if (!seen.add(signature)) continue;
          final overlapStart = _clock(
            _serving.begin.add(Duration(minutes: math.max(a.start, b.start))),
          );
          pairs.add(
            '$overlapStart · ${a.dish}（${a.title}）与 ${b.dish}（${b.title}）',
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
    return WechefAtmosphereBackdrop(
      isNight: p.isDark,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          title: Text('开饭安排', style: Wc.serifTitle(p.ink, size: 20)),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            // 紧凑整桌节奏概览（确保下方 3 条预览工序首屏清晰可见）
            WcCard(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Expanded(
                        child: Text(
                          '${_brief.scene} · ${_brief.people} 人 · ${_menu.length} 道',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Wc.serifDisplay(p.ink, size: 19),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        planOutcome(_serving),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                          color: _serving.status == ServingStatus.feasible
                              ? p.success
                              : p.danger,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${_clock(_serving.begin)} 开工',
                            style: TextStyle(
                              fontFamily: Wc.fontSans,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: p.ink,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                            child: Icon(
                              Icons.arrow_forward_rounded,
                              size: 14,
                              color: p.faint,
                            ),
                          ),
                          Text(
                            '${_clock(_serving.readyAt)} 上桌',
                            style: TextStyle(
                              fontFamily: Wc.fontSans,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: _serving.status == ServingStatus.feasible
                                  ? p.accent
                                  : p.danger,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                      InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: _adjustServeTime,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          child: Text(
                            '目标 ${_clock(_brief.serveAt)}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: p.accent,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (parallelPairs.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      '可同时做：${parallelPairs.first}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: p.inkSoft,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 10),
            if (_brief.cooks > 1)
              CookAssignments(
                preview: true,
                cooks: _brief.resources['cook']!,
                displayName: (lane) => _cookLabel(int.parse(lane.substring(4))),
                openStep: _openPlan,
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
                  step: _scheduledSummary(step, _serving.begin, (
                    start: step.start,
                    end: step.end,
                  ), cookNames: _cookNames),
                  onTap: () => _openPlan(step.id),
                ),
            const SizedBox(height: 4),
            WcCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              menuPriceSummary(_menu, _brief),
                              style: TextStyle(fontSize: 12.5, color: p.inkSoft),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '厨师：${[for (var cook = 1; cook <= _brief.cooks; cook++) _cookLabel(cook)].join('、')} · ${_brief.burners} 个灶口 · ${_brief.resources['wok']!.length} 口炒锅',
                              style: TextStyle(fontSize: 12, color: p.inkSoft),
                            ),
                            if (_brief.cooks > 1)
                              for (var cook = 1; cook <= _brief.cooks; cook++)
                                Builder(
                                  builder: (_) {
                                    final work = _serving.steps.where(
                                      (step) =>
                                          step.resources.contains('备餐人 $cook'),
                                    );
                                    final minutes = work.fold<int>(
                                      0,
                                      (total, step) => total + step.minutes,
                                    );
                                    return Text(
                                      '${_cookLabel(cook)} · ${work.length} 步 · 预计动手 $minutes 分钟',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: p.inkSoft,
                                      ),
                                    );
                                  },
                                ),
                          ],
                        ),
                      ),
                      OutlinedButton.icon(
                        key: const Key('meal-assistant-button'),
                        onPressed: _openAssistant,
                        icon: const Icon(Icons.auto_awesome_outlined, size: 16),
                        label: const Text('问 AI 助手'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 36),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      ActionChip(
                        avatar: Icon(
                          Icons.people_outline_rounded,
                          size: 15,
                          color: p.inkSoft,
                        ),
                        label: Text('${_brief.cooks} 人下厨'),
                        onPressed: () {
                          final nextCooks = _brief.cooks >= 3
                              ? 1
                              : _brief.cooks + 1;
                          setState(() {
                            _brief = _brief.copyWith(cooks: nextCooks);
                            _refreshPlan();
                          });
                        },
                      ),
                      ActionChip(
                        avatar: Icon(
                          Icons.local_fire_department_outlined,
                          size: 15,
                          color: p.inkSoft,
                        ),
                        label: Text('${_brief.burners} 灶'),
                        onPressed: () {
                          final nextBurners = _brief.burners >= 3
                              ? 1
                              : _brief.burners + 1;
                          setState(() {
                            _brief = _brief.copyWith(burners: nextBurners);
                            _refreshPlan();
                          });
                        },
                      ),
                    ],
                  ),
                  if (parallelPairs.length > 1) ...[
                    const SizedBox(height: 8),
                    for (final pair in parallelPairs.skip(1))
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          '可同时做：$pair',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: p.inkSoft,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                  ],
                  if (_serving.bottleneck.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        _serving.bottleneck,
                        style: TextStyle(fontSize: 13, color: p.danger),
                      ),
                    ),
                  for (final note in _serving.freshness)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        note,
                        style: TextStyle(fontSize: 13, color: p.brass),
                      ),
                    ),
                  if (_adjustments != null) _adjustmentList(),
                  if (_prepared.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        '已确认提前完成 ${_prepared.length} 项备菜',
                        style: TextStyle(fontSize: 12.5, color: p.success),
                      ),
                    ),
                  if (_brief.excluded.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        '已排除：${_brief.excluded.join('、')}',
                        style: TextStyle(fontSize: 12.5, color: p.inkSoft),
                      ),
                    ),
                ],
              ),
            ),
            if (widget.model != null)
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 6),
                child: Text(
                  '推荐理由 · ${widget.model!.reason}',
                  style: TextStyle(
                    fontSize: 13,
                    color: p.inkSoft,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            if (widget.analyze && _serving.steps.isNotEmpty) ...[
              const SizedBox(height: 10),
              const _Heading('排程分析'),
              FutureBuilder<String>(
                future: _advice,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Text('正在分析锅具占用和备菜顺序…');
                  }
                  if (snapshot.hasData) return Text(snapshot.data!);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (snapshot.error case final MealProblem issue)
                        Text(issue.message),
                      TextButton(
                        onPressed: () =>
                            setState(() => _advice = _analyzePlan()),
                        child: const Text('分析当前排程'),
                      ),
                    ],
                  );
                },
              ),
            ],
            const SizedBox(height: 8),
            const _Heading('本桌菜品'),
            for (final (index, dish) in _menu.indexed)
              Builder(
                builder: (context) {
                  final dishTiming = _serving.dishes
                      .where((d) => d.dish == dish.name)
                      .firstOrNull;
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: RecipeThumbnail(dish: dish),
                    onTap: () => openRecipe(
                      context,
                      dish,
                      _brief.people,
                      portionFactor: _portionFactors[dish.id] ?? 1,
                    ),
                    title: Text(
                      dish.name,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      dishTiming == null
                          ? '${dish.category} · ${_dishPrice(dish, _brief.people)}'
                          : '${_clock(dishTiming.start)} 开做 → ${_clock(dishTiming.served)} 出菜 · ${_dishPrice(dish, _brief.people)}',
                      style: const TextStyle(
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    trailing: _prepared.contains('${dish.id}-0')
                        ? const Text('已备菜')
                        : _brief.locked.contains(dish.id)
                        ? const Text('已保留')
                        : PopupMenuButton<String>(
                            tooltip: '调整菜品',
                            onSelected: (action) =>
                                _swap(index, methodOnly: action == 'method'),
                            itemBuilder: (_) => [
                              const PopupMenuItem(
                                value: 'swap',
                                child: Text('换菜'),
                              ),
                              if (widget.candidates.any(
                                (other) =>
                                    other != dish &&
                                    other.family == dish.family,
                              ))
                                const PopupMenuItem(
                                  value: 'method',
                                  child: Text('改做法'),
                                ),
                            ],
                          ),
                  );
                },
              ),
            const Divider(),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              shape: const Border(),
              collapsedShape: const Border(),
              title: const Text('集中备菜'),
              children: [
                for (final item in shopping.where(
                  (entry) => entry.dishes.length > 1,
                ))
                  ListTile(
                    title: Text('${item.name} · ${item.amount}'),
                    subtitle: Text(item.dishes.join('、')),
                  ),
              ],
            ),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              shape: const Border(),
              collapsedShape: const Border(),
              title: Text('采购清单（${shopping.length} 项）'),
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
          ],
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(16, 8, 16, 14),
          child: Row(
            children: [
              OutlinedButton(
                onPressed: _openPlan,
                child: const Text('查看做菜顺序'),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: () => openCooking(
                    context,
                    brief: _brief,
                    menu: List.of(_menu),
                    portionFactors: _portionFactors,
                    prepared: Set.of(_prepared),
                    preparedAt: _preparedAt,
                    cookSkills: _brief.cookSkills,
                    preview: _serving.steps,
                    previewBegin: _serving.begin,
                    cookNames: Map.of(_cookNames),
                  ),
                  child: const Text('开始做饭'),
                ),
              ),
            ],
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
    this.initialStep,
  });
  final MealBrief brief;
  final List<Dish> menu;
  final Map<String, double> portionFactors;
  final Set<String> prepared;
  final int? preparedAt;
  final Map<int, String> cookNames;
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
              '${step.dish} · ${step.title}',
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

String _dishPrice(Dish dish, int people) =>
    dish.hasPrice ? _money(dish.costCents(people)) : '暂无价格';

String menuPriceSummary(List<Dish> menu, MealBrief brief) {
  final priced = menu.where((dish) => dish.hasPrice).toList();
  final missing = menu.length - priced.length;
  final budget = brief.usesDefaultBudget
      ? ''
      : ' / 预算 ${_money(brief.budgetCents)}';
  if (priced.isEmpty) return '全桌暂无价格，无法核对总价$budget';
  final cost = priced.fold<int>(
    0,
    (sum, dish) => sum + dish.costCents(brief.people),
  );
  if (missing > 0) {
    return '已知小计 ${_money(cost)}$budget · $missing 道缺价，无法核对总价';
  }
  return '常规份量估算 ${_money(cost)}$budget';
}

String _money(int cents) =>
    '¥${(cents / 100).toStringAsFixed(cents % 100 == 0 ? 0 : 2)}';
int _dishMinutes(Dish dish) =>
    dish.steps.fold(0, (sum, step) => sum + step.minutes);
String _clock(DateTime time) =>
    '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
