import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

final kitchen = KitchenStore();
const kitchenDevice = MethodChannel('zhiwei/kitchen');

class KitchenStore extends ChangeNotifier {
  Map<String, dynamic> _data = {};
  Future<void>? _load;
  bool _ready = false;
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

  Map<String, dynamic> object(String key) {
    final value = _data[key];
    return value is Map<String, dynamic> ? Map.of(value) : {};
  }

  List<Map<String, dynamic>> rows(String key) => ((_data[key] as List?) ?? [])
      .cast<Map<String, dynamic>>()
      .map(Map<String, dynamic>.of)
      .toList();

  Future<void> _mutate(void Function(Map<String, dynamic>) update) async {
    await load();
    final write = _writes.then((_) async {
      final next = Map<String, dynamic>.of(_data);
      update(next);
      try {
        await kitchenDevice.invokeMethod<bool>('write', {
          'json': jsonEncode(next),
        });
      } on MissingPluginException {
        // Host-side Flutter widget tests use an in-memory workspace.
      }
      _data = next;
      notifyListeners();
    });
    _writes = write.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    await write;
  }

  Future<void> put(String key, Object? value) => _mutate((data) {
    if (value == null) {
      data.remove(key);
    } else {
      data[key] = value;
    }
  });

  Future<void> upsert(String key, Map<String, dynamic> row) => _mutate((data) {
    final updated = rows(key)..removeWhere((item) => item['id'] == row['id']);
    data[key] = [row, ...updated];
  });

  Future<void> remove(String key, String id) => _mutate((data) {
    data[key] = rows(key)..removeWhere((row) => row['id'] == id);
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
