import 'dart:math' as math;

import 'meal_planner.dart';

const minuteMs = 60000;

typedef DishTask = ({
  String id,
  String dish,
  String? previous,
  RecipeStep recipe,
  int? servingWindow,
  bool advancePrep,
});

typedef ActualWindow = ({int start, int end, List<String> lanes});
typedef ResourceInterval = ({int start, int end});

List<DishTask> mealTasks(List<Dish> menu) => [
  for (final dish in menu)
    for (final (index, step) in dish.steps.indexed)
      (
        id: '${dish.id}-$index',
        dish: dish.name,
        previous: index == 0 ? null : '${dish.id}-${index - 1}',
        recipe: step,
        servingWindow: index != _servingIndex(dish)
            ? null
            : switch (dish.kind) {
                '蔬菜' || '热菜' => 18,
                '凉菜' => 60,
                _ => 28,
              },
        advancePrep:
            index == 0 &&
            const {'greens', 'broccoli', 'noodle'}.contains(dish.id),
      ),
];

int _servingIndex(Dish dish) =>
    dish.steps.lastIndexWhere((step) => step.title != '清洗炒锅');

String taskDishId(String stepId) =>
    stepId.substring(0, stepId.lastIndexOf('-'));

typedef DishServing = ({
  String dish,
  DateTime start,
  DateTime served,
  DateTime windowStart,
  DateTime windowEnd,
});

enum ServingStatus { feasible, infeasible, unresolved }

class ServingPlan {
  const ServingPlan({
    required this.steps,
    required this.begin,
    required this.readyAt,
    required this.target,
    required this.freshness,
    required this.status,
    required this.bottleneck,
    required this.freshnessPenalty,
    required this.dishes,
  });

  final List<ScheduledStep> steps;
  final DateTime begin;
  final DateTime readyAt;
  final DateTime target;
  final List<String> freshness;
  final ServingStatus status;
  final String bottleneck;
  final int freshnessPenalty;
  final List<DishServing> dishes;

  int get minutes => readyAt.difference(begin).inMinutes;
  int get lateMinutes => math.max(
    0,
    (readyAt.difference(target).inMilliseconds / minuteMs).ceil(),
  );
}

class MealSchedule {
  const MealSchedule(this.windows, this.ready, this.freshness, this.score);
  final Map<String, ActualWindow> windows;
  final int ready;
  final List<String> freshness;
  final List<int> score;
}

ServingPlan planForServing(
  MealBrief brief,
  List<Dish> menu, {
  required DateTime availableFrom,
  Set<String> prepared = const {},
  bool thorough = true,
  List<DishTask>? taskGraph,
  Map<String, List<String>>? kitchenResources,
}) {
  final tasks = taskGraph ?? mealTasks(menu);
  final resources = kitchenResources ?? brief.resources;
  final now =
      ((availableFrom.millisecondsSinceEpoch + minuteMs - 1) ~/ minuteMs) *
      minuteMs;
  final target = brief.serveAt.millisecondsSinceEpoch;
  final done = <String, ActualWindow>{
    for (final task in tasks)
      if (task.advancePrep && prepared.contains(task.id))
        task.id: (start: now, end: now, lanes: const []),
  };
  final schedule = scheduleForServing(
    tasks,
    resources,
    now,
    target,
    done: done,
    thorough: thorough,
  );
  final pending = tasks.where((task) => !done.containsKey(task.id)).toList()
    ..sort(
      (a, b) => schedule.windows[a.id]!.start.compareTo(
        schedule.windows[b.id]!.start,
      ),
    );
  final first = pending.isEmpty
      ? now
      : schedule.windows[pending.first.id]!.start;
  final lastOnLane = <String, String>{};
  final steps = <ScheduledStep>[];
  for (final task in pending) {
    final slot = schedule.windows[task.id]!;
    final previous = task.previous;
    steps.add(
      ScheduledStep(
        id: task.id,
        dish: task.dish,
        title: task.recipe.title,
        start: (slot.start - first) ~/ minuteMs,
        minutes: task.recipe.minutes,
        resources: slot.lanes,
        dependencies: {
          if (previous != null && !done.containsKey(previous)) previous,
          for (final lane in slot.lanes)
            if (lastOnLane[lane] != null) lastOnLane[lane]!,
        },
      ),
    );
    for (final lane in slot.lanes) {
      lastOnLane[lane] = task.id;
    }
  }
  final required = _lowerBound(pending, resources);
  final status = schedule.ready <= target && schedule.freshness.isEmpty
      ? ServingStatus.feasible
      : now + required.minutes * minuteMs > target
      ? ServingStatus.infeasible
      : ServingStatus.unresolved;
  final openMinutes = math.max(0, (target - now) ~/ minuteMs);
  return ServingPlan(
    steps: steps,
    begin: DateTime.fromMillisecondsSinceEpoch(first),
    readyAt: DateTime.fromMillisecondsSinceEpoch(schedule.ready),
    target: brief.serveAt,
    status: status,
    freshness: schedule.freshness,
    freshnessPenalty: schedule.score[2],
    dishes: [
      for (final dish in menu)
        _dishServing(dish, tasks, schedule, done, target),
    ],
    bottleneck: required.minutes > 0
        ? '${required.name}至少要 ${required.minutes} 分钟，距开饭还有 $openMinutes 分钟。'
        : '',
  );
}

