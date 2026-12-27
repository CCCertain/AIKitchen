import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zhiwei_kitchen/cooking_session.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';
import 'package:zhiwei_kitchen/serving_plan.dart';
import 'package:zhiwei_kitchen/table_cooking.dart';

void main() {
  final recipes = readRecipeData(
    File('assets/desktop/recipe_library.json').readAsStringSync(),
  );
  final menu = [
    for (final name in ['蒜泥茄子', '凉拌黄瓜', '清蒸鲈鱼'])
      recipes.singleWhere((d) => d.name == name),
  ];
  const now = 1800000000000;
  const target = now + 120 * minuteMs;
  for (final cooks in [1, 2, 3]) {
    test(
      'crew $cooks keeps a paused stove through restore, delay and handoff',
      () {
        final brief = MealBrief(
          scene: '家常',
          people: 4,
          count: 3,
          budgetCents: 30000,
          serveAt: DateTime.fromMillisecondsSinceEpoch(target),
          request: '',
          avoid: '',
          cooks: cooks,
          burners: 2,
          hasWok: true,
          hasSteamer: true,
          hasRiceCooker: true,
          dishOwners: {for (final (i, d) in menu.indexed) d.id: i % cooks + 1},
        );
        final resources = tableResources(brief);
        final snapshot = jsonDecode(
          jsonEncode(buildTableCooking(brief, menu, {}).toJson()),
        ) as Map;
        final graph = TableCooking.restore(snapshot);
        final timer = graph.tasks.singleWhere((t) => t.recipe.title == '持续蒸茄子');
        final load = graph.tasks.singleWhere((t) => t.id == timer.previous);
        final lanes = [
          '备餐人 1',
          resources['burner']!.last,
          resources['steamer']!.first,
        ];
        final facts = <String, dynamic>{
          load.id: {
            'status': 'paused',
            'start': now - minuteMs,
            'remaining': 3 * minuteMs,
            'lanes': lanes,
          },
        };
        final handoff = graph.handoff(load, facts, resources)!;
        expect(handoff.task.id, timer.id);
        expect(handoff.lanes, orderedEquals(lanes.skip(1)));
        for (final graphToRun in [
          graph,
          TableCooking.restore({...snapshot, 'version': 2}),
        ]) {
          for (final clock in [now, now + 7 * minuteMs]) {
            final result = remainingMeal(
              graphToRun.tasks,
              resources,
              facts,
              clock,
              target,
              dependencies: graphToRun.dependencies,
            );
            final steam = result.windows[timer.id]!;
            expect(steam.start, clock + 3 * minuteMs);
            expect(steam.lanes, orderedEquals(handoff.lanes));
            expect(result.windows[load.id]!.start, now - minuteMs);
            for (final t in graphToRun.tasks) {
              final w = result.windows[t.id]!;
              if (needsCook(t.recipe)) {
                final owner = brief.dishOwners[graphToRun.dishIds(t).single];
                expect(w.lanes, contains('备餐人 $owner'));
              }
              if (t.id != timer.id &&
                  w.start < steam.end &&
                  w.end > steam.start) {
                expect(w.lanes.any(steam.lanes.contains), isFalse);
              }
            }
          }
        }
      },
    );
  }
}
