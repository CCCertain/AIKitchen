// 整桌排程：确定性、约束不变量与饱和压力基准。
//
// 在 mobile/ 目录运行：
//   dart run tool/scheduler_stress_benchmark.dart
//
// 这个脚本只调用端侧纯 Dart 排程内核，不访问网络、不调用大模型：
//   1. 生成 5 桌 8 道菜的饱和菜单（固定种子，可复现）；
//   2. 在 6 种厨房配置（1~4 人、1~3 灶、专长技能、35~90 分钟窗口）下重复排程；
//   3. 校验确定性、依赖、资源互斥、技能时长、下界与评分一致性；
//   4. 从原排程构造已完成/进行中事实，做一次动态重排并校验事实保持；
//   5. 输出耗时分位数与不变量违规计数，任何违例都会以非零退出码失败。

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';
import 'package:zhiwei_kitchen/serving_plan.dart';
import 'package:zhiwei_kitchen/table_cooking.dart';

const _menuCount = 5;
const _targetDishes = 8;
const _baseTime = '2026-12-22T16:00:00';

class _KitchenCase {
  const _KitchenCase(
    this.label, {
    required this.cooks,
    required this.burners,
    required this.horizonMinutes,
    this.wokCount = 1,
    this.steamerCount = 1,
    this.boardCount = 1,
    this.sinkCount = 1,
    this.bowlCount = 1,
    this.withSkills = false,
    this.tight = false,
  });

  final String label;
  final int cooks;
  final int burners;
  final int horizonMinutes;
  final int wokCount;
  final int steamerCount;
  final int boardCount;
  final int sinkCount;
  final int bowlCount;
  final bool withSkills;
  final bool tight;

  Map<String, int> get tools => {
    'wok': wokCount,
    'steamer': steamerCount,
    'rice_cooker': 1,
    'oven': 1,
    'microwave': 1,
    'board': boardCount,
    'sink': sinkCount,
    'prep_bowl': bowlCount,
  };

  CookSkills get skills => withSkills
      ? cookSkillsFromTiers({
          '备餐人 1': {'stir': '擅长', 'prep': '生疏', 'wash': '生疏'},
          '备餐人 2': {'prep': '擅长', 'stir': '生疏', 'wash': '擅长'},
          '备餐人 3': {'stir': '擅长', 'prep': '擅长', 'steam': '擅长'},
          '备餐人 4': {'prep': '擅长', 'bake': '擅长'},
        })
      : const {};
}

MealBrief _brief(_KitchenCase kitchen, DateTime from, int count) =>
    MealBrief(
      scene: '家常',
      people: 4,
      count: count,
      budgetCents: 1000000,
      serveAt: from.add(Duration(minutes: kitchen.horizonMinutes)),
      request: '',
      avoid: '',
      cooks: kitchen.cooks,
      burners: kitchen.burners,
      hasWok: true,
      hasSteamer: true,
      hasRiceCooker: true,
      hasOven: true,
      hasMicrowave: true,
      toolQuantities: kitchen.tools,
    );

class _CaseResult {
  _CaseResult({
    required this.label,
    required this.tasks,
    required this.elapsedMs,
    required this.score,
    required this.ready,
    required this.target,
    required this.freshnessCount,
    required this.lateMinutes,
    required this.deterministic,
    required this.invariantErrors,
    required this.dynamicErrors,
    required this.dynamicElapsedMs,
    required this.dynamicDeterministic,
  });

  final String label;
  final int tasks;
  final double elapsedMs;
  final List<int> score;
  final int ready;
  final int target;
  final int freshnessCount;
  final int lateMinutes;
  final bool deterministic;
  final List<String> invariantErrors;
  final List<String> dynamicErrors;
  final double dynamicElapsedMs;
  final bool dynamicDeterministic;
}

({double mean, double p50, double p95, double max}) _stats(
  List<double> values,
) {
  final sorted = [...values]..sort();
  final mean = sorted.reduce((a, b) => a + b) / sorted.length;
  double percentile(double fraction) {
    final index = ((sorted.length - 1) * fraction).round();
    return sorted[index];
  }

  return (
    mean: mean,
    p50: percentile(.5),
    p95: percentile(.95),
    max: sorted.last,
  );
}

