import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show compute;
import 'package:material_ui/material_ui.dart';

import 'cooking_session.dart';
import 'kitchen_notes.dart';
import 'kitchen_store.dart';
import 'meal_planner.dart';
import 'menu_adjustments.dart';
import 'serving_plan.dart';
import 'sample_meal.dart';

const appDisplayName = '知味厨房';
const _paper = Color(0xFFF7F3EB);
const _ink = Color(0xFF30291F);
const _red = Color(0xFF913E2C);
const _leaf = Color(0xFF46604D);
const _light = Color(0xFFFFFCF6);
const _modelUrl = String.fromEnvironment(
  'KITCHEN_API_URL',
  defaultValue: 'http://127.0.0.1:8765',
);

void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: appDisplayName,
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: _red, surface: _paper),
      scaffoldBackgroundColor: _paper,
      appBarTheme: const AppBarTheme(
        backgroundColor: _paper,
        foregroundColor: _ink,
      ),
      textTheme: ThemeData.light().textTheme.apply(
        bodyColor: _ink,
        displayColor: _ink,
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: _light,
        border: OutlineInputBorder(
          borderSide: BorderSide(color: Color(0xFFD2C6B7)),
        ),
        enabledBorder: OutlineInputBorder(
          borderSide: BorderSide(color: Color(0xFFD2C6B7)),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: _red,
          minimumSize: const Size(0, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
    ),
    home: const MealRequestPage(),
  );
}

class MealRequestPage extends StatefulWidget {
  const MealRequestPage({super.key});

  @override
  State<MealRequestPage> createState() => _MealRequestPageState();
}

