// 可复现的排程质量基准。
// 在 mobile/ 目录运行：
//   dart run tool/planner_benchmark.dart
//
// 输出固定 12 组菜单（上一版研究记录口径）与扩大到 60 组菜单的统计，
// 包含均值、样本标准差、最小/最大值和 95% 置信区间，避免只看均值下结论。
//
// 理论下界统一调用 serving_plan.dart 的 servingLowerBound，与线上可行性判定、
// 瓶颈文案同一实现，不会各自漂移。两个口径回答不同问题，因此都打印：
//   · 出菜前：只统计出菜前必须完成的工序，与线上「能否准点开饭」的判定同源；
//   · 含清锅：把出菜后的清锅也计入，对「总跨度」是更紧的下界，
//     研究记录里的跨度-下界差用的是这个口径。
//
// 样本筛选：只保留「2 名备餐人能准点排完」的菜单，其余作为难例丢弃。
// 丢弃原因、丢弃比例和保留样本中的迟到计划数都会单独打印，避免只报均值
// 而掩盖难例。
//
// 技能场景：同一批菜单在几组技能表下重排，检验三件事——
//   · 擅长的人是否真的拿到了对应的活（擅长匹配率）；
//   · 跨度是否随之下降；
//   · 带技能的下界是否仍然成立（跨度不得低于下界）。

import 'dart:io';
import 'dart:math';

import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';
import 'package:zhiwei_kitchen/serving_plan.dart';

const _start = '2026-12-21T16:00:00';
const _target = '2026-12-21T19:00:00';
const _documentSampleSize = 12;
const _broadSampleSize = 60;

MealBrief _brief(int cooks) => MealBrief(
  scene: '家常',
  people: 3,
  count: 4,
  budgetCents: 30000,
  serveAt: DateTime.parse(_target),
  request: '',
  avoid: '',
  cooks: cooks,
  burners: 2,
  hasWok: true,
  hasSteamer: true,
  hasRiceCooker: true,
);

class _MenuCase {
  _MenuCase(this.seed, this.menu);
  final int seed;
  final List<Dish> menu;
}

class _Metrics {
  _Metrics({
    required this.span,
    required this.gap,
    required this.lowerBound,
    required this.spanGap,
    required this.spanBound,
    required this.penalty,
    required this.waiting,
    required this.spread,
    required this.switches,
    required this.elapsedMs,
    required this.late,
  });

  final double span;
  final double gap;
  final int lowerBound;
  final double spanGap;
  final int spanBound;
  final double penalty;
  final double waiting;
  final double spread;
  final double switches;
  final double elapsedMs;
  final bool late;

  double value(String metric) => switch (metric) {
    'span' => span,
    'gap' => gap,
    'lowerBound' => lowerBound.toDouble(),
    'spanGap' => spanGap,
    'spanBound' => spanBound.toDouble(),
    'penalty' => penalty,
    'waiting' => waiting,
    'spread' => spread,
    'switches' => switches,
    'elapsedMs' => elapsedMs,
    _ => throw ArgumentError(metric),
  };
}

({double mean, double sd, double min, double max, double ci95}) _stats(
  List<double> values,
) {
  final mean = values.reduce((a, b) => a + b) / values.length;
  final minValue = values.reduce(min);
  final maxValue = values.reduce(max);
  final variance = values.length < 2
      ? 0.0
      : values.fold<double>(
              0,
              (sum, value) => sum + pow(value - mean, 2).toDouble(),
            ) /
            (values.length - 1);
  final sd = sqrt(variance);
  final ci95 = 1.96 * sd / sqrt(values.length);
  return (mean: mean, sd: sd, min: minValue, max: maxValue, ci95: ci95);
}

_Metrics _measure(
  List<DishTask> tasks,
  Map<String, List<String>> resources,
  int start,
  int target,
) {
  final watch = Stopwatch()..start();
  final schedule = scheduleForServing(tasks, resources, start, target);
  watch.stop();
  final span = schedule.score[3] / minuteMs;
  final lowerBound = servingLowerBound(tasks, resources).minutes;
  final spanBound = servingLowerBound(
    tasks,
    resources,
    includePostServe: true,
  ).minutes;
  return _Metrics(
    span: span,
    gap: span - lowerBound,
    lowerBound: lowerBound,
    spanGap: span - spanBound,
    spanBound: spanBound,
    penalty: schedule.score[2] / minuteMs,
    waiting: schedule.score[6] / minuteMs,
    spread: schedule.score[4].toDouble(),
    switches: schedule.score[7].toDouble(),
    elapsedMs: watch.elapsedMicroseconds / 1000,
    late: schedule.score[0] > 0,
  );
}

