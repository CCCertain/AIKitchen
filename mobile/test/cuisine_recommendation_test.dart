import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zhiwei_kitchen/main.dart';
import 'package:zhiwei_kitchen/kitchen_store.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';
import 'package:zhiwei_kitchen/menu_adjustments.dart';
import 'package:zhiwei_kitchen/table_cooking.dart';
import 'package:zhiwei_kitchen/serving_plan.dart';

import 'wait_for_menu.dart';

void main() {
  final catalog = readRecipeData(
    File('assets/desktop/recipe_library.json').readAsStringSync(),
    localization: File('assets/desktop/recipe_localizations.json')
        .readAsStringSync(),
  );
  setUpAll(() => installRecipeData(const [], published: catalog));
  tearDownAll(() => installRecipeData(const []));
  final brief = MealBrief(
    scene: '家常',
    people: 3,
    count: 4,
    budgetCents: 12000,
    request: '三个人吃，想吃湖南家常菜，做四道菜',
    avoid: '',
    serveAt: DateTime(2026, 12, 25, 0, 50),
    cooks: 2,
    burners: 2,
    hasWok: true,
    hasSteamer: true,
    hasRiceCooker: true,
    toolQuantities: const {'wok': 1, 'steamer': 1, 'rice_cooker': 1},
  );
  final start = brief.serveAt.subtract(const Duration(minutes: 117));
  test('Price-free candidate pool seamlessly includes missing-price dishes', () {
    final known = catalog.firstWhere((d) => d.hasPrice);
    final unknown = catalog.firstWhere((d) => !d.hasPrice);
    final noBudgetBrief = brief.copyWith(budgetCents: 0);
    final pool = noBudgetBrief.candidates();
    expect(pool.any((d) => d.id == unknown.id), isTrue);
    expect(pool.any((d) => d.id == known.id), isTrue);
    final menu = chooseMenu(noBudgetBrief, pool);
    expect(menu, hasLength(4));
  });
  test('Timed search preserves locks, candidate pool, cuisine and midnight deadline', () {
    final pool = brief.candidates();
    final menu = chooseMenu(brief, pool);
    final locked = menu.singleWhere((d) => d.name == '长沙炒粉');
    final next = brief.copyWith(locked: {locked.id});
    final candidates = timedCandidates(next, pool);
    List<String>? search(MealBrief meal, List<Dish> options) => findTimedPair((
      brief: meal,
      menu: menu,
      candidates: options,
      availableFrom: start,
      portionBases: <String, int>{},
    ));
    final ids = search(next, candidates)!;
    expect(ids, contains(locked.id));
    expect(ids.toSet(), hasLength(4));
    final revised = ids
        .map((id) => candidates.singleWhere((d) => d.id == id))
        .toList();
    expect(revised.every((d) => d.tags.contains('湘菜')), isTrue);
    final plan = planTableForServing(next, revised, availableFrom: start);
    expect(plan.status, ServingStatus.feasible);
    expect(plan.freshnessPenalty, 0);
    expect(search(next, menu), isNull);
    expect(
      search(next.copyWith(locked: menu.map((d) => d.id).toSet()), candidates),
      isNull,
    );
    expect(search(next.copyWith(serveAt: start), candidates), isNull);
  });

  testWidgets(
    'Natural language request with no budget or mentioned budget recommends smoothly without price prompts',
    (tester) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            kitchenDevice,
            (call) async => call.method == 'read' ? '{}' : true,
          );
      await tester.pumpWidget(const MaterialApp(home: MealRequestPage()));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('meal-description')),
        '三个人吃，做两道菜，不吃香菜',
      );
      expect(find.byKey(const Key('budget')), findsNothing);
      final button = find.text('离线搭配');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await waitForMenu(tester);
      expect(find.textContaining('预算'), findsNothing);
      expect(find.textContaining('缺价'), findsNothing);
      expect(find.textContaining('¥'), findsNothing);
    },
  );

  testWidgets(
    'Missing-price regional dishes recommend directly without price dialogs',
    (tester) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            kitchenDevice,
            (call) async => call.method == 'read' ? '{}' : true,
          );
      await tester.pumpWidget(const MaterialApp(home: MealRequestPage()));
      await tester.pumpAndSettle();
      final field = find.byKey(const Key('meal-description'));
      const raw = '三个人吃，二人下厨，两个灶，想吃湖南家常菜，做四道菜';
      await tester.enterText(field, raw);
      final button = find.text('离线搭配');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await waitForMenu(tester);
      expect(find.text('部分菜品没有价格'), findsNothing);
      expect(find.textContaining('缺价'), findsNothing);
      expect(find.textContaining('确认开饭时间'), findsOneWidget);
    },
  );
}
