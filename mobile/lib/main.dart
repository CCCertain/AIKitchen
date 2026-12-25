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

const _paper = Color(0xFFF3F1EC);
const _ink = Color(0xFF1C1A18);
const _red = Color(0xFF9C5A3C);
const _leaf = Color(0xFF3E5846);
const _light = Color(0xFFFFFFFF);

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
  Widget build(BuildContext context) => MaterialApp(
    title: appDisplayName,
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: _red,
        primary: _red,
        secondary: _leaf,
        surface: _paper,
      ),
      scaffoldBackgroundColor: Wc.grouped,
      dividerColor: const Color(0x141E1916),
      dividerTheme: const DividerThemeData(color: Color(0x141E1916)),
      iconTheme: const IconThemeData(size: 22),
      iconButtonTheme: const IconButtonThemeData(
        style: ButtonStyle(iconSize: WidgetStatePropertyAll(22)),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Wc.grouped,
        foregroundColor: _ink,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        toolbarHeight: 56,
        iconTheme: IconThemeData(size: 22, color: _ink),
        titleTextStyle: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
          color: _ink,
        ),
      ),
      cardTheme: CardThemeData(
        color: _light,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Wc.radius),
          side: const BorderSide(color: Wc.line),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: _light,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: _light,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        indicatorColor: Wc.accentSoft,
        indicatorShape: const StadiumBorder(),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: 23,
            color: states.contains(WidgetState.selected)
                ? _red
                : const Color(0xFF655C55),
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontSize: 11,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w800
                : FontWeight.w600,
            color: states.contains(WidgetState.selected)
                ? _red
                : const Color(0xFF655C55),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: _light,
        selectedColor: _red,
        side: const BorderSide(color: Color(0x1A1E1916)),
        shape: const StadiumBorder(),
        labelStyle: TextStyle(
          fontWeight: FontWeight.w600,
          color: WidgetStateColor.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return const Color(0xFF6E5A49);
            }
            return states.contains(WidgetState.selected) ? _light : _ink;
          }),
        ),
        checkmarkColor: _light,
      ),
      textSelectionTheme: const TextSelectionThemeData(
        cursorColor: _red,
        selectionHandleColor: _red,
        selectionColor: Color(0x33CC3C16),
      ),
      textTheme: ThemeData.light().textTheme.apply(
        bodyColor: _ink,
        displayColor: _ink,
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: _light,
        contentPadding: EdgeInsets.symmetric(horizontal: 15, vertical: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(14)),
          borderSide: BorderSide(color: Color(0x1F1E1916)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(14)),
          borderSide: BorderSide(color: Color(0x1F1E1916)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(14)),
          borderSide: BorderSide(color: Color(0xFFFF6338), width: 1.8),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: _red,
          foregroundColor: _light,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: _ink,
          side: const BorderSide(color: Color(0x281E1916)),
          minimumSize: const Size(0, 46),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: Wc.ink,
        contentTextStyle: const TextStyle(fontSize: 12.5, color: Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll(Colors.white),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? Wc.green
              : const Color(0x241C1A18),
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      listTileTheme: const ListTileThemeData(
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        titleTextStyle: TextStyle(fontSize: 14, color: Wc.ink),
        subtitleTextStyle: TextStyle(fontSize: 12, color: Wc.muted),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: Wc.accent,
        linearTrackColor: Wc.line,
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: WcPageTransitionsBuilder(),
          TargetPlatform.iOS: WcPageTransitionsBuilder(),
        },
      ),
    ),
    home: WechefAuthGate(
      child: KitchenHub(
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
  );
}

