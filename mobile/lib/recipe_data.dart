import 'dart:convert';

import 'meal_planner.dart';
import 'recipe_portions.dart' show parseRecipeAmount;

const recipeDataAsset = 'assets/recipe_library.json';
const recipeLocalizationAsset = 'assets/recipe_localizations.json';

List<Dish> readRecipeData(String payload, {String? localization}) {
  final translations = localization == null
      ? const <String, dynamic>{}
      : jsonDecode(localization) as Map<String, dynamic>;
  final document = jsonDecode(payload) as Map<String, dynamic>;
  if (document['version'] != 1) {
    throw const FormatException('Unknown recipe database version');
  }
  final ids = <String>{};
  final result = <Dish>[];
  for (final row
      in (document['recipes'] as List).cast<Map<String, dynamic>>()) {
    final id = row['id'] as String;
    final name = row['name'] as String;
    final collection = row['collection'] as String;
    final source = Uri.parse(row['source'] as String);
    final servings = row['servings'] as int?;
    final translation = translations[id] as Map<String, dynamic>?;
    final translatedAmounts =
        (translation?['ingredients'] as List?) ?? const [];
    final translatedSteps = (translation?['steps'] as List?) ?? const [];
    final amountRows = (row['ingredients'] as List)
        .cast<Map<String, dynamic>>();
    if (!RegExp(r'^[a-z0-9_]{1,40}$').hasMatch(id) ||
        !ids.add(id) ||
        name.trim().isEmpty ||
        !source.hasAuthority ||
        source.scheme != 'https' ||
        !const {'github.com', 'en.wikibooks.org'}.contains(source.host) ||
        (servings != null && (servings < 1 || servings > 40))) {
      throw FormatException('Invalid recipe record: $id');
    }
    final ingredients = <RecipeAmount>[
      for (final (index, item) in amountRows.indexed)
        parseRecipeAmount(
          RecipeAmount(
            item['name'] as String,
            quantity: (item['quantity'] as num?)?.toDouble(),
            unit: item['unit'] as String?,
            raw: item['raw'] as String?,
            seasoning: item['seasoning'] == true,
          ),
        ).withTranslation(
          translatedAmounts.length == amountRows.length
              ? (translatedAmounts[index] as List)[0] as String?
              : null,
          translatedAmounts.length == amountRows.length
              ? (translatedAmounts[index] as List)[1] as String?
              : null,
        ),
    ];
    final steps = <RecipeStep>[];
    final directions = <RecipeDirection>[];
    final waits = <int, int>{};
    final sourceSteps = (row['steps'] as List).cast<Map<String, dynamic>>();
    var parallelThrough = -1;
    for (final (index, step) in sourceSteps.indexed) {
      final title = step['title'] as String;
      final text = step['detail'] as String;
      final minutes = step['minutes'] as int;
      final needs = (step['needs'] as List).cast<String>().toList();
      final wait = step['waitAfter'];
      if (title.trim().isEmpty ||
          text.trim().isEmpty ||
          minutes < 1 ||
          minutes > 720 ||
          needs.toSet().length != needs.length ||
          (step['handsFree'] == true
              ? needs.any((need) => need != 'rice_cooker')
              : !needs.contains('cook')) ||
          !needs.every(kitchenResourceNames.containsKey)) {
        throw FormatException('Invalid cooking step: $id');
      }
      final previous = steps.lastOrNull;
      // Each reviewed prep direction and the following join keep separate IDs.
      if (index <= parallelThrough &&
          (wait != null ||
              title == '清洗炒锅' ||
              !needs.contains('cook') ||
              needs.any((kind) => kind != 'cook' && kind != 'board'))) {
        throw FormatException('Invalid parallel preparation: $id');
      }
      if (row['illustrated'] != true &&
          wait == null &&
          index > parallelThrough + 1 &&
          !waits.containsKey(steps.length - 1) &&
          title != '清洗炒锅' &&
          previous != null &&
          previous.title == title &&
          previous.needs.join('|') == needs.join('|')) {
        steps[steps.length - 1] = (
          title: title,
          minutes: previous.minutes + minutes,
          needs: needs,
        );
      } else {
        steps.add((title: title, minutes: minutes, needs: needs));
      }
      if (wait != null) {
        if (title == '清洗炒锅' ||
            needs.length != 1 ||
            needs.single != 'cook' ||
            wait is! Map ||
            wait['title'] is! String ||
            (wait['title'] as String).trim().isEmpty ||
            wait['title'] == '清洗炒锅' ||
            wait['minutes'] is! int ||
            wait['minutes'] < 1 ||
            wait['minutes'] > 720) {
          throw FormatException('Invalid wait after cooking step: $id');
        }
        final prep = wait['parallelPrep'] ?? 0;
        if (prep is! int ||
            prep < 0 ||
            (prep > 0 &&
                (prep >= sourceSteps.length - index - 1 ||
                    sourceSteps[index + prep + 1]['title'] == '清洗炒锅'))) {
          throw FormatException('Missing preparation join: $id');
        }
        if (prep > 0) parallelThrough = index + prep;
        waits[steps.length] = prep;
        steps.add((
          title: wait['title'] as String,
          minutes: wait['minutes'] as int,
          needs: const [],
        ));
      }
      if (title != '清洗炒锅') {
        directions.add((
          title: title,
          detail: text,
          minutes: minutes,
          needs: needs,
          image: step['image'] as int?,
        ));
      }
    }
    if (ingredients.length < 2 ||
        directions.length < 2 ||
        ingredients.any(
          (item) =>
              item.name.trim().isEmpty ||
              (item.quantity != null &&
                  (item.quantity! <= 0 || item.unit == null)),
        )) {
      throw FormatException('Incomplete recipe: $id');
    }
    result.add(
      Dish(
        id,
        translation?['name'] as String? ?? name,
        row['kind'] as String,
        row['priceForFour'] as int? ?? 0,
        (row['tags'] as List? ?? [collection]).whereType<String>().toList(),
        const [],
        steps,
        profile: RecipeProfile(
          collection,
          source,
          row['license'] as String,
          servings,
          ingredients,
          directions,
          illustrated: row['illustrated'] == true,
          waitSteps: waits,
          originalName: collection == '国际菜谱' ? name : null,
          origins: (translation?['origins'] as List? ?? const [])
              .cast<String>(),
          translatedSteps: translatedSteps.length == directions.length
              ? translatedSteps.cast<String?>()
              : const [],
        ),
      ),
    );
  }
  return List.unmodifiable(result);
}
