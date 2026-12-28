import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';

void main() {
  test('服务端 published_recipes.json 与手机端 501 道正式菜谱逐条一致', () {
    final file = File('../data/published_recipes.json');
    expect(file.existsSync(), isTrue, reason: 'run from mobile/ working directory');
    final doc = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    final rows = (doc['recipes'] as List).cast<Map<String, dynamic>>();
    final dishes = readRecipeData(
      File('assets/desktop/recipe_library.json').readAsStringSync(),
      localization: File(
        'assets/desktop/recipe_localizations.json',
      ).readAsStringSync(),
    );
    expect(dishes, hasLength(501));
    expect(rows, hasLength(501));

    final byId = {for (final d in dishes) d.id: d};
    for (final row in rows) {
      final dish = byId[row['id']];
      expect(dish, isNotNull, reason: 'unknown id ${row['id']}');
      expect(row['name'], dish!.name);
      expect(row['table_role'], dish.tableRole.label, reason: dish.id);
      expect(row['staple_type'], dish.stapleType?.wire, reason: dish.id);
      expect(row['auto_staple'], dish.isAutoStapleWhitelisted, reason: dish.id);
      expect(row['is_composite_staple'], dish.isCompositeStaple, reason: dish.id);
      expect(row['course'], dish.mealCourse.label, reason: dish.id);
      expect(row['family'], dish.family, reason: dish.id);
      expect(row['estimated_minutes'], dish.estimatedMinutes, reason: dish.id);
      expect(row['animal_flesh'], dish.containsAnimalFlesh || dish.usesUnverifiedStock);
      expect(row['egg_dairy'], dish.containsEggOrDairy);
    }
  });
}