DishServing _dishServing(
  Dish dish,
  List<DishTask> tasks,
  MealSchedule schedule,
  Map<String, ActualWindow> done,
  int target,
) {
  final dishTasks = tasks.where((task) => taskDishId(task.id) == dish.id);
  final plated = dishTasks.singleWhere((task) => task.servingWindow != null);
  final first = dishTasks.firstWhere(
    (task) => !done.containsKey(task.id),
    orElse: () => plated,
  );
  DateTime asTime(int stamp) => DateTime.fromMillisecondsSinceEpoch(stamp);
  return (
    dish: dish.name,
    start: asTime(schedule.windows[first.id]!.start),
    served: asTime(schedule.windows[plated.id]!.end),
    windowStart: asTime(target - plated.servingWindow! * minuteMs),
    windowEnd: asTime(target),
  );
}

({String name, int minutes}) _lowerBound(
  List<DishTask> tasks,
  Map<String, List<String>> resources,
) {
  final critical = <String, int>{};
  final busy = <String, int>{};
  var bound = (name: '', minutes: 0);
  for (final task in tasks) {
    // Cleanup after plating may move past serving time. Leaving it out makes
    // this a lower bound even when some cleanup must happen earlier.
    if (task.recipe.title == '清洗炒锅') continue;
    final end = (critical[task.previous] ?? 0) + task.recipe.minutes;
    critical[task.id] = end;
    if (end > bound.minutes) bound = (name: '${task.dish}的前置步骤', minutes: end);
    for (final resource in task.recipe.needs) {
      busy.update(
        resource,
        (minutes) => minutes + task.recipe.minutes,
        ifAbsent: () => task.recipe.minutes,
      );
    }
  }
  const names = {
    'cook': '下厨人手',
    'burner': '灶口',
    'wok': '炒锅',
    'steamer': '蒸锅',
    'rice_cooker': '电饭锅',
    'oven': '烤箱',
    'microwave': '微波炉',
  };
  for (final entry in busy.entries) {
    final minutes = (entry.value / resources[entry.key]!.length).ceil();
    if (minutes > bound.minutes) {
      bound = (name: names[entry.key]!, minutes: minutes);
    }
  }
  return bound;
}

