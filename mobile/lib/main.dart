import 'package:material_ui/material_ui.dart';

import 'sample_meal.dart';

// 展示名称集中在这里，后续改名无需调整应用内部标识。
const appDisplayName = '知味厨房';

void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: appDisplayName,
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF28664F)),
      scaffoldBackgroundColor: const Color(0xFFF6F7F2),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFFF7F9F6),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        contentPadding: const EdgeInsets.all(16),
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
  final _people = TextEditingController();
  final _budget = TextEditingController();
  final _equipment = TextEditingController();
  DateTime _serveAt = DateTime.now().add(const Duration(hours: 2));
  String? _timeError;

  @override
  void dispose() {
    for (final controller in [_request, _people, _budget, _equipment]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _chooseTime() async {
    final now = DateTime.now();
    final initial = _serveAt.isBefore(now) ? now : _serveAt;
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365)),
      helpText: '选择开饭日期',
      cancelText: '取消',
      confirmText: '下一步',
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
      helpText: '选择开饭时间',
      cancelText: '取消',
      confirmText: '确定',
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (time == null || !mounted) return;
    setState(() {
      _serveAt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
      _timeError = null;
    });
  }

  void _preview() {
    FocusScope.of(context).unfocus();
    final valid = _form.currentState!.validate();
    final future = _serveAt.isAfter(DateTime.now());
    setState(() => _timeError = future ? null : '请选择晚于现在的开饭时间');
    if (!valid || !future) return;
    final parts = _budget.text.trim().split('.');
    // 金额使用整数分；这里仅整理输入，不做费用或可行性推断。
    final cents =
        int.parse(parts[0]) * 100 +
        (parts.length == 2 ? int.parse(parts[1].padRight(2, '0')) : 0);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RequestPreviewPage(
          request: _request.text.trim(),
          people: int.parse(_people.text.trim()),
          budgetCents: cents,
          equipment: _equipment.text.trim(),
          serveAt: _serveAt,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text(
        appDisplayName,
        style: TextStyle(fontWeight: FontWeight.bold),
      ),
      backgroundColor: const Color(0xFFF6F7F2),
      actions: const [
        Padding(
          padding: EdgeInsets.only(right: 20),
          child: Icon(Icons.restaurant),
        ),
      ],
    ),
    body: Form(
      key: _form,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: const Color(0xFFE3EEE2),
                borderRadius: BorderRadius.circular(24),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('从一顿好饭开始', style: TextStyle(color: Color(0xFF42634D))),
                  SizedBox(height: 10),
                  Text(
                    '一桌好菜，\n慢慢安排。',
                    style: TextStyle(
                      fontSize: 30,
                      height: 1.35,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF244E3C),
                    ),
                  ),
                  SizedBox(height: 12),
                  Text(
                    '告诉我们人数、预算和厨房条件，\n一起准备这顿饭。',
                    style: TextStyle(height: 1.6),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 26),
            const Text(
              '安排一顿饭',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            const Text(
              '先填写需求，下一步检查是否准确。',
              style: TextStyle(color: Colors.black54),
            ),
            const SizedBox(height: 22),
            _label('这顿饭有什么想法？', optional: true),
            TextFormField(
              key: const Key('request'),
              controller: _request,
              minLines: 3,
              maxLines: 5,
              maxLength: 2000,
              decoration: const InputDecoration(
                hintText: '例如：朋友来家里吃饭，想丰盛一点，清淡、不放葱。也可以写想吃的菜。',
              ),
            ),
            _label('几个人吃饭？'),
            TextFormField(
              key: const Key('people'),
              controller: _people,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                hintText: '例如：4',
                suffixText: '人',
              ),
              validator: (value) {
                final number = int.tryParse(value?.trim() ?? '');
                return number == null || number < 1 || number > 99
                    ? '请输入1至99之间的整数人数'
                    : null;
              },
            ),
            const SizedBox(height: 20),
            _label('这顿饭的预算'),
            TextFormField(
              key: const Key('budget'),
              controller: _budget,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                hintText: '例如：150',
                prefixText: '¥ ',
              ),
              validator: (value) {
                final text = value?.trim() ?? '';
                if (!RegExp(r'^\d{1,7}(\.\d{1,2})?$').hasMatch(text) ||
                    (double.tryParse(text) ?? 0) <= 0) {
                  return '请输入大于0的预算，最多保留两位小数';
                }
                return null;
              },
            ),
            const SizedBox(height: 20),
            _label('什么时候开饭？'),
            OutlinedButton.icon(
              key: const Key('serve-time'),
              onPressed: _chooseTime,
              icon: const Icon(Icons.schedule),
              label: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Text(formatMealTime(_serveAt)),
              ),
            ),
            if (_timeError != null)
              Text(
                _timeError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const SizedBox(height: 20),
            _label('你有哪些厨具？'),
            TextFormField(
              key: const Key('equipment'),
              controller: _equipment,
              minLines: 2,
              maxLines: 4,
              maxLength: 1000,
              decoration: const InputDecoration(
                hintText: '例如：两个灶口、一口炒锅、一个电饭锅。请写上数量。',
              ),
              validator: (value) =>
                  (value?.trim().isEmpty ?? true) ? '请描述可用的厨具和数量' : null,
            ),
            const SizedBox(height: 16),
            const Text(
              '核对需求后，可以体验一套示例菜单和做菜安排。',
              style: TextStyle(
                fontSize: 12,
                color: Colors.black54,
                height: 1.6,
              ),
            ),
          ],
        ),
      ),
    ),
    bottomNavigationBar: SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(20, 10, 20, 14),
      child: FilledButton(
        key: const Key('preview'),
        onPressed: _preview,
        child: const Padding(
          padding: EdgeInsets.all(16),
          child: Text('检查这顿饭的需求  →'),
        ),
      ),
    ),
  );

  Widget _label(String title, {bool optional = false}) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(
      '$title${optional ? '（选填）' : ''}',
      style: const TextStyle(fontWeight: FontWeight.w600),
    ),
  );
}

String formatMealTime(DateTime time) =>
    '${time.year}年${time.month}月${time.day}日  ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

class RequestPreviewPage extends StatelessWidget {
  const RequestPreviewPage({
    super.key,
    required this.request,
    required this.people,
    required this.budgetCents,
    required this.equipment,
    required this.serveAt,
  });
  final String request;
  final int people;
  final int budgetCents;
  final String equipment;
  final DateTime serveAt;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('需求预览')),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Text(
          '看看有没有遗漏',
          style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        const Text(
          '请核对填写的信息。你也可以打开固定示例，体验菜单、计划和执行流程。',
          style: TextStyle(color: Colors.black54, height: 1.6),
        ),
        const SizedBox(height: 24),
        _item('用餐人数', '$people人'),
        _item('预算', '¥${(budgetCents / 100).toStringAsFixed(2)}'),
        _item('开饭时间', formatMealTime(serveAt)),
        _item('可用厨具', equipment),
        _item('你的想法', request.isEmpty ? '没有额外要求' : request),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const SampleMealPage()),
          ),
          child: const Text('体验示例菜单'),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('返回修改'),
        ),
      ],
    ),
  );

  Widget _item(String title, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 22),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(color: Colors.black54)),
        const SizedBox(height: 6),
        Text(value, style: const TextStyle(fontSize: 17, height: 1.5)),
      ],
    ),
  );
}
