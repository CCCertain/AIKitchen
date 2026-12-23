import '../frontend/cooking_tasks.dart';
import '../mobile/lib/meal_planner.dart';
import '../mobile/lib/serving_plan.dart';

void require(bool valid, String description) {
  if (!valid) throw StateError(description);
}

void verifySchedule(List<DishTask> tasks, MealSchedule schedule) {
  for (final task in tasks) {
    final slot = schedule.windows[task.id]!;
    final previous = task.previous;
    if (previous != null) {
      require(
        schedule.windows[previous]!.end <= slot.start,
        'Overlapping dependency: ${task.id}',
      );
    }
    for (final entry in schedule.windows.entries) {
      final other = entry.value;
      if (task.id == entry.key ||
          other.lanes.every((lane) => !slot.lanes.contains(lane)))
        continue;
      require(
        slot.end <= other.start || other.end <= slot.start,
        'Overlapping equipment: ${task.id} and ${entry.key}',
      );
    }
  }
}

void main() {
  final target = DateTime(2026, 12, 3, 19);
  final brief = MealBrief(
    scene: '家常',
    people: 4,
    count: 8,
    budgetCents: 30000,
    serveAt: target,
    request: '',
    avoid: '',
    cooks: 2,
    burners: 1,
    hasWok: true,
    hasSteamer: true,
    hasRiceCooker: true,
  );
  final byId = {for (final dish in dishes) dish.id: dish};
  final menu = [
    for (final id in [
      'rice',
      'egg',
      'soup',
      'broccoli',
      'greens',
      'fish',
      'cucumber',
      'beef',
    ])
      byId[id]!,
  ];
  final guide = buildTableCooking(brief, menu, const {}, legacy: true);
  final tasks = guide.tasks;
  final byTask = {for (final task in tasks) task.id: task};
  require(tasks.length == byTask.length, 'Task IDs must be unique');
  require(
    byTask['egg-1']!.previous == 'batch-tomato' &&
        byTask['soup-1']!.previous == 'batch-tomato',
    'Both dishes must wait for shared tomato prep',
  );
  require(
    byTask['greens-1']!.previous == 'batch-greens' &&
        byTask['broccoli-1']!.previous == 'batch-greens',
    'Both vegetables must wait for shared board prep',
  );
  require(
    !byTask.containsKey('egg-0') && !byTask.containsKey('soup-0'),
    'Do not repeat merged prep',
  );
  require(
    guide.instructions['batch-tomato']!.length == 3,
    'Show each dish portion separately',
  );
  require(
    guide.instructions['egg-1']!.any(
      (step) => step.title.contains('清锅') || step.title.contains('腾出炒锅'),
    ),
    'Clean the pan before freeing it',
  );
  final resources = tableResources(brief);
  final from = target.subtract(const Duration(hours: 2)).millisecondsSinceEpoch;
  final deadline = target.millisecondsSinceEpoch;
  for (final thorough in [true, false]) {
    final schedule = scheduleForServing(
      tasks,
      resources,
      from,
      deadline,
      thorough: thorough,
    );
    verifySchedule(tasks, schedule);
  }
  final split = buildTableCooking(brief, menu, const {
    'greens-0',
  }, legacy: true).tasks;
  require(
    split.any((task) => task.id == 'greens-0' && task.advancePrep),
    'Previously prepared greens keep their saved ID',
  );
  require(
    !split.any((task) => task.id == 'batch-greens'),
    'Do not re-batch work already finished',
  );
  final staggered = scheduleForServing(
    tasks,
    resources,
    from,
    deadline,
    done: {
      'rice-0': (start: from - 4 * minuteMs, end: from, lanes: ['备餐人 1', '电饭锅']),
    },
    active: {
      'rice-1': (start: from, end: from + 28 * minuteMs, lanes: ['电饭锅']),
    },
  );
  require(
    staggered.windows['rice-1']!.start == from,
    'Keep a running timer unchanged',
  );
  require(
    staggered.windows['rice-2']!.start >= from + 28 * minuteMs,
    'Hold the rice cooker until the running step ends',
  );
  print(
    'Eight dishes: verified both shared prep branches, one stove, one board, two cooks, and a live rice-cooker reservation.',
  );
}
