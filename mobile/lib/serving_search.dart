part of 'serving_plan.dart';

/// Improve an initial plan by moving tasks within a topological order and
/// changing cooks. Only new meals enter this search. The caller keeps the
/// incumbent, scores actual windows and handles all confirmed/live records.
void _refineServing({
  required List<DishTask> tasks,
  required Map<String, Set<String>> parents,
  required Map<String, List<String>> resources,
  required CookSkills skills,
  required int from,
  required int target,
  required MealSchedule seed,
  required bool urgent,
  required bool Function() expired,
  required void Function(Map<String, ActualWindow>) submit,
}) {
  final n = tasks.length;
  final ids = {for (final (i, t) in tasks.indexed) t.id: i};
  final before = [
    for (final t in tasks) [for (final p in parents[t.id]!) ids[p]!],
  ];
  final after = List.generate(n, (_) => <int>[]);
  for (var i = 0; i < n; i++) {
    for (final p in before[i]) {
      after[p].add(i);
    }
  }
  final lanes = resources.values.expand((v) => v).toSet().toList();
  final cooks = resources['cook'] ?? const <String>[];
  final workers = [for (final c in cooks) lanes.indexOf(c)];
  final devices = [
    for (final t in tasks)
      [
        for (final kind in t.recipe.needs.toSet())
          if (kind != 'cook')
            [for (final lane in resources[kind]!) lanes.indexOf(lane)],
      ],
  ];
  final fixedLengths = [
    for (final t in tasks) fastestMinutes(t, resources, skills),
  ];
  final durations = [
    for (final t in tasks)
      t.recipe.needs.contains('cook')
          ? [
              for (final c in cooks) taskMinutesFor(t, [c], skills),
            ]
          : <int>[],
  ];
  final limits = [for (final t in tasks) t.servingWindow];
  final release = List.filled(lanes.length, 0);
  final finishes = List.filled(n, 0);
  final length = List.filled(n, 0);
  final selected = [
    for (final t in tasks) List<int>.filled(t.recipe.needs.toSet().length, 0),
  ];
  final horizon = (target - from) ~/ minuteMs;
  final random = math.Random(1729);
  final original = List.generate(n, (i) => i)
    ..sort(
      (i, j) => seed.windows[tasks[i].id]!.start.compareTo(
        seed.windows[tasks[j].id]!.start,
      ),
    );
  var bestLate = seed.score[1];
  var bestPenalty = seed.score[2];

  // Append on the earliest free device of each kind. A cook can be pinned
  // by a mutation, otherwise use earliest completion with skill scaling.
  double evaluate(List<int> order, List<int> pins) {
    release.fillRange(0, release.length, 0);
    var ready = horizon;
    for (final i in order) {
      var start = 0;
      for (final p in before[i]) {
        start = math.max(start, finishes[p]);
      }
      var k = 0;
      for (final group in devices[i]) {
        var lane = group.first;
        for (final l in group) {
          if (release[l] < release[lane]) lane = l;
        }
        selected[i][k++] = lane;
        start = math.max(start, release[lane]);
      }
      final times = durations[i];
      var end = start + fixedLengths[i];
      if (times.isNotEmpty) {
        var c = math.max(0, pins[i]);
        end = math.max(start, release[workers[c]]) + times[c];
        if (pins[i] < 0) {
          for (var j = 1; j < times.length; j++) {
            final finish = math.max(start, release[workers[j]]) + times[j];
            if (finish < end) {
              c = j;
              end = finish;
            }
          }
        }
        selected[i][k] = workers[c];
        length[i] = times[c];
      } else {
        length[i] = fixedLengths[i];
      }
      finishes[i] = end;
      if (limits[i] != null) ready = math.max(ready, end);
      for (final l in selected[i]) {
        release[l] = end;
      }
    }
    // Pack each lane against serving time, keeping all predecessor edges.
    // Post-serving cleanup may finish later than dinner.
    release.fillRange(0, release.length, ready);
    var penalty = 0, waiting = 0;
    for (var pos = n - 1; pos >= 0; pos--) {
      final i = order[pos];
      var end = ready;
      for (final j in after[i]) {
        end = math.min(end, finishes[j] - length[j]);
      }
      for (final l in selected[i]) {
        end = math.min(end, release[l]);
      }
      end = math.max(end, finishes[i]);
      finishes[i] = end;
      for (final l in selected[i]) {
        release[l] = end - length[i];
      }
      final limit = limits[i];
      if (limit != null) {
        waiting += ready - end;
        penalty += math.max(0, ready - end - limit);
      }
    }
    final late = math.max(0, from + ready * minuteMs - target);
    if (late < bestLate ||
        (late == bestLate && penalty * minuteMs < bestPenalty)) {
      bestLate = late;
      bestPenalty = penalty * minuteMs;
      submit({
        for (var i = 0; i < n; i++)
          tasks[i].id: (
            start: from + (finishes[i] - length[i]) * minuteMs,
            end: from + finishes[i] * minuteMs,
            lanes: [
              if (durations[i].isNotEmpty) lanes[selected[i].last],
              for (final l in selected[i].take(devices[i].length)) lanes[l],
            ],
          ),
      });
    }
    // Search can cross plateaus. Only the public lexicographic score
    // decides whether a candidate actually replaces the incumbent.
    return (ready - horizon) * 8.0 + penalty * 0.25 + waiting * 0.003;
  }

  // Use longer annealing runs only when the lower bound still permits
  // an on-time dinner. The caller's wall clock budget always takes priority.
  final rounds = urgent ? 36000 : 720;
  final cycle = urgent ? 2400 : 240;
  var order = [...original];
  var pins = List.filled(n, -1);
  var score = double.infinity;
  for (var step = 0; step < rounds; step++) {
    if (step % 32 == 0 && expired()) break;
    if (bestLate == 0 && bestPenalty == 0) break;
    if (step % cycle == 0) {
      order = [...original];
      pins = List.filled(n, -1);
      score = evaluate(order, pins);
    }
    final pos = random.nextInt(n);
    final i = order[pos];
    final old = pins[i];
    var dest = pos;
    if (skills.isNotEmpty &&
        durations[i].length > 1 &&
        random.nextInt(4) == 0) {
      pins[i] = random.nextInt(workers.length + 1) - 1;
    } else {
      var lo = 0, hi = n - 1;
      for (final p in before[i]) {
        lo = math.max(lo, order.indexOf(p) + 1);
      }
      for (final j in after[i]) {
        hi = math.min(hi, order.indexOf(j) - 1);
      }
      dest = lo + random.nextInt(hi - lo + 1);
      if (dest == pos) continue;
      order.insert(dest, order.removeAt(pos));
    }
    final next = evaluate(order, pins);
    final temperature = (urgent ? 18.0 : 5.0) * (1 - step % cycle / cycle);
    if (next <= score ||
        random.nextDouble() < math.exp((score - next) / temperature)) {
      score = next;
    } else {
      pins[i] = old;
      if (dest != pos) order.insert(pos, order.removeAt(dest));
    }
  }
}

