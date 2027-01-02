import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zhiwei_kitchen/cooking_session.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';
import 'package:zhiwei_kitchen/recipe_timing.dart';
import 'package:zhiwei_kitchen/serving_plan.dart';
import 'package:zhiwei_kitchen/table_cooking.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Off-heat rest holds the wok only after switching off the heat', () {
    const timer = (title: '静置计时', minutes: 6, needs: ['wok']);
    const wait = {
      'attendance': 'handsFree',
      'handsFree': true,
      'offHeat': true,
    };
    expect(
      checkAttendance('egg', wait, timer, startup: '关火后加盖静置 6 分钟。'),
      Attendance.handsFree,
    );
    for (final text in ['大火加热', '热油翻炒后关火后加盖静置', '']) {
      expect(
        () => checkAttendance('egg', wait, timer, startup: text),
        throwsFormatException,
      );
    }
    expect(
      () => checkAttendance(
        'egg',
        {...wait, 'offHeat': false},
        timer,
        startup: '关火后加盖静置',
      ),
      throwsFormatException,
    );
  });
  final from = DateTime(2026, 12, 23, 17);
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
  late Map<String, Dish> catalog;
  late String source;
  setUpAll(() {
    source = File('assets/desktop/recipe_library.json').readAsStringSync();
    installRecipeData([], published: readRecipeData(source));
    catalog = {for (final dish in dishes) dish.name: dish};
  });
  tearDownAll(() => installRecipeData([]));

  test('Rose pastry dough rests before shaping without occupying the cook', () {
    final graph = buildTableCooking(brief, [catalog['鲜花饼']!], {});
    final rest = graph.tasks.singleWhere(
      (task) => task.recipe.title == '两种面团醒发',
    );
    final shape = graph.tasks.singleWhere(
      (task) => task.recipe.title == '包制造型',
    );
    expect(rest.recipe.minutes, 20);
    expect(rest.recipe.needs, isEmpty);
    expect(graph.attendance[rest.id], Attendance.handsFree);
    expect(taskParents(shape, graph.dependencies), contains(rest.id));
  });

  test('Boiled shrimp releases burner before covered rest and sauce prep', () {
    final graph = buildTableCooking(brief, [catalog['白灼虾']!], {});
    final rest = graph.tasks.singleWhere((task) => task.recipe.title == '静置计时');
    final sauce = graph.tasks.singleWhere(
      (task) => graph.instructions[task.id]!.any(
        (step) => step.detail.contains('调匀成蘸料'),
      ),
    );
    final heatOil = graph.tasks.singleWhere(
      (task) => task.recipe.title == '热油调味',
    );
    expect(rest.recipe.minutes, 5);
    expect(rest.recipe.needs, ['wok']);
    expect(graph.attendance[rest.id], Attendance.handsFree);
    expect(sauce.previous, rest.previous);
    expect(taskParents(heatOil, graph.dependencies), contains(rest.id));
  });

  test('Ningbo tangyuan chills independently and rejoins before wrapping', () {
    final dish = catalog['宁波汤圆']!;
    final graph = buildTableCooking(brief, [dish], {});
    DishTask named(String title) =>
        graph.tasks.singleWhere((task) => task.recipe.title == title);
    final fry = named('炒香黑芝麻');
    final cleanup = named('清理炒锅');
    final pack = named('碾碎拌馅并压紧');
    final chill = named('冷藏芝麻馅');
    final dough = named('和糯米面团');
    final balls = named('搓小馅球');
    final wrap = named('包馅搓圆');
    expect(fry.recipe.needs, containsAll(['cook', 'burner', 'wok']));
    expect(cleanup.recipe.needs, ['cook', 'wok']);
    expect(pack.recipe.needs, ['cook']);
    expect(chill.recipe.minutes, 60);
    expect(chill.recipe.needs, isEmpty);
    expect(graph.timerAfter[pack.id], chill.id);
    expect(taskParents(dough, graph.dependencies), {pack.id});
    expect(taskParents(balls, graph.dependencies), {chill.id});
    expect(taskParents(wrap, graph.dependencies), {dough.id, balls.id});
    expect(graph.instructions[balls.id]!.single.title, '搓小馅球');
  });

  test('Cabbage noodles join soaking and simmering before serving', () {
    final graph = buildTableCooking(brief, [catalog['白菜猪肉炖粉条']!], {});
    DishTask named(String title) =>
        graph.tasks.singleWhere((task) => task.recipe.title == title);
    final noodles = named('等待粉条泡软');
    final stew = named('小火慢煮白菜猪肉');
    final prepared = named('沥水切粉条');
    final checked = named('检查并关火');
    expect(noodles.recipe.needs, isEmpty);
    expect(stew.recipe.needs, containsAll(['burner', 'wok']));
    expect(stew.recipe.needs, isNot(contains('cook')));
    expect(taskParents(prepared, graph.dependencies), {noodles.id});
    expect(taskParents(checked, graph.dependencies), {stew.id});
    expect(
      graph.tasks.any(
        (task) => taskParents(
          task,
          graph.dependencies,
        ).containsAll({prepared.id, checked.id}),
      ),
      isTrue,
    );
  });

  test('Roast duck gives the cook a separate midway turn', () {
    final graph = buildTableCooking(brief, [catalog['北京烤鸭']!], {});
    DishTask named(String title) =>
        graph.tasks.singleWhere((task) => task.recipe.title == title);
    final first = named('烤箱烘烤前半程');
    final turn = named('翻面并刷脆皮水');
    final second = named('烤箱烘烤后半程');
    expect(first.recipe.needs, ['oven']);
    expect(turn.recipe.needs, containsAll(['cook', 'oven']));
    expect(second.recipe.needs, ['oven']);
    expect(taskParents(turn, graph.dependencies), {first.id});
    expect(graph.timerAfter[named('继续烘烤').id], second.id);
  });

  test('Published recipes preserve every guide, duration and timer through restore', () {
    for (final dish in dishes) {
      final graph = TableCooking.restore(
        jsonDecode(jsonEncode(buildTableCooking(brief, [dish], {}).toJson())),
      );
      final profile = dish.profile!;
      final raw = mealTasks([dish]);
      final timers = {for (final i in profile.waitSteps.keys) raw[i].id};
      final instructions = <String>[];
      final seen = <String>{};
      var minutes = 0;
      for (final task in graph.tasks) {
        expect(
          taskParents(task, graph.dependencies).difference(seen),
          isEmpty,
          reason: dish.name,
        );
        expect(seen.add(task.id), isTrue, reason: dish.name);
        minutes += task.recipe.minutes;
        final guide = graph.instructions[task.id]!;
        expect(guide, isNotEmpty, reason: dish.name);
        if (timers.contains(task.id)) {
          final original = raw.singleWhere((t) => t.id == task.id);
          expect(task.recipe.needs, original.recipe.needs, reason: dish.name);
          expect(needsCook(task.recipe), isFalse, reason: dish.name);
          expect(graph.timerAfter[task.previous], task.id, reason: dish.name);
          expect(guide.single.title, task.recipe.title);
          continue;
        }
        if (isToolCleanup(task)) continue;
        final finishTitles = {
          for (final i in profile.finishDetails.keys) raw[i].recipe.title,
        };
        instructions.addAll(
          guide
              .map((s) => s.title)
              .where(
                (title) =>
                    !finishTitles.contains(title) &&
                    !const {'这道菜的用量', '盛出并腾出炒锅', '接着开始计时'}.contains(title),
              ),
        );
      }
      expect(minutes, dish.estimatedMinutes, reason: dish.name);
      expect(
        instructions,
        profile.directions.map((step) => step.title),
        reason: dish.name,
      );
      expect(seen, containsAll(timers), reason: dish.name);
      for (final entry in profile.waitSteps.entries.where((e) => e.value > 0)) {
        final timer = raw[entry.key];
        final first = graph.tasks.singleWhere(
          (t) => t.id == raw[entry.key + 1].id,
        );
        final join = graph.tasks.singleWhere(
          (t) => t.id == raw[entry.key + entry.value + 1].id,
        );
        expect(first.previous, timer.previous);
        expect(
          taskParents(join, graph.dependencies),
          containsAll([timer.id, raw[entry.key + entry.value].id]),
        );
      }
    }
  });

  test(
    'Candidates see the same board and optional appliances as the scheduler',
    () {
      final dish = catalog['香干肉丝']!;
      expect(brief.candidates(), contains(dish));
      expect(brief.resources['board'], ['菜板']);
      expect(
        brief.copyWith(toolQuantities: const {'board': 0}).candidates(),
        isNot(contains(dish)),
      );
      expect(brief.candidates(), isNot(contains(catalog['虎皮肘子'])));
      final equipped = brief.copyWith(
        toolQuantities: const {'board': 2, 'pressure_cooker': 1},
      );
      expect(equipped.candidates(), contains(catalog['虎皮肘子']));
      expect(tableResources(equipped)['board'], ['菜板', '菜板 2']);
    },
  );

  test(
    'Keep both stir-fries intact while other people work during marinating',
    () {
      final menu = [
        '孜然牛肉',
        '小炒藕丁',
        '凉拌黄瓜',
        '番茄牛肉蛋花汤',
        '电饭煲蒸米饭',
      ].map((n) => catalog[n]!).toList();
      final plan = planTableForServing(brief, menu, availableFrom: from);
      final graph = buildTableCooking(brief, menu, {});
      for (final name in ['孜然牛肉', '小炒藕丁']) {
        final hot = graph.tasks.singleWhere(
          (s) => s.dish == name && s.recipe.needs.contains('wok'),
        );
        final guide = graph.instructions[hot.id]!;
        expect(guide.last.title, '盛出并腾出炒锅');
        expect(
          guide.any((s) => s.detail.contains(name == '孜然牛肉' ? '青椒丝' : '生抽')),
          isTrue,
        );
        final slot = plan.steps.singleWhere((s) => s.id == hot.id);
        for (final kind in ['cook', 'burner', 'wok']) {
          expect(
            slot.resources.where(brief.resources[kind]!.contains),
            hasLength(1),
          );
        }
        for (final other in plan.steps.where(
          (s) => s.id != hot.id && s.start < slot.end && s.end > slot.start,
        )) {
          expect(other.resources.any(slot.resources.contains), isFalse);
        }
      }
      final wait = plan.steps.singleWhere(
        (s) => s.dish == '孜然牛肉' && s.resources.isEmpty,
      );
      expect(wait.minutes, 30);
      final prep = plan.steps.singleWhere(
        (s) => s.dish == wait.dish && s.title == '拌匀牛肉和调料',
      );
      expect(wait.start, prep.end);
      expect(
        plan.steps.any(
          (s) =>
              s.dish != wait.dish &&
              s.start < wait.end &&
              s.end > wait.start &&
              s.resources.any(prep.resources.contains),
        ),
        isTrue,
      );
      expect(
        plan.steps.expand((s) => s.resources).toSet(),
        containsAll([
          ...brief.resources['cook']!,
          ...brief.resources['burner']!,
          ...brief.resources['wok']!,
        ]),
      );
      // Separate blanching and chopping still permit the pan to be released.
      final potato = buildTableCooking(brief, [catalog['酸辣土豆丝']!], {});
      expect(
        potato.tasks.where((s) => s.recipe.needs.contains('wok')),
        hasLength(2),
      );
      final stew = buildTableCooking(brief, [catalog['猪肉烩酸菜']!], {});
      final watched = stew.tasks.singleWhere(
        (s) => stew.instructions[s.id]!.any(
          (g) => g.detail.contains('1.5 至 2 小时'),
        ),
      );
      expect(watched.recipe.needs, containsAll(['cook', 'burner', 'wok']));
    },
  );

  test(
    'Marinating and prep join before frying, even after restart or overrun',
    () {
      final dish = catalog['香干肉丝']!;
      final graph = TableCooking.restore(
        jsonDecode(jsonEncode(buildTableCooking(brief, [dish], {}).toJson())),
      );
      final tasks = graph.tasks;
      final wait = tasks.singleWhere((s) => s.recipe.needs.isEmpty);
      final heat = tasks.singleWhere((s) => s.recipe.needs.contains('wok'));
      final skills = {
        for (final c in brief.resources['cook']!) c: {'prep': 0.75},
      };
      final plan = planTableForServing(
        brief,
        [dish],
        availableFrom: from,
        cookSkills: skills,
      );
      final slots = {for (final s in plan.steps) s.id: s};
      expect(slots[wait.id]!.minutes, 10);
      expect(slots[wait.id]!.start, slots[wait.previous]!.end);
      expect(slots[tasks[2].id]!.start, lessThan(slots[wait.id]!.end));
      expect(slots[heat.id]!.start, greaterThanOrEqualTo(slots[wait.id]!.end));
      final now = from.millisecondsSinceEpoch;
      final facts = {
        for (final s in tasks.where((s) => s.id != heat.id))
          s.id: {
            'start': now + slots[s.id]!.start * minuteMs,
            'lanes': slots[s.id]!.resources,
            'status': s.id == wait.id ? 'running' : 'done',
            if (s.id == wait.id)
              'deadline': now + slots[s.id]!.end * minuteMs
            else
              'end': now + slots[s.id]!.end * minuteMs,
          },
      };
      final later = now + (slots[wait.id]!.end + 5) * minuteMs;
      final live = remainingMeal(
        tasks,
        brief.resources,
        facts,
        later,
        later + minuteMs,
        dependencies: graph.dependencies,
      );
      expect(live.windows[wait.id]!.start, facts[wait.id]!['start']);
      expect(live.windows[wait.id]!.lanes, isEmpty);
      expect(live.windows[heat.id]!.start, greaterThan(later));
      expect(
        live.windows[heat.id]!.start,
        greaterThanOrEqualTo(live.windows[wait.id]!.end),
      );
    },
  );

  test(
    'Solo steam overlaps prep, retains equipment and joins after restore',
    () {
      final solo = brief.copyWith(cooks: 1, burners: 1);
      final menu = [catalog['蒜泥茄子']!, catalog['凉拌黄瓜']!];
      final graph = TableCooking.restore(
        jsonDecode(jsonEncode(buildTableCooking(solo, menu, {}).toJson())),
      );
      final start = from.millisecondsSinceEpoch;
      final plan = scheduleForServing(
        graph.tasks,
        solo.resources,
        start,
        start + 50 * minuteMs,
        dependencies: graph.dependencies,
      );
      final timer = graph.tasks.singleWhere((t) => t.recipe.title == '持续蒸茄子');
      final sauce = graph.tasks.singleWhere((t) => t.recipe.title == '调匀料汁');
      final join = graph.tasks.singleWhere((t) => t.recipe.title == '混合拌匀');
      final w = plan.windows[timer.id]!;
      expect(plan.freshness, isEmpty);
      expect(plan.windows[sauce.id]!.start, greaterThanOrEqualTo(w.start));
      expect(plan.windows[sauce.id]!.end, lessThanOrEqualTo(w.end));
      expect(taskParents(join, graph.dependencies), contains(sauce.id));
      expect(
        graph.tasks.any(
          (t) =>
              t.dish == '凉拌黄瓜' &&
              plan.windows[t.id]!.start >= w.start &&
              plan.windows[t.id]!.end <= w.end,
        ),
        isTrue,
      );
      for (final t in graph.tasks) {
        final a = plan.windows[t.id]!;
        for (final p in taskParents(t, graph.dependencies)) {
          expect(plan.windows[p]!.end, lessThanOrEqualTo(a.start));
        }
        for (final other in graph.tasks.where((o) => o.id != t.id)) {
          final b = plan.windows[other.id]!;
          if (a.start < b.end && b.start < a.end)
            expect(a.lanes.any(b.lanes.contains), isFalse);
        }
      }
      final setup = graph.tasks.firstWhere((t) => t.id == timer.previous);
      final transfer = graph.handoff(setup, {
        setup.id: {'status': 'running', 'lanes': plan.windows[setup.id]!.lanes},
      }, solo.resources);
      expect(transfer!.lanes, w.lanes);
      expect(transfer.task.id, timer.id);
      expect(transfer.lanes, isNot(contains('备餐人 1')));
      final facts = <String, dynamic>{
        setup.id: {
          'status': 'done',
          'lanes': plan.windows[setup.id]!.lanes,
          'start': w.start - 2 * minuteMs,
          'end': w.start,
        },
        timer.id: {
          'status': 'running',
          'lanes': w.lanes,
          'start': w.start,
          'deadline': w.end,
        },
        sauce.id: {
          'status': 'running',
          'lanes': ['备餐人 1'],
          'start': w.start,
          'deadline': w.start + 4 * minuteMs,
        },
      };
      final live = remainingMeal(
        graph.tasks,
        solo.resources,
        facts,
        w.start + minuteMs,
        start + 50 * minuteMs,
        dependencies: graph.dependencies,
      );
      expect(live.windows[timer.id]!.start, w.start);
      expect(live.windows[sauce.id]!.start, w.start);
      expect(live.windows[join.id]!.start, greaterThanOrEqualTo(w.end));
    },
  );

  test('Reject unreviewed resource releases and malformed prep branches', () {
    final row = (jsonDecode(source)['recipes'] as List).singleWhere(
      (r) => r['name'] == '香干肉丝',
    );
    void invalid(void Function(List steps) change) {
      final copy = jsonDecode(jsonEncode(row));
      change(copy['steps']);
      expect(
        () => readRecipeData(
          jsonEncode({
            'version': 1,
            'recipes': [copy],
          }),
        ),
        throwsFormatException,
      );
    }

    invalid((s) => s[0]['needs'] = ['cook', 'burner', 'wok']);
    invalid((s) => s[0]['waitAfter']['minutes'] = 0);
    invalid((s) => s[0]['waitAfter']['minutes'] = 721);
    invalid((s) => s[0]['waitAfter']['title'] = ' ');
    invalid((s) => s[0]['waitAfter']['parallelPrep'] = 100);
    invalid((s) => s[0]['waitAfter']['parallelPrep'] = -1);
    invalid((s) => s[0]['waitAfter']['parallelPrep'] = 1.5);
    invalid((s) => s[1]['needs'] = ['cook', 'burner', 'wok']);
    invalid((s) => s[1]['waitAfter'] = s[0]['waitAfter']);
  });
}
