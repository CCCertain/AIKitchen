import 'dart:math' as math;

import 'meal_planner.dart';

typedef DishTask = ({
  String id,
  String dish,
  String? previous,
  RecipeStep recipe,
});

List<DishTask> mealTasks(List<Dish> menu) => [
  for (final dish in menu)
    for (final (index, step) in dish.steps.indexed)
      (
        id: '${dish.id}-$index',
        dish: dish.name,
        previous: index == 0 ? null : '${dish.id}-${index - 1}',
        recipe: step,
      ),
];

String taskDishId(String stepId) =>
    stepId.substring(0, stepId.lastIndexOf('-'));

class ServingPlan {
  const ServingPlan(this.steps, this.minutes, this.freshness);
  final List<ScheduledStep> steps;
  final int minutes;
  final List<String> freshness;

  DateTime latestStart(DateTime serveAt) =>
      serveAt.subtract(Duration(minutes: minutes));
}

ServingPlan planForServing(MealBrief brief, List<Dish> menu) {
  if (menu.isEmpty) return const ServingPlan([], 0, []);
  final backwards = [...menu]
    ..sort((a, b) => _servingPriority(a).compareTo(_servingPriority(b)));
  final possible = mealTasks(backwards);
  final draft = <ScheduledStep>[];
  final freeBy = <String, int>{};
  final successorStart = <String, int>{};
  for (final dish in backwards) {
    final dishTasks = possible
        .where((task) => taskDishId(task.id) == dish.id)
        .toList();
    for (final task in dishTasks.reversed) {
      var end = successorStart[task.id] ?? 0;
      final lanes = <String>[];
      for (final kind in task.recipe.needs) {
        final lane = brief.resources[kind]!.reduce(
          (left, right) =>
              (freeBy[left] ?? 0) >= (freeBy[right] ?? 0) ? left : right,
        );
        end = math.min(end, freeBy[lane] ?? 0);
        lanes.add(lane);
      }
      final start = end - task.recipe.minutes;
      if (task.previous != null) successorStart[task.previous!] = start;
      for (final lane in lanes) {
        freeBy[lane] = start;
      }
      draft.add(
        ScheduledStep(
          id: task.id,
          dish: task.dish,
          title: task.recipe.title,
          start: start,
          minutes: task.recipe.minutes,
          resources: lanes,
          dependencies: {if (task.previous != null) task.previous!},
        ),
      );
    }
  }
  draft.sort((a, b) => a.start.compareTo(b.start));
  final first = draft.first.start;
  final lastOnLane = <String, String>{};
  final steps = <ScheduledStep>[];
  for (final step in draft) {
    steps.add(
      ScheduledStep(
        id: step.id,
        dish: step.dish,
        title: step.title,
        start: step.start - first,
        minutes: step.minutes,
        resources: step.resources,
        dependencies: {
          ...step.dependencies,
          for (final resource in step.resources)
            if (lastOnLane[resource] != null) lastOnLane[resource]!,
        },
      ),
    );
    for (final lane in step.resources) {
      lastOnLane[lane] = step.id;
    }
  }
  final duration = -first;
  final notes = <String>[];
  for (final dish in menu) {
    final serving = steps.lastWhere(
      (step) => taskDishId(step.id) == dish.id && !step.title.contains('清洗炒锅'),
    );
    final window = switch (dish.kind) {
      '蔬菜' || '热菜' => 18,
      '凉菜' => 60,
      _ => 28,
    };
    final wait = duration - serving.end;
    if (wait > window) {
      notes.add('${dish.name}预计提前 $wait 分钟完成，超过这版的 $window 分钟出菜窗口。');
    }
  }
  return ServingPlan(steps, duration, notes);
}

int _servingPriority(Dish dish) => switch (dish.kind) {
  '蔬菜' => 0,
  '热菜' => 1,
  '主菜' => 2,
  '汤' => 3,
  '主食' => 4,
  _ => 5,
};

String kitchenBottleneck(List<ScheduledStep> steps) {
  final busy = <String, int>{};
  for (final step in steps) {
    for (final resource in step.resources) {
      busy.update(
        resource,
        (value) => value + step.minutes,
        ifAbsent: () => step.minutes,
      );
    }
  }
  if (busy.isEmpty) return '当前没有安排';
  final lane = busy.entries.reduce((a, b) => a.value >= b.value ? a : b);
  return '${lane.key}累计占用 ${lane.value} 分钟';
}
