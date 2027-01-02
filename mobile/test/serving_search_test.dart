import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';
import 'package:zhiwei_kitchen/serving_plan.dart';
import 'package:zhiwei_kitchen/table_cooking.dart';

import '../tool/scheduler_stress_benchmark.dart' show validateSchedule;

void main() {
  final start = DateTime(2026, 12, 23, 17);
  final skills = cookSkillsFromTiers({
    '备餐人 1': {'stir': '擅长', 'prep': '生疏'},
    '备餐人 2': {'prep': '擅长', 'stir': '生疏'},
    '备餐人 3': {'steam': '擅长', 'wash': '擅长'},
  });
  final brief = MealBrief(
    scene: '家常',
    people: 5,
    count: 5,
    budgetCents: 100000,
    serveAt: start.add(const Duration(hours: 1)),
    request: '',
    avoid: '',
    cooks: 3,
    burners: 2,
    hasWok: true,
    hasSteamer: true,
    hasRiceCooker: true,
    toolQuantities: const {'wok': 2},
    cookSkills: skills,
  );
  setUpAll(() {
    // These solver regression thresholds were measured on v11 durations.
    // Pin those inputs instead of shortening a 60-minute simmer by cook skill.
    final original = jsonDecode(
      File('assets/desktop/recipe_library.json').readAsStringSync(),
    );
    for (final row in original['recipes']) {
      for (final step in row['steps']) {
        final source = step['waitAfter']?['sourceMinutes'];
        if (source == null) continue;
        step['minutes'] = source;
        step.remove('waitAfter');
      }
    }
    installRecipeData(
      [],
      published: readRecipeData(
        jsonEncode(original),
        localization: File('assets/desktop/recipe_localizations.json')
            .readAsStringSync(),
      ),
    );
  });
  tearDownAll(() => installRecipeData([]));
  TableCooking graphFor(List<String> names) => buildTableCooking(brief, [
    for (final name in names) dishes.singleWhere((dish) => dish.name == name),
  ], {});

  test(
    'Tight skilled menu meets dinner time without moving a confirmed slot',
    () {
      final graph = graphFor(['开封花生糕', '京酱肉丝', '蒜香黄油虾', '蒜泥白肉', '苏州绿豆汤']);
      final from = start.millisecondsSinceEpoch,
          target = brief.serveAt.millisecondsSinceEpoch;
      final resources = tableResources(brief);
      MealSchedule plan([Map<String, ActualWindow> confirmed = const {}]) =>
          scheduleForServing(
            graph.tasks,
            resources,
            from,
            target,
            dependencies: graph.dependencies,
            cookSkills: skills,
            confirmed: confirmed,
          );
      final result = plan();
      expect(result.ready, target);
      expect(
        validateSchedule(
          tasks: graph.tasks,
          resources: resources,
          from: from,
          target: target,
          schedule: result,
          fixed: const {},
          dependencies: graph.dependencies,
          skills: skills,
        ),
        isEmpty,
      );
      expect(plan(result.windows).windows, result.windows);
      expect(
        result.windows.values.expand((e) => e.lanes),
        containsAll(resources['cook']!),
      );
    },
  );

  test('No speculative deadline proof when skilled cooks contend for the same work', () {
    final menu = [
      for (final name in ['沙县拌面', '蒜蓉空心菜', '鳊鱼炖豆腐', '湘西酸辣鸡杂', '青椒酿'])
        dishes.singleWhere((d) => d.name == name),
    ];
    final plan = planTableForServing(brief, menu, availableFrom: start);
    expect(plan.lateMinutes, greaterThan(0));
    expect(plan.status, ServingStatus.unresolved);
  });

  test('Batter mixing overlaps the timer but coating requires both', () {
    final graph = graphFor(['椒盐排条']);
    final rest = graph.tasks.singleWhere((t) => t.recipe.needs.isEmpty);
    final batter = graph.tasks.singleWhere((t) => t.recipe.title == '加蛋调匀炸糊');
    final coat = graph.tasks.singleWhere((t) => t.previous == batter.id);
    expect(rest.recipe.minutes, 20);
    expect(batter.recipe.needs, ['cook']);
    expect(taskParents(coat, graph.dependencies), {rest.id, batter.id});
    expect(
      graph.tasks.where((t) => t.recipe.needs.contains('burner')),
      hasLength(1),
    );
  });

  test('Seasoning in a loaded pan stays inside the continuous reservation', () {
    for (final name in ['地三鲜', '青椒土豆炒肉', '炒茄子', '法式热巧克力']) {
      final graph = graphFor([name]);
      final hot = graph.tasks.singleWhere(
        (t) => t.recipe.needs.contains('wok'),
      );
      expect(hot.recipe.needs, containsAll(['cook', 'burner']));
      expect(hot.servingWindow, isNotNull);
      expect(graph.instructions[hot.id]!.last.title, '盛出并腾出炒锅');
    }
  });
  test('A shorter serving wait does not drop the fourth cook', () {
    final group = MealBrief(
      scene: '家常',
      people: 6,
      count: 7,
      budgetCents: 100000,
      serveAt: start.add(const Duration(minutes: 100)),
      request: '',
      avoid: '',
      cooks: 4,
      burners: 2,
      hasWok: true,
      hasSteamer: true,
      hasRiceCooker: true,
      hasOven: true,
      hasMicrowave: true,
      toolQuantities: const {
        'wok': 3,
        'pressure_cooker': 1,
        'board': 2,
        'prep_bowl': 2,
        'sink': 2,
      },
      cookSkills: cookSkillsFromTiers({
        '备餐人 1': {'steam': '擅长', 'prep': '擅长'},
        '备餐人 2': {'stir': '擅长', 'prep': '生疏'},
        '备餐人 3': {'wash': '擅长', 'steam': '生疏'},
      }),
    );
    final graph = buildTableCooking(group, [
      for (final name in [
        '西湖莼菜汤',
        '脆皮豆腐',
        '冬瓜薏米老鸭汤',
        '桂花糖芋苗',
        '鸭血粉丝汤',
        '岐山臊子面',
        '啤酒鸭',
      ])
        dishes.singleWhere((d) => d.name == name),
    ], {});
    final from = start.millisecondsSinceEpoch,
        target = group.serveAt.millisecondsSinceEpoch;
    final result = scheduleForServing(
      graph.tasks,
      group.resources,
      from,
      target,
      dependencies: graph.dependencies,
      cookSkills: group.cookSkills,
    );
    expect(
      result.windows.values.expand((s) => s.lanes),
      containsAll(group.resources['cook']!),
    );
    // The published winter-melon soup now includes its one-hour barley soak.
    expect(result.score[1], lessThanOrEqualTo(50 * minuteMs));
    expect(
      validateSchedule(
        tasks: graph.tasks,
        resources: group.resources,
        from: from,
        target: target,
        schedule: result,
        fixed: const {},
        dependencies: graph.dependencies,
        skills: group.cookSkills,
      ),
      isEmpty,
    );
  });
}
