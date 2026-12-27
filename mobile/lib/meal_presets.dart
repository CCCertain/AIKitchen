import 'meal_calendar.dart' show MealSlot;
import 'meal_planner.dart';

/// 用发布库的稳定 ID 固定菜单，展示标签从当前菜谱读取。
/// 用餐人数是可编辑的建议值，和备餐人数量独立。
class MealPreset {
  const MealPreset(
    this.title,
    this.scene,
    this.people,
    this.ids, {
    this.cover = 0,
  });
  final String title;
  final String scene;
  final int people;
  final List<String> ids;
  final int cover;
  String get heroId => ids[cover];
}

const tablePresets = <MealSlot, List<MealPreset>>{
  MealSlot.breakfast: [
    MealPreset('燕麦与茶叶蛋', '轻盈早餐', 2, [
      'htc_0f850528c9848307d3', // 牛奶燕麦
      'htc_c75ae014f76e19cdf4', // 茶叶蛋
      'htc_f5e44764c05423961b', // 凉拌黄瓜
    ], cover: 1),
    MealPreset('鸡蛋三明治与黄瓜', '一人早饭', 1, [
      'htc_40b2e9e9786833ec95', // 鸡蛋三明治
      'htc_f5e44764c05423961b', // 凉拌黄瓜
    ]),
    MealPreset('小米粥与蒸花卷', '全家晨粥', 4, [
      'htc_8ad51751e8b63ae205', // 小米粥
      'htc_20f6144a04ec886a71', // 菠菜炒鸡蛋
      'htc_35820a0555d3e6826f', // 蒸花卷
    ]),
    MealPreset('番茄蛋面与时蔬', '热汤面', 2, [
      'htc_49e4e1e85bbfe8f859', // 西红柿鸡蛋挂面
      'htc_8b9856cd204710449a', // 炒青菜
    ]),
  ],
  MealSlot.lunch: [
    MealPreset('宫保鸡丁套餐', '家常午餐', 2, [
      'kung_pao', // 宫保鸡丁
      'htc_8b9856cd204710449a', // 炒青菜
      'htc_cf3dabc066de2aa054', // 电饭煲蒸米饭
    ]),
    MealPreset('荞麦面与洋葱炒蛋', '工作午餐', 1, [
      'htc_c638d9f85df8f09cf2', // 酱拌荞麦面
      'htc_11b4b5d7abe0bafa8b', // 洋葱炒鸡蛋
      'htc_f5e44764c05423961b', // 凉拌黄瓜
    ]),
    MealPreset('龙井虾仁与玉米', '清爽轻食', 2, [
      'wk_15275825698a3b0f', // 龙井虾仁
      'htc_92f286f58f84ff0a18', // 蒜蓉西兰花
      'htc_853f4dcc16af4157d1', // 水煮玉米
    ]),
    MealPreset('肉末酸豆角与蒸芋头', '湘味下饭', 3, [
      'wk_59a945114758443c', // 酸豆角炒肉末
      'wk_abe51a3f59533539', // 剁椒蒸芋头
      'htc_8b9856cd204710449a', // 炒青菜
      'htc_cf3dabc066de2aa054', // 电饭煲蒸米饭
    ], cover: 1),
  ],
  MealSlot.dinner: [
    MealPreset('白灼虾与时蔬', '清淡晚餐', 2, [
      'htc_61ffbcb05ceb03ee31', // 白灼虾
      'htc_8b9856cd204710449a', // 炒青菜
      'htc_cf3dabc066de2aa054', // 电饭煲蒸米饭
    ]),
    MealPreset('孜然牛肉与话梅毛豆', '两人小聚', 2, [
      'htc_127edac8e578c1e16b', // 孜然牛肉
      'htc_d50d59c1ca77bcd16b', // 话梅煮毛豆
      'htc_9d5b2964d96ab5324e', // 凉拌木耳
      'htc_cf3dabc066de2aa054', // 电饭煲蒸米饭
    ]),
    MealPreset('可乐鸡翅与小炒藕丁', '周末家宴', 4, [
      'htc_3a892c884d6f39e0b6', // 可乐鸡翅
      'htc_a5e465c958471c8208', // 小炒藕丁
      'htc_92f286f58f84ff0a18', // 蒜蓉西兰花
      'htc_b435c11c8067498b25', // 紫菜蛋花汤
      'htc_cf3dabc066de2aa054', // 电饭煲蒸米饭
    ]),
    MealPreset('清蒸鲈鱼与玉米排骨汤', '四菜一汤', 6, [
      'wk_dfb180812517038e', // 清蒸鲈鱼
      'kung_pao', // 宫保鸡丁
      'htc_9d5b2964d96ab5324e', // 凉拌木耳
      'htc_8b9856cd204710449a', // 炒青菜
      'htc_38f5fbfaae4052a847', // 玉米排骨汤
      'htc_cf3dabc066de2aa054', // 电饭煲蒸米饭
    ]),
  ],
};

/// 旧离线目录没有完整的 501 道菜时，只展示真正能载入的整套菜单。
List<MealPreset> availablePresets(MealSlot slot) {
  final available = tablePresets[slot]!
      .where((set) => set.ids.every((id) => recipeById(id) != null))
      .toList();
  if (available.isNotEmpty) return available;
  return [
    switch (slot) {
      MealSlot.breakfast => const MealPreset('葱油面与黄瓜', '家常早餐', 2, [
        'noodle',
        'cucumber',
      ]),
      MealSlot.lunch => const MealPreset('鸡肉与西兰花', '家常午餐', 2, [
        'chicken',
        'broccoli',
        'rice',
      ]),
      MealSlot.dinner => const MealPreset('虾与时蔬', '家常晚餐', 2, [
        'shrimp',
        'greens',
        'rice',
      ]),
    },
  ];
}

String presetFlavor(Iterable<Dish> dishes) {
  final tags = dishes.expand((dish) => dish.tags).toSet();
  const flavors = [
    '麻辣',
    '偏辣',
    '蒜香',
    '奶香',
    '清淡',
    '咸鲜',
    '五香',
    '酸甜口',
    '甜口',
    '酱香',
    '孜然',
    '酸辣',
  ];
  return flavors.where(tags.contains).take(2).join(' · ');
}
