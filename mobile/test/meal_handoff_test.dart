import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zhiwei_kitchen/main.dart' show MealRequestPage;
import 'package:zhiwei_kitchen/kitchen_store.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';
import 'package:zhiwei_kitchen/cooking_session.dart';
import 'package:zhiwei_kitchen/table_cooking.dart';
import 'package:zhiwei_kitchen/kitchen_equipment.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    List<Dish> read(String sub) {
      String f(String a) =>
          File('assets/${sub}recipe_$a.json').readAsStringSync();
      return readRecipeData(f('library'), localization: f('localizations'));
    }

    installRecipeData(read(''), published: read('desktop/'));
  });
  test('Hand and equipment counts are independent of servings', () {
    expect(kitchenCounts('5人吃饭，三人可以下厨，2灶台可用，2炒锅可用'), (
      cooks: 3,
      burners: 2,
      woks: 2,
    ));
    expect(kitchenCounts('5人晚餐，两人一起做饭，两个灶口，两口炒锅'), (
      cooks: 2,
      burners: 2,
      woks: 2,
    ));
    expect(kitchenCounts('5人份，3道菜，20分钟后开饭'), (
      cooks: null,
      burners: null,
      woks: null,
    ));
    expect(kitchenCounts('0个灶口，0口炒锅，13人下厨'), (
      cooks: null,
      burners: 0,
      woks: 0,
    ));
  });

  testWidgets(
    'Five diners, three cooks: manual and text entry, previous meal and restore',
    (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        kitchenDevice,
        (c) async => switch (c.method) {
          'read' => '{}',
          'write' || 'setAlarm' => true,
          _ => null,
        },
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(kitchenDevice, null),
      );
      tester.view.physicalSize = const Size(480, 1700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final ids = [
        '宫保鸡丁',
        '酸辣土豆丝',
        '炒青菜',
        '紫菜蛋花汤',
        '电饭煲蒸米饭',
      ].map((s) => dishes.firstWhere((d) => d.name == s).id).toList();
      String? previous;
      for (final mode in ['explicit', 'description', 'single', 'restored']) {
        if (mode != 'restored') await kitchen.put('active_meal', null);
        await kitchen.put('crew_selected', null);
        await kitchen.put('crew_roster', const <Object>[]);
        await tester.pumpWidget(
          MaterialApp(
            home: MealRequestPage(forArrangement: true, initialDishes: ids),
          ),
        );
        await tester.pumpAndSettle();
        Future<void> tap(Finder f) async {
          expect(f, findsOneWidget);
          await tester.ensureVisible(f);
          await tester.pumpAndSettle();
          await tester.tap(f);
          await tester.pumpAndSettle();
        }

        await tester.enterText(
          find.byKey(const Key('meal-description')),
          mode == 'description' ? '5人吃饭，三人可以下厨，2个灶台，2口炒锅' : '5人吃饭',
        );
        await tester.pumpAndSettle();
        final single = mode == 'single';
        if (mode == 'explicit' || mode == 'restored') {
          await tap(find.byKey(const ValueKey('config-crew-row')));
          // 添加并选择两位协作者，组成 3 人备餐（我 + 小陈 + 妈妈）
          for (final name in ['小陈', '妈妈']) {
            await tap(find.byKey(const ValueKey('crew-add-member')));
            await tester.enterText(
              find.byKey(const ValueKey('crew-editor-name')),
              name,
            );
            await tester.pumpAndSettle();
            await tap(find.byKey(const ValueKey('crew-editor-save')));
          }
          await tap(find.byKey(const ValueKey('crew-confirm-save')));
          await tap(find.byKey(const ValueKey('config-equipment-row')));
          await tap(find.byKey(const ValueKey('equip-burners-plus')));
          await tap(find.byTooltip('增加炒锅数量'));
          await tap(find.byKey(const ValueKey('config-equipment-save')));
          // An edit to the request must not replace a manually adjusted field.
          await tester.enterText(
            find.byKey(const Key('meal-description')),
            '5人吃饭，1人下厨，1个灶台，1口炒锅',
          );
          await tester.pumpAndSettle();
        }
        if (!single) {
          expect(find.textContaining('2 个灶口 · 2 口炒锅'), findsOneWidget);
          expect(find.textContaining('3 人'), findsWidgets);
        }
        await tap(find.byKey(const ValueKey('meal-generate-plan-btn')));
        await tap(find.byKey(const ValueKey('menu-confirm-timing-btn')));
        expect(
          find.textContaining(single ? '单人多菜并行' : '三人协同'),
          findsWidgets,
        );
        await tap(find.text('查看做菜顺序'));
        await tap(find.text('开始实际计时'));
        expect(find.text('使用步骤列表'), findsNothing);
        if (mode == 'restored') {
          expect(find.text('还有一餐未结束'), findsOneWidget);
          expect(kitchen.object('active_meal')['id'], previous);
          await tap(find.text('暂存上一餐，开始新餐'));
          expect(kitchen.rows('saved_meals').single['id'], previous);
        }
        await tap(find.text('菜单与本餐设置'));
        final liveLabel = tester
            .widget<Text>(find.textContaining('人下厨'))
            .data!;
        expect(liveLabel, contains(single ? '1 人下厨' : '3 人下厨'));
        final data = tester.widget<CookingPage>(find.byType(CookingPage)).data;
        expect(data['people'], 5);
        expect(data['cooks'], single ? 1 : 3);
        expect(data['burners'], single ? 1 : 2);
        expect(data['tool_quantities']['wok'], single ? 1 : 2);
        if (single) previous = data['id'];
        if (mode == 'restored') expect(data['id'], isNot(previous));
        final graph = TableCooking.restore(data['task_graph']);
        final brief = MealBrief(
          scene: '家常',
          people: data['people'],
          count: 5,
          budgetCents: data['budget'] as int? ?? 0,
          serveAt: DateTime.fromMillisecondsSinceEpoch(data['target']),
          request: data['request'],
          avoid: '',
          cooks: data['cooks'],
          burners: data['burners'],
          hasWok: data['wok'],
          hasSteamer: data['steamer'],
          hasRiceCooker: data['rice_cooker'],
          toolQuantities: Map<String, int>.from(data['tool_quantities']),
        );
        final approved = readPreviewWindows(data['preview_windows']);
        expect(approved.length, graph.tasks.length);
        final result = remainingMeal(
          graph.tasks,
          tableResources(brief),
          data['facts'],
          data['created'],
          data['target'],
          dependencies: graph.dependencies,
          confirmed: approved,
        );
        final jobs = <String, int>{};
        for (final entry in result.windows.entries) {
          final slot = entry.value;
          expect(slot.lanes, approved[entry.key]!.lanes);
          expect(slot.start, approved[entry.key]!.start);
          for (final r in slot.lanes.where((l) => l.startsWith('备餐人'))) {
            jobs[r] = (jobs[r] ?? 0) + 1;
          }
        }
        expect(jobs.length, single ? 1 : 3, reason: mode);
        if (!single) {
          for (final resource in ['灶口 1', '灶口 2', '炒锅', '炒锅 2']) {
            expect(
              result.windows.values.any(
                (slot) => slot.lanes.contains(resource),
              ),
              isTrue,
            );
          }
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        if (mode == 'restored') {
          await tester.pumpWidget(
            const MaterialApp(
              home: Scaffold(body: SingleChildScrollView(child: SavedMeals())),
            ),
          );
          await tester.pumpAndSettle();
          await tap(find.text('暂存的餐次（1）'));
          await tap(find.text('恢复'));
          await tap(find.text('暂存并切换'));
          expect(
            tester.widget<CookingPage>(find.byType(CookingPage)).data['id'],
            previous,
          );
          expect(kitchen.rows('saved_meals').single['id'], data['id']);
          await tester.pumpWidget(const SizedBox.shrink());
        }
      }
    },
  );
}
