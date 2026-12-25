// Offline replay of the v9 sample. Does not contact the model or change data.
import 'dart:convert';
import 'dart:io';

import '../../mobile/lib/meal_planner.dart';
import '../../mobile/lib/recipe_data.dart';
import '../../mobile/lib/serving_plan.dart';
import '../../mobile/lib/table_cooking.dart';

String read(String path) =>
    File.fromUri(Platform.script.resolve(path)).readAsStringSync();

void check(bool ok, String message) {
  if (!ok) throw StateError(message);
}

void main() {
  const assets = '../../mobile/assets/desktop';
  final recipes = readRecipeData(
    read('$assets/recipe_library.json'),
    localization: read('$assets/recipe_localizations.json'),
  );
  installRecipeData(const [], published: recipes);
  final library = {for (final dish in recipes) dish.id: dish};
  final mapping = jsonDecode(read('catalog/本地编号对照.json'));
  final byNo = <int, Dish>{};
  final groups = <String, List<String>>{};
  for (final row in mapping['recipes']) {
    final dish = library[row['id']]!;
    final int no = row['no'];
    check(
      no == byNo.length + 1 && row['name'] == dish.name,
      'Invalid dish #$no',
    );
    byNo[no] = dish;
    final group = (row['group'] as List).join(' ');
    (groups[group] ??= []).add('$no${dish.name}');
  }
  check(
    byNo.length == 501 && byNo.values.toSet().length == library.length,
    'Catalog mismatch',
  );
  final catalog = groups.entries
      .map((e) => '[${e.key}]\n${e.value.join(' ')}')
      .join('\n');
  check(
    catalog == read('catalog/501道菜精简目录.txt').replaceAll('\r\n', '\n'),
    'Catalog text mismatch',
  );
  print(
    '${byNo.length} dishes, ${groups.length} groups, ${utf8.encode(catalog).length} bytes (LF)',
  );

  final examples = RegExp(r'```json\s*([^\n]+)')
      .allMatches(read('catalog/测算与请求样例.md'))
      .map((m) => jsonDecode(m[1]!))
      .toList();
  final input = examples[0], output = examples[1];
  check(mapping['catalog'] == input['catalog'], 'Catalog version mismatch');
  final menu = (output['menu'] as List).cast<int>();
  final alternatives = (output['alternatives'] as List).cast<List>();
  final start = DateTime(2026, 12, 24, 22, 53);
  final brief = MealBrief(
    scene: input['scene'],
    people: input['diners'],
    count: menu.length,
    budgetCents: 12000,
    request: input['request'],
    avoid: '',
    serveAt: start.add(Duration(minutes: input['available_minutes'])),
    cooks: input['cooks'],
    burners: input['burners'],
    hasWok: true,
    hasSteamer: true,
    hasRiceCooker: true,
    toolQuantities: {
      for (final t in ['wok', 'steamer', 'rice_cooker']) t: input[t] as int,
    },
  );
  final pool = brief.candidates();
  final blocked = byNo.keys.where((n) => !pool.contains(byNo[n])).toList();
  check(
    jsonEncode(blocked) == jsonEncode(input['blocked']),
    'Blocked list mismatch',
  );
  print(
    '${pool.length} eligible, ${blocked.length} blocked, ${recipes.where((d) => d.hasPrice).length} priced',
  );
  for (final term in ['湖南', '湘菜']) {
    final intent = RequirementIntent(
      keywords: [term],
      people: brief.people,
      scene: brief.scene,
    );
    final test = brief.copyWith(intent: intent);
    final shortlist = shortlistRecipes(test, test.candidates(), 26);
    final matches = shortlist.where((d) => d.tags.contains('湘菜')).length;
    print('$term -> $matches/${shortlist.length} tagged 湘菜');
  }

  void replay(List<int> numbers) {
    check(
      numbers.toSet().length == numbers.length &&
          numbers.toSet().containsAll(input['locked']),
      'Duplicate or missing locked dish',
    );
    final selected = numbers.map((n) => byNo[n]!).toList();
    check(selected.every(pool.contains), 'Ineligible dish');
    final p = planTableForServing(brief, selected, availableFrom: start);
    print(
      '${selected.map((d) => d.name).join('、')}  ${p.minutes} min, ${p.status.name}, freshness penalty ${p.freshnessPenalty}',
    );
    check(
      p.status == ServingStatus.feasible && p.freshnessPenalty == 0,
      'Review timing',
    );
  }

  replay(menu);
  check(alternatives.length == menu.length, 'Alternative slots mismatch');
  for (final (index, options) in alternatives.indexed) {
    check(options.length <= 2, 'Too many alternatives');
    for (final n in options.cast<int>()) {
      replay([...menu]..[index] = n);
    }
  }
}