class _MealRequestPageState extends State<MealRequestPage> {
  final _form = GlobalKey<FormState>();
  final _request = TextEditingController();
  final _avoid = TextEditingController();
  final _inventory = TextEditingController();
  var _recreate = <String>{};
  final _budget = TextEditingController();
  final _people = TextEditingController();
  final _errorAnchor = GlobalKey();
  DateTime _serveAt = DateTime.fromMillisecondsSinceEpoch(
    (DateTime.now().millisecondsSinceEpoch ~/ minuteMs + 120) * minuteMs,
  );
  var _cooks = 1;
  var _burners = 1;
  var _wok = true;
  var _steamer = true;
  var _riceCooker = true;
  var _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    kitchen.load().then((_) {
      if (!mounted) return;
      final saved = kitchen.object('equipment');
      setState(() {
        _cooks = saved['cooks'] as int? ?? _cooks;
        _burners = saved['burners'] as int? ?? _burners;
        _wok = saved['wok'] as bool? ?? _wok;
        _steamer = saved['steamer'] as bool? ?? _steamer;
        _riceCooker = saved['rice_cooker'] as bool? ?? _riceCooker;
      });
    });
  }

  void _openNotes() {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => KitchenNotesPage(
          onRecreate: (ids) => setState(() {
            _recreate = ids.toSet();
          }),
        ),
      ),
    );
  }

  Future<void> _saveEquipment() async {
    await kitchen.put('equipment', {
      'cooks': _cooks,
      'burners': _burners,
      'wok': _wok,
      'steamer': _steamer,
      'rice_cooker': _riceCooker,
    });
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已保存本机厨房条件')));
    }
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
    setState(
      () => _serveAt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      ),
    );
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

  Future<void> _arrange({required bool withModel}) async {
    if (_loading) return;
    FocusScope.of(context).unfocus();
    if (!_form.currentState!.validate()) {
      _showError('请核对人数和预算后再生成安排。');
      return;
    }
    if (!_serveAt.isAfter(DateTime.now())) {
      _showError('请选择晚于现在的开饭时间。');
      return;
    }
    final description = _request.text.trim();
    final hasExtraInput = [
      _people,
      _budget,
      _inventory,
      _avoid,
    ].any((field) => field.text.trim().isNotEmpty);
    if (description.isEmpty && !hasExtraInput && _recreate.isEmpty) {
      _showError('请先描述这顿饭，或填写一项用餐条件。');
      return;
    }
    final inferred = _mealContext(description);
    final people = int.tryParse(_people.text.trim()) ?? inferred.people;
    final budget = double.tryParse(_budget.text.trim());
    final cents = budget == null
        ? inferred.budgetCents ?? people * 4000
        : (budget * 100).round();
    final prefs = kitchen.object('preferences');
    final cookingHistory = cookingHistoryFor(
      description,
      kitchen.rows('cooked'),
    );
    MealBrief briefFor(int count) => MealBrief(
      scene: inferred.scene,
      people: people,
      count: count,
      budgetCents: cents,
      serveAt: _serveAt,
      request:
          '$description ${prefs['咸淡'] == '偏淡' ? '清淡' : ''} ${prefs['辣度'] ?? ''}',
      avoid: _avoid.text.trim(),
      cooks: _cooks,
      burners: _burners,
      hasWok: _wok,
      hasSteamer: _steamer,
      hasRiceCooker: _riceCooker,
      inventory: ingredientNames(_inventory.text),
      locked: Set.of(_recreate),
      favorites: kitchen.favorites,
      cookingHistory: cookingHistory,
      goal: prefs['饮食目标']?.toString() ?? '',
      skill: prefs['难度']?.toString() ?? '',
    );
    setState(() {
      _error = null;
      _loading = true;
    });
    try {
      final constraints = briefFor(1);
      final candidates = constraints.candidates();
      if (candidates.isEmpty) throw const MealProblem('目前的预算、忌口和厨具条件下没有可用的菜谱。');
      if (!candidates
          .map((dish) => dish.id)
          .toSet()
          .containsAll(constraints.locked)) {
        throw const MealProblem('复做的菜单与当前条件冲突，请调整条件或取消复做。');
      }
      final model = withModel
          ? await _proposeWithModel(constraints, candidates)
          : null;
      final menu = model == null
          ? _offlineMenu(constraints, candidates, briefFor)
          : _checkProposal(constraints, candidates, model.ids);
      final brief = briefFor(menu.length);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => _MenuPage(
            brief: brief,
            candidates: candidates,
            menu: menu,
            model: model,
          ),
        ),
      );
    } on MealProblem catch (error) {
      if (mounted) _showError(error.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text(
        appDisplayName,
        style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1.4),
      ),
      actions: [
        IconButton(
          onPressed: _openNotes,
          icon: const Icon(Icons.person_outline),
          tooltip: '我的厨房',
        ),
        TextButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => const SampleMealPage()),
          ),
          child: const Text('三菜示例'),
        ),
        const SizedBox(width: 8),
      ],
    ),
    body: Form(
      key: _form,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Image.asset(
                'assets/supper-table.jpg',
                height: 178,
                fit: BoxFit.cover,
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => const ColoredBox(
                  color: _leaf,
                  child: SizedBox(height: 100),
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              '这一桌怎么做？',
              style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            const SizedBox(height: 14),
            TextField(
              key: const Key('meal-description'),
              controller: _request,
              minLines: 3,
              maxLines: 5,
              maxLength: 800,
              decoration: const InputDecoration(
                labelText: '描述这顿饭',
                hintText: '比如：四位朋友来聚餐，预算 150 元，想吃点下酒菜，不放葱。',
              ),
            ),
            if (_recreate.isNotEmpty)
              InputChip(
                label: Text('复做上次的 ${_recreate.length} 道菜'),
                onDeleted: () => setState(_recreate.clear),
              ),
            AnimatedBuilder(
              animation: kitchen,
              builder: (context, _) => kitchen.object('active_meal').isEmpty
                  ? const SizedBox.shrink()
                  : FilledButton.icon(
                      onPressed: () => openCooking(context),
                      icon: const Icon(Icons.timer_outlined),
                      label: const Text('继续上次做菜'),
                    ),
            ),
            const SizedBox(height: 19),
            ExpansionTile(
              title: const Text('补充人数、预算和食材'),
              maintainState: true,
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 8),
              children: [
                TextFormField(
                  controller: _people,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: '用餐人数（选填）'),
                  validator: (value) {
                    final text = value?.trim() ?? '';
                    if (text.isEmpty) return null;
                    final people = int.tryParse(text) ?? 0;
                    return people >= 1 && people <= 16 ? null : '请输入 1 到 16 人';
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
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
                  controller: _inventory,
                  maxLength: 100,
                  decoration: const InputDecoration(
                    labelText: '家里已有食材',
                    hintText: '例如：西红柿、鸡蛋、大米',
                  ),
                ),
                TextField(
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
                '开饭 · ${_serveAt.month}月${_serveAt.day}日 ${_clock(_serveAt)}',
              ),
            ),
            const SizedBox(height: 8),
            const _Heading('厨房条件'),
            _Counter(
              label: '下厨人数',
              value: _cooks,
              min: 1,
              max: 3,
              onChange: (value) => setState(() => _cooks = value),
            ),
            _Counter(
              label: '灶口数量',
              value: _burners,
              min: 0,
              max: 3,
              onChange: (value) => setState(() => _burners = value),
            ),
            Wrap(
              spacing: 8,
              children: [
                FilterChip(
                  label: const Text('炒锅'),
                  selected: _wok,
                  onSelected: (value) => setState(() => _wok = value),
                ),
                FilterChip(
                  label: const Text('蒸锅'),
                  selected: _steamer,
                  onSelected: (value) => setState(() => _steamer = value),
                ),
                FilterChip(
                  label: const Text('电饭锅'),
                  selected: _riceCooker,
                  onSelected: (value) => setState(() => _riceCooker = value),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _saveEquipment,
                child: const Text('保存厨房条件'),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                key: _errorAnchor,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 8),
            const Text(
              '推荐菜单会用本餐描述生成菜数和搭配。离线试用使用本机菜谱。',
              style: TextStyle(fontSize: 12),
            ),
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
            child: const Text('离线试用'),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton(
              onPressed: _loading ? null : () => _arrange(withModel: true),
              child: Text(_loading ? '正在搭配菜单…' : '推荐菜单'),
            ),
          ),
        ],
      ),
    ),
  );
}

