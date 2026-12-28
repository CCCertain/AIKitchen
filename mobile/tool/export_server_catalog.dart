import 'dart:convert';
import 'dart:io';

import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';

/// 将手机端正式发布的菜谱目录导出为服务端全库检索文件，字段计算与端侧完全一致。
void main(List<String> args) {
  final assetsDir = File('pubspec.yaml').parent.path;
  final published = readRecipeData(
    File('$assetsDir/assets/desktop/recipe_library.json').readAsStringSync(),
    localization: File(
      '$assetsDir/assets/desktop/recipe_localizations.json',
    ).readAsStringSync(),
  );
  final rows = <Map<String, Object?>>[
    for (final dish in published)
      {
        'id': dish.id,
        'name': dish.name,
        'category': dish.category,
        'kind': dish.kind,
        'course': dish.mealCourse.label,
        'table_role': dish.tableRole.label,
        'staple_type': dish.stapleType?.wire,
        'is_composite_staple': dish.isCompositeStaple,
        'auto_staple': dish.isAutoStapleWhitelisted,
        'family': dish.family,
        'estimated_minutes': dish.estimatedMinutes,
        'price_for_four': dish.priceForFour,
        'animal_flesh': dish.containsAnimalFlesh || dish.usesUnverifiedStock,
        'egg_dairy': dish.containsEggOrDairy,
        'tags': dish.recommendationTags.take(10).toList(),
        'all_tags': dish.tags.toList(),
        'tastes': recipeTastes(dish).toList(),
        'ingredient_names': dish.amounts
            .where((item) => !item.seasoning)
            .map((item) => item.displayName)
            .take(8)
            .toList(),
        'main_ingredients': mainIngredientsOf(dish),
        'primary_ingredient': primaryIngredientOf(dish),
        'required_resources': {
          for (final step in dish.steps)
            for (final need in step.needs)
              if (need != 'cook' && !need.startsWith('owner_')) need,
        }.toList()..sort(),
        'search_text': [
          dish.name,
          dish.category,
          ...dish.tags,
          ...?dish.profile?.origins,
          ...dish.ingredientNames,
          for (final amount in dish.amounts) amount.name,
          ...mainIngredientsOf(dish),
        ].join(' ').toLowerCase(),
      },
  ];
  final out = args.isNotEmpty ? args[0] : '../data/published_recipes.json';
  final file = File(out);
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(
    jsonEncode({'version': 1, 'recipes': rows}),
  );
  stdout.writeln('Exported ${rows.length} recipes to ${file.path}');
}
