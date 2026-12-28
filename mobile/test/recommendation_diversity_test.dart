import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zhiwei_kitchen/main.dart' show buildMenuProposalBody;
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';
import 'package:zhiwei_kitchen/wechef_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<Dish> published;
  setUpAll(() async {
    final dishes = readRecipeData(
      await File('assets/desktop/recipe_library.json').readAsString(),
      localization: await File(
        'assets/desktop/recipe_localizations.json',
      ).readAsString(),
    );
    installRecipeData(dishes, published: dishes);
    published = dishes;
  });

  group('库存食材识别与本地兜底多样性', () {
    test('parseInventoryFromText 从“冰箱里有”句子抽取食材并过滤动作词', () {
      expect(parseInventoryFromText('冰箱里有西红柿'), {'番茄'});
      final multiple = parseInventoryFromText('家里有西红柿、鸡蛋和豆腐，想做晚饭');
      expect(multiple, containsAll(<String>['番茄', '鸡蛋', '豆腐']));
      expect(multiple.any((item) => item.contains('想') || item.contains('做')), isFalse);
    });

    test('冰箱里有西红柿时本地兜底不会推荐一桌番茄菜', () {
      final request = '冰箱里有西红柿';
      final intent = const RequirementIntent(
        includeIngredients: ['西红柿'],
      );
      final brief = MealBrief(
        scene: '家常',
        people: 3,
        count: 4,
        serveAt: DateTime(2026, 12, 28, 12, 40),
        request: '午餐时段 $request',
        avoid: '',
        cooks: 3,
        burners: 2,
        hasWok: true,
        hasSteamer: true,
        hasRiceCooker: true,
        hasOven: false,
        hasMicrowave: true,
        inventory: {...parseInventoryFromText(request)},
        intent: intent,
      );
      final candidates = brief.candidates();
      final raw = chooseMenu(brief, candidates);
      final menu = enforceMainIngredientVariety(brief, raw, candidates);

      expect(menu, hasLength(4));
      final primaries = menu
          .map(primaryIngredientOf)
          .where((p) => p.isNotEmpty)
          .toList();
      expect(primaries.toSet().length, primaries.length);
      final usedMains = <String>{};
      for (final dish in menu) {
        final mains = mainIngredientsOf(dish).toSet();
        expect(usedMains.intersection(mains), isEmpty, reason: dish.name);
        usedMains.addAll(mains);
      }
      final tomatoDishes = menu
          .where((d) => d.name.contains('西红柿') || d.name.contains('番茄'))
          .length;
      expect(tomatoDishes, lessThanOrEqualTo(1), reason: menu.map((d) => d.name).join('、'));
    });

    test('enforceMainIngredientVariety 替换模型重复主料且保留锁定菜', () {
      final brief = MealBrief(
        scene: '家常',
        people: 3,
        count: 4,
        serveAt: DateTime(2026, 12, 28, 13),
        request: '',
        avoid: '',
        cooks: 3,
        burners: 2,
        hasWok: true,
        hasSteamer: true,
        hasRiceCooker: true,
      );
      final tomatoNamed = published
          .where((d) => d.name.contains('西红柿') || d.name.contains('番茄'))
          .take(4)
          .toList();
      if (tomatoNamed.length < 2) return;
      final locked = tomatoNamed.first;
      final proposed = [
        locked,
        for (final d in published)
          if (primaryIngredientOf(d) == primaryIngredientOf(locked) &&
              d.id != locked.id)
            d,
      ].take(3).toList();
      if (proposed.length < 2) return;
      final menu = enforceMainIngredientVariety(brief, proposed, published);
      expect(menu, hasLength(proposed.length));
      expect(menu, contains(locked));
    });
  });

  group('服务端全库推荐请求体', () {
    test('只传条件与锁定菜摘要，不上传本地排序候选或价格字段', () {
      final brief = MealBrief(
        scene: '家常',
        people: 3,
        count: 4,
        serveAt: DateTime(2026, 12, 28, 12, 41),
        request: '冰箱里有西红柿',
        avoid: '',
        cooks: 3,
        burners: 2,
        hasWok: true,
        hasSteamer: true,
        hasRiceCooker: true,
        inventory: parseInventoryFromText('冰箱里有西红柿'),
      );
      final body = buildMenuProposalBody(
        brief,
        brief.candidates(),
        fixedCount: null,
        now: DateTime(2026, 12, 28, 11, 23),
      );
      expect(body['mode'], 'catalog');
      expect(body.containsKey('candidates'), isFalse);
      final meal = body['meal'] as Map;
      expect(meal['people'], 3);
      expect(meal['budget_mode'], 'soft');
      expect(meal['inventory'], contains('番茄'));
      expect(meal.containsKey('resources'), isTrue);
      final encoded = jsonEncode(body);
      expect(encoded, isNot(contains('budget_cents')));
      expect(encoded, isNot(contains('total_cents')));
      expect(encoded, isNot(contains('price')));
    });
  });

  group('弹窗不透明背景', () {
    test('日/夜 dialogTheme 与 bottomSheetTheme 均为 100% 不透明', () {
      for (final brightness in [Brightness.light, Brightness.dark]) {
        final theme = buildWechefTheme(brightness);
        final dialogBg = theme.dialogTheme.backgroundColor;
        final sheetBg = theme.bottomSheetTheme.backgroundColor;
        expect(dialogBg, isNotNull);
        expect(dialogBg!.a, 1.0, reason: '$brightness dialog must be opaque');
        expect(sheetBg, isNotNull);
        expect(sheetBg!.a, 1.0, reason: '$brightness sheet must be opaque');
      }
    });

    testWidgets('AlertDialog 渲染背景 alpha 为 1', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildWechefTheme(Brightness.light),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => const AlertDialog(
                    title: Text('取消当前这一餐？'),
                    content: Text('取消后将清除本餐进度与倒计时'),
                  ),
                ),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      final material = tester.widget<Material>(
        find
            .ancestor(of: find.text('取消当前这一餐？'), matching: find.byType(Material))
            .first,
      );
      expect(material.color!.a, 1.0);
      expect(material.surfaceTintColor, Colors.transparent);
    });
  });
}