({String scene, int people, int? budgetCents}) _mealContext(
  String description,
) {
  final scene = RegExp(r'正式|招待|领导|宴请').hasMatch(description)
      ? '正式招待'
      : RegExp(r'朋友|下酒|小聚').hasMatch(description)
      ? '朋友小聚'
      : '家常';
  final match = RegExp(r'([0-9]{1,2}|十[一二三四五六]?|[一二两三四五六七八九])\s*(?:个人|人份|人|位)')
      .firstMatch(description);
  final term = match?.group(1) ?? '';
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
    people: (number ?? 4).clamp(1, 16),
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
  List<Dish>? viable;
  for (var count = most; count >= minimum; count--) {
    try {
      final sized = atCount(count);
      final menu = chooseMenu(sized, candidates);
      viable ??= menu;
      if (planForServing(
            sized,
            menu,
            availableFrom: DateTime.now(),
          ).lateMinutes ==
          0) {
        return menu;
      }
    } on MealProblem {
      // The next smaller count may fit this kitchen and budget.
    }
  }
  return viable ?? (throw const MealProblem('当前条件下无法搭配菜单，请检查预算、忌口或厨房条件。'));
}

List<Dish> _checkProposal(
  MealBrief brief,
  List<Dish> candidates,
  List<String> ids,
) {
  final byId = {for (final dish in candidates) dish.id: dish};
  const invalid = MealProblem('这份推荐未通过菜谱或预算检查，请重试或离线试用。');
  if (ids.isEmpty ||
      ids.length > 8 ||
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
  List<Dish> candidates,
) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
  try {
    final request = await client.postUrl(
      Uri.parse('$_modelUrl/demo/menu/propose'),
    );
    request.headers.contentType = ContentType.json;
    final payload = utf8.encode(
      jsonEncode({
        'meal': {
          ...brief.toJson(includeDishCount: false),
          'available_minutes': brief.serveAt
              .difference(DateTime.now())
              .inMinutes,
        },
        'candidates': [
          for (final dish in candidates)
            {
              'id': dish.id,
              'name': dish.name,
              'kind': dish.kind,
              'family': dish.family,
              'estimated_minutes': dish.steps.fold(
                0,
                (sum, step) => sum + step.minutes,
              ),
              'tags': dish.tags,
              'ingredient_names': dish.ingredients
                  .map((food) => food.name)
                  .toList(),
              'total_cents': dish.costCents(brief.people),
            },
        ],
      }),
    );
    request.contentLength = payload.length;
    request.add(payload);
    final response = await request.close().timeout(const Duration(seconds: 32));
    final data = jsonDecode(
      await utf8.decoder
          .bind(response)
          .join()
          .timeout(const Duration(seconds: 6)),
    );
    if (data is! Map) throw const MealProblem('没有收到模型的有效结果。');
    if (response.statusCode != 200) {
      throw MealProblem(data['error']?.toString() ?? '模型服务暂时不可用。');
    }
    final ids = data['dish_ids'];
    final reason = data['reason'];
    if (data['source'] != 'deepseek' ||
        ids is! List ||
        !ids.every((id) => id is String) ||
        reason is! String ||
        reason.trim().isEmpty) {
      throw const MealProblem('没有收到模型的有效结果。');
    }
    return (ids: ids.cast<String>().toList(), reason: reason);
  } on MealProblem {
    rethrow;
  } on Exception {
    throw const MealProblem('暂时连不上电脑端智能服务。你可以重试，或先离线试用。');
  } finally {
    client.close(force: true);
  }
}