MealSchedule scheduleForServing(
  List<DishTask> tasks,
  Map<String, List<String>> resources,
  int from,
  int target, {
  Map<String, ActualWindow> done = const {},
  Map<String, ActualWindow> active = const {},
  Set<String> cancelled = const {},
  bool thorough = true,
}) {
  final servingTasks = tasks
      .where(
        (task) => task.servingWindow != null && !cancelled.contains(task.id),
      )
      .toList();
  final fixed = {...done, ...active};
  final pending = tasks.where((task) => !fixed.containsKey(task.id)).toList();
  final lanesByNeeds = <String, List<List<String>>>{};
  final laneOptions = {
    for (final task in pending)
      task.id: lanesByNeeds.putIfAbsent(
        task.recipe.needs.join(','),
        () => _availableLanes(task, resources),
      ),
  };
  final byId = {for (final task in pending) task.id: task};
  final successors = <String, List<String>>{};
  for (final task in pending) {
    if (task.previous case final previous?) {
      (successors[previous] ??= []).add(task.id);
    }
  }
  final tail = <String, int>{};
  for (final task in pending.reversed) {
    final next = successors[task.id] ?? const [];
    tail[task.id] =
        task.recipe.minutes +
        next.fold<int>(0, (best, id) => math.max(best, tail[id] ?? 0));
  }

  MealSchedule? best;
  int? earliest;
  void consider(Map<String, ActualWindow> windows) {
    final serving = math.max(target, _readyAt(servingTasks, windows, from));
    final warnings = <String>[];
    var penalty = 0;
    var late = 0;
    for (final task in servingTasks) {
      final end = windows[task.id]!.end;
      final allowed = task.servingWindow!;
      late = math.max(late, end - target);
      final excess = serving - end - allowed * minuteMs;
      if (excess > 0) {
        penalty += excess;
        warnings.add(
          '${task.dish}预计提前 ${((serving - end) / minuteMs).ceil()} 分钟出菜，建议在上桌前 $allowed 分钟内完成。',
        );
      }
    }
    final first = pending.fold<int>(
      serving,
      (start, task) => math.min(start, windows[task.id]!.start),
    );
    final score = [late > 0 ? 1 : 0, late, penalty, -first];
    final trial = MealSchedule(windows, serving, warnings, score);
    if (best == null || compareScheduleScore(trial.score, best!.score) < 0) {
      best = trial;
    }
  }

  final attempts = thorough ? 4 : 2;
  final forwardPlans = <Map<String, ActualWindow>>[];
  for (var preference = 0; preference < attempts; preference++) {
    final forward = _trial(
      pending,
      byId,
      successors,
      tail,
      laneOptions,
      fixed,
      active,
      from,
      target,
      backwards: false,
      preference: preference,
    )!;
    consider(forward);
    forwardPlans.add(forward);
    final ready = _readyAt(servingTasks, forward, from);
    earliest = earliest == null ? ready : math.min(earliest, ready);
  }
  final horizon = math.max(target, earliest ?? from);
  for (final forward in forwardPlans) {
    final anchor = math.max(target, _readyAt(servingTasks, forward, from));
    consider(_rightShift(pending, successors, forward, active, anchor));
    if (!thorough && best!.score[0] == 0 && best!.score[2] == 0) return best!;
  }
  for (final anchor in {target, horizon}) {
    if (anchor < from) continue;
    for (var preference = 0; preference < attempts; preference++) {
      final backward = _trial(
        pending,
        byId,
        successors,
        tail,
        laneOptions,
        fixed,
        active,
        from,
        anchor,
        backwards: true,
        preference: preference,
      );
      if (backward != null) consider(backward);
    }
  }
  return best!;
}

Map<String, ActualWindow> _rightShift(
  List<DishTask> pending,
  Map<String, List<String>> successors,
  Map<String, ActualWindow> forward,
  Map<String, ActualWindow> active,
  int target,
) {
  final shifted = {...forward};
  final ordered = [...pending]
    ..sort((a, b) => forward[b.id]!.start.compareTo(forward[a.id]!.start));
  final nextOnLane = <String, int>{};
  for (final task in ordered) {
    final original = forward[task.id]!;
    final length = original.end - original.start;
    var end = target + (task.servingWindow == null ? length : 0);
    for (final next in successors[task.id] ?? const <String>[]) {
      end = math.min(end, shifted[next]!.start);
    }
    for (final lane in original.lanes) {
      end = math.min(end, nextOnLane[lane] ?? end);
      for (final reservation in active.values) {
        if (reservation.start >= original.end &&
            reservation.lanes.contains(lane)) {
          end = math.min(end, reservation.start);
        }
      }
    }
    // A feasible forward plan may have a long tail of post-serve cleanup.
    end = math.max(end, original.end);
    final start = end - length;
    shifted[task.id] = (start: start, end: end, lanes: original.lanes);
    for (final lane in original.lanes) {
      nextOnLane[lane] = start;
    }
  }
  return shifted;
}

