import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:zhiwei_kitchen/serving_plan.dart';

// Brute force uses every order and every lane, independent of the solver.
int _enumerate(List<(int, int)> jobs, List<int> ends) {
  var best = 1 << 30;
  void visit(int visited) {
    if (ends.reduce(math.max) >= best) return;
    if (visited == (1 << jobs.length) - 1) {
      best = ends.reduce(math.max);
      return;
    }
    for (var i = 0; i < jobs.length; i++) {
      final bit = 1 << i;
      if (visited & bit != 0) continue;
      for (var k = 0; k < ends.length; k++) {
        final old = ends[k];
        ends[k] = math.max(old, jobs[i].$1) + jobs[i].$2;
        visit(visited | bit);
        ends[k] = old;
      }
    }
  }

  visit(0);
  return best;
}

void main() {
  test(
    'One and two non-preemptive burners agree with exhaustive schedules',
    () {
      final rng = math.Random(20261223);
      final samples = <List<(int, int)>>[
        [(0, 8), (8, 97), (0, 23), (20, 67), (16, 26), (13, 18)],
        [(8, 84), (0, 65), (12, 33), (15, 18), (15, 33)],
        for (var n = 0; n < 80; n++)
          [
            for (var i = 0; i < 1 + n % 6; i++)
              (rng.nextInt(12), 1 + rng.nextInt(15)),
          ],
      ];
      for (final jobs in samples) {
        final tasks = <DishTask>[
          for (final (i, job) in jobs.indexed) ...[
            if (job.$1 > 0)
              (
                id: 'w$i',
                dish: '菜$i',
                previous: null,
                recipe: (title: '等待', minutes: job.$1, needs: <String>[]),
                servingWindow: null,
                advancePrep: false,
              ),
            (
              id: 'h$i',
              dish: '菜$i',
              previous: job.$1 == 0 ? null : 'w$i',
              recipe: (title: '连续用灶', minutes: job.$2, needs: ['burner']),
              servingWindow: 18,
              advancePrep: false,
            ),
          ],
        ];
        for (final lanes in [1, 2]) {
          final bound = servingLowerBound(tasks, {
            'burner': [for (var i = 0; i < lanes; i++) '灶口 $i'],
          });
          expect(
            bound.minutes,
            _enumerate(jobs, List.filled(lanes, 0)),
            reason: '$lanes: $jobs',
          );
        }
      }
    },
  );
}