class MealRequestPage extends StatefulWidget {
  const MealRequestPage({
    super.key,
    this.slot,
    this.day,
    this.forArrangement = false,
    this.initialDishes = const [],
  });
  final MealSlot? slot;
  final DateTime? day;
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
    if (description.isEmpty && !hasExtraInput && _selectedDishes.isEmpty) {
      _showError('请先描述这顿饭，或填写一项用餐条件。');
      return;
    }
    final legacyIntent = recipeRequest(description);
    if (legacyIntent.unavailable && _selectedDishes.isEmpty) {
      _showError('菜谱库里暂时没有找到这道菜，试试换个菜名或用主要食材来找。');
      return;
    }
    final exact = _selectedDishes.isNotEmpty
        ? _selectedDishes.map(recipeById).whereType<Dish>().toList()
        : legacyIntent.exact
        ? legacyIntent.dishes
        : const <Dish>[];
    final namedIds = (exact.isEmpty ? legacyIntent.dishes : exact)
        .map((dish) => dish.id)
        .toSet();
    final legacyRequestedCount = legacyIntent.requestedCount;
    final single = exact.isEmpty ? legacyIntent.single : exact.length == 1;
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
      final constraints = briefFor(fixedCount ?? 1);
      var candidates = constraints.candidates();
      var requirePrices = inferredBudget != null;
      if (requirePrices) {
        if (exact.fold<int>(0, (sum, dish) => sum + dish.costCents(people)) > cents) {
          throw const MealProblem('指定菜的已知价格超过本餐预算，请调整人数或预算。');
        }
        final relevant = exact.isEmpty ? candidates : exact;
        final priced = relevant.where((dish) => dish.hasPrice).length;
        if (priced < relevant.length) {
          final strict = await _choosePricePolicy(priced, relevant.length, cents);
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
            mealSlot: widget.slot,
            equipment: equipment,
            onPlan: (page) => Navigator.of(page).push(
              MaterialPageRoute<void>(
                builder: (_) => _MenuPage(
                  brief: brief,
                  candidates: candidates,
                  menu: menu,
                  model: model,
                  initialPlan: (plan: preview, checkedAt: checkedAt),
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

  @override
  Widget build(BuildContext context) {
    final equipment = _equipment;
    final inferredTime = _suggestedServeAt(_request.text);
    final describedPeople = _mealContext(_request.text).people;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.forArrangement ? '做饭计划' : '定制${widget.slot?.label ?? '菜单'}',
        ),
      ),
      body: Form(
        key: _form,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.forArrangement) ...[
                Card(
                  margin: EdgeInsets.zero,
                  child: ListTile(
                    leading: const Icon(Icons.restaurant_menu),
                    title: const Text('选择这餐要做的菜'),
                    subtitle: Text(
                      _selectedDishes.isEmpty
                          ? '从菜谱库选择最多 8 道菜'
                          : _selectedDishes
                                .map((id) => recipeById(id)?.name ?? id)
                                .join('、'),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _selectDishes,
                  ),
                ),
                const SizedBox(height: 16),
              ],
              _Heading(widget.forArrangement ? '这餐有什么要求？' : '这餐想怎么吃？'),
              const SizedBox(height: 8),
              TextField(
                cursorHeight: kitchenCaretHeight(context),
                key: const Key('meal-description'),
                controller: _request,
                onChanged: (_) => setState(() {}),
                minLines: 2,
                maxLines: 4,
                maxLength: 800,
                decoration: InputDecoration(
                  helperText: describedPeople != null
                      ? '从描述识别到 $describedPeople 人，可在下方修改'
                      : null,
                  hintText: widget.forArrangement
                      ? '例如：三人晚餐，想半小时内上桌，不吃辣'
                      : '例如：两人家常，清淡一点，预算 50 元',
                ),
              ),
              ExpansionTile(
                title: const Text('补充人数、预算和食材'),
                maintainState: true,
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 8),
                children: [
                  TextFormField(
                    cursorHeight: kitchenCaretHeight(context),
                    controller: _people,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: '用餐人数（选填）'),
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
                      if (!RegExp(r'^\d{1,6}(\.\d{1,2})?$').hasMatch(text) ||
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
              OutlinedButton.icon(
                onPressed: _chooseTime,
                icon: const Icon(Icons.schedule_outlined),
                label: Text(
                  inferredTime == null
                      ? '开饭 · ${_serveAt.month}月${_serveAt.day}日 ${_clock(_serveAt)}'
                      : '开饭 · ${_clock(inferredTime)}（按描述估算）',
                ),
              ),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('本餐厨具和人手'),
                subtitle: Text(
                  '${equipment.cooks} 人下厨 · ${equipment.burners} 个灶口 · ${equipment.wok ? equipment.wokCount : 0} 口炒锅',
                ),
                children: [
                  KitchenEquipmentFields(
                    value: equipment,
                    onChange: _editEquipment,
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  key: _errorAnchor,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(20, 8, 20, 14),
        child: Row(
          children: [
            OutlinedButton(
              onPressed: _loading ? null : () => _arrange(withModel: false),
              child: Text(widget.forArrangement ? '本机规划' : '离线搭配'),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                onPressed: _loading ? null : () => _arrange(withModel: true),
                child: Text(
                  _loading
                      ? '正在分析菜单…'
                      : widget.forArrangement
                      ? '生成做饭计划'
                      : '推荐菜单',
                ),
              ),
            ),
          ],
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
          'kind': dish.kind,
          'course': dish.mealCourse.label,
          'table_role': dish.tableRole.label,
          'animal_flesh': dish.containsAnimalFlesh || dish.usesUnverifiedStock,
          'egg_dairy': dish.containsEggOrDairy,
          'family': dish.family,
          'estimated_minutes': dish.steps.fold(
            0,
            (sum, step) => sum + step.minutes,
          ),
          'tags': dish.tags,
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

class _MealRecipesPage extends StatelessWidget {
  const _MealRecipesPage({
    required this.brief,
    required this.menu,
    required this.summary,
    required this.preview,
    required this.equipment,
    this.mealSlot,
    required this.onPlan,
  });
  final MealBrief brief;
  final List<Dish> menu;
  final String summary;
  final ServingPlan preview;
  final KitchenEquipment equipment;
  final MealSlot? mealSlot;
  final void Function(BuildContext) onPlan;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: kitchen,
    builder: (context, _) => _buildMenu(context),
  );

  Widget _buildMenu(BuildContext context) {
    final portions = mealPortionFactors(
      menu,
      brief.people,
      portionBases: kitchen.recipePortionBases,
    );
    final courses = menu.map((dish) => dish.mealCourse).toSet();
    return Scaffold(
      appBar: AppBar(title: const Text('这桌菜单')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            '${brief.scene} · ${brief.people} 人 · ${menu.length} 道',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 6),
          Text(menuPriceSummary(menu, brief)),
          const SizedBox(height: 8),
          Text(summary),
          const SizedBox(height: 8),
          Text(
            planOutcome(preview),
            key: const Key('menu-feasibility'),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          if (preview.status != ServingStatus.feasible &&
              preview.bottleneck.isNotEmpty)
            Text(preview.bottleneck),
          const SizedBox(height: 12),
          Text('搭配 · ${courses.map((course) => course.label).join('、')}'),
          if (mealCoreCourses.difference(courses) case final missing
              when missing.isNotEmpty)
            Text(
              '本菜单未单列${missing.map((course) => course.label).join('、')}，可按需要补充。',
            ),
          Text('按 ${brief.people} 人共享换算。整桌备料量会随主食、配菜和汤一起调整。'),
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
              icon: const Icon(Icons.calendar_month_outlined),
              label: const Text('加入膳食计划'),
            ),
          ),
          const SizedBox(height: 18),
          const _Heading('各道菜的做法'),
          for (final (index, dish) in menu.indexed)
            ExpansionTile(
              key: PageStorageKey(dish.id),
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
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              children: [
                RecipeDetails(
                  dish: dish,
                  people: brief.people,
                  portionFactor: portions[dish.id] ?? 1,
                ),
              ],
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(20, 8, 20, 14),
        child: FilledButton(
          onPressed: () => onPlan(context),
          child: const Text('查看整桌排程'),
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

  var _changed = false;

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
              _changed = true;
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
      _changed = true;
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
        _changed = true;
        _refreshPlan();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final shopping = shoppingAmounts(
      _menu,
      _brief.people,
      portionBases: kitchen.recipePortionBases,
      portionFactors: _portionFactors,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('开饭安排')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          Text(
            '${_brief.scene} · ${_brief.people} 人 · ${_menu.length} 道',
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 14),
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
          _Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(menuPriceSummary(_menu, _brief)),
                const SizedBox(height: 6),
                Text(
                  planOutcome(_serving),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  '建议 ${_clock(_serving.begin)} 开工 · 预计 ${_clock(_serving.readyAt)} 上桌',
                ),
                if (_serving.bottleneck.isNotEmpty) Text(_serving.bottleneck),
                for (final note in _serving.freshness) Text(note),
                if (_adjustments != null) _adjustmentList(),
                if (_prepared.isNotEmpty)
                  Text('已确认提前完成 ${_prepared.length} 项备菜'),
                if (_brief.excluded.isNotEmpty)
                  Text('已按菜谱食材排除：${_brief.excluded.join('、')}'),
                const SizedBox(height: 4),
                Text(
                  '厨师：${[for (var cook = 1; cook <= _brief.cooks; cook++) _cookLabel(cook)].join('、')}',
                ),
                Text(
                  '${_brief.burners} 个灶口 · ${_brief.resources['wok']!.length} 口炒锅',
                ),
                if (_brief.cooks > 1)
                  for (var cook = 1; cook <= _brief.cooks; cook++)
                    Builder(
                      builder: (_) {
                        final work = _serving.steps.where(
                          (step) => step.resources.contains('备餐人 $cook'),
                        );
                        final minutes = work.fold<int>(
                          0,
                          (total, step) => total + step.minutes,
                        );
                        return Text(
                          '${_cookLabel(cook)} · ${work.length} 步 · 预计动手 $minutes 分钟',
                        );
                      },
                    ),
                const SizedBox(height: 4),
                OutlinedButton.icon(
                  key: const Key('meal-assistant-button'),
                  onPressed: _openAssistant,
                  icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                  label: const Text('问 AI 助手'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (_brief.cookingHistory.isNotEmpty)
            const Text('已参考你做过的菜，搭配相似或互补的菜品。'),
          Text(
            _changed
                ? '已根据调整重新排程'
                : widget.model == null
                ? '时间线已按本餐厨具和人手计算'
                : '推荐理由 · ${widget.model!.reason}',
            style: const TextStyle(color: _leaf),
          ),
          if (widget.analyze && _serving.steps.isNotEmpty) ...[
            const SizedBox(height: 12),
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
                      onPressed: () => setState(() => _advice = _analyzePlan()),
                      child: const Text('分析当前排程'),
                    ),
                  ],
                );
              },
            ),
          ],
          const SizedBox(height: 8),
          for (final (index, dish) in _menu.indexed)
            ListTile(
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
                '${dish.kind} · ${_dishPrice(dish, _brief.people)}',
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
                        const PopupMenuItem(value: 'swap', child: Text('换菜')),
                        if (widget.candidates.any(
                          (other) =>
                              other != dish && other.family == dish.family,
                        ))
                          const PopupMenuItem(
                            value: 'method',
                            child: Text('改做法'),
                          ),
                      ],
                    ),
            ),
          const Divider(),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('各菜开工与出菜时间'),
            children: [
              for (final dish in _serving.dishes)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(dish.dish),
                  subtitle: Text(
                    '按本方案 ${_clock(dish.start)} 开做，预计 ${_clock(dish.served)} 出菜\n目标窗口 ${_clock(dish.windowStart)}–${_clock(dish.windowEnd)}',
                  ),
                ),
            ],
          ),
          _Heading('餐桌搭配'),
          Text('类型：${_menu.map((dish) => dish.kind).toSet().join('、')}'),
          Text(
            '已标注味型：${_menu.expand((dish) => dish.tags).where((tag) => ['清淡', '辣', '酸甜', '下饭', '下酒'].contains(tag)).toSet().join('、')}',
          ),
          if (_brief.goal.contains('减脂'))
            const Text('已参考你选的清淡饮食目标，候选优先选择清蒸、清炒等做法。可按个人情况调整份量。'),
          const Divider(),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('集中备菜'),
            subtitle: const Text('合并清点重复食材，分别分装'),
            children: [
              for (final item in shopping.where(
                (entry) => entry.dishes.length > 1,
              ))
                ListTile(
                  title: Text('${item.name} · ${item.amount}'),
                  subtitle: Text(item.dishes.join('、')),
                ),
              const ListTile(title: Text('洗切时生熟分开，按菜分装后再下锅。')),
            ],
          ),
          const _Heading('采购清单'),
          const Text('食材用量按整桌分量换算。标为原谱用量的食材可在菜谱里补原方人数。'),
          if (_menu.any((dish) => !dish.hasPrice))
            const Text('部分菜品暂无价格，食材估算只计已标价部分。'),
          const SizedBox(height: 6),
          for (final item in shopping)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(item.name),
              subtitle: Text(_brief.hasFood(item.name) ? '已有，核对数量' : '待采购'),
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
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(20, 8, 20, 14),
        child: FilledButton(onPressed: _openPlan, child: const Text('查看做菜顺序')),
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
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: _Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '预计上桌  ${_clock(served)}',
                      style: const TextStyle(
                        fontSize: 23,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      lateBy.inSeconds > 0
                          ? '比目标晚 ${(lateBy.inSeconds / 60).ceil()} 分钟 · 可减少菜数或延后开饭'
                          : '目标 ${_clock(widget.target)} · ${earlyDishes.isEmpty ? '预计可按时上桌' : '部分菜品出锅偏早'}',
                    ),
                    if (_running)
                      Text(
                        '完成 ${_done.length} / ${widget.steps.length} 步 · 手动演练',
                      ),
                    if (earlyDishes.isNotEmpty)
                      Text('偏早出菜 · ${earlyDishes.join('、')}'),
                  ],
                ),
              ),
            ),
            Expanded(
              child: ListView(
                key: ValueKey(focused?.id ?? 'planned-step-list'),
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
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
              style: const TextStyle(color: _red, fontWeight: FontWeight.bold),
            ),
            Text(
              '${step.dish} · ${step.title}',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            Text(
              '预计用时 ${window.end - window.start} 分钟 · ${step.resources.isEmpty ? '等待期间可做其他步骤' : step.resources.map(_resourceLabel).join('、')}',
              style: const TextStyle(color: _leaf),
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
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      title,
      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
    ),
  );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: _light,
      border: Border.all(color: const Color(0x141E1916)),
      borderRadius: BorderRadius.circular(22),
      boxShadow: const [
        BoxShadow(
          color: Color(0x141E1916),
          blurRadius: 22,
          offset: Offset(0, 8),
        ),
      ],
    ),
    child: Padding(padding: const EdgeInsets.all(16), child: child),
  );
}

String _dishPrice(Dish dish, int people) =>
    dish.hasPrice ? _money(dish.costCents(people)) : '暂无价格';

String menuPriceSummary(List<Dish> menu, MealBrief brief) {
  final priced = menu.where((dish) => dish.hasPrice).toList();
  final missing = menu.length - priced.length;
  final budget = brief.usesDefaultBudget ? '' : ' / 预算 ${_money(brief.budgetCents)}';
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
String _clock(DateTime time) =>
    '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
