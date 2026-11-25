import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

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
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          children: [
            const _SampleNotice('固定演示菜单。你的需求已留在上一页。'),
            const SizedBox(height: 24),
            Text('这顿饭做什么', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            for (final id in ['tomato_egg', 'greens', 'rice'])
              Card(
                child: ListTile(
                  leading: const Icon(Icons.restaurant),
                  title: Text(_dishes[id]!),
                ),
              ),
            const SizedBox(height: 16),
            const Text('示例厨房：1人、1个灶口、1口炒锅、1个电饭锅'),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => _SampleTimeline(steps: steps, end: end),
                ),
              ),
              icon: const Icon(Icons.schedule),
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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('示例时间线')),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
      children: [
        const _SampleNotice('人工编排的测试数据，仅用于展示流程。'),
        const SizedBox(height: 20),
        Text(
          '预计开饭 · 开始后 ${_minutes(end)}',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        const Text('煮饭等待和备菜可同时进行。两道炒菜共用炒锅，中间留出清洗时间。'),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => _SampleExecution(steps: steps),
            ),
          ),
          icon: const Icon(Icons.play_arrow),
          label: const Text('开始模拟做饭'),
        ),
        const SizedBox(height: 16),
        for (final step in steps)
          Card(
            child: ListTile(
              title: Text(step.name),
              subtitle: Text(
                '${_minutes(step.start)} – ${_minutes(step.end)}'
                '\n${_dishes[step.dishId]} · ${step.resourceLabels}',
              ),
              isThreeLine: true,
            ),
          ),
      ],
    ),
  );
}

class _SampleNotice extends StatelessWidget {
  const _SampleNotice(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.secondaryContainer,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Text(message),
  );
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
    return Scaffold(
      appBar: AppBar(title: const Text('模拟做饭')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _done.length == widget.steps.length
                      ? '全部步骤已完成'
                      : '已完成 ${_done.length} / ${widget.steps.length} 步',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text('预计开饭 · 开始后 ${_minutes(serveAt)}'),
                if (overrun > 0)
                  Text(
                    '比原计划晚 ${_minutes(overrun)}',
                    key: const Key('serve-delay'),
                  ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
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
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(step.name, style: Theme.of(context).textTheme.titleMedium),
            Text(
              '${_minutes(window.start)} – ${_minutes(window.end)} · $status',
            ),
            Text(step.resourceLabels),
            if (active)
              Wrap(
                spacing: 8,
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
              )
            else if (ready && !done)
              TextButton(
                onPressed: () => setState(() => _active.add(step.id)),
                child: const Text('开始'),
              ),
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
