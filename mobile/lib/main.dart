import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'cooking_session.dart';
import 'kitchen_notes.dart';
import 'kitchen_store.dart';
import 'meal_planner.dart';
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
  var _mode = '帮我搭配';
  var _locked = <String>{};
  final _budget = TextEditingController(text: '160');
  final _errorAnchor = GlobalKey();
  DateTime _serveAt = DateTime.now().add(const Duration(hours: 2));
  var _scene = '家常';
  var _people = 4;
  var _count = 7;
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

  Future<void> _chooseDishes() async {
    final draft = {..._locked};
    final result = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => StatefulBuilder(
        builder: (context, update) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * .7,
            child: Column(
              children: [
                const ListTile(title: Text('保留想做的菜')),
                Expanded(
                  child: ListView(
                    children: [
                      for (final dish in dishes)
                        CheckboxListTile(
                          title: Text(dish.name),
                          subtitle: Text(dish.kind),
                          value: draft.contains(dish.id),
                          onChanged:
                              draft.length >= 8 && !draft.contains(dish.id)
                              ? null
                              : (checked) => update(() {
                                  if (checked == true) {
                                    draft.add(dish.id);
                                  } else {
                                    draft.remove(dish.id);
                                  }
                                }),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: FilledButton(
                    onPressed: () => Navigator.pop(sheet, draft),
                    child: const Text('保留所选菜品'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _locked = result;
      if (_mode == '我知道菜名' && result.isNotEmpty) {
        _count = result.length;
      } else {
        _count = math.max(_count, result.length);
      }
    });
  }

  void _openNotes() {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => KitchenNotesPage(
          onRecreate: (ids) => setState(() {
            _mode = '我知道菜名';
            _locked = ids.toSet();
            _count = ids.length;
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
    for (final controller in [_request, _avoid, _budget, _inventory]) {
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
      _showError('请核对预算后再生成安排。');
      return;
    }
    if (!_serveAt.isAfter(DateTime.now())) {
      _showError('请选择晚于现在的开饭时间。');
      return;
    }
    final parts = _budget.text.trim().split('.');
    final cents =
        int.parse(parts.first) * 100 +
        (parts.length == 2 ? int.parse(parts.last.padRight(2, '0')) : 0);
    final prefs = kitchen.object('preferences');
    final favorites = {...kitchen.favorites};
    for (final entry in kitchen.rows('eaten').take(5)) {
      favorites.addAll((entry['dish_ids'] as List? ?? []).cast<String>());
    }
    final mentioned = _mode == '我知道菜名'
        ? dishes
              .where(
                (d) =>
                    _request.text.replaceAll('西红柿炒鸡蛋', '番茄炒蛋').contains(d.name),
              )
              .map((d) => d.id)
        : <String>[];
    final locked = {..._locked, ...mentioned};
    final count = _mode == '我知道菜名' && _locked.isEmpty && locked.isNotEmpty
        ? locked.length
        : _count;
    if (_mode == '我知道菜名' && locked.isEmpty) {
      _showError('请选择或输入菜谱库中的菜名，也可以切换到帮我搭配。');
      return;
    }
    if (_mode == '我有食材' && ingredientNames(_inventory.text).isEmpty) {
      _showError('请先填写家里已有的食材。');
      return;
    }
    if (count > 8) {
      _showError('每餐最多安排 8 道菜。');
      return;
    }
    final brief = MealBrief(
      scene: _scene,
      people: _people,
      count: count,
      budgetCents: cents,
      serveAt: _serveAt,
      request:
          '${_request.text.trim()} ${prefs['咸淡'] == '偏淡' ? '清淡' : ''} ${prefs['辣度'] ?? ''}',
      avoid: _avoid.text.trim(),
      cooks: _cooks,
      burners: _burners,
      hasWok: _wok,
      hasSteamer: _steamer,
      hasRiceCooker: _riceCooker,
      inventory: _mode == '我有食材' ? ingredientNames(_inventory.text) : {},
      locked: locked,
      favorites: favorites,
      goal: prefs['饮食目标']?.toString() ?? '',
      skill: prefs['难度']?.toString() ?? '',
    );
    setState(() {
      _error = null;
      _loading = true;
    });
    try {
      final candidates = brief.candidates();
      // Prove a menu can be built before making a billable request.
      final localMenu = chooseMenu(brief, candidates);
      final model = withModel ? await _rankWithModel(brief, candidates) : null;
      final menu = model == null
          ? localMenu
          : chooseMenu(brief, candidates, ranking: model.ranking);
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
            const Text('选好场合，按预算配菜，再排出备菜和上桌顺序。'),
            const SizedBox(height: 23),
            const _Heading('从哪开始？'),
            Wrap(
              spacing: 8,
              children: [
                for (final mode in ['我知道菜名', '我有食材', '帮我搭配'])
                  ChoiceChip(
                    label: Text(mode),
                    selected: _mode == mode,
                    onSelected: (_) => setState(() => _mode = mode),
                  ),
              ],
            ),
            if (_mode == '我有食材')
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: TextField(
                  controller: _inventory,
                  maxLength: 100,
                  decoration: const InputDecoration(
                    labelText: '家里已有食材',
                    hintText: '例如：西红柿、鸡蛋、大米',
                  ),
                ),
              ),
            OutlinedButton.icon(
              onPressed: _chooseDishes,
              icon: const Icon(Icons.checklist),
              label: Text(
                _locked.isEmpty ? '选择要保留的菜' : '已保留 ${_locked.length} 道菜',
              ),
            ),
            if (_locked.isNotEmpty)
              Text(
                dishes
                    .where((dish) => _locked.contains(dish.id))
                    .map((dish) => dish.name)
                    .join('、'),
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
            const _Heading('用餐场合'),
            Wrap(
              spacing: 8,
              children: [
                for (final name in ['家常', '正式招待', '朋友小聚'])
                  ChoiceChip(
                    label: Text(name),
                    selected: _scene == name,
                    onSelected: (_) => setState(() => _scene = name),
                  ),
              ],
            ),
            _Counter(
              label: '用餐人数',
              value: _people,
              min: 1,
              max: 16,
              onChange: (value) => setState(() => _people = value),
            ),
            _Counter(
              label: '菜数（含主食）',
              value: _count,
              min: 1,
              max: 8,
              onChange: (value) => setState(() => _count = value),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _budget,
              key: const Key('budget'),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: '总预算（元）',
                prefixText: '¥ ',
              ),
              validator: (value) {
                final text = value?.trim() ?? '';
                if (!RegExp(r'^\d{1,6}(\.\d{1,2})?$').hasMatch(text) ||
                    (double.tryParse(text) ?? 0) <= 0) {
                  return '请输入大于 0 的金额，最多两位小数';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _chooseTime,
              icon: const Icon(Icons.schedule_outlined),
              label: Text(
                '开饭  ·  ${_serveAt.month}月${_serveAt.day}日 ${_clock(_serveAt)}',
              ),
            ),
            const SizedBox(height: 20),
            const _Heading('口味与忌口'),
            TextField(
              controller: _request,
              minLines: 2,
              maxLines: 4,
              maxLength: 800,
              decoration: const InputDecoration(
                labelText: '这顿饭想吃什么？',
                hintText: '比如：朋友来喝酒，想要几道凉菜，口味清淡。',
              ),
            ),
            TextField(
              controller: _avoid,
              maxLength: 80,
              decoration: const InputDecoration(
                labelText: '排除食材',
                hintText: '比如：葱、花生（用逗号隔开）',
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
              '智能搭配会发送本餐要求给模型。本地安排在手机上完成。',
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
            child: const Text('本地安排'),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton(
              onPressed: _loading ? null : () => _arrange(withModel: true),
              child: Text(_loading ? '正在搭配菜单…' : '智能搭配'),
            ),
          ),
        ],
      ),
    ),
  );
}

typedef ModelRanking = ({List<String> ranking, String reason});

Future<ModelRanking> _rankWithModel(
  MealBrief brief,
  List<Dish> candidates,
) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
  try {
    final request = await client.postUrl(
      Uri.parse('$_modelUrl/demo/menu/rank'),
    );
    request.headers.contentType = ContentType.json;
    request.add(
      utf8.encode(
        jsonEncode({
          'meal': brief.toJson(),
          'candidates': [
            for (final dish in candidates)
              {
                'id': dish.id,
                'name': dish.name,
                'kind': dish.kind,
                'tags': dish.tags,
                'ingredient_names': dish.ingredients
                    .map((food) => food.name)
                    .toList(),
                'total_cents': dish.costCents(brief.people),
              },
          ],
        }),
      ),
    );
    final response = await request.close().timeout(const Duration(seconds: 32));
    final data = jsonDecode(
      await utf8.decoder
          .bind(response)
          .join()
          .timeout(const Duration(seconds: 6)),
    ) as Map;
    if (response.statusCode != 200) {
      throw MealProblem(data['error']?.toString() ?? '模型服务暂时不可用。');
    }
    if (data['source'] != 'deepseek') throw const MealProblem('没有收到模型的有效结果。');
    return (
      ranking: (data['ranked_ids'] as List).cast<String>(),
      reason: data['reason'] as String,
    );
  } on MealProblem {
    rethrow;
  } on Exception {
    throw const MealProblem('暂时连不上电脑端智能服务。你可以重试，或先使用本地安排。');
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
  final ModelRanking? model;

  @override
  State<_MenuPage> createState() => _MenuPageState();
}

class _MenuPageState extends State<_MenuPage> {
  late final _menu = List<Dish>.of(widget.menu);
  late var _serving = planForServing(widget.brief, _menu);
  List<ScheduledStep> get _plan => _serving.steps;
  var _changed = false;

  int get _cost =>
      _menu.fold(0, (sum, dish) => sum + dish.costCents(widget.brief.people));
  int get _duration => _serving.minutes;
  final _purchased = <String>{};

  Future<void> _openPlan(DateTime idealStart) async {
    final earliest = DateTime.now();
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
          steps: _plan,
          begin: idealStart.isAfter(earliest) ? idealStart : earliest,
          target: widget.brief.serveAt,
          brief: widget.brief,
          menu: List.of(_menu),
        ),
      ),
    );
  }

  bool _tryShorterMenu() {
    final brief = widget.brief;
    var bestMinutes = _duration;
    List<Dish>? best;
    for (final (index, dish) in _menu.indexed) {
      if (brief.locked.contains(dish.id)) continue;
      for (final option in widget.candidates.where(
        (item) =>
            item != dish &&
            !_menu.any((other) => other != dish && other.family == item.family),
      )) {
        final cost =
            _cost -
            dish.costCents(brief.people) +
            option.costCents(brief.people);
        if (cost > brief.budgetCents) continue;
        final replaced = List<Dish>.of(_menu)..[index] = option;
        final duration = planForServing(brief, replaced).minutes;
        if (duration < bestMinutes) {
          best = replaced;
          bestMinutes = duration;
        }
      }
    }
    final shorter = best;
    if (shorter == null) return false;
    setState(() {
      _menu
        ..clear()
        ..addAll(shorter);
      _serving = planForServing(brief, _menu);
      _changed = true;
    });
    return true;
  }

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
        _serving = planForServing(widget.brief, _menu);
        _changed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final requested = widget.brief.serveAt;
    final idealStart = _serving.latestStart(requested);
    final now = DateTime.now();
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
                  '备餐约 $_duration 分钟 · ${idealStart.isAfter(now) ? '建议 ${_clock(idealStart)} 开始' : '按当前安排可能赶不上目标时间'}',
                ),
                const SizedBox(height: 4),
                Text(kitchenBottleneck(_plan)),
                if (idealStart.isBefore(now) ||
                    _serving.freshness.isNotEmpty) ...[
                  for (final note in _serving.freshness.take(2)) Text(note),
                  const Text('建议提前洗切、增加人手，或换一道用时短的菜。'),
                  TextButton(
                    onPressed: () {
                      if (!_tryShorterMenu()) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('当前候选和预算内没有单道更快替代，试试改变开饭时间。'),
                          ),
                        );
                      }
                    },
                    child: const Text('试试更快的搭配'),
                  ),
                ],
                if (widget.brief.excluded.isNotEmpty)
                  Text('已按菜谱食材排除：${widget.brief.excluded.join('、')}'),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            _changed
                ? '已根据手动换菜重新排程'
                : widget.model == null
                ? '本地菜谱搭配'
                : '模型参与搭配 · ${widget.model!.reason}',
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
              trailing: widget.brief.locked.contains(dish.id)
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
        child: FilledButton(
          onPressed: () => _openPlan(idealStart),
          child: const Text('查看做菜顺序'),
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
  });
  final MealBrief brief;
  final List<Dish> menu;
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
    final end = windows.values.map((slot) => slot.end).reduce(math.max);
    final served = widget.begin.add(Duration(minutes: end));
    final lateBy = served.difference(widget.target);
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
                        : '目标 ${_clock(widget.target)} · 预计可按时上桌',
                  ),
                  if (_running)
                    Text(
                      '完成 ${_done.length} / ${widget.steps.length} 步 · 手动演练',
                    ),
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
