import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zhiwei_kitchen/main.dart';

void main() {
  test('旧版会清洗的32种表达在软预算模式下全部原样提交', () {
    final cases = jsonDecode(File('test/budget_phrases.json').readAsStringSync())
        as Map<String, dynamic>;
    for (final text in cases.keys) {
      final body = buildRequirementParseBody(text, people: null, avoid: '');
      expect(body['request'], text);
      expect(body['budget_mode'], 'soft');
      expect(body.containsKey('ignore_budget'), isFalse);
    }
  });
}
