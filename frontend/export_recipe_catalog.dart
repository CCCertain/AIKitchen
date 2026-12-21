import 'dart:convert';
import 'dart:io';

import '../mobile/lib/meal_planner.dart';
import '../mobile/lib/recipe_data.dart';
import '../mobile/lib/recipe_guides.dart';

void main(List<String> args) {
  final project = File.fromUri(Platform.script).parent.parent;
  final assets = '${project.path}/mobile/assets';
  final source = jsonDecode(
    File('$assets/recipe_library.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final recipes = source['recipes'] as List;
  final extra = File('${project.path}/web/recipe_art/additional_recipes.json');
  if (extra.existsSync()) {
    final known = {for (final row in recipes) (row as Map)['id']};
    final additions = jsonDecode(extra.readAsStringSync())['recipes'] as List;
    recipes.addAll(additions.where((row) => known.add((row as Map)['id'])));
  }
  installRecipeData(
    readRecipeData(
      jsonEncode(source),
      localization: File('$assets/recipe_localizations.json')
          .readAsStringSync(),
    ),
  );
  final rows = [
    for (final dish in dishes)
      if (dish.hasPrice)
        {
          'id': dish.id,
          'name': dish.name,
          'family': dish.family,
          'course': dish.mealCourse.label,
          'table_role': dish.tableRole.label,
          'animal_flesh': dish.containsAnimalFlesh || dish.usesUnverifiedStock,
          'egg_dairy': dish.containsEggOrDairy,
          'price_for_four': dish.priceForFour,
          'minutes': dish.estimatedMinutes,
          'ingredients': dish.amounts
              .map((item) => normalizeFood(item.displayName))
              .toSet()
              .toList(),
          'flavors': recipeTastes(dish).toList()..sort(),
          'tags': dish.tags.toSet().toList(),
          'origins': dish.profile?.origins ?? const [],
          'methods':
              (dish.profile?.directions.map((step) => step.title) ??
                      recipeGuides[dish.id]?.steps.map((step) => step.title) ??
                      dish.steps.map((step) => step.title))
                  .toSet()
                  .take(4)
                  .toList(),
          'resources': dish.steps.expand((step) => step.needs).toSet().toList()
            ..sort(),
        },
  ];
  File(args.single).writeAsStringSync(jsonEncode(rows));
}
