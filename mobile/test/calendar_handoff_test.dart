import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zhiwei_kitchen/main.dart' show MealRequestPage;
import 'package:zhiwei_kitchen/kitchen_store.dart';
import 'package:zhiwei_kitchen/meal_calendar.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';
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
  testWidgets(
    'Calendar restores diners, tools and skills through a menu change',
    (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        kitchenDevice,
        (call) async => switch (call.method) {
          'read' => '{}',
          'write' || 'setAlarm' => true,
          _ => null,
        },
      );
      addTearDown(() {
        messenger.setMockMethodCallHandler(kitchenDevice, null);
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      tester.view.physicalSize = const Size(480, 1700);
      tester.view.devicePixelRatio = 1;
      const equipment = KitchenEquipment(
        cooks: 3,
        burners: 2,
        wokCount: 2,
        cookTiers: {
          '备餐人 2': {'prep': '擅长'},
        },
      );
      final names = ['宫保鸡丁', '酸辣土豆丝', '炒青菜', '紫菜蛋花汤', '电饭煲蒸米饭'];
      final ids = [
        for (final name in names) dishes.singleWhere((d) => d.name == name).id,
      ];
      Future<void> tap(String text) async {
        final button = find.text(text);
        expect(button, findsOneWidget, reason: text);
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => addToMealCalendar(
                  context,
                  ids,
                  people: 5,
                  equipment: equipment.toJson(),
                ),
                child: const Text('加入膳食计划'),
              ),
            ),
          ),
        ),
      );
      await tap('加入膳食计划');
      await tap('确定');
      await tap('晚餐');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        MaterialApp(
          home: MealCalendarPage(
            onArrange: (context, selected, slot, {day, people}) {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => MealRequestPage(
                    forArrangement: true,
                    initialDishes: selected,
                    slot: slot,
                    day: day,
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tap('安排这餐');
      expect(find.textContaining('2 个灶口 · 2 口炒锅'), findsOneWidget);
      expect(find.textContaining('3 人'), findsWidgets);
      for (final label in [
        '生成整桌方案',
        '确认开饭时间',
        '查看做菜顺序',
        '开始实际计时',
      ]) {
        await tap(label);
      }
      expect(find.text('使用步骤列表'), findsNothing);
      final data = kitchen.object('active_meal');
      expect(data['people'], 5);
      expect(data['cooks'], 3);
      expect(data['burners'], 2);
      expect(data['tool_quantities']['wok'], 2);
      expect(data['cook_skills'], equipment.cookSkills);
      await tap('菜单与本餐设置');
      await tap('换未开始的菜');
      await tap('宫保鸡丁');
      await tap('水煮牛肉');
      final revised = kitchen.object('active_meal');
      expect(revised['dish_ids'], isNot(contains(ids.first)));
      expect(revised['cook_skills'], equipment.cookSkills);
      expect(revised.containsKey('preview_windows'), isFalse);
      expect(calendarMeal(DateTime.now(), MealSlot.dinner)['dish_ids'], ids);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
