import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

final kitchen = KitchenStore();
const kitchenDevice = MethodChannel('zhiwei/kitchen');

class KitchenStore extends ChangeNotifier {
  Map<String, dynamic> _data = {};
  Future<void>? _load;
  bool _ready = false;
  int _pendingWrites = 0;
  Future<void> _writes = Future.value();

  Future<void> load() =>
      _ready ? SynchronousFuture<void>(null) : (_load ??= _read());

  Future<void> _read() async {
    try {
      final stored = await kitchenDevice.invokeMethod<String>('read');
      if (stored != null) _data = jsonDecode(stored) as Map<String, dynamic>;
      notifyListeners();
    } on MissingPluginException {
      // Host-side Flutter widget tests use an in-memory workspace.
    }
    _ready = true;
  }

  /// 重新从持久化通道加载（用于测试真实重启或切换存储）。
  @visibleForTesting
  Future<void> reloadForTest() async {
    if (_pendingWrites > 0) await _writes;
    _pendingWrites = 0;
    _writes = Future.value();
    _data = {};
    _ready = false;
    _load = null;
    await load();
  }

  Map<String, dynamic> object(String key) {
    final value = _data[key];
    return value is Map<String, dynamic> ? Map.of(value) : {};
  }

  List<Map<String, dynamic>> rows(String key) => ((_data[key] as List?) ?? [])
      .cast<Map<String, dynamic>>()
      .map(Map<String, dynamic>.of)
      .toList();

  Future<void> _mutate(void Function(Map<String, dynamic>) update) =>
      _mutateChecked<bool>((data) {
        update(data);
        return true;
      }).then((_) {});

  /// 在串行写入队列内执行「校验 + 条件更新」：
  /// 仅当 [update] 返回 true 时才落盘并通知监听者，避免并发写队列中旧操作覆盖新状态。
  Future<T> _mutateChecked<T>(
    T Function(Map<String, dynamic> data) update, {
    bool Function(T result)? shouldCommit,
  }) async {
    await load();
    Future<T> run() async {
      final next = Map<String, dynamic>.of(_data);
      final result = update(next);
      final commit = shouldCommit != null ? shouldCommit(result) : result == true;
      if (commit) {
        try {
          await kitchenDevice.invokeMethod<bool>('write', {
            'json': jsonEncode(next),
          });
        } on MissingPluginException {
          // Host-side Flutter widget tests use an in-memory workspace.
        }
        _data = next;
        notifyListeners();
      }
      return result;
    }

    final chained = _pendingWrites > 0;
    _pendingWrites++;
    final write = chained ? _writes.then((_) => run()) : run();
    _writes = write.then<void>(
      (_) => _pendingWrites--,
      onError: (Object _, StackTrace _) => _pendingWrites--,
    );
    return write;
  }

  /// 仅当队列执行时当前 `active_meal.id == expectedMealId` 才原子清除本餐。
  Future<bool> cancelActiveMealIfMatches(String expectedMealId) =>
      _mutateChecked<bool>((data) {
        final current = data['active_meal'];
        if (current is! Map || current['id'] != expectedMealId) {
          return false;
        }
        data.remove('active_meal');
        return true;
      });

  /// 仅当队列执行时当前没有活动餐次且 [guard] 仍有效，才原子恢复刚取消的餐次快照。
  Future<bool> restoreActiveMealIfEmpty(
    Map<String, dynamic> meal, {
    bool Function()? guard,
  }) => _mutateChecked<bool>((data) {
    final current = data['active_meal'];
    final empty = current == null || (current is Map && current.isEmpty);
    if (!empty) return false;
    if (guard != null && !guard()) return false;
    data['active_meal'] = Map<String, dynamic>.of(meal);
    return true;
  });

  bool _mayWriteMeal(Map<String, dynamic> data, String id, bool allowAdopt) {
    final current = data['active_meal'];
    if (current is Map && current['id'] == id) return true;
    final empty = current == null || (current is Map && current.isEmpty);
    if (!allowAdopt || !empty) return false;
    return !(data['cooked'] as List? ?? const []).any(
      (row) => row is Map && row['id'] == id,
    );
  }

  /// 仅当队列执行时当前活动餐次仍是 [expectedMealId]（或非绑定测试态允许首次接管）且 [guard] 有效，才原子更新进度。
  Future<bool> updateActiveMealIfMatches(
    String expectedMealId,
    Map<String, dynamic> updatedMeal, {
    bool allowAdopt = false,
    bool Function()? guard,
  }) => _mutateChecked<bool>((data) {
    if (!_mayWriteMeal(data, expectedMealId, allowAdopt)) return false;
    if (guard != null && !guard()) return false;
    data['active_meal'] = Map<String, dynamic>.of(updatedMeal);
    return true;
  });

