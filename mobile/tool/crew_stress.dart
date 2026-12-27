// Run from mobile with dart tool/crew_stress.dart [cases per crew size].
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';
import 'package:zhiwei_kitchen/serving_plan.dart';
import 'package:zhiwei_kitchen/table_cooking.dart';

import 'scheduler_stress_benchmark.dart' show validateSchedule;

void main(List<String> args) {
  final rounds = args.isEmpty ? 100 : int.parse(args.single);
  if (rounds < 1) throw ArgumentError('positive case count required');
  installRecipeData(
    [],
    published: readRecipeData(
      File('assets/desktop/recipe_library.json').readAsStringSync(),
    ),
  );
  final start = DateTime(2026, 12, 23, 17).millisecondsSinceEpoch;
  var failures = 0;
  for (var n = 1; n <= 3; n++) {
    final rng = Random(1806 + n);
    var timerCount = 0, jobs = 0, pinned = 0, simultaneous = 0, late = 0;
    for (var i = 0; i < rounds; i++) {
      final count = 3 + i % 6;
      final target = start + (i % 4 < 2 ? 45 + i % 5 * 20 : 360) * minuteMs;
      var brief = MealBrief(
        scene: '家常',
        people: 4,
        count: count,
        budgetCents: 100000,
        serveAt: DateTime.fromMillisecondsSinceEpoch(target),
        request: '',
        avoid: '',
        cooks: n,
        burners: 1 + i % 3,
        hasWok: true,
        hasRiceCooker: true,
        hasSteamer: true,
        toolQuantities: {'wok': 1 + i % 2, 'board': 2},
        cookSkills: cookSkillsFromTiers({
          '备餐人 1': {'stir': '擅长', 'prep': '生疏'},
          if (n >= 2) '备餐人 2': {'prep': '擅长', 'steam': '生疏'},
          if (n >= 3) '备餐人 3': {'steam': '擅长', 'stir': '生疏'},
        }),
      );
      final menu = (brief.candidates()..shuffle(rng)).take(count).toList();
      if (n > 1 && i.isOdd) {
        pinned++;
        brief = brief.copyWith(
          dishOwners: {for (final (j, d) in menu.indexed) d.id: j % n + 1},
        );
      }
      final resources = tableResources(brief);
      final graph = TableCooking.restore(
        jsonDecode(jsonEncode(buildTableCooking(brief, menu, {}).toJson())),
      );
      void fail(String why) {
        if (failures++ < 10) {
          stderr.writeln('$n/$i ${menu.map((d) => d.name)} $why');
        }
      }

      final plan = scheduleForServing(
        graph.tasks,
        resources,
        start,
        target,
        dependencies: graph.dependencies,
        cookSkills: brief.cookSkills,
      );
      if (plan.ready > target) late++;
      jobs += graph.tasks.length;
      void verify(
        MealSchedule schedule,
        int now,
        Map<String, ActualWindow> fixed,
      ) {
        for (final issue in validateSchedule(
          tasks: graph.tasks,
          resources: resources,
          from: now,
          target: target,
          schedule: schedule,
          fixed: fixed,
          dependencies: graph.dependencies,
          skills: brief.cookSkills,
          checkLowerBound: fixed.isEmpty,
        )) {
          fail(issue);
        }
        for (final link in graph.timerAfter.entries) {
          final prior = schedule.windows[link.key]!,
              wait = schedule.windows[link.value]!;
          if (wait.start != prior.end ||
              !wait.lanes.every(prior.lanes.contains)) {
            fail('handoff ${link.key} $prior => $wait');
          }
        }
        for (final entry in fixed.entries) {
          final actual = schedule.windows[entry.key]!, expected = entry.value;
          if (actual.start != expected.start ||
              actual.end != expected.end ||
              actual.lanes.join('|') != expected.lanes.join('|')) {
            fail('fact changed ${entry.key}');
          }
        }
      }

      verify(plan, start, {});
      timerCount += graph.timerAfter.length;
      // Delay a startup while its device is occupied, before the timer starts.
      final anchor = graph.timerAfter.keys.firstOrNull ?? graph.tasks.first.id;
      final now = plan.windows[anchor]!.end - 1;
      final done = <String, ActualWindow>{}, active = <String, ActualWindow>{};
      for (final entry in plan.windows.entries) {
        final w = entry.value;
        if (w.end <= now) {
          done[entry.key] = w;
        } else if (w.start <= now) {
          active[entry.key] = (
            start: w.start,
            end: w.end + (entry.key == anchor ? 5 * minuteMs : 0),
            lanes: w.lanes,
          );
        }
      }
      final revised = scheduleForServing(
        graph.tasks,
        resources,
        now,
        target,
        dependencies: graph.dependencies,
        cookSkills: brief.cookSkills,
        done: done,
        active: active,
        thorough: false,
      );
      verify(revised, now, {...done, ...active});
      final windows = plan.windows.values;
      if (windows.any(
        (a) =>
            windows
                .where(
                  (b) =>
                      b.start <= a.start &&
                      b.end > a.start &&
                      b.lanes.any(resources['cook']!.contains),
                )
                .length ==
            n,
      )) {
        simultaneous++;
      }
    }
    stdout.writeln(
      'cooks=$n menus=$rounds pinned=$pinned fullCrew=$simultaneous jobs=$jobs timers=$timerCount late=$late',
    );
  }
  stdout.writeln('errors=$failures');
  if (failures > 0) exitCode = 1;
}
