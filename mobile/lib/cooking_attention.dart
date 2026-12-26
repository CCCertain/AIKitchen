typedef CookingAttentionTask = ({
  String id,
  int start,
  List<String> parents,
  bool ready,
  bool watchedHeat,
});

enum CookingAction { check, start, resume, watch }

typedef CookingCue = ({String id, CookingAction action, int otherChecks});

const recentCookingCompletionMs = 25000;

/// Select one action without changing the schedule, timers, or task facts.
CookingCue? nextCookingCue(
  Iterable<CookingAttentionTask> tasks,
  Map<String, dynamic> facts,
  int now,
) {
  int byPlan(CookingAttentionTask a, CookingAttentionTask b) {
    final order = a.start.compareTo(b.start);
    return order == 0 ? a.id.compareTo(b.id) : order;
  }

  final overdue = <CookingAttentionTask>[];
  final ready = <CookingAttentionTask>[];
  final paused = <CookingAttentionTask>[];
  final running = <CookingAttentionTask>[];
  for (final task in tasks) {
    final fact = facts[task.id] as Map?;
    switch (fact?['status']) {
      case 'running':
        if ((fact!['deadline'] as int) <= now) {
          overdue.add(task);
        } else {
          running.add(task);
        }
      case 'paused':
        paused.add(task);
      case null:
        if (task.ready) ready.add(task);
    }
  }

  int byDeadline(CookingAttentionTask a, CookingAttentionTask b) {
    final order = (facts[a.id]['deadline'] as int).compareTo(
      facts[b.id]['deadline'] as int,
    );
    return order == 0 ? byPlan(a, b) : order;
  }

  if (overdue.isNotEmpty) {
    overdue.sort((a, b) {
      if (a.watchedHeat != b.watchedHeat) return a.watchedHeat ? -1 : 1;
      return byDeadline(a, b);
    });
    return (
      id: overdue.first.id,
      action: CookingAction.check,
      otherChecks: overdue.length - 1,
    );
  }
  if (ready.isNotEmpty) {
    ready.sort(byPlan);
    final first = ready.first;
    // Prefer a recently unlocked step among currently scheduled alternatives.
    final unlocked = ready.where((task) {
      if (task.start > now + 60000 || task.start > first.start + 60000) {
        return false;
      }
      return task.parents.any((id) {
        final fact = facts[id] as Map?;
        final end = fact?['end'] as int?;
        return fact?['status'] == 'done' &&
            fact?['prepared'] != true &&
            end != null &&
            now >= end &&
            now - end <= recentCookingCompletionMs;
      });
    }).firstOrNull;
    final candidate = unlocked ?? first;
    if (candidate.start <= now + 60000 || (paused.isEmpty && running.isEmpty)) {
      return (id: candidate.id, action: CookingAction.start, otherChecks: 0);
    }
  }
  if (paused.isNotEmpty) {
    paused.sort(byPlan);
    return (id: paused.first.id, action: CookingAction.resume, otherChecks: 0);
  }
  if (running.isNotEmpty) {
    running.sort(byDeadline);
    return (id: running.first.id, action: CookingAction.watch, otherChecks: 0);
  }
  return null;
}

const cookingHeatKinds = {
  'burner',
  'wok',
  'frying_pan',
  'stockpot',
  'steamer',
  'rice_cooker',
  'oven',
  'microwave',
  'pressure_cooker',
  'air_fryer',
  'kettle',
};

const cookingStationOrder = [
  'wok',
  'frying_pan',
  'stockpot',
  'steamer',
  'rice_cooker',
  'oven',
  'microwave',
  'pressure_cooker',
  'air_fryer',
  'kettle',
  'burner',
  'board',
  'sink',
  'prep_bowl',
  'plate',
  'prep',
];

/// Visual and operational cadence of one dish's active/next cooking task.
enum DishFlowState {
  due,
  watchedHeat,
  activeHandsOn,
  paused,
  handsFree,
  parallelReady,
  ready,
  waiting,
}

/// Strictly classifies a task from real task facts, needs, and parallel lanes.
DishFlowState classifyDishFlowState({
  required Map? fact,
  required int now,
  required bool watchedHeat,
  required bool needsCook,
  required bool parallelReady,
  required bool canStart,
}) {
  final status = fact?['status'];
  if (status == 'running') {
    final deadline = fact!['deadline'] as int;
    if (deadline <= now) return DishFlowState.due;
    if (watchedHeat) return DishFlowState.watchedHeat;
    return needsCook ? DishFlowState.activeHandsOn : DishFlowState.handsFree;
  }
  if (status == 'paused') return DishFlowState.paused;
  if (parallelReady) return DishFlowState.parallelReady;
  if (canStart) return DishFlowState.ready;
  return DishFlowState.waiting;
}

