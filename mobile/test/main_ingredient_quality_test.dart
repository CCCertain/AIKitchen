import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<Dish> published;
  late Map<String, Dish> byName;

  setUpAll(() {
    published = readRecipeData(
      File('assets/desktop/recipe_library.json').readAsStringSync(),
      localization: File(
        'assets/desktop/recipe_localizations.json',
      ).readAsStringSync(),
    );
    installRecipeData([], published: published);
    byName = {for (final dish in published) dish.name: dish};
  });

  Dish dish(String name) {
    final found = byName[name];
    expect(found, isNotNull, reason: '缺少测试菜谱 $name');
    return found!;
  }

  test('菜名点名的主料优先于排在前面的香料与少量液体（咖喱肥牛）', () {
    final mains = mainIngredientsOf(dish('咖喱肥牛'));
    expect(mains.first, '肥牛卷');
    expect(primaryIngredientOf(dish('咖喱肥牛')), '肥牛卷');
    expect(mains, isNot(contains('香叶')));
    expect(mains, isNot(contains('咖喱块')));
  });

  test('饮用水、开水、冷水、烹调油与干香料不进入主料', () {
    expect(mainIngredientsOf(dish('清蒸生蚝')), ['生蚝']);
    expect(primaryIngredientOf(dish('清蒸生蚝')), '生蚝');
    expect(mainIngredientsOf(dish('手抓饼')), isNot(contains('开水')));
    expect(mainIngredientsOf(dish('手抓饼')), isNot(contains('冷水')));
    expect(primaryIngredientOf(dish('手抓饼')), '面粉');

    for (final name in ['酱炖蟹', '小米辣炒肉', '油焖大虾']) {
      final mains = mainIngredientsOf(dish(name));
      for (final item in mains) {
        expect(item, isNot(contains('油')));
        expect(item, isNot('黄酒'));
      }
    }
    expect(mainIngredientsOf(dish('茶叶蛋')), isNot(contains('八角')));
  });

  test('脏尾缀与比例式名称清洗，缺失主料行的菜谱有兜底', () {
    expect(mainIngredientsOf(dish('太阳蛋')), ['鸡蛋']);
    expect(primaryIngredientOf(dish('小炒藕丁')), '莲藕');

    final rabbit = mainIngredientsOf(dish('冷吃兔'));
    expect(rabbit, ['兔肉']);
    expect(rabbit.any((m) => m.contains('量')), isFalse);
  });

  test('501 道正式菜谱主料全部非空且无比例/单位残尾', () {
    expect(published, hasLength(501));
    for (final dish in published) {
      final mains = mainIngredientsOf(dish);
      expect(mains, isNotEmpty, reason: '${dish.name} 主料不应为空');
      expect(mains.length, lessThanOrEqualTo(2), reason: dish.name);
      for (final item in mains) {
        expect(item, isNotEmpty, reason: dish.name);
        expect(item.length, lessThanOrEqualTo(12), reason: '${dish.name}: $item');
        expect(item.contains('量'), isFalse, reason: '${dish.name}: $item');
        expect(item.endsWith('的'), isFalse, reason: '${dish.name}: $item');
        expect(RegExp(r'\d').hasMatch(item), isFalse, reason: '${dish.name}: $item');
      }
    }
  });

  test('西红柿与番茄同义归一，番茄汤前二主料保留番茄供跨菜去重', () {
    expect(mainIngredientsOf(dish('西红柿鸡蛋汤')), contains('番茄'));
    expect(mainIngredientsOf(dish('西红柿豆腐汤羹')), contains('番茄'));
  });

  test('蒸鱼豉油不再误判荤腥；蚝油与未证实高汤保持严格素食安全口径', () {
    final choySum = dish('白灼菜心');
    expect(choySum.containsAnimalFlesh, isFalse);
    expect(choySum.usesUnverifiedStock, isFalse);
    expect(choySum.containsAnimalFlesh || choySum.usesUnverifiedStock, isFalse);
    expect(choySum.tableRole, TableRole.vegetable);

    // 蚝油是牡蛎提取物，严格素食过滤继续排除，不放宽。
    for (final name in ['小炒藕丁', '蚝油生菜']) {
      expect(dish(name).containsAnimalFlesh, isTrue, reason: '$name 蚝油应继续拦截');
    }

    // 纯饮用水/开水绝不能被当成来源不明高汤，否则素菜会被大面积误排。
    for (final name in ['清蒸生蚝', '手抓饼', '微波炉荷包蛋']) {
      expect(dish(name).usesUnverifiedStock, isFalse, reason: '$name 纯水不应算高汤');
    }
  });
}
