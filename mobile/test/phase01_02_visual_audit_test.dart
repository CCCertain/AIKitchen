import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zhiwei_kitchen/crew_roster.dart';
import 'package:zhiwei_kitchen/kitchen_equipment.dart';
import 'package:zhiwei_kitchen/kitchen_hub.dart';
import 'package:zhiwei_kitchen/kitchen_store.dart';
import 'package:zhiwei_kitchen/main.dart' show MealRequestPage;
import 'package:zhiwei_kitchen/meal_config_pages.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/meal_timing_page.dart';
import 'package:zhiwei_kitchen/recipe_cover.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';
import 'package:zhiwei_kitchen/wechef_atmosphere.dart';
import 'package:zhiwei_kitchen/wechef_profile.dart';
import 'package:zhiwei_kitchen/wechef_theme.dart';

Future<void> _loadFonts() async {
  ByteData? readFontFile(String path) {
    final file = File(path);
    if (!file.existsSync()) return null;
    return ByteData.sublistView(file.readAsBytesSync());
  }

  final sansRegular =
      readFontFile('C:/Windows/Fonts/msyh.ttc') ??
      readFontFile('C:/Windows/Fonts/simhei.ttf');
  final sansBold = readFontFile('C:/Windows/Fonts/msyhbd.ttc');
  final sansLight = readFontFile('C:/Windows/Fonts/msyhl.ttc');
  final emojiFont = readFontFile('C:/Windows/Fonts/seguiemj.ttf');
  final serifFont = readFontFile('C:/Windows/Fonts/simsun.ttc') ?? sansRegular;

  if (sansRegular != null) {
    for (final family in const [
      'Ahem',
      'FlutterTest',
      'Roboto',
      'sans-serif',
      'PingFang SC',
      'Noto Sans SC',
      '.SF Pro Text',
      '.SF Pro Display',
      '.AppleSystemUIFont',
    ]) {
      final loader = FontLoader(family)..addFont(Future.value(sansRegular));
      if (sansBold != null) loader.addFont(Future.value(sansBold));
      if (sansLight != null) loader.addFont(Future.value(sansLight));
      if (emojiFont != null) loader.addFont(Future.value(emojiFont));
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
  final iconBytes = readFontFile(
    'D:/develop/flutter/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
  );
  if (iconBytes != null) {
    final iconFamily = Icons.home.fontFamily ?? 'MaterialIcons';
    final iconPackage = Icons.home.fontPackage;
    for (final family in <String>{
      'MaterialIcons',
      iconFamily,
      if (iconPackage != null) 'packages/$iconPackage/$iconFamily',
    }) {
      final loader = FontLoader(family)..addFont(Future.value(iconBytes));
      await loader.load();
    }
  }
}

Future<void> _snap(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String outDir,
  String filename,
) async {
  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    final boundary =
        boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2.0);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes != null) {
      final file = File('$outDir/$filename');
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(bytes.buffer.asUint8List());
    }
    image.dispose();
  });
}

