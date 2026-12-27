import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zhiwei_kitchen/kitchen_store.dart';
import 'package:zhiwei_kitchen/kitchen_topics.dart';
import 'package:zhiwei_kitchen/wechef_profile.dart';
import 'package:zhiwei_kitchen/wechef_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  String disk = '{}';
  final deleted = <String>[];
  final share = <Map>[];
  final picked = <String>[];
  bool error = false;
  final photos = [
    'assets/recipe-egg.jpg',
    'assets/supper-table.jpg',
  ].map((p) => File(p).absolute.path).toList();
  setUp(() async {
    disk = '{}';
    WechefProfile.resetCache();
    deleted.clear();
    share.clear();
    picked.clear();
    error = false;
    messenger.setMockMethodCallHandler(kitchenDevice, (call) async {
      switch (call.method) {
        case 'read':
          return disk;
        case 'write':
          if (error) throw PlatformException(code: 'DISK');
          disk = call.arguments['json'] as String;
          return true;
        case 'photo':
          return picked.isEmpty ? null : picked.removeAt(0);
        case 'deletePhoto':
          deleted.add(call.arguments['path'] as String);
          return true;
        case 'sharePost':
          share.add(call.arguments as Map);
          return null;
        default:
          throw StateError(call.method);
      }
    });
    await kitchen.reloadForTest();
  });
  tearDown(() => messenger.setMockMethodCallHandler(kitchenDevice, null));
  Finder key(String k) => find.byKey(ValueKey(k));
  Future<void> show(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildWechefTheme(Brightness.dark),
        home: const Scaffold(body: KitchenTopicsPage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('本机多图发布、左右翻页、用户主动分享、评论重启保留与级联删除', (tester) async {
    picked.addAll(photos);
    await show(tester);
    await tap(tester, key('topics-compose'));
    await tester.enterText(key('post-title'), '周末小炒');
    await tester.enterText(key('post-content'), '两盘菜同时出锅');
    for (final _ in photos) {
      await tap(tester, key('post-add-photo'));
    }
    await tap(tester, key('post-publish'));
    expect(deleted, isEmpty);
    expect(share, isEmpty);
    final post = kitchen.rows('kitchen_posts').single;
    expect(post['path'], photos.first);
    expect(post['paths'], photos);
    final id = post['id'];
    await tap(tester, key('photo-$id-0'));
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.fling(key('topic-gallery'), const Offset(-300, 0), 1150);
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('分享动态'));
    expect(share.single['paths'], photos);
    expect(share.single.containsKey('author_key'), false);
    await tap(tester, key('comments-$id'));
    await tester.enterText(key('comment-text'), '   ');
    expect(tester.widget<FilledButton>(key('comment-send')).onPressed, isNull);
    tester.view.viewInsets = const FakeViewPadding(bottom: 298);
    addTearDown(tester.view.resetViewInsets);
    await tester.enterText(key('comment-text'), '  刚好赶上了！ ');
    await tester.pumpAndSettle();
    expect(
      tester.getBottomRight(key('comment-send')).dy,
      lessThanOrEqualTo(502),
    );
    await tap(tester, key('comment-send'));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await kitchen.reloadForTest();
    await tester.pumpAndSettle();
    expect(kitchen.rows('kitchen_comments').single['content'], '刚好赶上了！');
    expect(find.text('刚好赶上了！'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('删除动态'));
    await tap(tester, find.text('删除'));
    expect(kitchen.rows('kitchen_posts'), isEmpty);
    expect(kitchen.rows('kitchen_comments'), isEmpty);
    expect(deleted, photos);
    expect(tester.takeException(), isNull);
  });

  testWidgets('旧版单图可以预览，账号不能删除别人的评论，作者可删除', (tester) async {
    disk = jsonEncode({
      'kitchen_posts': [
        {
          'id': 'old',
          'title': '旧帖',
          'content': '一张图',
          'path': photos.first,
          'date': '2026-12-26',
        },
      ],
    });
    await kitchen.reloadForTest();
    await show(tester);
    await tap(tester, key('photo-old-0'));
    expect(find.text('1 / 1'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(tester, key('comments-old'));
    await tester.enterText(key('comment-text'), '真好吃');
    await tap(tester, key('comment-send'));
    final comment = kitchen.rows('kitchen_comments').single;
    expect(
      await kitchen.removeKitchenComment(comment['id'] as String, 'acct:other'),
      false,
    );
    final other = WechefProfile.savedForAccount('other', accountLabel: 'other');
    await other.save();
    await tester.pumpAndSettle();
    expect(find.byTooltip('删除评论'), findsNothing);
    await WechefProfile.signOut();
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('删除评论'));
    await tap(tester, find.text('删除'));
    expect(kitchen.rows('kitchen_comments'), isEmpty);
    expect(kitchen.rows('kitchen_posts'), hasLength(1));
  });

  testWidgets('示例评论保存失败不丢草稿，重试仅一条，其他话题不串帖', (tester) async {
    await show(tester);
    await tap(tester, key('comments-example:one-wok'));
    await tester.enterText(key('comment-text'), '只用一口锅');
    error = true;
    await tap(tester, key('comment-send'));
    expect(kitchen.rows('kitchen_comments'), isEmpty);
    expect(find.text('只用一口锅'), findsOneWidget);
    error = false;
    await tap(tester, key('comment-send'));
    await kitchen.reloadForTest();
    expect(
      kitchen.rows('kitchen_comments').single['post_id'],
      'example:one-wok',
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(tester, key('comments-example:family'));
    expect(find.text('只用一口锅'), findsNothing);
  });

  testWidgets('删草稿配图、发布失败再退出均回收未发布的本机副本', (tester) async {
    picked.addAll(photos);
    await show(tester);
    await tap(tester, key('topics-compose'));
    await tester.enterText(key('post-title'), '我的一餐');
    await tester.enterText(key('post-content'), '今天的菜单');
    for (final _ in photos) {
      await tap(tester, key('post-add-photo'));
    }
    await tap(tester, find.byTooltip('移除第 1 张照片'));
    expect(deleted, [photos.first]);
    error = true;
    await tap(tester, key('post-publish'));
    expect(kitchen.rows('kitchen_posts'), isEmpty);
    expect(key('photo-draft-0'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(deleted, photos);
  });

  test('串行检查归属与存在性，删帖后迟到评论不复活动态', () async {
    await kitchen.upsert('kitchen_posts', {
      'id': 'a',
      'author_key': 'acct:first',
    });
    expect(await kitchen.removeKitchenPost('a', 'guest'), isFalse);
    final remove = kitchen.removeKitchenPost('a', 'acct:first');
    final add = kitchen.addKitchenComment({
      'id': 'c',
      'post_id': 'a',
      'content': '迟到',
    }, example: false);
    expect(await remove, isTrue);
    expect(await add, isFalse);
    expect(kitchen.rows('kitchen_posts'), isEmpty);
    expect(kitchen.rows('kitchen_comments'), isEmpty);
  });
}