String _signature(MealSchedule schedule) {
  final keys = schedule.windows.keys.toList()..sort();
  return jsonEncode({
    'ready': schedule.ready,
    'freshness': schedule.freshness,
    'score': schedule.score,
    'windows': [
      for (final key in keys)
        {
          'id': key,
          'start': schedule.windows[key]!.start,
          'end': schedule.windows[key]!.end,
          'lanes': schedule.windows[key]!.lanes,
        },
    ],
  });
}

List<String> _validateSchedule({
  required List<DishTask> tasks,
  required Map<String, List<String>> resources,
  required int from,
  required int target,
  required MealSchedule schedule,
  required Map<String, ActualWindow> fixed,
  required Map<String, Set<String>> dependencies,
  required CookSkills skills,
  bool checkLowerBound = true,
}) {
  final errors = <String>[];
  if (schedule.score.length != 8) {
    errors.add('score 长度不是 8：${schedule.score.length}');
  }
  final pending = [
    for (final task in tasks)
      if (!fixed.containsKey(task.id)) task,
  ];
  for (final task in tasks) {
    final window = schedule.windows[task.id];
    if (window == null) {
      errors.add('缺少任务窗口 ${task.id}');
      continue;
    }
    if (window.end <= window.start) {
      errors.add('${task.id} 时间窗非正：${window.start}..${window.end}');
    }
    final needs = task.recipe.needs.toSet();
    if (window.lanes.length != needs.length ||
        window.lanes.toSet().length != window.lanes.length) {
      errors.add('${task.id} 资源通道数量/重复异常：${window.lanes}');
    }
    final covered = <String>{};
    for (final lane in window.lanes) {
      final kinds = resources.entries
          .where((entry) => entry.value.contains(lane))
          .map((entry) => entry.key)
          .where(needs.contains)
          .toList();
      if (kinds.isEmpty) {
        errors.add('${task.id} 使用了任务不需要的通道 $lane（needs=$needs）');
      } else {
        covered.addAll(kinds);
      }
    }
    if (!covered.containsAll(needs)) {
      errors.add('${task.id} 通道未覆盖全部需求：needs=$needs lanes=${window.lanes}');
    }
    if (!fixed.containsKey(task.id)) {
      if (window.start < from) {
        errors.add('${task.id} 早于可开始时间：${window.start} < $from');
      }
      final expected =
          taskMinutesFor(task, window.lanes, skills) * minuteMs;
      if (window.end - window.start != expected) {
        errors.add(
          '${task.id} 技能时长不一致：实际 ${window.end - window.start}ms，期望 ${expected}ms',
        );
      }
    } else {
      final original = fixed[task.id]!;
      if (window.start != original.start ||
          window.end != original.end ||
          window.lanes.join('|') != original.lanes.join('|')) {
        errors.add('${task.id} 已固定窗口被改写');
      }
    }
    for (final parent in taskParents(task, dependencies)) {
      final parentWindow = schedule.windows[parent];
      if (parentWindow != null && window.start < parentWindow.end) {
        errors.add(
          '${task.id} 早于前置 $parent：${window.start} < ${parentWindow.end}',
        );
      }
    }
  }
  final byLane = <String, List<(int, int, String)>>{};
  for (final task in tasks) {
    final window = schedule.windows[task.id];
    if (window == null) continue;
    for (final lane in window.lanes) {
      byLane.putIfAbsent(lane, () => []).add((window.start, window.end, task.id));
    }
  }
  for (final entry in byLane.entries) {
    final intervals = entry.value
      ..sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
    for (var i = 1; i < intervals.length; i++) {
      if (intervals[i].$1 < intervals[i - 1].$2) {
        errors.add(
          '通道 ${entry.key} 重叠：${intervals[i - 1].$3} 与 ${intervals[i].$3}',
        );
      }
    }
  }
  final servingTasks = tasks.where((task) => task.servingWindow != null);
  var servedEnd = target;
  var late = 0;
  var waiting = 0;
  final serving = math.max(
    target,
    tasks.fold<int>(
      from,
      (value, task) => task.servingWindow == null
          ? value
          : math.max(value, schedule.windows[task.id]!.end),
    ),
  );
  var penalty = 0;
  for (final task in servingTasks) {
    final end = schedule.windows[task.id]!.end;
    servedEnd = math.max(servedEnd, end);
    late = math.max(late, end - target);
    waiting += serving - end;
    final excess = serving - end - task.servingWindow! * minuteMs;
    if (excess > 0) penalty += excess;
  }
  if (schedule.ready != serving) {
    errors.add('ready 不一致：${schedule.ready} != $serving');
  }
  if (schedule.score.isNotEmpty) {
    if (schedule.score[0] != (late > 0 ? 1 : 0)) {
      errors.add('迟到标志不一致：${schedule.score[0]} late=$late');
    }
    if (schedule.score[1] != late) {
      errors.add('迟到分钟不一致：${schedule.score[1]} != $late');
    }
    if (schedule.score[2] != penalty) {
      errors.add('新鲜度惩罚不一致：${schedule.score[2]} != $penalty');
    }
    if (schedule.score[6] != waiting) {
      errors.add('等待分不一致：${schedule.score[6]} != $waiting');
    }
  }
  if (checkLowerBound && pending.isNotEmpty) {
    final bound = servingLowerBound(
      pending,
      resources,
      dependencies: dependencies,
      cookSkills: skills,
    );
    final span = schedule.score[3] ~/ minuteMs;
    if (span < bound.minutes) {
      errors.add('跨度 $span 低于下界 ${bound.minutes}');
    }
  }
  return errors;
}