void main() {
  final outDir = Platform.environment['WECHEF_SHOT_DIR'] ?? '';
  final shouldCapture = outDir.isNotEmpty;

  late List<Dish> desktopCatalog;

  setUpAll(() async {
    String read(String path) => File(path).readAsStringSync();
    final mobileCatalog = readRecipeData(
      read('assets/recipe_library.json'),
      localization: read('assets/recipe_localizations.json'),
    );
    desktopCatalog = readRecipeData(
      read('assets/desktop/recipe_library.json'),
      localization: read('assets/desktop/recipe_localizations.json'),
    );
    installRecipeData(mobileCatalog, published: desktopCatalog);
    installRecipeCovers(read('assets/recipe_covers.json'));
    if (shouldCapture) await _loadFonts();
  });

  tearDownAll(() => installRecipeData(const []));

  testWidgets(
    'Capture Day & Night visual audit screenshots for Phase 01 & Phase 02',
    (tester) async {
      if (!shouldCapture) return;

      var persisted = '{}';
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(kitchenDevice, (call) async {
            if (call.method == 'read') return persisted;
            if (call.method == 'write') {
              final args = call.arguments;
              if (args is Map && args['data'] is String) {
                persisted = args['data'] as String;
              }
              return true;
            }
            return true;
          });
      await kitchen.load();

      tester.view.physicalSize = const Size(780, 1688);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(() => wechefMood.setMode(WechefMoodMode.auto));

      final crew = const [
        CookMember(
          id: 'self',
          name: '小陈',
          isSelf: true,
          colorIndex: 0,
          skillTiers: {'stir_fry': '擅长'},
        ),
        CookMember(
          id: 'c_mama',
          name: '妈妈',
          colorIndex: 2,
          skillTiers: {'prep': '擅长', 'stir_fry': '擅长'},
        ),
        CookMember(
          id: 'c_wang',
          name: '小王',
          colorIndex: 4,
          skillTiers: {'prep': '擅长'},
        ),
      ];
      await CrewRoster.saveRoster(crew);
      await CrewRoster.saveSelectedIds(crew.map((m) => m.id).toList());

      final now = DateTime(2026, 12, 27, 17, 40);
      final sampleMenu = [
        for (final name in ['宫保鸡丁', '清蒸鲈鱼', '紫菜蛋花汤'])
          dishes.firstWhere((d) => d.name == name),
      ];
      final sampleIds = sampleMenu.map((d) => d.id).toList();

      for (final isNight in [false, true]) {
        final tag = isNight ? 'night' : 'day';
        wechefMood.setMode(isNight ? WechefMoodMode.night : WechefMoodMode.day);
        final theme = buildWechefTheme(
          isNight ? Brightness.dark : Brightness.light,
        );
        final key = GlobalKey();

        // 1. 首页（含进行中本餐取消按钮 + 统一「定制一桌菜」入口）
        await kitchen.put('active_meal', {
          'id': 'visual_active_01',
          'scene': '家常',
          'people': 3,
          'target': now.add(const Duration(minutes: 45)).millisecondsSinceEpoch,
          'request': '三菜一汤',
          'avoid': '',
          'cooks': 2,
          'burners': 2,
          'wok': true,
          'steamer': true,
          'rice_cooker': true,
          'dish_ids': sampleIds,
          'cook_names': {'1': '小陈', '2': '妈妈'},
          'facts': {
            '${sampleIds.first}:cook': {
              'status': 'running',
              'start': now.millisecondsSinceEpoch - 120000,
              'deadline': now.millisecondsSinceEpoch + 240000,
              'lanes': ['灶口 1', '炒锅', '备餐人 1'],
            },
          },
          'created': now.millisecondsSinceEpoch - 120000,
          'events': const <Object>[],
        });
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: theme,
              home: KitchenHub(
                clock: () => now,
                onDesign: (_, _) {},
                onArrange: (_, _, _, {day, people}) {},
              ),
            ),
          ),
        );
        await _snap(tester, key, outDir, '01_home_$tag.png');

        // 2. 需求输入一级页面
        await kitchen.put('active_meal', null);
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: theme,
              home: MealRequestPage(
                forArrangement: true,
                initialDishes: sampleIds.take(2).toList(),
              ),
            ),
          ),
        );
        await _snap(tester, key, outDir, '02_meal_request_$tag.png');

        // 3. 常用备餐人管理页
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: theme,
              home: const CrewManagementPage(
                initialSelectedIds: ['self', 'c_mama', 'c_wang'],
              ),
            ),
          ),
        );
        await _snap(tester, key, outDir, '03_crew_management_$tag.png');

        // 4. 开饭安排页（日间展示「现在开始」，夜间展示「预约开饭」倒推）
        final brief = MealBrief(
          scene: '家常',
          people: 3,
          count: sampleMenu.length,
          request: isNight ? '晚上七点开饭' : '',
          avoid: '',
          serveAt: isNight
              ? DateTime(2026, 12, 27, 19, 0)
              : now.add(const Duration(minutes: 60)),
          cooks: 3,
          burners: 2,
          hasWok: true,
          hasSteamer: true,
          hasRiceCooker: true,
          toolQuantities: const {'wok': 2, 'steamer': 1, 'rice_cooker': 1},
        );
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: theme,
              home: MealTimingPage(
                brief: brief,
                candidates: brief.candidates(),
                menu: sampleMenu,
                crew: crew,
                equipment: const KitchenEquipment(
                  cooks: 3,
                  burners: 2,
                  wokCount: 2,
                ),
                initialScheduled: isNight,
                detectedServeAt: isNight ? DateTime(2026, 12, 27, 19, 0) : null,
                clock: () => now,
                onOpenTimeline: (
                  _, {
                  required plan,
                  required brief,
                  required menu,
                  required portionFactors,
                  required prepared,
                  required preparedAt,
                  required cookNames,
                  required cookMembers,
                  initialStep,
                }) {},
              ),
            ),
          ),
        );
        await _snap(tester, key, outDir, '04_meal_timing_$tag.png');

        // 5. 「我的」个人主页（日间：未设置占位「添加个性签名」；夜间：自定义多行 Emoji 签名）
        WechefProfile.resetCache();
        await WechefProfile.savedForAccount(
          isNight ? 'night@wechef.app' : 'day@wechef.app',
          accountLabel: isNight ? 'night@wechef.app' : 'day@wechef.app',
        ).copyWith(
          nickname: isNight ? '小陈厨师' : '微厨主理人',
          signature: isNight ? '慢火细熬烟火气 🍲\n今晚给家人做三菜一汤' : '',
        ).save();
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: theme,
              home: KitchenHub(
                clock: () => now,
                onDesign: (_, _) {},
                onArrange: (_, _, _, {day, people}) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('我的'));
        await _snap(tester, key, outDir, '05_profile_signature_$tag.png');

        // 6. 「我的」下滑展示设置区（验证「显示与动效」已整项移除且视觉连贯）
        await tester.drag(find.byType(Scrollable).last, const Offset(0, -320));
        await _snap(tester, key, outDir, '06_profile_settings_$tag.png');
      }
    },
  );
}
