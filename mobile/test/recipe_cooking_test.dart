import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zhiwei_kitchen/kitchen_notes.dart';
import 'package:zhiwei_kitchen/kitchen_store.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_cooking.dart';
import 'package:zhiwei_kitchen/recipe_cooking_steps.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';
import 'package:zhiwei_kitchen/recipe_guides.dart';

void main() {
  late Dish kungPao;
  setUpAll(() {
    kungPao = readRecipeData(File(recipeDataAsset).readAsStringSync())
        .singleWhere((dish) => dish.id == 'kung_pao');
  });

  test('Only a clear source interval is promoted to a countdown', () {
    expect(recipeReminderSeconds('冷藏 10 分钟'), 600);
    expect(recipeReminderSeconds('煮十五分钟'), 900);
    expect(recipeReminderSeconds('翻炒半分钟'), 30);
    expect(recipeReminderSeconds('Bake at 350 °F for 15–18 minutes.'), 900);
    expect(recipeReminderSeconds('Cook 1 hour, then rest 20 minutes.'), isNull);
    expect(recipeReminderSeconds('Cook 20 minutes per pound.'), isNull);
    expect(recipeReminderSeconds('切成 2 厘米的丁，炒至上色。'), isNull);
    expect(recipeReminderSeconds('煮一小时三十分钟。'), isNull);
  });

  test(
    'Curated steps follow the order of preparation, seasoning and finish',
    () {
      final steps = recipeCookingSteps(kungPao, 4, 2);
      expect(steps.first.reminderSeconds, 600);
      expect(steps[1].title, contains('切黄瓜'));
      expect(steps[2].detail, contains('30 毫升 生抽'));
      expect(steps[3].detail, contains('74 摄氏度'));
      expect(steps.last.title, contains('再加花生'));
    },
  );

  test('All packaged recipes have complete follow-along steps', () {
    installRecipeData(
      readRecipeData(
        File(recipeDataAsset).readAsStringSync(),
        localization: File(recipeLocalizationAsset).readAsStringSync(),
      ),
    );
    expect(dishes, hasLength(3592));
    final rice = dishes.singleWhere((dish) => dish.id == 'rice');
    final riceSteps = recipeCookingSteps(rice, 2, 4);
    expect(riceSteps.first.title, '备好食材');
    expect(riceSteps[1].detail, contains('淘洗'));

    for (final dish in dishes) {
      final source =
          dish.profile?.directions.length ??
          recipeGuides[dish.id]?.steps.length ??
          0;
      final base = dish.profile == null ? 4 : dish.profile!.servings;
      final steps = recipeCookingSteps(dish, 2, base);
      expect(steps.length, greaterThanOrEqualTo(source), reason: dish.id);
      expect(steps, isNotEmpty, reason: dish.id);
      for (final step in steps) {
        expect(step.detail.trim(), isNotEmpty, reason: dish.id);
        expect(step.title.trim(), isNotEmpty, reason: dish.id);
        if (step.image case final frame?) {
          expect(
            File('assets/recipe_steps/${dish.id}-$frame.jpg').existsSync(),
            isTrue,
            reason: dish.id,
          );
        }
        expect(step.detail, isNot(contains('{{')), reason: dish.id);
        if (dish.profile?.originalName != null) {
          expect(step.original, isNotEmpty, reason: dish.id);
        }
      }
    }
  });

  test('Splits a regular recipe into ordered actions with source timers', () {
    final sample = _sampleRecipe(
      '切葱和青菜，然后把生抽与醋拌匀。热锅放油，接着下锅翻炒 20 秒。'
      '直到菜叶软下来。最后加入盐调味。装盘。',
    );
    final guide = recipeCookingSteps(sample, 2, 2);
    expect(guide.map((step) => step.title), [
      '切配食材',
      '拌匀或调汁',
      '炒锅烹调',
      '炒锅烹调',
      '加入调料',
      '装盘上桌',
    ]);
    expect(guide[3].detail, contains('直到菜叶软下来'));
    expect(guide[3].reminderSeconds, 20);
    expect(guide[2].reminderSeconds, isNull);
  });

  test('A localized step only inherits a timer supported by its source', () {
    final sample = _sampleRecipe(
      'Cut the vegetables. Then fry for 10–12 minutes.',
      translated: '切蔬菜。然后翻炒 10–12 分钟。',
    );
    final guide = recipeCookingSteps(sample, 2, 2);
    expect(guide.map((step) => step.reminderSeconds), [null, 600]);
    expect(guide.last.original, contains('10–12 minutes'));
    final mismatch = _sampleRecipe(
      'Cut the vegetables. Then fry for 10 minutes.',
      translated: '切蔬菜。然后翻炒 20 分钟。',
    );
    expect(recipeCookingSteps(mismatch, 2, 2).last.reminderSeconds, isNull);
    final singleMismatch = _sampleRecipe(
      'Fry for 10 minutes.',
      translated: '翻炒 20 分钟。',
    );
    expect(
      recipeCookingSteps(singleMismatch, 2, 2).single.reminderSeconds,
      isNull,
    );
  });

  testWidgets(
    'Opens the scaled recipe and restores the step and countdown after exit',
    (tester) async {
      final messages = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(kitchenDevice, (call) async {
        messages.add(call);
        return switch (call.method) {
          'write' || 'setAlarm' => true,
          _ => null,
        };
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(kitchenDevice, null),
      );
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => openRecipe(context, kungPao, 2),
                child: const Text('打开菜谱'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开菜谱'));
      await tester.pumpAndSettle();
      expect(find.text('主要食材'), findsOneWidget);
      await tester.tap(find.byTooltip('增加份量'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('开始跟做'));
      await tester.pumpAndSettle();
      expect(find.textContaining('3 人份 · 第 1'), findsOneWidget);
      expect(find.textContaining('7.5 毫升 生抽'), findsOneWidget);
      expect(find.text('开始计时 10:00'), findsOneWidget);

      var now = DateTime(2026, 11, 29, 19);
      Widget page(int key) => MaterialApp(
        key: ValueKey(key),
        home: RecipeCookingPage(
          dish: kungPao,
          people: 2,
          sourcePeople: 2,
          clock: () => now,
          draft: recipeCookingDraft(kungPao.id),
        ),
      );
      await tester.pumpWidget(page(1));
      await tester.tap(find.text('开始计时 10:00'));
      await tester.pumpAndSettle();
      final alarm = messages.singleWhere((call) => call.method == 'setAlarm');
      expect(alarm.arguments['key'], 'single-recipe:kung_pao');
      expect(
        alarm.arguments['when'],
        now.add(const Duration(minutes: 10)).millisecondsSinceEpoch,
      );
      await tester.tap(find.text('这步完成，下一步'));
      await tester.pumpAndSettle();
      expect(find.text('切黄瓜、胡萝卜和香料'), findsOneWidget);
      now = now.add(const Duration(seconds: 20));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('09:40'), findsOneWidget);
      await tester.tap(find.text('暂停计时'));
      await tester.pumpAndSettle();
      expect(
        messages.where((call) => call.method == 'cancelAlarm'),
        isNotEmpty,
      );
      now = now.add(const Duration(minutes: 4));
      await tester.pumpWidget(page(2));
      await tester.pumpAndSettle();
      expect(find.text('09:40'), findsOneWidget);
      expect(find.text('切黄瓜、胡萝卜和香料'), findsOneWidget);
      await tester.tap(find.text('继续计时'));
      await tester.pumpAndSettle();
      now = now.add(const Duration(minutes: 10));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('00:00'), findsOneWidget);
      expect(find.text('时间到了，请检查实际状态。'), findsOneWidget);
      expect(find.text('切黄瓜、胡萝卜和香料'), findsOneWidget);
      await tester.tap(find.text('清除提醒'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('自定计时'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).last, '5');
      await tester.tap(find.text('开始计时'));
      await tester.pumpAndSettle();
      expect(find.text('00:05'), findsOneWidget);
    },
  );
}

Dish _sampleRecipe(String detail, {String? translated}) => Dish(
  'test_only',
  '测试菜谱',
  '蔬菜',
  0,
  const [],
  const [],
  const [],
  profile: RecipeProfile(
    '测试',
    Uri.parse('https://en.wikibooks.org/'),
    '',
    2,
    const [],
    [
      (
        title: '步骤',
        detail: detail,
        minutes: 99,
        needs: const ['cook'],
        image: null,
      ),
    ],
    originalName: translated == null ? null : 'Sample',
    translatedSteps: translated == null ? const [] : [translated],
  ),
);