// Redistribute only interchangeable work. A move must strictly reduce
// squared loads, preserve duration and fit the recipient's existing gaps.
// No timestamps, equipment, dependencies or timer boundaries are changed.
Map<String, ActualWindow> _balanceCooks(
  List<DishTask> tasks,
  Map<String, ActualWindow> windows,
  List<String> cooks,
  CookSkills skills,
) {
  final result = {...windows};
  final loads = {for (final cook in cooks) cook: 0};
  final owners = <String, String>{};
  for (final task in tasks) {
    final slot = result[task.id]!;
    final cook = slot.lanes.where(loads.containsKey).firstOrNull;
    if (cook == null) continue;
    owners[task.id] = cook;
    loads[cook] = loads[cook]! + (slot.end - slot.start) ~/ minuteMs;
  }
  // A bounded number of passes keeps the interactive search predictable.
  for (var pass = 0; pass < tasks.length; pass++) {
    var gain = 0;
    String? move, to;
    for (final task in tasks) {
      if (!task.recipe.needs.contains('cook')) continue;
      final owner = owners[task.id];
      if (owner == null) continue;
      final slot = result[task.id]!;
      final minutes = (slot.end - slot.start) ~/ minuteMs;
      for (final cook in cooks) {
        final saving = minutes * (loads[owner]! - loads[cook]! - minutes);
        if (saving <= gain || taskMinutesFor(task, [cook], skills) != minutes) {
          continue;
        }
        if (result.values.any(
          (s) =>
              s.start < slot.end &&
              slot.start < s.end &&
              s.lanes.contains(cook),
        )) {
          continue;
        }
        gain = saving;
        move = task.id;
        to = cook;
      }
    }
    if (move == null || to == null) break;
    final slot = result[move]!;
    final owner = owners[move]!;
    final minutes = (slot.end - slot.start) ~/ minuteMs;
    final lanes = [...slot.lanes];
    lanes[lanes.indexOf(owner)] = to;
    result[move] = (start: slot.start, end: slot.end, lanes: lanes);
    owners[move] = to;
    loads[owner] = loads[owner]! - minutes;
    loads[to] = loads[to]! + minutes;
  }
  return result;
}