Map<String, ActualWindow> _fixedAt(
  List<DishTask> tasks,
  MealSchedule schedule,
  int moment,
) {
  final done = <String, ActualWindow>{};
  final active = <String, ActualWindow>{};
  for (final task in tasks) {
    final slot = schedule.windows[task.id]!;
    if (slot.end <= moment) {
      done[task.id] = slot;
    } else if (slot.start <= moment) {
      active[task.id] = slot;
    }
  }
  return {...done, ...active};
}

List<List<Dish>> _generateMenus(List<Dish> catalog) {
  const fullNeeds = {
    'cook',
    'burner',
    'wok',
    'steamer',
    'rice_cooker',
    'oven',
    'microwave',
  };
  final pool =
      catalog
          .where(
            (dish) =>
                dish.steps.length >= 7 &&
                dish.steps.length <= 9 &&
                dish.family.trim().isNotEmpty &&
                dish.steps.every(
                  (step) =>
                      step.needs.isNotEmpty &&
                      step.needs.every(fullNeeds.contains),
                ) &&
                dish.steps.fold<int>(0, (sum, step) => sum + step.minutes) >= 15 &&
                dish.steps.fold<int>(0, (sum, step) => sum + step.minutes) <= 95,
          )
          .toList()
        ..sort((a, b) => a.id.compareTo(b.id));
  final menus = <List<Dish>>[];
  for (var seed = 1; seed <= 500 && menus.length < _menuCount; seed++) {
    final rng = math.Random(seed * 7919);
    final menu = <Dish>[];
    final families = <String>{};
    final ids = <String>{};
    var attempts = 0;
    while (menu.length < _targetDishes && attempts < 200) {
      attempts++;
      final dish = pool[rng.nextInt(pool.length)];
      if (!ids.add(dish.id)) continue;
      if (!families.add(dish.family)) {
        ids.remove(dish.id);
        continue;
      }
      menu.add(dish);
    }
    if (menu.length < _targetDishes) continue;
    final steps = menu.fold<int>(0, (sum, dish) => sum + dish.steps.length);
    final minutes = menu.fold<int>(
      0,
      (sum, dish) =>
          sum + dish.steps.fold<int>(0, (total, step) => total + step.minutes),
    );
    // 只保留真正有压力的桌面：至少 56 个工序（每道 7–9 步）、总配方时长 140–520 分钟。
    if (steps < 56 || minutes < 140 || minutes > 520) continue;
    menus.add(menu);
  }
  return menus;
}

