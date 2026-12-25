import 'meal_planner.dart';
import 'serving_plan.dart';
import 'table_cooking.dart';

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

MenuAdjustment? feasibleMenuSwap(Iterable<MenuAdjustment> options) {
  final feasible = options.where(
    (option) => option.plan.status == ServingStatus.feasible,
  );
  return feasible
          .where((option) => option.kind == AdjustmentKind.method)
          .firstOrNull ??
      feasible
          .where((option) => option.kind == AdjustmentKind.swap)
          .firstOrNull;
}

String planOutcome(ServingPlan plan) => switch (plan.status) {
  ServingStatus.feasible => '预计可按时上桌，各菜满足出菜窗口',
  ServingStatus.infeasible => '当前条件下无法按时上桌',
  ServingStatus.unresolved =>
    plan.lateMinutes > 0 ? '本轮安排比目标晚 ${plan.lateMinutes} 分钟' : '能按时完成，部分菜品出锅偏早',
};

List<MenuAdjustment> tableAdjustments(
  (
    AdjustmentRequest request,
    Map<String, int> portionBases,
    Map<String, double> portionFactors,
  )
  input,
) => calculateAdjustments(
  input.$1,
  planMenu: (menu, prepared) => planTableForServing(
    input.$1.brief,
    menu,
    availableFrom: input.$1.availableFrom,
    prepared: prepared,
    portionBases: input.$2,
    portionFactors: mealPortionFactors(
      menu,
      input.$1.brief.people,
      portionBases: input.$2,
      fixedFactors: {
        for (final dish in menu)
          if (prepared.contains('${dish.id}-0') &&
              input.$3.containsKey(dish.id))
            dish.id: input.$3[dish.id]!,
      },
    ),
    thorough: false,
  ),
);

List<MenuAdjustment> calculateAdjustments(
  AdjustmentRequest input, {
  ServingPlan Function(List<Dish> menu, Set<String> prepared)? planMenu,
}) {
  final result = <AdjustmentKind, MenuAdjustment>{};
  final clock = Stopwatch()..start();
  final baseScore = _quality(input.baseline);
  final baseMix = menuMixPenalty(input.brief, input.menu);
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
    if (clock.elapsedMilliseconds >= 180 ||
        menuMixPenalty(input.brief, menu) > baseMix) {
      return;
    }
    ServingPlan plan;
    try {
      plan =
          planMenu?.call(menu, prepared) ??
          planForServing(
            input.brief,
            menu,
            availableFrom: input.availableFrom,
            prepared: prepared,
            thorough: false,
          );
    } on MealProblem {
      return;
    }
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
  search:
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
      ...alternatives
          .where((dish) => dish.tableRole == current.tableRole)
          .take(6),
      ...alternatives.where((dish) => dish.kind == current.kind).take(10),
      ...alternatives.take(10),
    };
    for (final option in options) {
      if (clock.elapsedMilliseconds >= 180) break search;
      if (option == current ||
          !input.brief.allowsIngredients(option) ||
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

// Include quick alternatives for scarce roles, without widening the model request.
List<Dish> timedCandidates(MealBrief brief, List<Dish> eligible) {
  final quick = List.of(eligible)
    ..sort((a, b) {
      final diff = a.estimatedMinutes.compareTo(b.estimatedMinutes);
      return diff != 0 ? diff : a.id.compareTo(b.id);
    });
  return {
    ...shortlistRecipes(brief, eligible, 26),
    for (final role in TableRole.values)
      if (role != TableRole.other)
        ...quick.where((d) => d.tableRole == role).take(2),
  }.toList();
}

// Only for an initial offline recommendation. Keep the input pool prefiltered
// (notably for strict budgets) and send IDs back across the isolate boundary.
List<String>? findTimedPair(
  ({
    MealBrief brief,
    List<Dish> menu,
    List<Dish> candidates,
    DateTime availableFrom,
    Map<String, int> portionBases,
  })
  input,
) {
  final (:brief, :menu, :candidates, :availableFrom, :portionBases) = input;
  final slots =
      [
        for (final (index, dish) in menu.indexed)
          if (!brief.locked.contains(dish.id)) index,
      ]..sort(
        (a, b) => menu[b].estimatedMinutes.compareTo(menu[a].estimatedMinutes),
      );
  if (slots.length < 2 || !brief.serveAt.isAfter(availableFrom)) return null;
  final ids = menu.map((d) => d.id).toSet();
  if (!ids.containsAll(brief.locked)) return null;
  final options = candidates
      .where((d) => !ids.contains(d.id) && brief.allowsIngredients(d))
      .toList();
  final mix = menuMixPenalty(brief, menu);
  final coverage = menu
      .map((d) => d.mealCourse)
      .toSet()
      .intersection(mealCoreCourses);
  final fit = {
    for (final d in [...menu, ...options])
      d.id: brief.discoveryFit(d) + brief.tasteFit(d),
  };
  int points(Dish a, Dish b) => fit[a.id]! + fit[b.id]!;
  final pairs = <({int i, int j, Dish a, Dish b, int gain, int duration})>[];
  for (final (pos, i) in slots.indexed) {
    for (final j in slots.skip(pos + 1)) {
      final previous = points(menu[i], menu[j]);
      for (final (k, a) in options.indexed) {
        for (final b in options.skip(k + 1)) {
          final gain = points(a, b) - previous;
          if (gain < 0 || a.id == b.id) continue;
          final trial = List.of(menu)
            ..[i] = a
            ..[j] = b;
          if (trial.map((d) => d.family).toSet().length != menu.length ||
              menuMixPenalty(brief, trial) > mix ||
              !trial.map((d) => d.mealCourse).toSet().containsAll(coverage) ||
              trial.fold<int>(0, (sum, d) => sum + d.costCents(brief.people)) >
                  brief.budgetCents) {
            continue;
          }
          pairs.add((
            i: i,
            j: j,
            a: a,
            b: b,
            gain: gain,
            duration:
                a.estimatedMinutes +
                b.estimatedMinutes -
                menu[i].estimatedMinutes -
                menu[j].estimatedMinutes,
          ));
        }
      }
    }
  }
  pairs.sort(
    (a, b) => a.gain != b.gain
        ? b.gain.compareTo(a.gain)
        : a.duration.compareTo(b.duration),
  );
  // Bound the number of full schedule evaluations even on eight-course menus.
  for (final pair in pairs.take(20)) {
    final trial = List.of(menu)
      ..[pair.i] = pair.a
      ..[pair.j] = pair.b;
    try {
      final plan = planTableForServing(
        brief,
        trial,
        availableFrom: availableFrom,
        portionBases: portionBases,
      );
      if (plan.status == ServingStatus.feasible) {
        return trial.map((d) => d.id).toList();
      }
    } on MealProblem {
      continue;
    }
  }
  return null;
}