class _MenuPage extends StatefulWidget {
  const _MenuPage({
    required this.brief,
    required this.candidates,
    required this.menu,
    required this.model,
  });
  final MealBrief brief;
  final List<Dish> candidates;
  final List<Dish> menu;
  final ModelMenu? model;

  @override
  State<_MenuPage> createState() => _MenuPageState();
}

class _MenuPageState extends State<_MenuPage> {
  late final _menu = List<Dish>.of(widget.menu);
  var _prepared = <String>{};
  int? _preparedAt;
  late ServingPlan _serving;
  Future<List<MenuAdjustment>>? _adjustments;

  @override
  void initState() {
    super.initState();
    _refreshPlan();
  }

  void _refreshPlan() {
    final now = DateTime.now();
    _serving = planForServing(
      widget.brief,
      _menu,
      availableFrom: now,
      prepared: _prepared,
    );
    _adjustments = _serving.status == ServingStatus.feasible
        ? null
        : compute(calculateAdjustments, (
            brief: widget.brief,
            menu: List.of(_menu),
            candidates: widget.candidates,
            availableFrom: now,
            prepared: Set.of(_prepared),
            baseline: _serving,
          ));
  }

  var _changed = false;

  int get _cost =>
      _menu.fold(0, (sum, dish) => sum + dish.costCents(widget.brief.people));
  final _purchased = <String>{};

