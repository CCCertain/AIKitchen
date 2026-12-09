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

/// Keep the planned devices when free. If they are busy, one free device of
/// each required kind is enough to start; the fact records those actual lanes.
List<String>? freeTaskLanes(
  DishTask task,
  Map<String, List<String>> resources,
  Set<String> occupied,
  List<String> preferred,
) {
  if (!preferred.any(occupied.contains) &&
      task.recipe.needs.every(
        (kind) => resources[kind]?.any(preferred.contains) == true,
      )) {
    return preferred;
  }
  final lanes = <String>[];
  for (final kind in task.recipe.needs.toSet()) {
    final lane = resources[kind]
        ?.where((id) => !occupied.contains(id))
        .firstOrNull;
    if (lane == null) return null;
    lanes.add(lane);
  }
  return lanes;
}

Set<String> taskParents(
  DishTask task, [
  Map<String, Set<String>> additional = const {},
]) => {?task.previous, ...?additional[task.id]};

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

String taskDishId(String stepId) {
  final delimiter = stepId.lastIndexOf('-');
  return delimiter < 0 || stepId.startsWith('shared:')
      ? stepId
      : stepId.substring(0, delimiter);
}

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
  Map<String, Set<String>> dependencies = const {},
  Map<String, List<String>> taskDishes = const {},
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
    dependencies: dependencies,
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
    steps.add(
      ScheduledStep(
        id: task.id,
        dish: task.dish,
        title: task.recipe.title,
        start: (slot.start - first) ~/ minuteMs,
        minutes: task.recipe.minutes,
        resources: slot.lanes,
        dependencies: {
          for (final parent in taskParents(task, dependencies))
            if (!done.containsKey(parent)) parent,
          for (final lane in slot.lanes)
            if (lastOnLane[lane] != null) lastOnLane[lane]!,
        },
      ),
    );
    for (final lane in slot.lanes) {
      lastOnLane[lane] = task.id;
    }
  }
  final required = _lowerBound(pending, resources, dependencies);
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
        _dishServing(dish, tasks, schedule, done, target, taskDishes),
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
  Map<String, List<String>> taskDishes,
) {
  final dishTasks = tasks.where(
    (task) => (taskDishes[task.id] ?? [taskDishId(task.id)]).contains(dish.id),
  );
  final plated = dishTasks.singleWhere((task) => task.servingWindow != null);
  final first = dishTasks
      .where((task) => !done.containsKey(task.id))
      .fold(
        schedule.windows[plated.id]!.start,
        (start, task) => math.min(start, schedule.windows[task.id]!.start),
      );
  DateTime asTime(int stamp) => DateTime.fromMillisecondsSinceEpoch(stamp);
  return (
    dish: dish.name,
    start: asTime(first),
    served: asTime(schedule.windows[plated.id]!.end),
    windowStart: asTime(target - plated.servingWindow! * minuteMs),
    windowEnd: asTime(target),
  );
}