void main() {
  final catalog = readRecipeData(
    File(recipeDataAsset).readAsStringSync(),
    localization: File(recipeLocalizationAsset).readAsStringSync(),
  );
  installRecipeData(catalog);
  try {
    final from = DateTime.parse(_baseTime).millisecondsSinceEpoch;
    final menus = _generateMenus(catalog);
    if (menus.length < _menuCount) {
      stdout.writeln('可用饱和菜单不足：${menus.length} < $_menuCount');
      exitCode = 1;
      return;
    }
    const kitchens = [
      _KitchenCase('1人·全厨具·120分钟', cooks: 1, burners: 1, horizonMinutes: 120),
      _KitchenCase('2人·单灶·180分钟', cooks: 2, burners: 1, horizonMinutes: 180),
      _KitchenCase(
        '2人·双灶·180分钟',
        cooks: 2,
        burners: 2,
        horizonMinutes: 180,
      ),
      _KitchenCase(
        '3人·双灶+专长·180分钟',
        cooks: 3,
        burners: 2,
        horizonMinutes: 180,
        wokCount: 2,
        steamerCount: 2,
        boardCount: 2,
        sinkCount: 2,
        bowlCount: 2,
        withSkills: true,
      ),
      _KitchenCase(
        '4人·三灶+专长·150分钟',
        cooks: 4,
        burners: 3,
        horizonMinutes: 150,
        wokCount: 2,
        steamerCount: 2,
        boardCount: 2,
        sinkCount: 2,
        bowlCount: 2,
        withSkills: true,
      ),
      _KitchenCase(
        '1人·双灶·35分钟·过载',
        cooks: 1,
        burners: 2,
        horizonMinutes: 35,
        tight: true,
      ),
    ];

    final results = <_CaseResult>[];
    var deterministicFailures = 0;
    var invariantViolations = 0;
    var dynamicViolations = 0;
    var dynamicDeterministicFailures = 0;

    for (var menuIndex = 0; menuIndex < menus.length; menuIndex++) {
      final menu = menus[menuIndex];
      final menuSteps = menu.fold<int>(0, (sum, dish) => sum + dish.steps.length);
      final menuMinutes = menu.fold<int>(
        0,
        (sum, dish) =>
            sum +
            dish.steps.fold<int>(0, (total, step) => total + step.minutes),
      );
      stdout.writeln(
        '菜单 ${menuIndex + 1}: ${menu.length} 道 / $menuSteps 工序 / $menuMinutes 配方分钟 '
        '| ${menu.map((dish) => dish.name).join('、')}',
      );
      for (final kitchen in kitchens) {
        final brief = _brief(kitchen, DateTime.fromMillisecondsSinceEpoch(from), menu.length);
        final graph = buildTableCooking(brief, menu, const {});
        final resources = tableResources(brief);
        final target = brief.serveAt.millisecondsSinceEpoch;
        final watch = Stopwatch()..start();
        final first = scheduleForServing(
          graph.tasks,
          resources,
          from,
          target,
          dependencies: graph.dependencies,
          cookSkills: kitchen.skills,
        );
        watch.stop();
        final signature = _signature(first);
        final second = scheduleForServing(
          graph.tasks,
          resources,
          from,
          target,
          dependencies: graph.dependencies,
          cookSkills: kitchen.skills,
        );
        final deterministic = signature == _signature(second);
        if (!deterministic) deterministicFailures++;
        final errors = _validateSchedule(
          tasks: graph.tasks,
          resources: resources,
          from: from,
          target: target,
          schedule: first,
          fixed: const {},
          dependencies: graph.dependencies,
          skills: kitchen.skills,
        );
        invariantViolations += errors.length;

        // 动态重排：从原排程中冻结“当前时刻”之前已完成/进行中的事实。
        final moment = from + (kitchen.horizonMinutes * 0.35).round() * minuteMs;
        final fixed = _fixedAt(graph.tasks, first, moment);
        final done = <String, ActualWindow>{};
        final active = <String, ActualWindow>{};
        for (final entry in fixed.entries) {
          final slot = entry.value;
          if (slot.end <= moment) {
            done[entry.key] = slot;
          } else {
            active[entry.key] = slot;
          }
        }
        final dynamicWatch = Stopwatch()..start();
        final dynamicFirst = scheduleForServing(
          graph.tasks,
          resources,
          moment,
          target,
          done: done,
          active: active,
          dependencies: graph.dependencies,
          cookSkills: kitchen.skills,
          thorough: false,
        );
        dynamicWatch.stop();
        final dynamicSecond = scheduleForServing(
          graph.tasks,
          resources,
          moment,
          target,
          done: done,
          active: active,
          dependencies: graph.dependencies,
          cookSkills: kitchen.skills,
          thorough: false,
        );
        final dynamicDeterministic =
            _signature(dynamicFirst) == _signature(dynamicSecond);
        if (!dynamicDeterministic) dynamicDeterministicFailures++;
        final dynamicErrors = _validateSchedule(
          tasks: graph.tasks,
          resources: resources,
          from: moment,
          target: target,
          schedule: dynamicFirst,
          fixed: fixed,
          dependencies: graph.dependencies,
          skills: kitchen.skills,
          checkLowerBound: false,
        );
        dynamicViolations += dynamicErrors.length;

        final lateMinutes = first.score[0] > 0
            ? (first.score[1] / minuteMs).ceil()
            : 0;
        final result = _CaseResult(
          label: kitchen.label,
          tasks: graph.tasks.length,
          elapsedMs: watch.elapsedMicroseconds / 1000,
          score: first.score,
          ready: first.ready,
          target: target,
          freshnessCount: first.freshness.length,
          lateMinutes: lateMinutes,
          deterministic: deterministic,
          invariantErrors: errors,
          dynamicErrors: dynamicErrors,
          dynamicElapsedMs: dynamicWatch.elapsedMicroseconds / 1000,
          dynamicDeterministic: dynamicDeterministic,
        );
        results.add(result);
        if (errors.isNotEmpty) {
          stdout.writeln(
            '  [违例] 菜单${menuIndex + 1} ${kitchen.label}: ${errors.take(3).join('; ')}',
          );
        }
        if (dynamicErrors.isNotEmpty) {
          stdout.writeln(
            '  [重排违例] 菜单${menuIndex + 1} ${kitchen.label}: ${dynamicErrors.take(3).join('; ')}',
          );
        }
      }
    }

    final elapsed = _stats([for (final r in results) r.elapsedMs]);
    final dynamicElapsed = _stats([for (final r in results) r.dynamicElapsedMs]);
    final lateCases = results.where((r) => r.lateMinutes > 0).length;
    final warningCases = results.where((r) => r.freshnessCount > 0).length;
    final nearBudget = results.where((r) => r.elapsedMs >= 650).length;
    final maxTasks = results.map((r) => r.tasks).reduce(math.max);
    stdout.writeln('\n=== 饱和压力与确定性汇总 ===');
    stdout.writeln(
      'cases=${results.length} menus=${menus.length} kitchens=${kitchens.length} '
      'max_tasks=$maxTasks',
    );
    stdout.writeln(
      '静态排程耗时(ms): mean=${elapsed.mean.toStringAsFixed(1)} '
      'p50=${elapsed.p50.toStringAsFixed(1)} '
      'p95=${elapsed.p95.toStringAsFixed(1)} '
      'max=${elapsed.max.toStringAsFixed(1)}',
    );
    stdout.writeln(
      '动态重排耗时(ms): mean=${dynamicElapsed.mean.toStringAsFixed(1)} '
      'p50=${dynamicElapsed.p50.toStringAsFixed(1)} '
      'p95=${dynamicElapsed.p95.toStringAsFixed(1)} '
      'max=${dynamicElapsed.max.toStringAsFixed(1)}',
    );
    stdout.writeln(
      '确定性: 静态失败=$deterministicFailures / ${results.length}, '
      '动态失败=$dynamicDeterministicFailures / ${results.length}',
    );
    stdout.writeln(
      '约束不变量: 静态违例=$invariantViolations, 动态重排违例=$dynamicViolations',
    );
    stdout.writeln(
      '压力结果: 迟到计划=$lateCases / ${results.length}, '
      '有新鲜度提醒=$warningCases / ${results.length}, '
      '接近700ms预算=$nearBudget / ${results.length}',
    );
    stdout.writeln('内存驻留: ${(ProcessInfo.currentRss / 1024 / 1024).toStringAsFixed(1)} MB');

    // 按厨房配置给出简表，便于看出哪一种资源最吃紧。
    stdout.writeln('\n--- 各配置结果 ---');
    for (final kitchen in kitchens) {
      final rows = results.where((r) => r.label == kitchen.label).toList();
      final times = _stats([for (final r in rows) r.elapsedMs]);
      final late = rows.where((r) => r.lateMinutes > 0).length;
      final warn = rows.where((r) => r.freshnessCount > 0).length;
      stdout.writeln(
        '${kitchen.label}\t'
        '耗时 p50=${times.p50.toStringAsFixed(1)}ms max=${times.max.toStringAsFixed(1)}ms\t'
        '迟到=$late/${rows.length}\t新鲜度提醒=$warn/${rows.length}',
      );
    }

    if (deterministicFailures > 0 ||
        invariantViolations > 0 ||
        dynamicViolations > 0 ||
        dynamicDeterministicFailures > 0) {
      exitCode = 1;
    }
  } finally {
    installRecipeData(const []);
  }
}