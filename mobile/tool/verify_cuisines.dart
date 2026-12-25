// Offline check. From the repository root: dart mobile/tool/verify_cuisines.dart
import 'dart:convert';
import 'dart:io';

import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/menu_adjustments.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';
import 'package:zhiwei_kitchen/serving_plan.dart';
import 'package:zhiwei_kitchen/table_cooking.dart';

String read(String path) =>
    File.fromUri(Platform.script.resolve('../$path')).readAsStringSync();

void check(bool ok, String message) {
  if (!ok) throw StateError(message);
}

void main(List<String> args) {
  final dishes = readRecipeData(
    read('assets/desktop/recipe_library.json'),
    localization: read('assets/desktop/recipe_localizations.json'),
  );
  installRecipeData(const [], published: dishes);
  final groups =
      jsonDecode(read('recipe_cuisines.json')) as Map<String, dynamic>;
  final tagged = {for (final d in dishes) d.id: d};
  final pending = {...tagged};
  for (final row in groups.entries) {
    for (final item in (row.value as Map).entries) {
      final dish = pending.remove(item.key);
      check(dish != null && dish.name == item.value, 'Check ${item.key}');
      final categories = dish!.tags.where(groups.containsKey);
      check(categories.length == 1 && categories.single == row.key, dish.name);
    }
  }
  check(pending.isEmpty && tagged.length == dishes.length, 'Catalog mismatch');
  for (final item in const {
    '辣椒炒肉': '湘菜',
    '小炒黄牛肉': '湘菜',
    '湖南家常红烧肉': '湘菜',
    '余干辣椒炒肉': '赣菜',
    '新疆大盘鸡': '新疆菜',
    '贵州辣子鸡': '黔菜',
    '山西过油肉': '晋菜',
    '宫保鸡丁': '川菜',
    '热干面': '鄂菜',
    '家常日本豆腐': '家常风味',
    '电饭煲蒸米饭': '家常风味',
  }.entries) {
    final dish = dishes.singleWhere((d) => d.name == item.key);
    check(dish.tags.contains(item.value), dish.name);
  }
  final brief = MealBrief(
    scene: '家常',
    people: 3,
    count: 4,
    budgetCents: 12000,
    request: '湖南家常菜，三人',
    avoid: '',
    serveAt: DateTime(2026, 12, 25, 0, 50),
    cooks: 2,
    burners: 2,
    hasWok: true,
    hasSteamer: true,
    hasRiceCooker: true,
    toolQuantities: const {'wok': 1, 'steamer': 1, 'rice_cooker': 1},
  );
  stdout.writeln(
    '${dishes.length} dishes, ${groups.length} cuisine/style labels, '
    '${brief.candidates().length} eligible',
  );
  String? reference;
  for (final term in ['湘菜', '湖南', '湖南菜', '湘味', '湖南家常菜']) {
    final test = brief.copyWith(
      intent: RequirementIntent(
        keywords: [term],
        people: brief.people,
        scene: brief.scene,
      ),
    );
    final pool = test.candidates();
    final result = shortlistRecipes(test, pool, 26);
    final ids = result.map((d) => d.id).join(',');
    reference ??= ids;
    check(reference == ids, 'Different shortlist: $term');
    check(
      result.length == 26 &&
          result.toSet().length == 26 &&
          result.every(pool.contains),
      'Invalid shortlist',
    );
    final matches = result.where((d) => d.tags.contains('湘菜')).length;
    check(
      matches > 16 && result.any((d) => d.name == '辣椒炒肉'),
      'Check $term recall',
    );
    stdout.writeln('$term -> $matches/${result.length} 湘菜');
    if (term == '湘菜') {
      stdout.writeln(
        '未入选的可用湘菜：${pool.where((d) => d.tags.contains('湘菜') && !result.contains(d)).map((d) => d.name).join('、')}',
      );
      stdout.writeln(
        '其他候选：${result.where((d) => !d.tags.contains('湘菜')).map((d) => d.name).join('、')}',
      );
    }
  }

  final aliases = jsonDecode(read('tool/aliases.json')) as Map<String, dynamic>;
  String shortlistFor(List<String> terms) {
    final query = brief.copyWith(
      request: '三人吃饭',
      intent: RequirementIntent.fromJson({'people': 3, 'keywords': terms}),
    );
    return shortlistRecipes(
      query,
      query.candidates(),
      26,
    ).map((d) => d.id).join(',');
  }

  var count = 0;
  for (final group in aliases.entries) {
    check(groups.containsKey(group.key), group.key);
    final canonical = shortlistFor([group.key]);
    for (final alias in (group.value as String).split(' ')) {
      check(shortlistFor([alias]) == canonical, 'Alias mismatch: $alias');
      check(
        shortlistFor([alias, group.key]) == canonical,
        'Duplicate score: $alias',
      );
      count++;
    }
  }
  stdout.writeln('$count aliases verified');

  // Real local parsing, with no model response or explicit price requirement.
  final offline = brief.copyWith(request: '三个人吃，想吃湖南家常菜，做四道菜');
  final parsed = recipeRequest(offline.request);
  check(
    !parsed.unavailable &&
        !parsed.exact &&
        parsed.requestedCount == 4 &&
        parsed.dishes.isEmpty,
    'Offline parsing',
  );
  final pool = offline.candidates();
  final menu = chooseMenu(offline, pool);
  final start = offline.serveAt.subtract(const Duration(minutes: 117));
  final preview = planTableForServing(offline, menu, availableFrom: start);
  check(
    menu.length == 4 &&
        menu.every(pool.contains) &&
        menu.any((d) => d.tags.contains('湘菜')),
    'Offline menu',
  );
  stdout.writeln(
    'Offline: ${menu.map((d) => d.name).join("、")} ${preview.status.name}, ${preview.minutes} min, freshness penalty ${preview.freshnessPenalty}',
  );
  final ids = preview.status == ServingStatus.feasible
      ? null
      : findTimedPair((
          brief: offline,
          menu: menu,
          candidates: timedCandidates(offline, pool),
          availableFrom: start,
          portionBases: const <String, int>{},
        ));
  final revised = ids?.map((id) => tagged[id]!).toList() ?? menu;
  final checked = planTableForServing(offline, revised, availableFrom: start);
  check(
    revised.length == 4 &&
        revised.every((d) => pool.contains(d) && d.tags.contains('湘菜')) &&
        checked.status == ServingStatus.feasible &&
        checked.freshnessPenalty == 0,
    'Timed offline menu',
  );
  stdout.writeln(
    'Timed offline: ${revised.map((d) => d.name).join("、")} ${checked.minutes} min, feasible',
  );
  final priced = offline.candidates(requirePrices: true);
  check(
    priced.every((d) => d.hasPrice),
    'Unpriced recipe in strict budget mode',
  );
  stdout.writeln('Strict budget: ${priced.length} eligible');

  // Synthetic model proposal selected from the shortlist.
  final query = offline.copyWith(
    intent: RequirementIntent.fromJson({
      'people': 3,
      'keywords': ['湖南家常菜'],
      'dish_count': 4,
    }),
  );
  final candidates = query.candidates();
  final sent = shortlistRecipes(query, candidates, 26);
  final proposed = [
    for (final name in ['酸豆角炒肉末', '剁椒蒸芋头', '酸辣藕丁', '常德牛肉粉'])
      sent.singleWhere((d) => d.name == name),
  ];
  final balanced = improveMenuBalance(
    query,
    proposed,
    candidates,
    availableMinutes: 117,
  );
  final plan = planTableForServing(query, balanced, availableFrom: start);
  check(
    balanced.length == 4 &&
        balanced.every((d) => d.tags.contains('湘菜')) &&
        plan.status == ServingStatus.feasible &&
        plan.freshnessPenalty == 0,
    'Check fixture timing',
  );
  stdout.writeln(
    'Fixture: ${balanced.map((d) => d.name).join("、")} ${plan.minutes} min, feasible',
  );

  if (args.contains('--matrix')) {
    runMatrix(
      brief,
      terms: const [
        '湘菜',
        '川菜',
        '粤菜',
        '东北菜',
        '家常菜',
        '清淡',
        '酸甜',
        '不吃辣',
        '江西菜',
        '下饭',
      ],
      windows: const [45, 75, 117],
      counts: const [3, 4, 5],
      varyPeople: false,
    );
    runMatrix(
      brief,
      terms: const [
        '湘味',
        '上海菜',
        '闽菜',
        '粤式',
        '回锅',
        '日式',
        '想吃鱼',
        '豆腐',
        '牛肉',
        '素食',
        '不吃葱',
        '少油',
        '小聚',
        '鸡肉',
        '快手菜',
        '蒸菜',
      ],
      windows: const [55, 90, 135],
      counts: const [3, 4, 6],
      varyPeople: true,
    );
  }
}

