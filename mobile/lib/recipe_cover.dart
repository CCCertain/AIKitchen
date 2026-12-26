import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'meal_planner.dart';
import 'wechef_brand.dart';
import 'wechef_icons.dart';

const recipeCoverAsset = 'assets/recipe_covers.json';
const featuredRecipes = [
  'kung_pao',
  'htc_8b9856cd204710449a',
  'htc_4a879c3b12a8a4efaf',
  'htc_26f2457ef559816ffd',
];
const _legacyFeatured = {'egg', 'fish', 'noodle', 'cucumber'};
const _builtinRecipeCovers = {
  'rice',
  'pan_fish',
  'chicken',
  'ribs',
  'beef',
  'tofu',
  'greens',
  'broccoli',
  'steamed_broccoli',
  'corn',
  'peanut',
  'cold_tofu',
  'shrimp',
  'soup',
  'steam_egg',
  'snow_chicken',
  'eggplant',
  'veg_spinach',
  'golden_tofu',
  'corn_soup',
  'veg_cabbage',
  'carrot_potato',
  'vegetable_congee',
  'veg_mushroom',
};
const _verifiedDesktopCovers = {
  'kung_pao',
  'htc_61ffbcb05ceb03ee31', // 白灼虾
  'htc_4a879c3b12a8a4efaf', // 蒜蓉虾
  'htc_26f2457ef559816ffd', // 皮蛋豆腐
  'wk_52988b29d8cd7c59', // 白灼菜心
  'wk_ad19ef128cd3b3ce', // 麻婆豆腐
  'htc_65d4c06a5b4800be6a', // 煮锅蒸米饭
  'htc_cf3dabc066de2aa054', // 电饭煲蒸米饭
  'htc_92f286f58f84ff0a18', // 蒜蓉西兰花
  'htc_0f850528c9848307d3', // 牛奶燕麦
  'htc_c75ae014f76e19cdf4', // 茶叶蛋
  'htc_f5e44764c05423961b', // 凉拌黄瓜
  'htc_414f79bd9c044d7a0e', // 西红柿鸡蛋汤
  'htc_8b9856cd204710449a', // 炒青菜
  'htc_515e68668fde39090e', // 燕麦鸡蛋饼
  'htc_40b2e9e9786833ec95', // 鸡蛋三明治
};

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
        ? const RecipeCover('', '器皿示意')
        : RecipeCover('$desktopAssetDirectory/${dish.id}-0.jpg', 'AI 成品示意');
  }
  if (isPublishedRecipe(dish.id) || _verifiedDesktopCovers.contains(dish.id)) {
    return RecipeCover('$desktopAssetDirectory/${dish.id}-0.jpg', 'AI 成品示意');
  }
  if (dish.profile?.illustrated == true) {
    return RecipeCover('assets/recipe_steps/${dish.id}-0.jpg', 'AI 成品示意');
  }
  if (_legacyFeatured.contains(dish.id)) {
    return RecipeCover('assets/recipe-${dish.id}.jpg', '成品示意');
  }
  if (_covers[dish.id] case final RecipeCover found) {
    return found;
  }
  if (_builtinRecipeCovers.contains(dish.id)) {
    return RecipeCover('assets/recipe_covers/${dish.id}.jpg', '成品示意');
  }
  // 缺图时返回空资源，由 RecipePhoto 渲染原创陶瓷器皿图形，绝不用洗菜/切菜图充当成菜
  return const RecipeCover('', '器皿示意');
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
      return WechefDishVessel(
        kind: dish.kind,
        dishName: dish.name,
        height: height,
      );
    }
    return Image.asset(
      cover.asset,
      width: double.infinity,
      height: height,
      fit: BoxFit.cover,
      cacheWidth: height == null ? 240 : 640,
      semanticLabel: '${dish.name}${cover.caption}',
      errorBuilder: (_, _, _) => WechefDishVessel(
        kind: dish.kind,
        dishName: dish.name,
        height: height,
      ),
    );
  }
}
