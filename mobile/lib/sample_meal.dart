import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'wechef_theme.dart';

const _dishes = {
  'rice': '米饭',
  'tomato_egg': '西红柿炒鸡蛋',
  'greens': '清炒青菜',
  'transition': '厨具切换',
};
const _resources = {
  'cook_1': '操作人',
  'burner_1': '灶口',
  'wok_1': '炒锅',
  'rice_cooker_1': '电饭锅',
};

class SampleMealPage extends StatefulWidget {
  const SampleMealPage({super.key});

  @override
  State<SampleMealPage> createState() => _SampleMealPageState();
}

class _SampleMealPageState extends State<SampleMealPage> {
  late Future<List<_SampleStep>> _steps = _loadSteps();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('三项餐食示例')),
    body: FutureBuilder<List<_SampleStep>>(
      future: _steps,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('暂时无法打开示例'),
                TextButton(
                  onPressed: () => setState(() => _steps = _loadSteps()),
                  child: const Text('重试'),
                ),
              ],
            ),
          );
        }
        final steps = snapshot.data;
        if (steps == null) {
          return const Center(child: CircularProgressIndicator());
        }

        final end = steps.last.end;
        final p = WcPalette.of(context);
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            const _SampleNotice('固定演示菜单。你的需求已留在上一页。'),
            const SizedBox(height: 20),
            Text('这顿饭做什么', style: Wc.serifDisplay(p.ink, size: 24)),
            const SizedBox(height: 12),
            for (final id in ['tomato_egg', 'greens', 'rice'])
              WcCard(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: p.accentSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(Icons.restaurant_rounded, color: p.accent, size: 19),
                  ),
                  title: Text(
                    _dishes[id]!,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: p.ink,
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 8),
            Text(
              '示例厨房：1人、1个灶口、1口炒锅、1个电饭锅',
              style: TextStyle(fontSize: 13, color: p.inkSoft),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => _SampleTimeline(steps: steps, end: end),
                ),
              ),
              icon: const Icon(Icons.schedule_rounded, size: 19),
              label: const Text('查看示例时间线'),
            ),
          ],
        );
      },
    ),
  );
}

class _SampleTimeline extends StatelessWidget {
  const _SampleTimeline({required this.steps, required this.end});

  final List<_SampleStep> steps;
  final int end;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('示例时间线')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          const _SampleNotice('人工编排的测试数据，仅用于展示流程。'),
          const SizedBox(height: 14),
          WcHeroSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('三菜并行预演', style: Wc.microEyebrow(p.heroAccent)),
                const SizedBox(height: 6),
                Text(
                  '预计开饭 · 开始后 ${_minutes(end)}',
                  style: Wc.serifTitle(p.heroInk, size: 22),
                ),
                const SizedBox(height: 6),
                Text(
                  '煮饭等待和备菜可同时进行。两道炒菜共用炒锅，中间留出清洗时间。',
                  style: TextStyle(fontSize: 13.5, color: p.heroMuted, height: 1.45),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => _SampleExecution(steps: steps),
                    ),
                  ),
                  icon: const Icon(Icons.play_arrow_rounded, size: 20),
                  label: const Text('开始模拟做饭'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          for (final step in steps)
            WcCard(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  step.name,
                  style: TextStyle(fontWeight: FontWeight.w700, color: p.ink),
                ),
                subtitle: Text(
                  '${_minutes(step.start)} – ${_minutes(step.end)}'
                  '\n${_dishes[step.dishId]} · ${step.resourceLabels}',
                  style: TextStyle(color: p.inkSoft, height: 1.4),
                ),
                isThreeLine: true,
              ),
            ),
        ],
      ),
    );
  }
}

