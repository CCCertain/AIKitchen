import 'meal_planner.dart';
import 'serving_plan.dart';

typedef AdjustmentRequest = ({
  MealBrief brief,
  List<Dish> menu,
  List<Dish> candidates,
  DateTime availableFrom,
  Set<String> prepared,
  ServingPlan baseline,
});

enum AdjustmentKind { swap, method, preparation }

class MenuAdjustment {
  const MenuAdjustment(
    this.kind,
    this.title,
    this.menu,
    this.prepared,
    this.plan,
  );
  final AdjustmentKind kind;
  final String title;
  final List<Dish> menu;
  final Set<String> prepared;
  final ServingPlan plan;
}

String planOutcome(ServingPlan plan) => switch (plan.status) {
  ServingStatus.feasible => '预计可按时上桌，各菜满足出菜窗口',
  ServingStatus.infeasible => '当前条件下无法按时上桌',
  ServingStatus.unresolved =>
    plan.lateMinutes > 0 ? '本轮安排比目标晚 ${plan.lateMinutes} 分钟' : '能按时完成，部分菜品出锅偏早',
};

List<MenuAdjustment> calculateAdjustments(
  AdjustmentRequest input, {
  ServingPlan Function(List<Dish> menu, Set<String> prepared)? planMenu,
}) {
  final result = <AdjustmentKind, MenuAdjustment>{};
  final baseScore = _quality(input.baseline);
  final cost = input.menu.fold(
    0,
    (sum, dish) => sum + dish.costCents(input.brief.people),
  );

  void consider(
    AdjustmentKind kind,
    String title,
    List<Dish> menu,
    Set<String> prepared,
  ) {
    final plan =
        planMenu?.call(menu, prepared) ??
        planForServing(
          input.brief,
          menu,
          availableFrom: input.availableFrom,
          prepared: prepared,
          thorough: false,
        );
    final newScore = _quality(plan);
    if (compareScheduleScore(newScore, baseScore) >= 0) return;
    final old = result[kind];
    if (old != null &&
        compareScheduleScore(newScore, _quality(old.plan)) >= 0) {
      return;
    }
    result[kind] = MenuAdjustment(kind, title, menu, prepared, plan);
  }

  final byDuration = List<Dish>.of(input.candidates)
    ..sort((a, b) => a.estimatedMinutes.compareTo(b.estimatedMinutes));
  for (final (index, current) in input.menu.indexed) {
    if (input.brief.locked.contains(current.id) ||
        input.prepared.contains('${current.id}-0')) {
      continue;
    }
    final remaining = cost - current.costCents(input.brief.people);
    final alternatives = byDuration.where(
      (dish) => dish.family != current.family,
    );
    final options = {
      ...input.candidates.where((dish) => dish.family == current.family),
      ...alternatives.where((dish) => dish.kind == current.kind).take(10),
      ...alternatives.take(10),
    };
    for (final option in options) {
      if (option == current ||
          remaining + option.costCents(input.brief.people) >
              input.brief.budgetCents ||
          input.menu.any(
            (dish) => dish != current && dish.family == option.family,
          )) {
        continue;
      }
      final mode = option.family == current.family
          ? AdjustmentKind.method
          : AdjustmentKind.swap;
      final label = mode == AdjustmentKind.method ? '改做法' : '换菜';
      consider(
        mode,
        '$label · ${current.name}换成${option.name}',
        List<Dish>.of(input.menu)..[index] = option,
        input.prepared,
      );
    }
  }
  final toPrep = mealTasks(input.menu)
      .where((task) => task.advancePrep && !input.prepared.contains(task.id))
      .toList();
  if (toPrep.isNotEmpty) {
    consider(
      AdjustmentKind.preparation,
      '提前备菜 · ${toPrep.map((task) => task.dish).join('、')}',
      input.menu,
      {...input.prepared, ...toPrep.map((task) => task.id)},
    );
  }
  return result.values.toList()
    ..sort((a, b) => compareScheduleScore(_quality(a.plan), _quality(b.plan)));
}

List<int> _quality(ServingPlan plan) => [
  plan.lateMinutes,
  plan.freshnessPenalty,
  plan.minutes,
];