// Compare the existing single-swap path with the additional offline search.
// These fixed scenarios use estimated durations, not observations in kitchens.
void runMatrix(
  MealBrief base, {
  required List<String> terms,
  required List<int> windows,
  required List<int> counts,
  required bool varyPeople,
}) {
  var before = 0;
  var recovered = 0;
  final total = terms.length * windows.length * counts.length;
  for (final term in terms) {
    for (final minutes in windows) {
      for (final count in counts) {
        final people = varyPeople ? count : 3;
        final brief = base.copyWith(
          request: '$people个人吃，想吃$term，做$count道菜',
          count: count,
          people: people,
          cooks: varyPeople ? (count == 6 ? 3 : 2) : (count == 3 ? 1 : 2),
        );
        final start = brief.serveAt.subtract(Duration(minutes: minutes));
        final pool = brief.candidates();
        final menu = chooseMenu(brief, pool);
        ServingPlan preview(List<Dish> dishes) =>
            planTableForServing(brief, dishes, availableFrom: start);
        final plan = preview(menu);
        if (plan.status == ServingStatus.feasible) {
          before++;
          continue;
        }
        final swap = feasibleMenuSwap(
          tableAdjustments((
            (
              brief: brief,
              menu: menu,
              candidates: shortlistRecipes(brief, pool, 24),
              availableFrom: start,
              prepared: <String>{},
              baseline: plan,
            ),
            <String, int>{},
            <String, double>{},
          )),
        );
        if (swap != null &&
            preview(swap.menu).status == ServingStatus.feasible) {
          before++;
          continue;
        }
        final ids = findTimedPair((
          brief: brief,
          menu: menu,
          candidates: timedCandidates(brief, pool),
          availableFrom: start,
          portionBases: <String, int>{},
        ));
        final label = '$term $count dishes $minutes min';
        if (ids == null) {
          stdout.writeln(
            'Unresolved: $label, late ${plan.lateMinutes}, freshness ${plan.freshnessPenalty}',
          );
          continue;
        }
        final revised = ids
            .map((id) => pool.singleWhere((d) => d.id == id))
            .toList();
        check(
          ids.length == count &&
              ids.toSet().length == count &&
              revised.map((d) => d.family).toSet().length == count &&
              revised.every(brief.allowsIngredients) &&
              revised.fold<int>(
                    0,
                    (sum, d) => sum + d.costCents(brief.people),
                  ) <=
                  brief.budgetCents &&
              menuMixPenalty(brief, revised) <= menuMixPenalty(brief, menu),
          'Invalid menu: $label',
        );
        check(
          preview(revised).status == ServingStatus.feasible,
          'Timing mismatch: $label',
        );
        recovered++;
      }
    }
  }
  stdout.writeln(
    'Feasible: $before/$total -> ${before + recovered}/$total (+$recovered)',
  );
}