String _row(List<_Metrics> rows, String label, String metric) {
  final stats = _stats([for (final row in rows) row.value(metric)]);
  return '$label\t'
      '均值 ${stats.mean.toStringAsFixed(2)} ± ${stats.sd.toStringAsFixed(2)}\t'
      '范围 ${stats.min.toStringAsFixed(2)}–${stats.max.toStringAsFixed(2)}\t'
      '95%CI ±${stats.ci95.toStringAsFixed(2)}';
}

void _printMetrics(String title, List<_Metrics> rows) {
  stdout.writeln('--- $title（n=${rows.length}） ---');
  for (final (metric, label) in const [
    ('span', '总跨度(分钟)'),
    ('lowerBound', '理论下界·出菜前(分钟)'),
    ('gap', '跨度-下界·出菜前(分钟)'),
    ('spanBound', '理论下界·含清锅(分钟)'),
    ('spanGap', '跨度-下界·含清锅(分钟)'),
    ('penalty', '新鲜度惩罚(分钟)'),
    ('waiting', '等待(分钟)'),
    ('spread', '忙时极差(分钟)'),
    ('switches', '跨菜切换'),
    ('elapsedMs', '单次耗时(ms)'),
  ]) {
    stdout.writeln(_row(rows, label, metric));
  }
  final late = rows.where((row) => row.late).length;
  stdout.writeln('迟到计划数\t$late / ${rows.length}');
}

void _printChannel(String title, List<_Metrics> two, List<_Metrics> three) {
  stdout.writeln('--- $title ---');
  for (final (metric, label) in const [
    ('span', '总跨度(分钟)'),
    ('gap', '跨度-下界·出菜前(分钟)'),
    ('spanGap', '跨度-下界·含清锅(分钟)'),
    ('spread', '忙时极差(分钟)'),
    ('switches', '跨菜切换'),
    ('elapsedMs', '单次耗时(ms)'),
  ]) {
    stdout.writeln('2人·$label\t${_channelRow(two, metric)}');
    stdout.writeln('3人·$label\t${_channelRow(three, metric)}');
  }
  stdout.writeln('2人·迟到计划数\t${two.where((row) => row.late).length} / ${two.length}');
  stdout.writeln('3人·迟到计划数\t${three.where((row) => row.late).length} / ${three.length}');
}

String _channelRow(List<_Metrics> rows, String metric) {
  final stats = _stats([for (final row in rows) row.value(metric)]);
  return '${stats.mean.toStringAsFixed(2)} ± ${stats.sd.toStringAsFixed(2)} '
      '[${stats.min.toStringAsFixed(2)}–${stats.max.toStringAsFixed(2)}]';
}

String _share(int part, int whole) =>
    whole == 0 ? '0.0%' : '${(part / whole * 100).toStringAsFixed(1)}%';

/// 1 号擅长炒、2 号擅长备菜，3 号起为中性。系数取自 `cookSkillTiers`。
CookSkills _specialists(int cooks) => cookSkillsFromTiers({
  '备餐人 1': {'stir': '擅长', 'prep': '生疏'},
  '备餐人 2': {'stir': '生疏', 'prep': '擅长'},
});

CookSkills _mirrored(int cooks) => cookSkillsFromTiers({
  '备餐人 1': {'stir': '生疏', 'prep': '擅长'},
  '备餐人 2': {'stir': '擅长', 'prep': '生疏'},
});

/// 最常见的现实配置：只标出「A 更擅长炒菜」，其他人保持默认。
CookSkills _onlyOne(int cooks) =>
    cookSkillsFromTiers({
      '备餐人 1': {'stir': '擅长'},
    });

CookSkills _allSlower(int cooks) => {
  for (var i = 1; i <= cooks; i++) '备餐人 $i': {'stir': 1.15, 'prep': 1.15},
};

