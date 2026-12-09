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
