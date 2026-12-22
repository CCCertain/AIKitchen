import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_cover.dart';
import 'package:zhiwei_kitchen/recipe_cooking_steps.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';
import 'package:zhiwei_kitchen/wechef_brand.dart';

void main() {
  test(
    'Android publishes the desktop recipes and can still resolve old records',
    () {
      final published = readRecipeData(
        File('$desktopAssetDirectory/recipe_library.json').readAsStringSync(),
        localization: File('$desktopAssetDirectory/recipe_localizations.json')
            .readAsStringSync(),
      );
      final covers = File('$desktopAssetDirectory/recipe_covers.json')
          .readAsStringSync();
      final entries = jsonDecode(covers) as Map<String, dynamic>;
      final legacy = readRecipeData(File(recipeDataAsset).readAsStringSync());
      installRecipeData(legacy, published: published);
      installRecipeCovers('{}', published: covers);
      addTearDown(() {
        installRecipeData(const []);
        installRecipeCovers('{}');
      });

      expect(dishes.map((dish) => dish.id).toSet(), entries.keys.toSet());
      expect(dishes.any((dish) => dish.id == 'egg'), isFalse);
      expect(recipeById('egg')?.id, 'egg');
      expect(featuredRecipes.every(isPublishedRecipe), isTrue);
      expect(File(wechefLogoAsset).existsSync(), isTrue);
      expect(File(wechefHomeCoverAsset).existsSync(), isTrue);

      for (final dish in dishes) {
        final cover = recipeCover(dish);
        if (entries[dish.id]['text_only'] == true) {
          expect(cover.asset, isEmpty, reason: dish.id);
        } else {
          expect(File(cover.asset).existsSync(), isTrue, reason: dish.id);
        }
        final directions = dish.profile!.directions;
        final expectedFrames = directions
            .map((step) => step.image)
            .whereType<int>();
        final guided = recipeCookingSteps(dish, 2, dish.profile!.servings);
        expect(
          guided.map((step) => (step.title, step.image)),
          directions.map((step) => (step.title, step.image)),
          reason: dish.id,
        );
        const splitDirections = {
          'kung_pao': (1, 0),
          'htc_961ae3ea5f72116b34': (3, 2),
        };
        if (splitDirections[dish.id] case (final oldIndex, final sourceIndex)) {
          expect(migrateRecipeCookingIndex(dish, oldIndex), sourceIndex);
        }
        for (final frame in expectedFrames) {
          expect(
            File('$desktopAssetDirectory/${dish.id}-$frame.jpg').existsSync(),
            isTrue,
            reason: dish.id,
          );
        }
      }
    },
  );
}
