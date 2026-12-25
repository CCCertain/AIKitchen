// Offline check. From the repository root: dart mobile/tool/verify_cuisines.dart
import 'dart:convert';
import 'dart:io';

import '../lib/meal_planner.dart';
import '../lib/recipe_data.dart';

String read(String path) =>
    File.fromUri(Platform.script.resolve('../$path')).readAsStringSync();

void check(bool ok, String message) {
  if (!ok) throw StateError(message);
}

void main() {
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
  print(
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
    print('$term -> $matches/${result.length} 湘菜');
    if (term == '湘菜') {
      print(
        '未入选的可用湘菜：${pool.where((d) => d.tags.contains('湘菜') && !result.contains(d)).map((d) => d.name).join('、')}',
      );
      print(
        '其他候选：${result.where((d) => !d.tags.contains('湘菜')).map((d) => d.name).join('、')}',
      );
    }
  }
}