  /// 仅当队列执行时当前活动餐次仍是 [expectedMealId]（或非绑定测试态允许接管）且 [guard] 有效，
  /// 才在同一次写入内记录完成历史并清空 `active_meal`。
  Future<bool> completeActiveMealIfMatches(
    String expectedMealId, {
    Map<String, dynamic>? cookedRow,
    bool allowAdopt = false,
    bool Function()? guard,
  }) => _mutateChecked<bool>((data) {
    if (!_mayWriteMeal(data, expectedMealId, allowAdopt)) return false;
    if (guard != null && !guard()) return false;
    if (cookedRow != null) {
      final existing = ((data['cooked'] as List?) ?? const [])
          .cast<Map<String, dynamic>>()
          .map(Map<String, dynamic>.of)
          .toList()
        ..removeWhere((item) => item['id'] == cookedRow['id']);
      data['cooked'] = [cookedRow, ...existing];
    }
    data.remove('active_meal');
    return true;
  });

  Future<void> put(String key, Object? value) => _mutate((data) {
    if (value == null) {
      data.remove(key);
    } else {
      data[key] = value;
    }
  });

  // Swap the entire meal in one write. A late dialog or write must never
  // replace progress saved while the user was choosing between meals.
  Future<void> switchMeal(
    Map<String, dynamic> expected,
    Map<String, dynamic> nextMeal, {
    bool restoring = false,
  }) => _mutate((data) {
    final current = data['active_meal'] ?? <String, dynamic>{};
    if (jsonEncode(current) != jsonEncode(expected)) {
      throw StateError('本餐进度已更新，请重新选择。');
    }
    final saved = rows('saved_meals');
    if (restoring &&
        !saved.any(
          (entry) =>
              entry['id'] == nextMeal['id'] &&
              jsonEncode(entry) == jsonEncode(nextMeal),
        )) {
      throw StateError('该记录已更新，请重新选择。');
    }
    if ((expected['facts'] as Map?)?.values.any(
          (fact) => fact is Map && fact['status'] == 'running',
        ) ==
        true) {
      throw StateError('上一餐仍在计时，请先处理正在进行的步骤。');
    }
    data['saved_meals'] = [
      if (expected.isNotEmpty) expected,
      for (final item in saved)
        if (item['id'] != nextMeal['id'] && item['id'] != expected['id']) item,
    ];
    data['active_meal'] = nextMeal;
  });

  Future<void> upsert(String key, Map<String, dynamic> row) => _mutate((data) {
    final updated = rows(key)..removeWhere((item) => item['id'] == row['id']);
    data[key] = [row, ...updated];
  });

  Future<void> remove(String key, String id) => _mutate((data) {
    data[key] = rows(key)..removeWhere((row) => row['id'] == id);
  });

  /// 在同一条写队列里验证帖子仍存在，避免发评论与删帖并发时留下孤立记录。
  Future<bool> addKitchenComment(
    Map<String, dynamic> comment, {
    required bool example,
  }) => _mutateChecked<bool>((data) {
    final id = comment['post_id'];
    if (!example && !rows('kitchen_posts').any((post) => post['id'] == id)) {
      return false;
    }
    final content = comment['content'];
    if (content is! String || content.trim().isEmpty) return false;
    final comments = rows('kitchen_comments');
    if (comments.any((row) => row['id'] == comment['id'])) return false;
    data['kitchen_comments'] = [...comments, comment];
    return true;
  });

  Future<bool> removeKitchenComment(String id, String accountKey) =>
      _mutateChecked<bool>((data) {
        final comments = rows('kitchen_comments');
        final count = comments.length;
        comments.removeWhere((row) =>
            row['id'] == id && row['author_key'] == accountKey);
        if (comments.length == count) return false;
        data['kitchen_comments'] = comments;
        return true;
      });

  Future<bool> removeKitchenPost(String id, String accountKey) =>
      _mutateChecked<bool>((data) {
        final posts = rows('kitchen_posts');
        final count = posts.length;
        posts.removeWhere((row) => row['id'] == id &&
            (row['author_key'] == null || row['author_key'] == accountKey));
        if (posts.length == count) return false;
        data['kitchen_posts'] = posts;
        data['kitchen_comments'] = rows('kitchen_comments')
          ..removeWhere((row) => row['post_id'] == id);
        return true;
      });

  Map<String, int> get recipePortionBases => {
    for (final row in rows('recipe_portion_bases'))
      if (row['id'] case final String id)
        if (row['people'] case final int people
            when people >= 1 && people <= 40)
          id: people,
  };

  Set<String> get favorites =>
      rows('favorites').map((row) => row['id'] as String).toSet();

  Set<String> get lessLiked =>
      rows('less_liked').map((row) => row['id'] as String).toSet();
}

String newKitchenId() => DateTime.now().microsecondsSinceEpoch.toString();

String dayLabel(String value) =>
    value.length >= 10 ? value.substring(0, 10) : value;