class _SkillSample {
  _SkillSample({
    required this.span,
    required this.bound,
    required this.spread,
    required this.matchRate,
    required this.late,
    required this.violates,
  });

  final double span;
  final int bound;
  final double spread;
  final double matchRate;
  final bool late;
  final bool violates;
}

_SkillSample _measureSkill(
  List<DishTask> tasks,
  Map<String, List<String>> resources,
  int start,
  int target,
  CookSkills skills,
) {
  final schedule = scheduleForServing(
    tasks,
    resources,
    start,
    target,
    cookSkills: skills,
  );
  final bound = servingLowerBound(
    tasks,
    resources,
    includePostServe: true,
    cookSkills: skills,
  ).minutes;
  var matched = 0;
  var total = 0;
  for (final task in tasks) {
    if (!task.recipe.needs.contains('cook')) continue;
    final lane = schedule.windows[task.id]!.lanes
        .where((name) => name.startsWith('备餐人 '))
        .firstOrNull;
    if (lane == null) continue;
    final kind = taskSkillKind(task);
    total += taskMinutesFor(task, [lane], skills);
    var best = double.infinity;
    for (final cook in resources['cook'] ?? const <String>[]) {
      final factor = skills[cook]?[kind] ?? 1.0;
      if (factor < best) best = factor;
    }
    if ((skills[lane]?[kind] ?? 1.0) <= best) {
      matched += taskMinutesFor(task, [lane], skills);
    }
  }
  return _SkillSample(
    span: schedule.score[3] / minuteMs,
    bound: bound,
    spread: schedule.score[4].toDouble(),
    matchRate: total == 0 ? 1 : matched / total,
    late: schedule.score[0] > 0,
    violates: schedule.score[3] < bound * minuteMs,
  );
}

void _printSkillScenario(
  String title,
  List<_MenuCase> cases,
  int start,
  int target,
) {
  stdout.writeln('--- $title（n=${cases.length * 2}） ---');
  stdout.writeln(
    '场景\t跨度(分钟)\t下界·含清锅\t跨度-下界\t忙时极差\t擅长匹配率\t下界违例\t迟到',
  );
  for (final (label, builder) in <(String, CookSkills Function(int))>[
    ('无技能', (_) => const {}),
    ('1号炒2号备', _specialists),
    ('1号备2号炒', _mirrored),
    ('只有1号擅长炒', _onlyOne),
    ('全员慢 15%', _allSlower),
  ]) {
    final rows = <_SkillSample>[];
    for (final item in cases) {
      final tasks = mealTasks(item.menu);
      for (final cooks in [2, 3]) {
        rows.add(
          _measureSkill(
            tasks,
            _brief(cooks).resources,
            start,
            target,
            builder(cooks),
          ),
        );
      }
    }
    final span = _stats([for (final row in rows) row.span]);
    final bound = _stats([for (final row in rows) row.bound.toDouble()]);
    final gap = _stats([for (final row in rows) row.span - row.bound]);
    final spread = _stats([for (final row in rows) row.spread]);
    final match = _stats([for (final row in rows) row.matchRate * 100]);
    stdout.writeln(
      '$label\t'
      '${span.mean.toStringAsFixed(2)} ± ${span.sd.toStringAsFixed(2)}\t'
      '${bound.mean.toStringAsFixed(2)}\t'
      '${gap.mean.toStringAsFixed(2)} ± ${gap.sd.toStringAsFixed(2)}\t'
      '${spread.mean.toStringAsFixed(1)}\t'
      '${match.mean.toStringAsFixed(1)}%\t'
      '${rows.where((row) => row.violates).length}\t'
      '${rows.where((row) => row.late).length}',
    );
  }
  stdout.writeln(
    '说明：擅长匹配率 = 派给「该类工序最快的人」的分钟数占比；'
    '无技能时所有人同速，恒为 100%。',
  );
  stdout.writeln('下界违例 = 跨度低于带技能下界的样本数，必须为 0。');
  stdout.writeln(
    '忙时极差随技能上升是专业化分工的必然结果：'
    '把活交给更擅长的人，跨度下降，但其他人会闲下来。',
  );
}