int _readyAt(
  List<DishTask> tasks,
  Map<String, ActualWindow> windows,
  int fallback,
) => tasks.fold(
  fallback,
  (value, task) => math.max(value, windows[task.id]!.end),
);

int compareScheduleScore(List<int> left, List<int> right) {
  for (var index = 0; index < left.length; index++) {
    final comparison = left[index].compareTo(right[index]);
    if (comparison != 0) return comparison;
  }
  return 0;
}

Map<String, ActualWindow>? _trial(
  List<DishTask> pending,
  Map<String, DishTask> byId,
  Map<String, List<String>> successors,
  Map<String, int> tail,
  Map<String, List<List<String>>> laneOptions,
  Map<String, ActualWindow> fixed,
  Map<String, ActualWindow> active,
  int from,
  int target, {
  required bool backwards,
  required int preference,
}) {
  final placed = {...fixed};
  final used = <String, List<ResourceInterval>>{};
  void reserve(ActualWindow slot) {
    for (final lane in slot.lanes) {
      (used[lane] ??= []).add((start: slot.start, end: slot.end));
    }
  }

  for (final slot in active.values) {
    reserve(slot);
  }
  final remaining = [...pending];
  while (remaining.isNotEmpty) {
    DishTask? chosen;
    ActualWindow? bestSlot;
    List<int>? bestScore;
    for (final task in remaining) {
      final next = successors[task.id] ?? const <String>[];
      final previous = task.previous;
      if (backwards
          ? next.any((id) => !placed.containsKey(id))
          : previous != null && !placed.containsKey(previous)) {
        continue;
      }
      final floor = math.max(from, fixed[previous]?.end ?? from);
      final length = task.recipe.minutes * minuteMs;
      final boundary = backwards
          ? next.isEmpty
                ? (task.servingWindow == null ? target + length : target)
                : next.map((id) => placed[id]!.start).reduce(math.min)
          : math.max(floor, placed[previous]?.end ?? from);
      final slot = _findSlot(
        laneOptions[task.id]!,
        length,
        used,
        boundary,
        backwards,
      );
      if (backwards && slot.start < floor) return null;
      final window =
          task.servingWindow ??
          next.fold<int>(
            75,
            (shortest, id) => math.min(shortest, byId[id]?.servingWindow ?? 75),
          );
      final edge = backwards ? -slot.end : slot.start;
      final priority = backwards ? window : -tail[task.id]!;
      final score = switch (preference) {
        1 => [priority, edge, -length],
        2 => [edge, -length, priority],
        3 => [edge, priority, length],
        _ => [edge, priority, -length],
      };
      if (bestScore == null || compareScheduleScore(score, bestScore) < 0) {
        bestSlot = slot;
        bestScore = score;
        chosen = task;
      }
    }
    if (chosen == null || bestSlot == null) return null;
    placed[chosen.id] = bestSlot;
    reserve(bestSlot);
    remaining.remove(chosen);
  }
  return placed;
}

List<List<String>> _availableLanes(
  DishTask task,
  Map<String, List<String>> resources,
) {
  var choices = <List<String>>[const []];
  for (final need in task.recipe.needs) {
    choices = [
      for (final prefix in choices)
        for (final lane in resources[need]!) [...prefix, lane],
    ];
  }
  return choices;
}

ActualWindow _findSlot(
  List<List<String>> choices,
  int length,
  Map<String, List<ResourceInterval>> used,
  int boundary,
  bool backwards,
) {
  ActualWindow? best;
  for (final lanes in choices) {
    var start = backwards ? boundary - length : boundary;
    final busy = [for (final lane in lanes) ...?used[lane]];
    while (true) {
      var moved = start;
      for (final slot in busy) {
        if (slot.start >= start + length || slot.end <= start) continue;
        moved = backwards
            ? math.min(moved, slot.start - length)
            : math.max(moved, slot.end);
      }
      if (moved == start) break;
      start = moved;
    }
    if (best == null || (backwards ? start > best.start : start < best.start)) {
      best = (start: start, end: start + length, lanes: lanes);
    }
  }
  return best!;
}
