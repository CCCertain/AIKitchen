import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'meal_planner.dart';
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
  void dispose() {
    for (final controller in [_request, _avoid, _budget]) {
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
    final brief = MealBrief(
      scene: _scene,
      people: _people,
      count: _count,
      budgetCents: cents,
      serveAt: _serveAt,
      request: _request.text.trim(),
      avoid: _avoid.text.trim(),
      cooks: _cooks,
      burners: _burners,
      hasWok: _wok,
      hasSteamer: _steamer,
      hasRiceCooker: _riceCooker,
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
              min: 3,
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
  late var _plan = scheduleMeal(widget.brief, _menu);
  var _changed = false;

  int get _cost =>
      _menu.fold(0, (sum, dish) => sum + dish.costCents(widget.brief.people));
  int get _duration => _plan.map((step) => step.end).reduce(math.max);

  Future<void> _swap(int index) async {
    final current = _menu[index];
    final remaining =
        widget.brief.budgetCents -
        _cost +
        current.costCents(widget.brief.people);
    final options = widget.candidates
        .where(
          (dish) =>
              !_menu.contains(dish) &&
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
            const ListTile(title: Text('换一道菜')),
            if (options.isEmpty) const ListTile(title: Text('剩余预算内没有可替换的候选菜。')),
            for (final item in options)
              ListTile(
                title: Text(item.name),
                subtitle: Text(item.kind),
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
        _plan = scheduleMeal(widget.brief, _menu);
        _changed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final requested = widget.brief.serveAt;
    final idealStart = requested.subtract(Duration(minutes: _duration));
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
              title: Text(
                dish.name,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                '${dish.kind} · ${_money(dish.costCents(widget.brief.people))}',
              ),
              trailing: TextButton(
                onPressed: () => _swap(index),
                child: const Text('换菜'),
              ),
            ),
          const Divider(),
          const _Heading('采购清单'),
          const Text('食材用量和费用为演示估算，可按实际用量调整。'),
          const SizedBox(height: 6),
          for (final item in shopping.entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(item.key),
                  Text('${(item.value * widget.brief.people / 4).ceil()} 克'),
                ],
              ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(20, 8, 20, 14),
        child: FilledButton(
          onPressed: () {
            final earliest = DateTime.now();
            Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => _PlanPage(
                  steps: _plan,
                  begin: idealStart.isAfter(earliest) ? idealStart : earliest,
                  target: requested,
                ),
              ),
            );
          },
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
  });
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
              child: FilledButton(
                onPressed: () => setState(() => _running = true),
                child: const Text('开始下厨演练'),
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
