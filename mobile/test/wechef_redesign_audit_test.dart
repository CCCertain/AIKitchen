import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zhiwei_kitchen/cooking_session.dart';
import 'package:zhiwei_kitchen/kitchen_hub.dart';
import 'package:zhiwei_kitchen/kitchen_store.dart';
import 'package:zhiwei_kitchen/main.dart' show MealRequestPage;
import 'package:zhiwei_kitchen/meal_calendar.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_cover.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';
import 'package:zhiwei_kitchen/serving_plan.dart' show minuteMs;
import 'package:zhiwei_kitchen/wechef_atmosphere.dart';
import 'package:zhiwei_kitchen/wechef_auth.dart';
import 'package:zhiwei_kitchen/wechef_brand.dart';
import 'package:zhiwei_kitchen/wechef_theme.dart';

Future<void> _loadAuditFonts() async {
  ByteData? readFontFile(String path) {
    final file = File(path);
    if (!file.existsSync()) return null;
    return ByteData.sublistView(file.readAsBytesSync());
  }

  final sansRegular =
      readFontFile('C:/Windows/Fonts/msyh.ttc') ??
      readFontFile('C:/Windows/Fonts/NotoSansSC-VF.ttf') ??
      readFontFile('C:/Windows/Fonts/simhei.ttf');
  final sansBold = readFontFile('C:/Windows/Fonts/msyhbd.ttc');
  final sansLight = readFontFile('C:/Windows/Fonts/msyhl.ttc');

  final serifFont =
      readFontFile('C:/Windows/Fonts/NotoSerifSC-VF.ttf') ??
      readFontFile('C:/Windows/Fonts/simsun.ttc') ??
      sansRegular;

  if (sansRegular != null) {
    // Override 'Ahem' and 'FlutterTest' so Material widgets (FilledButton,
    // OutlinedButton, AppBar, Chip, ListTile) never render tofu boxes in tests.
    for (final family in const [
      'Ahem',
      'FlutterTest',
      'Roboto',
      'sans-serif',
      'sans-serif-medium',
      'sans-serif-condensed',
      'monospace',
      'PingFang SC',
      'Noto Sans SC',
      '.SF Pro Text',
      '.SF Pro Display',
      '.AppleSystemUIFont',
    ]) {
      final loader = FontLoader(family)..addFont(Future.value(sansRegular));
      if (sansBold != null) {
        loader.addFont(Future.value(sansBold));
      }
      if (sansLight != null) {
        loader.addFont(Future.value(sansLight));
      }
      await loader.load();
    }
  }

  if (serifFont != null) {
    for (final family in const [
      'serif',
      'Georgia',
      'Noto Serif SC',
      'Songti SC',
    ]) {
      final loader = FontLoader(family)..addFont(Future.value(serifFont));
      await loader.load();
    }
  }

  ByteData? iconBytes;
  try {
    iconBytes = await rootBundle.load('fonts/MaterialIcons-Regular.otf');
  } catch (_) {}

  iconBytes ??= () {
    final flutterRoot = Platform.environment['FLUTTER_ROOT'];
    final candidates = <String>[
      if (flutterRoot != null && flutterRoot.isNotEmpty)
        '$flutterRoot/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
      'D:/develop/flutter/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
    ];
    for (final candidate in candidates) {
      final loaded = readFontFile(candidate);
      if (loaded != null) return loaded;
    }
    return null;
  }();

  if (iconBytes != null) {
    final iconFamily = Icons.home.fontFamily ?? 'MaterialIcons';
    final iconPackage = Icons.home.fontPackage;
    final families = <String>{
      'MaterialIcons',
      iconFamily,
      if (iconPackage != null) 'packages/$iconPackage/$iconFamily',
    };
    for (final family in families) {
      final iconLoader = FontLoader(family)..addFont(Future.value(iconBytes));
      await iconLoader.load();
    }
  }
}

