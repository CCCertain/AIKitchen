import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'meal_planner.dart';
import 'recipe_step_visual.dart';

const recipeCoverAsset = 'assets/recipe_covers.json';
const featuredRecipes = ['egg', 'fish', 'noodle', 'cucumber'];

class RecipeCover {
  const RecipeCover(
    this.asset,
    this.caption, {
    this.title,
    this.author,
    this.license,
    this.source,
    this.licenseUrl,
  });

  final String asset;
  final String caption;
  final String? title;
  final String? author;
  final String? license;
  final String? source;
  final String? licenseUrl;
}

Map<String, RecipeCover> _covers = const {};

void installRecipeCovers(String payload) {
  final entries = (jsonDecode(payload) as Map<String, dynamic>).entries;
  String? link(Object? value, String host) {
    final uri = value is String ? Uri.tryParse(value) : null;
    return uri?.scheme == 'https' && uri?.host == host ? uri.toString() : null;
  }

  _covers = Map.unmodifiable({
    for (final entry in entries)
      if (RegExp(r'^[a-z0-9_]{1,40}$').hasMatch(entry.key))
        entry.key: RecipeCover(
          'assets/recipe_covers/${entry.key}.jpg',
          entry.value['generated'] == true ? 'AI 成品示意' : '原菜谱配图',
          title: entry.value['title'] as String?,
          author: entry.value['author'] as String?,
          license: entry.value['license'] as String?,
          source: link(entry.value['source'], 'commons.wikimedia.org'),
          licenseUrl: link(entry.value['licenseUrl'], 'creativecommons.org'),
        ),
  });
}

RecipeCover recipeCover(Dish dish) {
  if (dish.profile?.illustrated == true) {
    return RecipeCover('assets/recipe_steps/${dish.id}-0.jpg', 'AI 成品示意');
  }
  if (featuredRecipes.contains(dish.id)) {
    return RecipeCover('assets/recipe-${dish.id}.jpg', '成品示意');
  }
  return _covers[dish.id] ?? _operationCover(dish);
}

RecipeCover _operationCover(Dish dish) {
  final steps = dish.profile?.directions;
  final step = steps?.firstOrNull;
  final action = step == null
      ? RecipeAction.measure
      : recipeAction(step.title, step.detail, step.needs);
  return RecipeCover('assets/recipe_actions/${action.asset}.jpg', '操作示意');
}

class RecipeThumbnail extends StatelessWidget {
  const RecipeThumbnail({super.key, required this.dish});
  final Dish dish;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(8),
    child: SizedBox(width: 52, height: 44, child: RecipePhoto(dish: dish)),
  );
}

class RecipePhoto extends StatelessWidget {
  const RecipePhoto({super.key, required this.dish, this.height});
  final Dish dish;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final cover = recipeCover(dish);
    return Image.asset(
      cover.asset,
      width: double.infinity,
      height: height,
      fit: BoxFit.cover,
      cacheWidth: height == null ? 240 : 640,
      semanticLabel: '${dish.name}${cover.caption}',
      errorBuilder: (_, _, _) {
        final fallback = _operationCover(dish);
        return Image.asset(
          fallback.asset,
          width: double.infinity,
          height: height,
          fit: BoxFit.cover,
          semanticLabel: fallback.caption,
        );
      },
    );
  }
}
