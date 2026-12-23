// Run from mobile with dart tool/published_schedule_stress.dart [cases per profile].
// Uses only the catalog shipped on Android. No API calls or real cooking.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';
import 'package:zhiwei_kitchen/serving_plan.dart';
import 'package:zhiwei_kitchen/table_cooking.dart';

import 'scheduler_stress_benchmark.dart' show validateSchedule;

const _seed = 20261223;

String _latency(List<int> times) {
  times.sort();
  String p(double pct) =>
      (times[((times.length - 1) * pct).round()] / 1000).toStringAsFixed(1);
  return '${p(.5)}/${p(.95)}/${p(1)}';
}

void main(List<String> args) {
  final rounds = args.isEmpty ? 200 : int.parse(args.single);
  if (rounds < 1) throw ArgumentError('Provide a positive case count');
  String asset(String key) =>
      File('assets/desktop/recipe_$key.json').readAsStringSync();
  installRecipeData(
    [],
    published: readRecipeData(
      asset('library'),
      localization: asset('localizations'),
    ),
  );
  final when = DateTime(2026, 12, 23, 17);
  final start = when.millisecondsSinceEpoch;
  final seen = <String>{};
  var errors = 0, total = 0, activeCases = 0, tasks = 0, timers = 0;
  final random = math.Random(_seed);
  stdout.writeln('seed=$_seed catalog=${dishes.length} p50/p95/max in ms');
  for (final (cooks, burners, woks, count, horizon, skills, full) in [
    (3, 2, 2, 5, 120, false, false),
    (3, 2, 2, 5, 60, true, false),
    (3, 2, 2, 8, 120, false, false),
    (1, 1, 1, 5, 35, false, false),
    (2, 1, 1, 8, 90, true, false),
    (4, 3, 3, 8, 180, true, true),
  ]) {
    final brief = MealBrief(
      scene: '家常',
      people: 5,
      count: count,
      budgetCents: 100000,
      serveAt: when.add(Duration(minutes: horizon)),
      request: '',
      avoid: '',
      cooks: cooks,
      burners: burners,
      hasWok: true,
      hasRiceCooker: true,
      hasSteamer: true,
      hasOven: full,
      hasMicrowave: full,
      toolQuantities: {
        'wok': woks,
        if (full) ...{
          'pressure_cooker': 1,
          'board': 2,
          'prep_bowl': 2,
          'sink': 2,
        },
      },
      cookSkills: skills
          ? cookSkillsFromTiers({
              '备餐人 1': {'stir': '擅长', 'prep': '生疏'},
              '备餐人 2': {'prep': '擅长', 'stir': '生疏'},
              if (cooks > 2) '备餐人 3': {'steam': '擅长', 'wash': '擅长'},
            })
          : const {},
    );
    final label =
        '${cooks}c/${burners}b/${woks}w ${count}d ${horizon}min skills=$skills';
    final pool = brief.candidates()..shuffle(random);
    final target = brief.serveAt.millisecondsSinceEpoch;
    final resources = tableResources(brief);
    final initial = <int>[], live = <int>[];
    var late = 0, freshness = 0, underused = 0, solo = 0, maxTasks = 0;
    var chain = 0, capacity = 0, shortMenus = 0, lateShort = 0;
    for (var round = 0; round < rounds; round++) {
      final menu = [
        for (int d = 0; d < count; d++) pool[(round * count + d) % pool.length],
      ];
      if ((round + 1) * count ~/ pool.length > round * count ~/ pool.length) {
        pool.shuffle(random);
      }
      seen.addAll(menu.map((d) => d.id));
      total++;
      void record(String issue) {
        if (errors++ < 12) {
          stderr.writeln(
            '$label #$round ${menu.map((d) => d.name).join("、")} $issue',
          );
        }
      }

      try {
        final watch = Stopwatch()..start();
        final graph = buildTableCooking(brief, menu, {});
        final plan = scheduleForServing(
          graph.tasks,
          resources,
          start,
          target,
          dependencies: graph.dependencies,
          cookSkills: brief.cookSkills,
        );
        initial.add(watch.elapsedMicroseconds);
        maxTasks = math.max(maxTasks, graph.tasks.length);
        tasks += graph.tasks.length;
        timers += graph.tasks
            .where((t) => !t.recipe.needs.contains('cook'))
            .length;
        void verify(
          MealSchedule value,
          int from,
          Map<String, ActualWindow> fixed,
        ) {
          for (final error in validateSchedule(
            tasks: graph.tasks,
            resources: resources,
            from: from,
            target: target,
            schedule: value,
            fixed: fixed,
            dependencies: graph.dependencies,
            skills: brief.cookSkills,
            checkLowerBound: fixed.isEmpty,
          )) {
            record(error);
          }
        }

        verify(plan, start, {});
        final short = menu.every((dish) => dish.estimatedMinutes <= 60);
        if (short) shortMenus++;
        if (plan.ready > target) {
          late++;
          if (short) lateShort++;
          final bound = servingLowerBound(
            graph.tasks,
            resources,
            dependencies: graph.dependencies,
            cookSkills: brief.cookSkills,
          );
          if (bound.chain > horizon) {
            chain++;
          } else if (bound.minutes > horizon) {
            capacity++;
          } else if (cooks == 3 && count == 5 && horizon == 120) {
            stdout.writeln(
              'review #$round ${menu.map((d) => d.name).join("、")} '
              'bound=${bound.minutes} late=${(plan.ready - target) ~/ minuteMs}',
            );
          }
        }
        if (plan.freshness.isNotEmpty) freshness++;
        final workers = plan.windows.values
            .expand((s) => s.lanes)
            .where(resources['cook']!.contains)
            .toSet();
        if (workers.length < cooks) underused++;
        if (cooks > 1 && workers.length == 1) solo++;
        final snapshot = TableCooking.restore(
          jsonDecode(jsonEncode(graph.toJson())),
        );
        final handoff = scheduleForServing(
          snapshot.tasks,
          resources,
          start,
          target,
          dependencies: snapshot.dependencies,
          confirmed: plan.windows,
          cookSkills: brief.cookSkills,
        );
        for (final item in plan.windows.entries) {
          final after = handoff.windows[item.key]!;
          final s = item.value;
          if (after.start != s.start ||
              after.end != s.end ||
              after.lanes.join('|') != s.lanes.join('|')) {
            record('assignment changed: ${item.key}');
          }
        }
        // Pick a real busy interval, including the cases with a late start.
        final pivot = plan.windows.values.elementAt(
          random.nextInt(graph.tasks.length),
        );
        final moment = pivot.start + (pivot.end - pivot.start) ~/ 2;
        final done = <String, ActualWindow>{},
            active = <String, ActualWindow>{};
        for (final e in plan.windows.entries) {
          final s = e.value;
          if (s.end <= moment) {
            done[e.key] = s;
          } else if (s.start <= moment) {
            active[e.key] = (
              start: s.start,
              end: s.end + 7 * minuteMs,
              lanes: s.lanes,
            );
          }
        }
        if (active.isNotEmpty) activeCases++;
        watch.reset();
        final revised = scheduleForServing(
          snapshot.tasks,
          resources,
          moment,
          target,
          dependencies: snapshot.dependencies,
          done: done,
          active: active,
          cookSkills: brief.cookSkills,
          thorough: false,
        );
        live.add(watch.elapsedMicroseconds);
        verify(revised, moment, {...done, ...active});
      } catch (e, stack) {
        record('$e ${stack.toString().split("\n").take(2).join(" ")}');
      }
    }
    if (initial.isNotEmpty && live.isNotEmpty) {
      stdout.writeln(
        '$label n=$rounds maxTasks=$maxTasks late=$late freshness=$freshness '
        'chain=$chain capacity=$capacity unresolved=${late - chain - capacity} lateShort=$lateShort/$shortMenus '
        'underused=$underused solo=$solo initial=${_latency(initial)} live=${_latency(live)}',
      );
    }
  }
  stdout.writeln(
    'cases=$total dishes=${seen.length} steps=$tasks handsFree=$timers delayed=$activeCases errors=$errors',
  );
  if (errors > 0 || activeCases != total) exitCode = 1;
}