class _SampleNotice extends StatelessWidget {
  const _SampleNotice(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: p.subtle,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.line),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, size: 16, color: p.inkSoft),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(fontSize: 13, color: p.inkSoft, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

class _SampleStep {
  const _SampleStep({
    required this.id,
    required this.start,
    required this.end,
    required this.name,
    required this.dishId,
    required this.resourceIds,
    required this.dependencies,
  });

  final String id;
  final int start;
  final int end;
  final String name;
  final String dishId;
  final List<String> resourceIds;
  final List<String> dependencies;

  String get resourceLabels =>
      resourceIds.map((id) => _resources[id] ?? id).join('、');
}

Future<List<_SampleStep>> _loadSteps() async {
  final source = await rootBundle.loadString('assets/demo_cases.json');
  final fixture = jsonDecode(source) as Map<String, dynamic>;
  final tasks = {
    for (final task in (fixture['tasks'] as List).cast<Map<String, dynamic>>())
      task['task_id'] as String: task,
  };
  final sample = (fixture['cases'] as List)
      .cast<Map<String, dynamic>>()
      .firstWhere((entry) => entry['case_id'] == 'basic_three_dishes');
  return (sample['sample_schedule'] as List).cast<Map<String, dynamic>>().map((
    slot,
  ) {
    final task = tasks[slot['task_id']]!;
    return _SampleStep(
      id: slot['task_id'] as String,
      start: slot['start_sec'] as int,
      end: slot['end_sec'] as int,
      name: (task['name'] as String).replaceFirst(RegExp(r'^测试'), ''),
      dishId: task['dish_id'] as String,
      resourceIds: (task['resource_ids'] as List).cast<String>(),
      dependencies: (task['dependencies'] as List).cast<String>(),
    );
  }).toList();
}

String _minutes(int seconds) =>
    '${seconds ~/ 60}分'
    '${seconds % 60 == 0 ? '' : '${seconds % 60}秒'}';

class _SampleExecution extends StatefulWidget {
  const _SampleExecution({required this.steps});

  final List<_SampleStep> steps;

  @override
  State<_SampleExecution> createState() => _SampleExecutionState();
}

class _SampleExecutionState extends State<_SampleExecution> {
  final _active = <String>{};
  final _done = <String>{};
  final _delaySeconds = <String, int>{};
  late final _prerequisites = _orderedDependencies(widget.steps);

  @override
  Widget build(BuildContext context) {
    final windows = <String, ({int start, int end})>{};
    var serveAt = 0;
    var originalServeAt = 0;
    for (final step in widget.steps) {
      var start = step.start;
      for (final prior in _prerequisites[step.id]!) {
        final priorEnd = windows[prior]!.end;
        if (priorEnd > start) start = priorEnd;
      }
      final end =
          start + (step.end - step.start) + (_delaySeconds[step.id] ?? 0);
      windows[step.id] = (start: start, end: end);
      if (end > serveAt) serveAt = end;
      if (step.end > originalServeAt) originalServeAt = step.end;
    }
    final overrun = serveAt - originalServeAt;
    final p = WcPalette.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('模拟做饭')),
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
                    _done.length == widget.steps.length
                        ? '全部步骤已完成'
                        : '已完成 ${_done.length} / ${widget.steps.length} 步',
                    style: Wc.serifTitle(p.heroInk, size: 20),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '预计开饭 · 开始后 ${_minutes(serveAt)}',
                        style: TextStyle(
                          fontSize: 13.5,
                          color: p.heroMuted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (overrun > 0)
                        WcTag(
                          '比原计划晚 ${_minutes(overrun)}',
                          key: const Key('serve-delay'),
                          onDark: true,
                          tone: const Color(0xFFFF8D75),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _SampleNotice('点开始和完成来模拟执行。可以给进行中的步骤加5分钟，查看后续变化。'),
                  const SizedBox(height: 12),
                  for (final step in widget.steps)
                    _stepCard(step, windows[step.id]!),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _stepCard(_SampleStep step, ({int start, int end}) window) {
    final p = WcPalette.of(context);
    final done = _done.contains(step.id);
    final active = _active.contains(step.id);
    final ready = _done.containsAll(_prerequisites[step.id]!);
    final status = done
        ? '已完成'
        : active
        ? '进行中'
        : ready
        ? '可开始'
        : '等待前置步骤';
    return Card(
      key: ValueKey(step.id),
      margin: const EdgeInsets.only(bottom: 10),
      color: p.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Wc.radius),
        side: BorderSide(
          color: active ? p.accent : p.line,
          width: active ? 1.4 : 1.0,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              step.name,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: p.ink,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${_minutes(window.start)} – ${_minutes(window.end)} · $status',
              style: TextStyle(
                fontSize: 13,
                color: active ? p.accent : p.inkSoft,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 2),
            Text(
              step.resourceLabels,
              style: TextStyle(fontSize: 12.5, color: p.faint),
            ),
            if (active) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  FilledButton(
                    onPressed: () => setState(() {
                      _active.remove(step.id);
                      _done.add(step.id);
                    }),
                    child: const Text('确认完成'),
                  ),
                  OutlinedButton(
                    onPressed: () => setState(() {
                      _delaySeconds.update(
                        step.id,
                        (seconds) => seconds + 300,
                        ifAbsent: () => 300,
                      );
                    }),
                    child: const Text('延误5分钟'),
                  ),
                ],
              ),
            ] else if (ready && !done) ...[
              const SizedBox(height: 6),
              TextButton(
                onPressed: () => setState(() => _active.add(step.id)),
                child: const Text('开始'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// The demo keeps the fixture's order for each shared resource. Waiting
// steps that only occupy the rice cooker leave the cook free to prep.
Map<String, Set<String>> _orderedDependencies(List<_SampleStep> steps) {
  final result = <String, Set<String>>{};
  final lastUse = <String, String>{};
  for (final step in steps) {
    final before = {...step.dependencies};
    for (final resource in step.resourceIds) {
      final previous = lastUse[resource];
      if (previous != null) before.add(previous);
      lastUse[resource] = step.id;
    }
    result[step.id] = before;
  }
  return result;
}
