import 'dart:convert';

import 'meal_planner.dart';
import 'recipe_timing.dart';
import 'staple_recipes.dart';
import 'recipe_portions.dart' show parseRecipeAmount;

const recipeDataAsset = 'assets/recipe_library.json';
const recipeLocalizationAsset = 'assets/recipe_localizations.json';
final _calorieLabel = RegExp(r'^约?\s*\d+\s*大卡$');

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
    final edges = RecipeEdges(id);
    final lastWait = sourceSteps.lastIndexWhere((s) => s['waitAfter'] != null);
    final explicit = sourceSteps.any((s) => s.containsKey('dependsOn'));
    final attendance = <int, Attendance>{};
    final finishes = <int, String>{};
    var parallelThrough = -1;
    for (final (index, step) in sourceSteps.indexed) {
      final title = step['title'] as String;
      final text = step['detail'] as String;
      final minutes = step['minutes'] as int;
      final needs = recipeNeeds(step['needs'], id);
      final wait = step['waitAfter'];
      if (title.trim().isEmpty ||
          text.trim().isEmpty ||
          minutes < 1 ||
          minutes > 720) {
        throw FormatException('Invalid cooking step: $id');
      }
      final current = (title: title, minutes: minutes, needs: needs);
      final mode = checkAttendance(id, step, current);
      edges.add(step, steps.length);
      final previous = steps.lastOrNull;
      // Each reviewed prep direction and the following join keep separate IDs.
      if (index <= parallelThrough &&
          (wait != null ||
              title == '清洗炒锅' ||
              !needs.contains('cook') ||
              needs.any((kind) => kind != 'cook' && kind != 'board'))) {
        throw FormatException('Invalid parallel preparation: $id');
      }
      if (!explicit &&
          mode == Attendance.active &&
          !finishes.containsKey(steps.length - 1) &&
          row['illustrated'] != true &&
          wait == null &&
          index > parallelThrough + 1 &&
          !waits.containsKey(steps.length - 1) &&
          title != '清洗炒锅' &&
          previous != null &&
          previous.title == title &&
          // Retain directive boundaries before a timer so another dish can
          // use the cook between prep actions. Never split a loaded pan.
          !(index < lastWait && title == '备菜与处理' &&
              needs.length == 1 && needs.single == 'cook') &&
          previous.needs.join('|') == needs.join('|')) {
        steps[steps.length - 1] = (
          title: title,
          minutes: previous.minutes + minutes,
          needs: needs,
        );
      } else {
        if (mode != Attendance.active) attendance[steps.length] = mode;
        steps.add(current);
      }
      if (wait != null) {
        if (title == '清洗炒锅' ||
            mode != Attendance.active ||
            wait is! Map ||
            wait.containsKey('dependsOn') ||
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
        if (prep > 0 && (explicit || wait['finish'] != null)) {
          throw FormatException('Ambiguous preparation join: $id');
        }
        if (prep > 0) parallelThrough = index + prep;
        final devices = recipeNeeds(wait['needs'] ?? const [], id);
        final held = needs.where((n) => !const {'cook', 'board', 'sink', 'prep_bowl'}.contains(n)).toSet();
        if (devices.contains('cook') || devices.length != held.length ||
            !held.containsAll(devices)) {
          throw FormatException('Wait must retain cooking equipment: $id');
        }
        final timer = (
          title: wait['title'] as String,
          minutes: wait['minutes'] as int,
          needs: devices,
        );
        edges.add(wait, steps.length);
        waits[steps.length] = prep;
        attendance[steps.length] = checkAttendance(id, wait, timer,
            startup: '$title $text');
        steps.add(timer);
        if (wait['finish'] case final finish?) {
          if (finish is! Map ||
              finish['minutes'] is! int || finish['minutes'] < 1 ||
              finish['minutes'] > 720 || finish['title'] is! String ||
              (finish['title'] as String).trim().isEmpty ||
              finish['title'] == '清洗炒锅' || finish['detail'] is! String ||
              (finish['detail'] as String).trim().isEmpty ||
              finish.containsKey('dependsOn')) {
            throw FormatException('Invalid timer finish: $id');
          }
          edges.add(finish, steps.length);
          finishes[steps.length] = finish['detail'] as String;
          steps.add((title: finish['title'] as String,
              minutes: finish['minutes'] as int, needs: ['cook', ...devices]));
        }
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
    edges.validate(steps);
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
      applyStapleRecipeOverride(
      Dish(
        id,
        translation?['name'] as String? ?? name,
        row['kind'] as String,
        row['priceForFour'] as int? ?? 0,
        (row['tags'] as List? ?? const [])
            .whereType<String>()
            .where((tag) => tag != collection && !_calorieLabel.hasMatch(tag))
            .toSet()
            .toList(),
        const [],
        steps,
        caloriesKcal: row['caloriesKcal'] as int?,
        profile: RecipeProfile(
          collection,
          source,
          row['license'] as String,
          servings,
          ingredients,
          directions,
          illustrated: row['illustrated'] == true,
          waitSteps: waits,
          attendance: attendance,
          finishDetails: finishes,
          parents: edges.parents,
          originalName: collection == '国际菜谱' ? name : null,
          origins: (translation?['origins'] as List? ?? const [])
              .cast<String>(),
          translatedSteps: translatedSteps.length == directions.length
              ? translatedSteps.cast<String?>()
              : const [],
        ),
      ),
      ),
    );
  }
  return List.unmodifiable(result);
}
