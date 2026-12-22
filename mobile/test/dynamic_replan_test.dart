import 'package:flutter_test/flutter_test.dart';
import 'package:zhiwei_kitchen/cooking_session.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/serving_plan.dart';

DishTask _task(String id, int minutes, {String? previous}) => (
  id: id,
  dish: '菜$id',
  previous: previous,
  recipe: (title: '步骤', minutes: minutes, needs: const ['cook']),
  servingWindow: 60,
  advancePrep: false,
);

void main() {
  test('Remaining work accounts for cook minutes already completed', () {
    const minute = minuteMs;
    final start = DateTime(2026, 12, 21, 18).millisecondsSinceEpoch;
    final tasks = [_task('a', 30), _task('b', 10), _task('c', 10)];
    final facts = <String, dynamic>{
      'a': {
        'status': 'done',
        'lanes': ['备餐人 1'],
        'start': start,
        'end': start + 30 * minute,
        'remaining': 0,
        'estimate_buffer': 0,
      },
    };
    final resources = {
      'cook': ['备餐人 1', '备餐人 2', '备餐人 3'],
    };
    final schedule = remainingMeal(
      tasks,
      resources,
      facts,
      start + 30 * minute,
      start + 120 * minute,
    );
    final loads = <String, int>{};
    for (final task in tasks) {
      final slot = schedule.windows[task.id]!;
      for (final lane in slot.lanes) {
        if (lane.startsWith('备餐人 ')) {
          loads[lane] = (loads[lane] ?? 0) + task.recipe.minutes;
        }
      }
    }
    expect(loads['备餐人 1'], 30);
    expect(loads['备餐人 2'], 10);
    expect(loads['备餐人 3'], 10);
  });

  test('Adding a helper mid-plan gives the new cook a meaningful share', () {
    const minute = minuteMs;
    final start = DateTime(2026, 12, 21, 18).millisecondsSinceEpoch;
    final tasks = [
      for (final id in ['a', 'b', 'c', 'd', 'e']) _task(id, 10),
    ];
    final twoCooks = {
      'cook': ['备餐人 1', '备餐人 2'],
    };
    final threeCooks = {
      'cook': ['备餐人 1', '备餐人 2', '备餐人 3'],
    };
    final first = scheduleForServing(
      tasks,
      twoCooks,
      start,
      start + 60 * minute,
    );
    final cut = start + 45 * minute;
    final done = <String, ActualWindow>{};
    for (final task in tasks) {
      final slot = first.windows[task.id]!;
      if (slot.end <= cut) done[task.id] = slot;
    }
    expect(done, isNotEmpty);
    final replanned = scheduleForServing(
      tasks,
      threeCooks,
      cut,
      start + 60 * minute,
      done: done,
    );
    var helperMinutes = 0;
    for (final task in tasks) {
      if (done.containsKey(task.id)) continue;
      final slot = replanned.windows[task.id]!;
      if (slot.lanes.contains('备餐人 3')) helperMinutes += task.recipe.minutes;
    }
    expect(helperMinutes, greaterThan(0));
  });

  test('Rejects fixed successors whose predecessor is still pending', () {
    const minute = minuteMs;
    final start = DateTime(2026, 12, 21, 18).millisecondsSinceEpoch;
    final tasks = [_task('a', 10), _task('b', 10, previous: 'a')];
    final resources = {
      'cook': ['备餐人 1'],
    };
    final done = <String, ActualWindow>{
      'b': (
        start: start + 120 * minute,
        end: start + 130 * minute,
        lanes: const ['备餐人 1'],
      ),
    };
    expect(
      () => scheduleForServing(
        tasks,
        resources,
        start,
        start + 200 * minute,
        done: done,
      ),
      throwsA(isA<MealProblem>()),
    );
    expect(
      scheduleForServing(
        tasks,
        resources,
        start,
        start + 200 * minute,
        done: done,
        cancelled: const {'b'},
      ),
      isNotNull,
    );
  });
}