({String name, int minutes}) _lowerBound(
  List<DishTask> tasks,
  Map<String, List<String>> resources,
  Map<String, Set<String>> dependencies,
) {
  final critical = <String, int>{};
  final busy = <String, int>{};
  var bound = (name: '', minutes: 0);
  final byId = {for (final task in tasks) task.id: task};
  void visit(DishTask task) {
    if (critical.containsKey(task.id)) return;
    var predecessorLength = 0;
    for (final parent in taskParents(task, dependencies)) {
      if (byId[parent] case final predecessor?) {
        visit(predecessor);
        predecessorLength = math.max(predecessorLength, critical[parent]!);
      }
    }
    // Cleanup after plating may move past serving time. Leaving it out makes
    // this a lower bound even when some cleanup must happen earlier.
    final end = predecessorLength + task.recipe.minutes;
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

  for (final task in tasks) {
    if (task.servingWindow != null) visit(task);
  }
  for (final entry in busy.entries) {
    final minutes = (entry.value / resources[entry.key]!.length).ceil();
    if (minutes > bound.minutes) {
      bound = (
        name: kitchenResourceNames[entry.key] ?? entry.key,
        minutes: minutes,
      );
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
  Map<String, Set<String>> dependencies = const {},
}) {
  final stopwatch = Stopwatch()..start();
  final budget = thorough ? 700 : 200;
  final parents = {
    for (final task in tasks) task.id: taskParents(task, dependencies),
  };
  if (parents.length != tasks.length ||
      parents.values.any((ids) => ids.any((id) => !parents.containsKey(id)))) {
    throw const MealProblem('有工序的前置步骤无法找到，请重新生成计划。');
  }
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
  final lanesByOption = <List<List<String>>, Set<String>>{};
  final watchedLanes = {
    for (final entry in laneOptions.entries)
      entry.key: lanesByOption.putIfAbsent(
        entry.value,
        () => entry.value.expand((lanes) => lanes).toSet(),
      ),
  };
  final byId = {for (final task in pending) task.id: task};
  final order = {for (final (index, task) in pending.indexed) task.id: index};
  final demand = <String, int>{};
  for (final task in pending) {
    for (final kind in task.recipe.needs) {
      demand.update(
        kind,
        (load) => load + task.recipe.minutes,
        ifAbsent: () => task.recipe.minutes,
      );
    }
  }
  final pressure = {
    for (final task in pending)
      task.id: task.recipe.needs.fold(
        0,
        (load, kind) => math.max(
          load,
          demand[kind]! ~/ math.max(1, resources[kind]?.length ?? 0),
        ),
      ),
  };
  final successors = <String, List<String>>{};
  for (final task in pending) {
    for (final previous in parents[task.id]!) {
      (successors[previous] ??= []).add(task.id);
    }
  }
  final tail = <String, int>{};
  final visiting = <String>{};
  int measureTail(DishTask task) {
    if (tail[task.id] case final cached?) return cached;
    if (!visiting.add(task.id)) {
      throw const MealProblem('工序存在循环依赖，请重新生成计划。');
    }
    final next = successors[task.id] ?? const [];
    final minutes =
        task.recipe.minutes +
        next.fold<int>(0, (best, id) => math.max(best, measureTail(byId[id]!)));
    visiting.remove(task.id);
    return tail[task.id] = minutes;
  }

  for (final task in pending) {
    measureTail(task);
  }

  MealSchedule? best;
  int? earliest;
  void consider(Map<String, ActualWindow> windows) {
    final serving = math.max(target, _readyAt(servingTasks, windows, from));
    final warnings = <String>[];
    var penalty = 0;
    var late = 0;
    var waiting = 0;
    for (final task in servingTasks) {
      final end = windows[task.id]!.end;
      final allowed = task.servingWindow!;
      late = math.max(late, end - target);
      waiting += serving - end;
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
    final last = pending.fold<int>(
      from,
      (end, task) => math.max(end, windows[task.id]!.end),
    );
    final switches = _cookSwitches(pending, windows);
    final score = [
      late > 0 ? 1 : 0,
      late,
      penalty,
      math.max(last, serving) - first,
      waiting,
      switches,
    ];
    final trial = MealSchedule(windows, serving, warnings, score);
    if (best == null || compareScheduleScore(trial.score, best!.score) < 0) {
      best = trial;
    }
  }

  final attempts = thorough ? 6 : 2;
  final forwardPlans = <Map<String, ActualWindow>>[];
  for (var preference = 0; preference < attempts; preference++) {
    if (preference > 0 && stopwatch.elapsedMilliseconds >= budget) break;
    final forward = _trial(
      pending,
      byId,
      parents,
      successors,
      tail,
      laneOptions,
      watchedLanes,
      order,
      pressure,
      fixed,
      active,
      from,
      target,
      backwards: false,
      preference: preference,
      expired: preference == 0
          ? null
          : () => stopwatch.elapsedMilliseconds >= budget,
    );
    if (forward == null) {
      if (best != null) break;
      throw const MealProblem('找不到满足工序依赖和厨具条件的安排。');
    }
    consider(forward);
    forwardPlans.add(forward);
    final ready = _readyAt(servingTasks, forward, from);
    earliest = earliest == null ? ready : math.min(earliest, ready);
  }
  final horizon = math.max(target, earliest ?? from);
  for (final forward in forwardPlans) {
    final anchor = math.max(target, _readyAt(servingTasks, forward, from));
    consider(_rightShift(pending, successors, forward, active, anchor));
  }
  for (final anchor in {target, horizon}) {
    if (anchor < from) continue;
    for (var preference = 0; preference < attempts; preference++) {
      if (stopwatch.elapsedMilliseconds >= budget) return best!;
      final backward = _trial(
        pending,
        byId,
        parents,
        successors,
        tail,
        laneOptions,
        watchedLanes,
        order,
        pressure,
        fixed,
        active,
        from,
        anchor,
        backwards: true,
        preference: preference,
        expired: () => stopwatch.elapsedMilliseconds >= budget,
      );
      if (backward != null) consider(backward);
    }
  }
  return best!;
}

int _cookSwitches(List<DishTask> tasks, Map<String, ActualWindow> windows) {
  final lanes = <String, List<DishTask>>{};
  for (final task in tasks) {
    if (!task.recipe.needs.contains('cook')) continue;
    for (final lane in windows[task.id]!.lanes) {
      if (lane.startsWith('备餐人 ')) (lanes[lane] ??= []).add(task);
    }
  }
  var switches = 0;
  for (final work in lanes.values) {
    work.sort((a, b) => windows[a.id]!.start.compareTo(windows[b.id]!.start));
    for (var i = 1; i < work.length; i++) {
      if (work[i].dish != work[i - 1].dish) switches++;
    }
  }
  return switches;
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
  Map<String, Set<String>> parents,
  Map<String, List<String>> successors,
  Map<String, int> tail,
  Map<String, List<List<String>>> laneOptions,
  Map<String, Set<String>> watchedLanes,
  Map<String, int> order,
  Map<String, int> pressure,
  Map<String, ActualWindow> fixed,
  Map<String, ActualWindow> active,
  int from,
  int target, {
  required bool backwards,
  required int preference,
  bool Function()? expired,
}) {
  final placed = {...fixed};
  final used = <String, List<ResourceInterval>>{};
  final updated = <String, int>{};
  var revision = 0;
  void reserve(ActualWindow slot) {
    if (slot.start >= slot.end) return;
    revision++;
    for (final lane in slot.lanes) {
      _reserve(used.putIfAbsent(lane, () => []), slot);
      updated[lane] = revision;
    }
  }

  for (final slot in active.values) {
    reserve(slot);
  }
  final blockers = <String, int>{
    for (final task in pending)
      task.id: backwards
          ? (successors[task.id]?.length ?? 0)
          : parents[task.id]!.where(byId.containsKey).length,
  };
  final ready = [
    for (final task in pending)
      if (blockers[task.id] == 0) task,
  ];
  final cached = <String, ({int revision, ActualWindow slot})>{};
  var remaining = pending.length;
  while (ready.isNotEmpty) {
    if (expired?.call() ?? false) return null;
    DishTask? chosen;
    ActualWindow? bestSlot;
    List<int>? bestScore;
    for (final task in ready) {
      final next = successors[task.id] ?? const <String>[];
      final previous = parents[task.id]!;
      final floor = previous.fold(
        from,
        (start, id) => math.max(start, fixed[id]?.end ?? from),
      );
      final length = task.recipe.minutes * minuteMs;
      final boundary = backwards
          ? next.isEmpty
                ? (task.servingWindow == null ? target + length : target)
                : next.map((id) => placed[id]!.start).reduce(math.min)
          : previous.fold(floor, (end, id) => math.max(end, placed[id]!.end));
      if (laneOptions[task.id]!.isEmpty) return null;
      final version = watchedLanes[task.id]!.fold(
        0,
        (value, lane) => math.max(value, updated[lane] ?? 0),
      );
      final saved = cached[task.id];
      final slot = saved?.revision == version
          ? saved!.slot
          : _findSlot(laneOptions[task.id]!, length, used, boundary, backwards);
      cached[task.id] = (revision: version, slot: slot);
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
        4 => [edge, -pressure[task.id]!, priority, -length],
        5 =>
          backwards
              ? [priority, -length, edge]
              : [
                  edge + math.min(15, 30 - tail[task.id]!) * minuteMs,
                  -pressure[task.id]!,
                  edge,
                ],
        _ => [edge, priority, -length],
      };
      score.add(order[task.id]!);
      if (bestScore == null || compareScheduleScore(score, bestScore) < 0) {
        bestSlot = slot;
        bestScore = score;
        chosen = task;
      }
    }
    if (chosen == null || bestSlot == null) return null;
    placed[chosen.id] = bestSlot;
    reserve(bestSlot);
    ready.remove(chosen);
    remaining--;
    final unlocked = backwards
        ? parents[chosen.id]!
        : successors[chosen.id] ?? const [];
    for (final id in unlocked) {
      if (!blockers.containsKey(id)) continue;
      if (blockers.update(id, (count) => count - 1) == 0) ready.add(byId[id]!);
    }
  }
  return remaining == 0 ? placed : null;
}

void _reserve(List<ResourceInterval> slots, ActualWindow window) {
  var start = window.start;
  var end = window.end;
  final first = _intervalBoundary(slots, (slot) => slot.end >= start);
  var next = first;
  while (next < slots.length && slots[next].start <= end) {
    start = math.min(start, slots[next].start);
    end = math.max(end, slots[next].end);
    next++;
  }
  slots.replaceRange(first, next, [(start: start, end: end)]);
}

int _intervalBoundary(
  List<ResourceInterval> slots,
  bool Function(ResourceInterval) accepts,
) {
  var low = 0;
  var high = slots.length;
  while (low < high) {
    final middle = (low + high) ~/ 2;
    if (accepts(slots[middle])) {
      high = middle;
    } else {
      low = middle + 1;
    }
  }
  return low;
}

List<List<String>> _availableLanes(
  DishTask task,
  Map<String, List<String>> resources,
) {
  var choices = <List<String>>[const []];
  for (final need in task.recipe.needs.toSet()) {
    final available = resources[need] ?? const [];
    choices = [
      for (final prefix in choices)
        for (final lane in available) [...prefix, lane],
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
    final busy = [for (final lane in lanes) ?used[lane]];
    while (true) {
      var moved = start;
      for (final slots in busy) {
        if (backwards) {
          final before = _intervalBoundary(
            slots,
            (slot) => slot.start >= start + length,
          );
          if (before > 0 && slots[before - 1].end > start) {
            moved = math.min(moved, slots[before - 1].start - length);
          }
        } else {
          final after = _intervalBoundary(slots, (slot) => slot.end > start);
          if (after < slots.length && slots[after].start < start + length) {
            moved = math.max(moved, slots[after].end);
          }
        }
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