void main() {
  test('Wechef brand spelling and day/night contextual copy facts', () {
    expect(appDisplayName, 'Wechef');

    // Morning + dark mode must STILL be morning, never evening
    final morningDark = WechefContextCopy.resolve(
      now: DateTime(2026, 12, 24, 9, 30),
      isNightTheme: true,
    );
    expect(morningDark.eyebrow, contains('上午'));
    expect(morningDark.headline, isNot(contains('晚上')));
    expect(morningDark.headline, isNot(contains('今晚')));

    // Morning actively selecting Lunch MUST NOT show breakfast greeting
    final morningLunch = WechefContextCopy.resolve(
      now: DateTime(2026, 12, 25, 9, 15),
      selectedSlot: MealSlot.lunch,
    );
    expect(morningLunch.headline, '午餐搭配');
    expect(morningLunch.suggestedSlot, MealSlot.lunch);
    expect(morningLunch.eyebrow, isNot(contains('早')));
    expect(morningLunch.headline, isNot(contains('早')));

    // Daytime actively planning dinner expresses afternoon + dinner
    final daytimeDinner = WechefContextCopy.resolve(
      now: DateTime(2026, 12, 24, 14, 15),
      selectedSlot: MealSlot.dinner,
    );
    expect(daytimeDinner.eyebrow, '午后 · 晚餐');
    expect(daytimeDinner.headline, '晚餐搭配');

    // Late night planning breakfast stays breakfast and explicitly says tomorrow
    final lateNightBreakfast = WechefContextCopy.resolve(
      now: DateTime(2026, 12, 24, 23, 20),
      selectedSlot: MealSlot.breakfast,
      isNightTheme: true,
    );
    expect(lateNightBreakfast.isTomorrow, isTrue);
    expect(lateNightBreakfast.suggestedSlot, MealSlot.breakfast);
    expect(lateNightBreakfast.headline, '早餐搭配');
    expect(lateNightBreakfast.eyebrow, contains('明天'));

    // Active cooking omits greeting & omits station count if null
    final cooking = WechefContextCopy.resolve(
      now: DateTime(2026, 12, 24, 9, 30),
      isCooking: true,
      activeTaskTitle: '右灶 · 番茄牛腩收汁',
      remainingMinutes: 12,
      activeStationsCount: null,
    );
    expect(cooking.eyebrow, '实时灶台进行中');
    expect(cooking.headline, '右灶 · 番茄牛腩收汁');

    // Welcome page 5 time-period labels
    expect(WechefAuthPage.periodLabelFor(DateTime(2026, 12, 25, 5, 0)), '清晨 早餐时段');
    expect(WechefAuthPage.periodLabelFor(DateTime(2026, 12, 25, 9, 59)), '清晨 早餐时段');
    expect(WechefAuthPage.periodLabelFor(DateTime(2026, 12, 25, 10, 0)), '午间 午餐时段');
    expect(WechefAuthPage.periodLabelFor(DateTime(2026, 12, 25, 13, 59)), '午间 午餐时段');
    expect(WechefAuthPage.periodLabelFor(DateTime(2026, 12, 25, 14, 0)), '下午茶时段');
    expect(WechefAuthPage.periodLabelFor(DateTime(2026, 12, 25, 15, 59)), '下午茶时段');
    expect(WechefAuthPage.periodLabelFor(DateTime(2026, 12, 25, 16, 0)), '傍晚 晚餐时段');
    expect(WechefAuthPage.periodLabelFor(DateTime(2026, 12, 25, 20, 30)), '傍晚 晚餐时段');
    expect(WechefAuthPage.periodLabelFor(DateTime(2026, 12, 25, 21, 0)), '深夜 夜宵时段');
    expect(WechefAuthPage.periodLabelFor(DateTime(2026, 12, 25, 4, 59)), '深夜 夜宵时段');
  });

  testWidgets(
    'Active cooking session shows resume hero on Home without overwrite',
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
      addTearDown(
        () => messenger.setMockMethodCallHandler(kitchenDevice, null),
      );

      tester.view.physicalSize = const Size(390 * 2, 844 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final now = DateTime(2026, 12, 25, 18, 20);
      final t0 = now.millisecondsSinceEpoch;
      await kitchen.put('active_meal', {
        'id': 'active-resume-test',
        'scene': '家常',
        'people': 2,
        'budget': 9000,
        'target': t0 + 30 * minuteMs,
        'request': '',
        'avoid': '',
        'cooks': 1,
        'burners': 1,
        'wok': true,
        'steamer': true,
        'rice_cooker': true,
        'dish_ids': ['rice', 'fish', 'egg'],
        'facts': {
          'rice-1': {
            'status': 'running',
            'start': t0 - 5 * minuteMs,
            'deadline': t0 + 12 * minuteMs,
            'lanes': ['电饭锅'],
          },
        },
        'events': <Object>[],
      });

      var arranged = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildWechefTheme(Brightness.light),
          home: KitchenHub(
            clock: () => now,
            onDesign: (_, _) {},
            onArrange: (_, _, _, {day}) => arranged = true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('home-active-meal-card')), findsOneWidget);
      expect(find.textContaining('继续本餐'), findsOneWidget);
      expect(arranged, isFalse);
      // Verify active_meal is NOT overwritten when tapping 自定义整桌排程
      await tester.ensureVisible(
        find.byKey(const ValueKey('home-custom-arrange-cta')),
      );
      await tester.tap(find.byKey(const ValueKey('home-custom-arrange-cta')));
      await tester.pumpAndSettle();
      expect(arranged, isTrue);
      expect(kitchen.object('active_meal')['id'], 'active-resume-test');
      await kitchen.put('active_meal', null);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Wechef original redesign renders cleanly across all key states', (
    tester,
  ) async {
    final prevDisableShadows = debugDisableShadows;
    debugDisableShadows = false;
    addTearDown(() => debugDisableShadows = prevDisableShadows);

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      kitchenDevice,
      (call) async => switch (call.method) {
        'write' || 'setAlarm' => true,
        _ => null,
      },
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(kitchenDevice, null),
    );

    final outPath =
        Platform.environment['WECHEF_AUDIT_OUT_DIR'] ??
        'C:/Users/Cerztain/.gemini/antigravity/brain/1dc3d649-e209-4fe0-888a-4a24b9afe6ad/scratch/audit_r1';
    final outDir = Directory(outPath);
    if (!outDir.existsSync()) outDir.createSync(recursive: true);

    addTearDown(() {
      wechefMood.setMode(WechefMoodMode.auto);
      wechefMood.setGlassStyle(WechefGlassStyle.soft);
      wechefMood.setReduceMotion(false);
    });

    await tester.runAsync(() async {
      await _loadAuditFonts();
      final legacy = await rootBundle.loadString(recipeDataAsset);
      final loc = await rootBundle.loadString(recipeLocalizationAsset);
      final covers = await rootBundle.loadString(recipeCoverAsset);
      installRecipeData(readRecipeData(legacy, localization: loc));
      installRecipeCovers(covers);
    });

    // Verify real finished covers for 白灼虾 & 米饭 (zero chopping/washing fallback)
    final shrimp = recipeById('htc_61ffbcb05ceb03ee31');
    final rice = recipeById('rice');
    expect(shrimp, isNotNull);
    expect(rice, isNotNull);
    expect(recipeCover(shrimp!).asset, contains('htc_61ffbcb05ceb03ee31'));
    expect(recipeCover(rice!).asset, contains('rice'));

    Future<void> snap(String name) async {
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final boundary =
            tester.renderObject(find.byType(RepaintBoundary).first)
                as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 2.0);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        if (bytes != null) {
          File('${outDir.path}/$name.png')
              .writeAsBytesSync(bytes.buffer.asUint8List());
        }
        image.dispose();
      });
    }

    tester.view.physicalSize = const Size(390 * 2, 844 * 2);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // 1. Locked Welcome Screen (Day, 09:15 -> 清晨 早餐时段)
    wechefMood.setMode(WechefMoodMode.day);
    await tester.pumpWidget(
      RepaintBoundary(
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildWechefTheme(Brightness.light),
          home: WechefAuthPage(
            onEntered: () {},
            clock: () => DateTime(2026, 12, 25, 9, 15),
          ),
        ),
      ),
    );
    expect(find.text('Wechef'), findsOneWidget);
    expect(find.text('We Are\nChef'), findsOneWidget);
    expect(find.text('清晨 早餐时段'), findsOneWidget);
    expect(find.text('09:15'), findsOneWidget);
    expect(find.text('开始备餐'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await snap('01_welcome_day');

    // 2. Locked Welcome Screen (Night, 21:30 -> 深夜 夜宵时段)
    wechefMood.setMode(WechefMoodMode.night);
    await tester.pumpWidget(
      RepaintBoundary(
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildWechefTheme(Brightness.dark),
          home: WechefAuthPage(
            key: const ValueKey('welcome-night-audit'),
            onEntered: () {},
            clock: () => DateTime(2026, 12, 25, 21, 30),
          ),
        ),
      ),
    );
    expect(find.text('Wechef'), findsOneWidget);
    expect(find.text('We Are\nChef'), findsOneWidget);
    expect(find.text('深夜 夜宵时段'), findsOneWidget);
    expect(find.text('21:30'), findsOneWidget);
    expect(find.text('开始备餐'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await snap('02_welcome_night');

    // 3. Home Empty Day (FIXED CLOCK 09:15 AM)
    final fixedClock = DateTime(2026, 12, 25, 9, 15);
    wechefMood.setMode(WechefMoodMode.day);
    await tester.pumpWidget(
      RepaintBoundary(
        child: ListenableBuilder(
          listenable: wechefMood,
          builder: (context, _) => MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildWechefTheme(Brightness.light),
            darkTheme: buildWechefTheme(Brightness.dark),
            themeMode: wechefMood.themeModeFor(fixedClock),
            home: KitchenHub(
              clock: () => fixedClock,
              onDesign: (_, _) {},
              onArrange: (_, _, _, {day}) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-custom-arrange-cta')), findsOneWidget);
    expect(find.text('自定义整桌排程'), findsOneWidget);
    expect(find.text('吃点什么呢'), findsOneWidget);
    expect(find.byKey(const ValueKey('home-rising-bubbles')), findsOneWidget);
    expect(find.text('还没选菜'), findsOneWidget);
    expect(find.text('快搭灵感'), findsNothing);
    expect(find.text('三菜演练'), findsNothing);
    expect(find.text('开饭时序预演'), findsNothing);
    expect(tester.takeException(), isNull);
    await snap('03_home_empty_day');

    // 4. Home Selected Table Day (select dishes via quick-pick chips -> real serving summary)
    await tester.tap(find.byKey(const ValueKey('home-quick-dish-0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-real-serve-time')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await snap('04_home_selected_table_day');

    // 5. Home Night Mode (morning time fact preserved!)
    await tester.tap(find.byKey(const ValueKey('wechef-mood-toggle')));
    await tester.pumpAndSettle();
    expect(find.textContaining('清晨'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await snap('05_home_night');

    // Switch back to Day for Pairing (FIXED CLOCK 09:15!)
    await tester.tap(find.byKey(const ValueKey('wechef-mood-toggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('搭配'));
    await tester.pumpAndSettle();

    // 7a. Pairing Breakfast (default at 09:15!)
    expect(find.byKey(const ValueKey('pairing-title-breakfast')), findsOneWidget);
    expect(find.text('早餐搭配'), findsOneWidget);
    expect(find.byKey(const ValueKey('pairing-cover-emblem-breakfast')), findsOneWidget);
    expect(find.byKey(const ValueKey('pairing-custom-cta-breakfast')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await snap('07a_pairing_breakfast');

    // 7b. Pairing Lunch (still 09:15! Must show 午餐搭配 + lunch emblem + zero breakfast greeting)
    await tester.tap(find.text('午餐'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pairing-title-lunch')), findsOneWidget);
    expect(find.text('午餐搭配'), findsOneWidget);
    expect(find.byKey(const ValueKey('pairing-cover-emblem-lunch')), findsOneWidget);
    expect(find.byKey(const ValueKey('pairing-custom-cta-lunch')), findsOneWidget);
    expect(find.text('清晨选菜开火'), findsNothing);
    expect(find.text('早餐搭配'), findsNothing);
    expect(tester.takeException(), isNull);
    await snap('07b_pairing_lunch');

    // 7c. Pairing Dinner (still 09:15! Must show 晚餐搭配 + dinner emblem)
    await tester.tap(find.text('晚餐'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pairing-title-dinner')), findsOneWidget);
    expect(find.text('晚餐搭配'), findsOneWidget);
    expect(find.byKey(const ValueKey('pairing-cover-emblem-dinner')), findsOneWidget);
    expect(find.byKey(const ValueKey('pairing-custom-cta-dinner')), findsOneWidget);
    expect(find.text('早餐搭配'), findsNothing);
    expect(find.text('午餐搭配'), findsNothing);
    expect(tester.takeException(), isNull);
    await snap('07c_pairing_dinner');

    // 9. Personal Kitchen Day (default + 3 burners auto-wok banner)
    await tester.tap(find.text('个性化厨房'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await snap('09_personal_kitchen_day');

    // Increase burners to 3 to verify auto-added wok banner & 3 burner chips
    final addBurner = find.byTooltip('增加灶口数量');
    await tester.ensureVisible(addBurner);
    await tester.tap(addBurner);
    await tester.pumpAndSettle();
    await tester.tap(addBurner);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('station-灶口 3')), findsOneWidget);
    expect(find.byKey(const ValueKey('auto-wok-banner')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await snap('09b_personal_kitchen_3burners_auto_wok');

    // 6. Home Narrow Screen 320x640 @ 1.3x
    tester.view.physicalSize = const Size(320 * 2, 640 * 2);
    await tester.pumpWidget(
      RepaintBoundary(
        child: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(1.3),
          ),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildWechefTheme(Brightness.light),
            home: KitchenHub(
              clock: () => DateTime(2026, 12, 25, 18, 10),
              onDesign: (_, _) {},
              onArrange: (_, _, _, {day}) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await snap('06_home_narrow_320_13x');

    // 8a-8d. Multi-Dish Flowing Glass Cooking (4-Dish Busy-Cook Scenario!)
    tester.view.physicalSize = const Size(390 * 2, 844 * 2);
    final cookClock = DateTime(2026, 12, 25, 18, 30);
    final t0 = cookClock.millisecondsSinceEpoch;
    Map<String, dynamic> fourDishData({bool doubleDue = false}) => {
      'id': doubleDue ? 'audit-4dish-due' : 'audit-4dish-live',
      'scene': '家常',
      'people': 3,
      'budget': 12000,
      'target': t0 + 30 * minuteMs,
      'request': '',
      'avoid': '',
      'cooks': 1,
      'burners': 1,
      'wok': true,
      'steamer': true,
      'rice_cooker': true,
      'dish_ids': ['rice', 'fish', 'broccoli', 'egg'],
      'facts': {
        'rice-0': {
          'status': 'done',
          'start': t0 - 4 * minuteMs,
          'end': t0 - 2 * minuteMs,
          'lanes': ['备餐人 1', '电饭锅'],
        },
        'rice-1': {
          'status': 'running',
          'start': t0 - 16 * minuteMs,
          'deadline': doubleDue ? t0 - 10 * 1000 : t0 + 12 * minuteMs,
          'lanes': ['电饭锅'],
        },
        'fish-0': {
          'status': 'done',
          'start': t0 - 14 * minuteMs,
          'end': t0 - 11 * minuteMs,
          'lanes': ['备餐人 1'],
        },
        'fish-1': {
          'status': 'done',
          'start': t0 - 11 * minuteMs,
          'end': t0 - 10 * minuteMs,
          'lanes': ['备餐人 1', '蒸锅'],
        },
        'fish-2': {
          'status': 'running',
          'start': t0 - 10 * minuteMs,
          'deadline': doubleDue ? t0 - 30 * 1000 : t0 + 2 * minuteMs,
          'lanes': ['灶口 1', '蒸锅'],
        },
        'egg-0': {
          'status': 'done',
          'start': t0 - 8 * minuteMs,
          'end': t0 - 5 * minuteMs,
          'lanes': ['备餐人 1'],
        },
      },
      'events': <Object>[],
    };

    // 8a. 4-Dish Flowing Glass Day
    await tester.pumpWidget(
      RepaintBoundary(
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildWechefTheme(Brightness.light),
          home: CookingPage(
            key: const ValueKey('audit-4dish-day'),
            data: fourDishData(),
            clock: () => cookClock,
            initialKitchenView: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('flowing-glass-surface')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await snap('08a_cooking_4dish_day');

    // 8b. 4-Dish Flowing Glass Night
    await tester.pumpWidget(
      RepaintBoundary(
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildWechefTheme(Brightness.dark),
          home: CookingPage(
            key: const ValueKey('audit-4dish-night'),
            data: fourDishData(),
            clock: () => cookClock,
            initialKitchenView: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await snap('08b_cooking_4dish_night');

    // 8c. 4-Dish Double-Due Day (focus broccoli-0 so non-hijacking banner + double due show)
    await tester.pumpWidget(
      RepaintBoundary(
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildWechefTheme(Brightness.light),
          home: CookingPage(
            key: const ValueKey('audit-4dish-double-due'),
            data: fourDishData(doubleDue: true),
            clock: () => cookClock,
            initialKitchenView: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('计时到，请检查状态，再延长或确认完成。'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await snap('08c_cooking_double_due_day');

    // 8d. 4-Dish Narrow 320x640 @ 1.3x
    tester.view.physicalSize = const Size(320 * 2, 640 * 2);
    await tester.pumpWidget(
      RepaintBoundary(
        child: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(1.3),
          ),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildWechefTheme(Brightness.light),
            home: CookingPage(
              key: const ValueKey('audit-4dish-narrow'),
              data: fourDishData(),
              clock: () => cookClock,
              initialKitchenView: false,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await snap('08d_cooking_narrow_320_13x');

    // 10. Meal Request Custom Arrangement Day -> Schedule Preview
    tester.view.physicalSize = const Size(390 * 2, 844 * 2);
    await tester.pumpWidget(
      RepaintBoundary(
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildWechefTheme(Brightness.light),
          home: const MealRequestPage(
            slot: MealSlot.dinner,
            forArrangement: true,
            initialDishes: ['egg', 'broccoli', 'rice'],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await snap('10_meal_request_custom');

    final planBtn = find.text('生成整桌计划');
    if (planBtn.evaluate().isNotEmpty) {
      await tester.ensureVisible(planBtn.first);
      await tester.tap(planBtn.first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await snap('10b_schedule_preview');
    }

    // 11. Redesigned Profile Day & Night + Profile Editor + Auth Register with Avatar
    final fixedEvening = DateTime(2026, 12, 25, 18, 0);
    wechefMood.setMode(WechefMoodMode.day);
    await tester.pumpWidget(
      RepaintBoundary(
        child: ListenableBuilder(
          listenable: wechefMood,
          builder: (_, _) => MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildWechefTheme(Brightness.light),
            darkTheme: buildWechefTheme(Brightness.dark),
            themeMode: wechefMood.themeModeFor(fixedEvening),
            home: KitchenHub(
              clock: () => fixedEvening,
              onDesign: (_, _) {},
              onArrange: (_, _, _, {day}) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('profile-cover-canvas')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-avatar')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-edit-btn')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await snap('11_profile_day');

    // Open profile editor, customize nickname/signature/cover/avatar and verify saved
    await tester.tap(find.byKey(const ValueKey('profile-edit-btn')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('profile-editor-nickname')),
      'CCertain',
    );
    await tester.enterText(
      find.byKey(const ValueKey('profile-editor-signature')),
      '三餐热气腾腾，慢慢把日常过成喜欢。',
    );
    await tester.tap(find.byKey(const ValueKey('avatar-preset-twilight')));
    await tester.tap(find.byKey(const ValueKey('cover-preset-supperTable')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('profile-editor-save')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('profile-editor-save')));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('profile-nickname')), findsOneWidget);
    expect(find.text('CCertain'), findsOneWidget);
    expect(find.text('三餐热气腾腾，慢慢把日常过成喜欢。'), findsOneWidget);
    await snap('11b_profile_custom_day');

    // Profile Night
    wechefMood.setMode(WechefMoodMode.night);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await snap('11c_profile_night');

    // 12. Auth Register Form with Avatar & Username setup
    wechefMood.setMode(WechefMoodMode.day);
    await tester.pumpWidget(
      RepaintBoundary(
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildWechefTheme(Brightness.light),
          home: WechefAuthPage(
            onEntered: () {},
            clock: () => DateTime(2026, 12, 25, 18, 0),
            initialShowAuthForm: true,
            initialRegister: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('auth-avatar-preview')), findsOneWidget);
    expect(find.byKey(const ValueKey('auth-nickname-field')), findsOneWidget);
    expect(find.byKey(const ValueKey('auth-signature-field')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await snap('12_auth_register_day');
  });

  testWidgets(
    'Pairing fixed clock 09:15 keeps distinct 3-meal identity, preserves per-slot edits and ignores theme toggle',
    (tester) async {
      addTearDown(() {
        wechefMood.setMode(WechefMoodMode.auto);
      });
      await tester.runAsync(() async {
        final legacy = await rootBundle.loadString(recipeDataAsset);
        final loc = await rootBundle.loadString(recipeLocalizationAsset);
        final covers = await rootBundle.loadString(recipeCoverAsset);
        installRecipeData(readRecipeData(legacy, localization: loc));
        installRecipeCovers(covers);
      });

      tester.view.physicalSize = const Size(390 * 2, 844 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final clock0915 = DateTime(2026, 12, 25, 9, 15);
      wechefMood.setMode(WechefMoodMode.day);

      await tester.pumpWidget(
        ListenableBuilder(
          listenable: wechefMood,
          builder: (context, _) => MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildWechefTheme(Brightness.light),
            darkTheme: buildWechefTheme(Brightness.dark),
            themeMode: wechefMood.themeModeFor(clock0915),
            home: KitchenHub(
              clock: () => clock0915,
              onDesign: (_, _) {},
              onArrange: (_, _, _, {day}) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('搭配'));
      await tester.pumpAndSettle();

      // Default at 09:15 -> Breakfast
      expect(find.byKey(const ValueKey('pairing-title-breakfast')), findsOneWidget);
      expect(find.text('早餐搭配'), findsOneWidget);
      expect(find.byKey(const ValueKey('pairing-cover-emblem-breakfast')), findsOneWidget);

      // Edit Breakfast: remove a dish (via delete icon) -> verify edit persists across slot switches
      final removeIcons = find.byIcon(Icons.close_rounded);
      final beforeCount = removeIcons.evaluate().length;
      if (beforeCount > 0) {
        await tester.ensureVisible(removeIcons.first);
        await tester.tap(removeIcons.first);
        await tester.pumpAndSettle();
        expect(find.text('恢复默认'), findsOneWidget);
      }

      // Switch to Lunch -> distinct title, emblem, zero breakfast greeting, unedited lunch menu!
      await tester.tap(find.text('午餐'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pairing-title-lunch')), findsOneWidget);
      expect(find.text('午餐搭配'), findsOneWidget);
      expect(find.byKey(const ValueKey('pairing-cover-emblem-lunch')), findsOneWidget);
      expect(find.text('恢复默认'), findsNothing);
      expect(find.text('早餐搭配'), findsNothing);

      // Toggle Day -> Night while on Lunch: MUST stay Lunch!
      await tester.tap(find.byKey(const ValueKey('wechef-mood-toggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pairing-title-lunch')), findsOneWidget);
      expect(find.text('午餐搭配'), findsOneWidget);

      // Switch to Dinner -> distinct title & emblem
      await tester.tap(find.text('晚餐'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pairing-title-dinner')), findsOneWidget);
      expect(find.text('晚餐搭配'), findsOneWidget);
      expect(find.byKey(const ValueKey('pairing-cover-emblem-dinner')), findsOneWidget);

      // Switch back to Breakfast -> edited state preserved!
      await tester.tap(find.text('早餐'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pairing-title-breakfast')), findsOneWidget);
      if (beforeCount > 0) {
        expect(find.text('恢复默认'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Liquid Glass 2.0 nav bar, segmented, switch, slider & glass styles',
    (tester) async {
      addTearDown(() {
        wechefMood.setMode(WechefMoodMode.auto);
        wechefMood.setGlassStyle(WechefGlassStyle.soft);
        wechefMood.setReduceMotion(false);
      });

      await tester.runAsync(() async {
        final legacy = await rootBundle.loadString(recipeDataAsset);
        final loc = await rootBundle.loadString(recipeLocalizationAsset);
        final covers = await rootBundle.loadString(recipeCoverAsset);
        installRecipeData(readRecipeData(legacy, localization: loc));
        installRecipeCovers(covers);
      });

      tester.view.physicalSize = const Size(390 * 2, 844 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      wechefMood.setMode(WechefMoodMode.day);
      wechefMood.setGlassStyle(WechefGlassStyle.soft);
      wechefMood.setReduceMotion(false);

      await tester.pumpWidget(
        ListenableBuilder(
          listenable: wechefMood,
          builder: (context, _) => MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildWechefTheme(Brightness.light),
            darkTheme: buildWechefTheme(Brightness.dark),
            themeMode: wechefMood.themeModeFor(DateTime(2026, 12, 24, 9, 30)),
            home: KitchenHub(
              clock: () => DateTime(2026, 12, 24, 9, 30),
              onDesign: (_, _) {},
              onArrange: (_, _, _, {day}) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> smoothDrag(Offset from, Offset to, {int steps = 8}) async {
        final gesture = await tester.startGesture(from);
        await tester.pump(const Duration(milliseconds: 16));
        for (var i = 1; i <= steps; i++) {
          final t = i / steps;
          await gesture.moveTo(Offset.lerp(from, to, t)!);
          await tester.pump(const Duration(milliseconds: 16));
        }
        await gesture.up();
        await tester.pumpAndSettle();
      }

      // 1. WcLiquidNavBar: continuous horizontal drag across all 4 tabs + direct taps
      final navFinder = find.byKey(const ValueKey('wechef-liquid-nav-track'));
      expect(navFinder, findsOneWidget);
      final navRect = tester.getRect(navFinder);
      final tabW = navRect.width / 4;
      Offset tabCenter(int index) =>
          Offset(navRect.left + tabW * (index + 0.5), navRect.center.dy);

      // Drag: 餐桌 (0) -> 搭配 (1)
      await smoothDrag(tabCenter(0), tabCenter(1));
      expect(find.byKey(const ValueKey('pairing-slot-segmented')), findsOneWidget);

      // 2. WcLiquidSegmented on Pairing: tap + continuous horizontal drag across 早餐/午餐/晚餐
      final slotFinder = find.byKey(const ValueKey('pairing-slot-segmented'));
      expect(find.text('早餐搭配'), findsOneWidget);
      await tester.tap(find.text('午餐'));
      await tester.pumpAndSettle();
      expect(find.text('午餐搭配'), findsOneWidget);

      final slotRect = tester.getRect(slotFinder);
      final slotSegW = slotRect.width / 3;
      await smoothDrag(
        Offset(slotRect.left + slotSegW * 1.5, slotRect.center.dy),
        Offset(slotRect.left + slotSegW * 2.5, slotRect.center.dy),
      );
      expect(find.text('晚餐搭配'), findsOneWidget);

      await smoothDrag(
        Offset(slotRect.left + slotSegW * 2.5, slotRect.center.dy),
        Offset(slotRect.left + slotSegW * 0.5, slotRect.center.dy),
      );
      expect(find.text('早餐搭配'), findsOneWidget);

      // Drag: 搭配 (1) -> 个性化厨房 (2)
      await smoothDrag(tabCenter(1), tabCenter(2));
      expect(find.text('个性化厨房'), findsWidgets);

      // Drag: 个性化厨房 (2) -> 我的 (3)
      await smoothDrag(tabCenter(2), tabCenter(3));
      expect(find.byKey(const ValueKey('profile-cover-canvas')), findsOneWidget);
      expect(find.byKey(const ValueKey('profile-avatar')), findsOneWidget);
      expect(find.byKey(const ValueKey('profile-edit-btn')), findsOneWidget);

      // Direct taps on every tab work cleanly
      await tester.tap(find.text('餐桌'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('home-custom-arrange-cta')), findsOneWidget);

      await tester.tap(find.text('搭配'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pairing-slot-segmented')), findsOneWidget);

      await tester.tap(find.text('个性化厨房'));
      await tester.pumpAndSettle();
      expect(find.text('个性化厨房'), findsWidgets);

      await tester.tap(find.text('我的'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('profile-cover-canvas')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('profile-glass-style-segmented')),
        220,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('profile-glass-style-segmented')),
        findsOneWidget,
      );

      // 3. WechefGlassStyle switcher (柔和 / 微光 / 晶莹) via tap & horizontal drag
      final styleFinder = find.byKey(
        const ValueKey('profile-glass-style-segmented'),
      );
      expect(styleFinder, findsOneWidget);
      expect(wechefMood.glassStyle, WechefGlassStyle.soft);

      await tester.tap(find.text('微光'));
      await tester.pumpAndSettle();
      expect(wechefMood.glassStyle, WechefGlassStyle.subtle);
      expect(tester.takeException(), isNull);

      final styleRect = tester.getRect(styleFinder);
      final styleSegW = styleRect.width / 3;
      await smoothDrag(
        Offset(styleRect.left + styleSegW * 1.5, styleRect.center.dy),
        Offset(styleRect.left + styleSegW * 2.5, styleRect.center.dy),
      );
      expect(wechefMood.glassStyle, WechefGlassStyle.crystal);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('柔和'));
      await tester.pumpAndSettle();
      expect(wechefMood.glassStyle, WechefGlassStyle.soft);
      expect(tester.takeException(), isNull);

      // 4. WcLiquidSlider: drag updates glassGloss cleanly
      final sliderFinder = find.byKey(
        const ValueKey('profile-glass-gloss-slider'),
      );
      await tester.ensureVisible(sliderFinder);
      await tester.pumpAndSettle();
      expect(sliderFinder, findsOneWidget);
      final sliderRect = tester.getRect(sliderFinder);
      final beforeGloss = wechefMood.glassGloss;
      await smoothDrag(
        Offset(sliderRect.left + 24, sliderRect.center.dy),
        Offset(sliderRect.right - 20, sliderRect.center.dy),
      );
      expect(wechefMood.glassGloss, greaterThan(beforeGloss));
      expect(tester.takeException(), isNull);

      // 5. WcLiquidSwitch: tap + horizontal drag toggle cleanly
      final switchTileFinder = find.byKey(
        const ValueKey('profile-reduce-motion-switch'),
      );
      await tester.ensureVisible(switchTileFinder);
      await tester.pumpAndSettle();
      final liquidSwitchFinder = find.descendant(
        of: switchTileFinder,
        matching: find.byType(WcLiquidSwitch),
      );
      expect(liquidSwitchFinder, findsOneWidget);
      expect(wechefMood.reduceMotion, isFalse);

      // Tap toggle false -> true
      await tester.tap(liquidSwitchFinder);
      await tester.pumpAndSettle();
      expect(wechefMood.reduceMotion, isTrue);

      // Drag left true -> false
      final swRect = tester.getRect(liquidSwitchFinder);
      await smoothDrag(
        Offset(swRect.right - 8, swRect.center.dy),
        Offset(swRect.left + 8, swRect.center.dy),
      );
      expect(wechefMood.reduceMotion, isFalse);

      // Drag right false -> true, then tap back to false
      await smoothDrag(
        Offset(swRect.left + 8, swRect.center.dy),
        Offset(swRect.right - 8, swRect.center.dy),
      );
      expect(wechefMood.reduceMotion, isTrue);

      await tester.tap(liquidSwitchFinder);
      await tester.pumpAndSettle();
      expect(wechefMood.reduceMotion, isFalse);
      expect(tester.takeException(), isNull);
    },
  );
}