int dishFlowSortRank(DishFlowState state) => switch (state) {
  DishFlowState.due => 0,
  DishFlowState.watchedHeat => 1,
  DishFlowState.activeHandsOn => 2,
  DishFlowState.paused => 3,
  DishFlowState.handsFree => 4,
  DishFlowState.parallelReady => 5,
  DishFlowState.ready => 6,
  DishFlowState.waiting => 7,
};

typedef DishFlowItem = ({
  String dishId,
  String primaryTaskId,
  List<String> secondaryTaskIds,
  DishFlowState state,
  int sortTimeMs,
  bool isCue,
  bool recentlyUnlocked,
});

/// Aggregates pending/active tasks by dish instance (and shared batch ID) so
/// every active dish stays visible on the shared glass surface without dropping
/// dishes via `queue.take(3)`.
List<DishFlowItem> groupDishFlows({
  required List<CookingAttentionTask> orderedTasks,
  required String Function(String taskId) dishIdOf,
  required bool Function(String taskId) needsCookOf,
  required Set<String> parallelTaskIds,
  required Map<String, dynamic> facts,
  required int now,
  required CookingCue? cue,
}) {
  final byDish = <String, List<CookingAttentionTask>>{};
  for (final task in orderedTasks) {
    final status = facts[task.id]?['status'];
    if (status == 'done' || status == 'cancelled') continue;
    final dishId = dishIdOf(task.id);
    (byDish[dishId] ??= []).add(task);
  }

  DishFlowState stateOf(CookingAttentionTask task) => classifyDishFlowState(
    fact: facts[task.id] as Map?,
    now: now,
    watchedHeat: task.watchedHeat,
    needsCook: needsCookOf(task.id),
    parallelReady: parallelTaskIds.contains(task.id),
    canStart: task.ready,
  );

  int timeOf(CookingAttentionTask task) {
    final fact = facts[task.id] as Map?;
    return switch (fact?['status']) {
      'running' => fact!['deadline'] as int,
      'paused' => now + (fact!['remaining'] as int),
      _ => task.start,
    };
  }

  bool isRecentlyUnlocked(CookingAttentionTask task) {
    if (facts[task.id] != null || !task.ready) return false;
    return task.parents.any((parentId) {
      final parentFact = facts[parentId] as Map?;
      final end = parentFact?['end'] as int?;
      return parentFact?['status'] == 'done' &&
          parentFact?['prepared'] != true &&
          end != null &&
          now >= end &&
          now - end <= recentCookingCompletionMs;
    });
  }

  final items = <DishFlowItem>[];
  for (final entry in byDish.entries) {
    final group = List<CookingAttentionTask>.of(entry.value)
      ..sort((a, b) {
        final aCue = a.id == cue?.id ? 0 : 1;
        final bCue = b.id == cue?.id ? 0 : 1;
        if (aCue != bCue) return aCue.compareTo(bCue);
        final r = dishFlowSortRank(
          stateOf(a),
        ).compareTo(dishFlowSortRank(stateOf(b)));
        if (r != 0) return r;
        final t = timeOf(a).compareTo(timeOf(b));
        return t == 0 ? a.id.compareTo(b.id) : t;
      });
    final primary = group.first;
    final primaryState = stateOf(primary);
    items.add((
      dishId: entry.key,
      primaryTaskId: primary.id,
      secondaryTaskIds: [for (final t in group.skip(1)) t.id],
      state: primaryState,
      sortTimeMs: timeOf(primary),
      isCue: primary.id == cue?.id,
      recentlyUnlocked: isRecentlyUnlocked(primary),
    ));
  }

  items.sort((a, b) {
    // All due dishes stay at the very top (watched-heat / cue first).
    final aDue = a.state == DishFlowState.due ? 0 : 1;
    final bDue = b.state == DishFlowState.due ? 0 : 1;
    if (aDue != bDue) return aDue.compareTo(bDue);
    if (a.state == DishFlowState.due && b.state == DishFlowState.due) {
      if (a.isCue != b.isCue) return a.isCue ? -1 : 1;
      final t = a.sortTimeMs.compareTo(b.sortTimeMs);
      return t == 0 ? a.primaryTaskId.compareTo(b.primaryTaskId) : t;
    }
    final r = dishFlowSortRank(a.state).compareTo(dishFlowSortRank(b.state));
    if (r != 0) return r;
    final t = a.sortTimeMs.compareTo(b.sortTimeMs);
    return t == 0 ? a.primaryTaskId.compareTo(b.primaryTaskId) : t;
  });

  return items;
}