  Future<void> _openPlan() async {
    setState(_refreshPlan);
    await kitchen.upsert('planned', {
      'id': newKitchenId(),
      'title': '${widget.brief.scene} · ${_menu.length} 道',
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
          target: widget.brief.serveAt,
          brief: widget.brief,
          menu: List.of(_menu),
          prepared: Set.of(_prepared),
          preparedAt: _preparedAt,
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
      _menu
        ..clear()
        ..addAll(option.menu);
      _prepared = Set.of(option.prepared);
      _changed = true;
      _refreshPlan();
    });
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
        widget.brief.budgetCents -
        _cost +
        current.costCents(widget.brief.people);
    final options = widget.candidates
        .where(
          (dish) =>
              dish != current &&
              (!methodOnly || dish.family == current.family) &&
              !_menu.any(
                (other) => other != current && other.family == dish.family,
              ) &&
              dish.costCents(widget.brief.people) <= remaining,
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
                trailing: Text(_money(item.costCents(widget.brief.people))),
                onTap: () => Navigator.pop(context, item),
              ),
          ],
        ),
      ),
    );
    if (choice != null && mounted) {
      setState(() {
        _menu[index] = choice;
        _changed = true;
        _refreshPlan();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final shopping = <String, int>{};
    for (final dish in _menu) {
      for (final item in dish.ingredients) {
        shopping.update(
          item.name,
          (grams) => grams + item.grams,
          ifAbsent: () => item.grams,
        );
      }
    }
    return Scaffold(
      appBar: AppBar(title: const Text('这桌菜单')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          Text(
            '${widget.brief.scene} · ${widget.brief.people} 人 · ${_menu.length} 道',
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 14),
          _Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '食材估算 ${_money(_cost)} / 预算 ${_money(widget.brief.budgetCents)}',
                ),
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
                if (widget.brief.excluded.isNotEmpty)
                  Text('已按菜谱食材排除：${widget.brief.excluded.join('、')}'),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (widget.brief.cookingHistory.isNotEmpty)
            const Text('已参考你做过的菜，搭配相似或互补的菜品。'),
          Text(
            _changed
                ? '已根据调整重新排程'
                : widget.model == null
                ? '离线菜谱推荐'
                : '推荐理由 · ${widget.model!.reason}',
            style: const TextStyle(color: _leaf),
          ),
          const SizedBox(height: 8),
          for (final (index, dish) in _menu.indexed)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                backgroundColor: const Color(0xFFECE1D1),
                foregroundColor: _red,
                child: Text(dish.kind.characters.first),
              ),
              onTap: () => openRecipe(context, dish, widget.brief.people),
              title: Text(
                dish.name,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                '${dish.kind} · ${_money(dish.costCents(widget.brief.people))}',
              ),
              trailing: _prepared.contains('${dish.id}-0')
                  ? const Text('已备菜')
                  : widget.brief.locked.contains(dish.id)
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
          if (widget.brief.goal.contains('减脂'))
            const Text('已参考你选的清淡饮食目标，候选优先选择清蒸、清炒等做法。可按个人情况调整份量。'),
          const Divider(),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('集中备菜'),
            subtitle: const Text('合并清点重复食材，分别分装'),
            children: [
              for (final ingredient in shopping.keys)
                if (_menu
                        .where(
                          (dish) => dish.ingredients.any(
                            (item) => item.name == ingredient,
                          ),
                        )
                        .length >
                    1)
                  ListTile(
                    title: Text(
                      '$ingredient · ${(shopping[ingredient]! * widget.brief.people / 4).ceil()} 克',
                    ),
                    subtitle: Text(
                      _menu
                          .where(
                            (dish) => dish.ingredients.any(
                              (item) => item.name == ingredient,
                            ),
                          )
                          .map((dish) => dish.name)
                          .join('、'),
                    ),
                  ),
              const ListTile(title: Text('洗切时生熟分开，按菜分装后再下锅。')),
            ],
          ),
          const _Heading('采购清单'),
          const Text('食材用量和费用为演示估算，可按实际用量调整。'),
          const SizedBox(height: 6),
          for (final item in shopping.entries)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(item.key),
              subtitle: Text(
                widget.brief.hasFood(item.key) ? '已有，核对数量' : '待采购',
              ),
              secondary: Text(
                '${(item.value * widget.brief.people / 4).ceil()} 克',
              ),
              value: _purchased.contains(item.key),
              onChanged: (value) => setState(() {
                if (value == true) {
                  _purchased.add(item.key);
                } else {
                  _purchased.remove(item.key);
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
    required this.prepared,
    required this.preparedAt,
  });
  final MealBrief brief;
  final List<Dish> menu;
  final Set<String> prepared;
  final int? preparedAt;
  final List<ScheduledStep> steps;
  final DateTime begin;
  final DateTime target;

  @override
  State<_PlanPage> createState() => _PlanPageState();
}

class _PlanPageState extends State<_PlanPage> {
  var _running = false;
  final _done = <String>{};
  final _active = <String>{};
  final _extra = <String, int>{};

  @override
  Widget build(BuildContext context) {
    final windows = forecastSteps(widget.steps, _extra);
    final servingSteps = mealTasks(widget.menu)
        .where((task) => task.servingWindow != null);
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
    final ordered = [...widget.steps];
    ordered.sort(
      (a, b) => windows[a.id]!.start.compareTo(windows[b.id]!.start),
    );
    return Scaffold(
      appBar: AppBar(title: Text(_running ? '下厨演练' : '整桌时间线')),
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
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              children: [
                if (!_running)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 10),
                    child: Text('时间段重叠的任务使用不同的人员或厨具，可以并行。'),
                  ),
                for (final step in ordered) _stepTile(step, windows[step.id]!),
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
                    onPressed: () => setState(() => _running = true),
                    child: const Text('开始下厨演练'),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => openCooking(
                        context,
                        brief: widget.brief,
                        menu: widget.menu,
                        prepared: widget.prepared,
                        preparedAt: widget.preparedAt,
                      ),
                      child: const Text('开始实际计时'),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _stepTile(ScheduledStep step, ({int start, int end}) window) {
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
              step.resources.join('、'),
              style: const TextStyle(color: _leaf),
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

class _Counter extends StatelessWidget {
  const _Counter({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChange,
  });
  final String label;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChange;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(label)),
      IconButton(
        onPressed: value > min ? () => onChange(value - 1) : null,
        tooltip: '减少$label',
        icon: const Icon(Icons.remove_circle_outline),
      ),
      SizedBox(
        width: 28,
        child: Text(
          '$value',
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      IconButton(
        onPressed: value < max ? () => onChange(value + 1) : null,
        tooltip: '增加$label',
        icon: const Icon(Icons.add_circle_outline),
      ),
    ],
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
      border: Border.all(color: const Color(0xFFE2D7C8)),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Padding(padding: const EdgeInsets.all(14), child: child),
  );
}

String _money(int cents) =>
    '¥${(cents / 100).toStringAsFixed(cents % 100 == 0 ? 0 : 2)}';
String _clock(DateTime time) =>
    '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
