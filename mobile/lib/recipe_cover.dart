import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'meal_planner.dart';
import 'recipe_step_visual.dart';
import 'wechef_brand.dart';

const recipeCoverAsset = 'assets/recipe_covers.json';
const featuredRecipes = [
  'kung_pao',
  'htc_92f286f58f84ff0a18',
  'htc_414f79bd9c044d7a0e',
  'htc_65d4c06a5b4800be6a',
];
const _legacyFeatured = ['egg', 'fish', 'noodle', 'cucumber'];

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
Map<String, dynamic> _publishedCovers = const {};

void installRecipeCovers(String payload, {String? published}) {
  _publishedCovers = published == null
      ? const {}
      : jsonDecode(published) as Map<String, dynamic>;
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
  if (_publishedCovers[dish.id] case final Map info) {
    return info['text_only'] == true
        ? const RecipeCover('', '文字菜谱')
        : RecipeCover('$desktopAssetDirectory/${dish.id}-0.jpg', 'AI 成品示意');
  }
  if (dish.profile?.illustrated == true) {
    return RecipeCover('assets/recipe_steps/${dish.id}-0.jpg', 'AI 成品示意');
  }
  if (_legacyFeatured.contains(dish.id)) {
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
    if (cover.asset.isEmpty) {
      return SizedBox(
        width: double.infinity,
        height: height,
        child: const ColoredBox(
          color: Color(0xFFF3EADC),
          child: Center(
            child: Icon(Icons.menu_book_outlined, color: Color(0xFF6E5A49)),
          ),
        ),
      );
    }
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