void main() {
  final catalog = readRecipeData(
    File(recipeDataAsset).readAsStringSync(),
    localization: File(recipeLocalizationAsset).readAsStringSync(),
  );
  installRecipeData(catalog);
  final probe = _brief(3).resources;
  final pool =
      catalog
          .where(
            (dish) =>
                dish.steps.length >= 3 &&
                dish.steps.length <= 8 &&
                dish.steps.fold<int>(0, (sum, step) => sum + step.minutes) <=
                    90 &&
                dish.steps.fold<int>(0, (sum, step) => sum + step.minutes) >=
                    15 &&
                dish.steps.every(
                  (step) =>
                      step.needs.isNotEmpty &&
                      step.needs.every(
                        (kind) => (probe[kind]?.isNotEmpty ?? false),
                      ),
                ),
          )
          .toList()
        ..sort((a, b) => a.id.compareTo(b.id));

  final start = DateTime.parse(_start).millisecondsSinceEpoch;
  final target = DateTime.parse(_target).millisecondsSinceEpoch;
  final cases = <_MenuCase>[];
  var scanned = 0;
  var rejectedLate = 0;
  var rejectedUnschedulable = 0;
  for (var seed = 1; seed <= 3000 && cases.length < _broadSampleSize; seed++) {
    scanned++;
    final rng = Random(seed);
    final menu = <Dish>[];
    final ids = <String>{};
    while (menu.length < 4) {
      final dish = pool[rng.nextInt(pool.length)];
      if (!ids.add(dish.id)) continue;
      menu.add(dish);
    }
    final tasks = mealTasks(menu);
    try {
      final base = scheduleForServing(
        tasks,
        _brief(2).resources,
        start,
        target,
      );
      if (base.score[0] > 0) {
        rejectedLate++;
        continue;
      }
    } on MealProblem {
      rejectedUnschedulable++;
      continue;
    }
    cases.add(_MenuCase(seed, menu));
  }

  if (cases.isEmpty) {
    stdout.writeln('没有筛出可用菜单，终止。');
    installRecipeData(const []);
    return;
  }

  final two = <_Metrics>[];
  final three = <_Metrics>[];
  final combined = <_Metrics>[];
  for (final item in cases) {
    final tasks = mealTasks(item.menu);
    for (final cooks in [2, 3]) {
      final metrics = _measure(tasks, _brief(cooks).resources, start, target);
      combined.add(metrics);
      (cooks == 2 ? two : three).add(metrics);
    }
  }
  final documentSize = min(_documentSampleSize, cases.length);
  final documentCombined = [
    for (var index = 0; index < documentSize; index++) ...[
      two[index],
      three[index],
    ],
  ];

  stdout.writeln('知味厨房排程基准');
  stdout.writeln(
    'recipes=${catalog.length} pool=${pool.length} '
    'cases=${cases.length} seeds=${cases.first.seed}..${cases.last.seed}',
  );
  stdout.writeln('--- 样本筛选（只保留 2 人能准点排完的菜单） ---');
  stdout.writeln('扫描种子数\t$scanned');
  stdout.writeln('接受\t${cases.length}\t${_share(cases.length, scanned)}');
  stdout.writeln(
    '丢弃·2人无法准点\t$rejectedLate\t${_share(rejectedLate, scanned)}',
  );
  stdout.writeln(
    '丢弃·无法排程\t$rejectedUnschedulable\t'
    '${_share(rejectedUnschedulable, scanned)}',
  );
  stdout.writeln('说明：均值只覆盖被接受的样本，丢弃的难例未纳入统计。');
  _printChannel(
    '固定 12 组菜单·分备餐人数（文档第四轮口径的可复现版本）',
    two.sublist(0, documentSize),
    three.sublist(0, documentSize),
  );
  _printMetrics('固定 12 组菜单·2/3 人合并', documentCombined);
  _printChannel('扩大样本·前 60 组菜单·分备餐人数', two, three);
  _printMetrics('扩大样本·前 60 组菜单·2/3 人合并', combined);
  _printSkillScenario(
    '技能场景·固定 12 组菜单 × 2/3 人',
    cases.sublist(0, documentSize),
    start,
    target,
  );
  installRecipeData(const []);
}
