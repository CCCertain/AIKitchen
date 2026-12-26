import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:zhiwei_kitchen/cooking_session.dart';
import 'package:zhiwei_kitchen/kitchen_store.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';
import 'package:zhiwei_kitchen/serving_plan.dart';
import 'package:zhiwei_kitchen/table_cooking.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final from = DateTime(2026, 12, 23, 17);
  final now = from.millisecondsSinceEpoch;
  final brief = MealBrief(
    scene: '家常',
    people: 5,
    count: 5,
    budgetCents: 30000,
    serveAt: from.add(const Duration(hours: 2)),
    request: '',
    avoid: '',
    cooks: 3,
    burners: 2,
    hasWok: true,
    hasSteamer: true,
    hasRiceCooker: true,
    toolQuantities: const {'wok': 2},
  );
  final target = brief.serveAt.millisecondsSinceEpoch;
  final resources = tableResources(brief);
  late List<Dish> menu;
  setUpAll(() {
    String asset(String name) =>
        File('assets/desktop/recipe_$name.json').readAsStringSync();
    installRecipeData(
      [],
      published: readRecipeData(
        asset('library'),
        localization: asset('localizations'),
      ),
    );
    menu = [
      '宫保鸡丁',
      '酸辣土豆丝',
      '炒青菜',
      '紫菜蛋花汤',
      '电饭煲蒸米饭',
    ].map((name) => dishes.singleWhere((dish) => dish.name == name)).toList();
  });

  test('Published menu: do not reserve a cook for automatic rice or soaking; keep hot wok sequences together', () {
    final graph = buildTableCooking(brief, menu, {});
    final rice = graph.tasks.where((t) => t.recipe.title == '自动煮饭与焖饭');
    expect(rice.map((t) => t.recipe.minutes), [30, 14]);
    for (final timer in rice) {
      expect(timer.recipe.needs, ['rice_cooker']);
    }
    final check = graph.tasks.singleWhere((t) => t.recipe.title == '检查保温状态');
    expect(check.recipe.needs, ['cook', 'rice_cooker']);
    expect(check.recipe.minutes, 1);
    expect(
      graph.tasks.singleWhere((t) => t.recipe.title == '等待紫菜泡发').recipe.needs,
      isEmpty,
    );
    for (final name in ['炒青菜', '宫保鸡丁']) {
      final hot = graph.tasks.singleWhere(
        (t) => t.dish == name && t.recipe.needs.contains('wok'),
      );
      expect(hot.recipe.needs, containsAll(['cook', 'burner']));
      expect(graph.instructions[hot.id]!.last.title, contains('腾出炒锅'));
    }
    final plan = planTableForServing(brief, menu, availableFrom: from);
    final loads = [
      for (final cook in resources['cook']!)
        plan.steps
            .where((s) => s.resources.contains(cook))
            .fold<int>(0, (m, s) => m + s.minutes),
    ];
    expect(loads.reduce(max) - loads.reduce(min), lessThanOrEqualTo(6));
    expect(plan.steps.any((s) => s.resources.contains('炒锅 2')), isTrue);
    expect(plan.steps.any((s) => s.resources.contains('灶口 2')), isTrue);
  });

  test('102 five-dish menus keep confirmed times and assignments after JSON handoff', () {
    final rng = Random(20261223);
    final candidates = brief.candidates();
    final menus = [
      menu,
      chooseMenu(brief, candidates),
      for (int i = 0; i < 100; i++)
        (candidates.toList()..shuffle(rng)).take(5).toList(),
    ];
    for (final selection in menus) {
      final graph = TableCooking.restore(
        jsonDecode(
          jsonEncode(buildTableCooking(brief, selection, {}).toJson()),
        ),
      );
      final plan = planTableForServing(brief, selection, availableFrom: from);
      final approved = readPreviewWindows(
        jsonDecode(jsonEncode(encodePreviewWindows(plan.begin, plan.steps))),
      );
      final live = remainingMeal(
        graph.tasks,
        resources,
        {},
        now,
        target,
        dependencies: graph.dependencies,
        confirmed: approved,
      );
      final seen = <String>{};
      for (final task in graph.tasks) {
        final s = live.windows[task.id]!;
        final p = approved[task.id]!;
        expect((s.start, s.end), (p.start, p.end));
        expect(s.lanes, p.lanes);
        expect(s.lanes.length, task.recipe.needs.toSet().length);
        for (final kind in task.recipe.needs) {
          expect(s.lanes.any(resources[kind]!.contains), isTrue);
        }
        seen.addAll(s.lanes.where(resources['cook']!.contains));
        for (final id in taskParents(task, graph.dependencies)) {
          if (live.windows[id]!.end > s.start) {
            fail('Dependency overlap $id / ${task.id}');
          }
        }
        for (final other in live.windows.entries) {
          if (other.key == task.id) continue;
          if (other.value.start < s.end &&
              s.start < other.value.end &&
              s.lanes.any(other.value.lanes.contains)) {
            fail('Resource overlap ${other.key} / ${task.id}');
          }
        }
      }
      expect(
        seen,
        resources['cook']!.toSet(),
        reason: selection.map((d) => d.name).join(','),
      );
    }
  });

  test('Reject invalid, obsolete and occupied preview windows', () {
    DishTask job(String id) => (
      id: id,
      dish: id,
      previous: null,
      recipe: (title: id, minutes: 5, needs: ['cook']),
      servingWindow: 15,
      advancePrep: false,
    );
    final inputs = [job('a'), job('b')];
    ActualWindow slot(String name, int start) =>
        (start: start, end: start + 5 * minuteMs, lanes: [name]);
    for (final bad in [
      slot('备餐人 1', now),
      slot('备餐人 9', now),
      slot('备餐人 2', now - minuteMs),
    ]) {
      final live = remainingMeal(
        inputs,
        resources,
        {},
        now,
        target,
        confirmed: {'a': slot('备餐人 1', now), 'b': bad},
      );
      final a = live.windows['a']!, b = live.windows['b']!;
      expect(b.start, greaterThanOrEqualTo(now));
      expect(resources['cook'], contains(b.lanes.single));
      expect(
        a.lanes.single == b.lanes.single && a.start < b.end && b.start < a.end,
        isFalse,
      );
    }
    expect(
      readPreviewWindows({
        'invalid': {'lanes': 3},
      }),
      isEmpty,
    );
    expect(
      freeTaskLanes(
        (
          id: 'w',
          dish: 'w',
          previous: null,
          recipe: (title: 'w', minutes: 3, needs: ['cook', 'burner', 'wok']),
          servingWindow: 12,
          advancePrep: false,
        ),
        resources,
        {'炒锅'},
        ['备餐人 3', '灶口 2', '炒锅'],
      ),
      ['备餐人 3', '灶口 2', '炒锅 2'],
    );
  });

  test(
    'Switch refuses a running timer and a stale dialog without losing progress',
    () async {
      final store = KitchenStore();
      final old = <String, dynamic>{
        'id': 'old',
        'facts': {
          'a': {'status': 'running'},
        },
      };
      final next = <String, dynamic>{'id': 'new', 'facts': {}};
      await store.put('active_meal', old);
      await expectLater(store.switchMeal(old, next), throwsStateError);
      expect(store.object('active_meal'), old);
      await store.put('active_meal', {
        ...old,
        'facts': {
          'a': {'status': 'done'},
        },
      });
      await expectLater(store.switchMeal(old, next), throwsStateError);
      expect(store.object('active_meal')['facts']['a']['status'], 'done');
      expect(store.rows('saved_meals'), isEmpty);
    },
  );
}
