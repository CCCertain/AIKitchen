/// 本餐主食类型与纯函数规则。
///
/// `staple_type` 是随请求传给服务端与本地选菜的显式主食约束：
/// - `null`（不传）：未指定，保持旧版“主食计入 dish_count”的兼容行为。
/// - 5 种食材主食：主食作为独立配额额外配 1 份，不占菜数 `count`（菜/汤道数）。
/// - `none`：本餐不要主食（用户手动保留的 `locked` 菜仍尊重）。
enum StapleType {
  rice('米饭', 'rice'),
  noodle('面条/粉', 'noodle'),
  dough('面点', 'dough'),
  congee('粥', 'congee'),
  coarse('杂粮粗粮', 'coarse'),
  none('不要主食', 'none');

  const StapleType(this.label, this.wire);

  /// 界面展示名称。
  final String label;

  /// 接口与存储使用的英文标识（wire format）。
  final String wire;

  static StapleType? fromWire(Object? value) {
    if (value is! String) return null;
    for (final type in StapleType.values) {
      if (type.wire == value) return type;
    }
    return null;
  }
}

/// 选择器展示的 6 档顺序，默认选中 [StapleType.rice]。
const stapleSelectorOptions = <StapleType>[
  StapleType.rice,
  StapleType.noodle,
  StapleType.dough,
  StapleType.congee,
  StapleType.coarse,
  StapleType.none,
];

/// 5 种参与独立主食配额的食材主食类型标识。
const stapleFoodWireValues = <String>{
  'rice',
  'noodle',
  'dough',
  'congee',
  'coarse',
};

final _staplePowder = RegExp(r'粉|米线|河粉|米粉|凉皮|凉粉|拉条子');
final _noodleFace = RegExp(r'面');
final _notNoodleNoun = RegExp(r'饼|包|饺|馒头|花卷|面包|烧饼|锅贴');

/// 根据菜名、目录分类和标签判断主食子类型；非主食菜返回 `null`。
///
/// 判断不依赖解析易脏的 `primary_ingredient`，只用稳定名称与分类字段。
StapleType? classifyStapleType({
  required String id,
  required String name,
  required String kind,
  required String category,
  required List<String> tags,
}) {
  final isStaple =
      id == 'corn' ||
      kind == '主食' ||
      category == '主食' ||
      tags.contains('主食');
  if (!isStaple) return null;
  if (name.contains('粥')) return StapleType.congee;
  if (name.contains('燕麦') && !name.contains('饼')) return StapleType.coarse;
  if (name.contains('饭') || name.contains('丼')) return StapleType.rice;
  if (_staplePowder.hasMatch(name)) return StapleType.noodle;
  if (_noodleFace.hasMatch(name) && !_notNoodleNoun.hasMatch(name)) {
    return StapleType.noodle;
  }
  if (RegExp(r'玉米|红薯|紫薯').hasMatch(name)) return StapleType.coarse;
  return StapleType.dough;
}

const _pureStapleNames = <String>{
  '电饭煲蒸米饭',
  '煮锅蒸米饭',
  '米饭',
  '米粥',
  '小米粥',
  '桂圆红枣粥',
  '银耳莲子粥',
  '水煮玉米',
  '蒸玉米',
  '牛奶燕麦',
  '蒸花卷',
  '汤面',
  '阳春面',
  '沙县拌面',
  '酱拌荞麦面',
  '麻油拌面',
};

final _compositeStaplePattern = RegExp(
  r'炒饭|焖饭|盖饭|煲仔饭|炊饭|咖喱饭|拌饭|蛋包饭|卤肉饭|手抓饭|海鲜饭|'
  r'焖面|炒面|炒河粉|炒粉|炒方便面|打卤面|炸酱面|肉酱面|臊子面|牛肉面|猪肉粉|'
  r'饺|馄饨|抄手|扁肉|小笼包|包子|烧卖|馅饼|锅贴|肉夹馍|汉堡|披萨|汤圆|煎饼|三明治',
);

/// 是否自带明显肉菜配料、本身接近“一道菜”的复合主食（如炒饭、焖面、炸酱面、饺子）。
/// 复合主食允许进入所选主食类别的候选（方案 2B），只在排序上轻度调节并参与重叠扣分。
bool computeIsCompositeStaple({
  required String id,
  required String name,
  required StapleType? type,
}) {
  if (type == null || type == StapleType.none) return false;
  if (id == 'rice') return false;
  if (_pureStapleNames.contains(name)) return false;
  return _compositeStaplePattern.hasMatch(name);
}

/// 自动推荐主食白名单（按主食类型分组）。手动选菜与手动保留不受白名单限制。
const autoStapleWhitelistIds = <StapleType, Set<String>>{
  StapleType.rice: {
    'htc_cf3dabc066de2aa054', // 电饭煲蒸米饭
    'htc_65d4c06a5b4800be6a', // 煮锅蒸米饭（覆盖为灶口免人看管焖煮）
    'htc_0e9866e5643e6ccd31', // 蛋炒饭
    'wk_bf4e2c1463e6a320', // 泰式菠萝炒饭
    'htc_9e09ccc87f3f13a40c', // 电饭煲三文鱼炊饭（覆盖为免人看管）
    'rice', // 旧离线目录兜底
  },
  StapleType.noodle: {
    'htc_920d017802b3b131e2', // 汤面
    'wk_0253ad72e1f6cf6c', // 阳春面
    'htc_49e4e1e85bbfe8f859', // 西红柿鸡蛋挂面
    'htc_c638d9f85df8f09cf2', // 酱拌荞麦面
    'htc_d916492c172d5d9ae5', // 炸酱面
    'wk_9fa061f83d2103b0', // 沙县拌面
    'htc_d97323116a8251331c', // 热干面
    'wk_4c15190641d3a19c', // 延吉冷面
    'noodle', // 旧离线目录兜底
  },
  StapleType.dough: {
    'htc_35820a0555d3e6826f', // 蒸花卷
    'htc_40b2e9e9786833ec95', // 鸡蛋三明治
    'wk_16303117620f9519', // 酸菜猪肉饺子
    'wk_cb2f145a03d67661', // 红油抄手
    'wk_c287c5e20fa2086e', // 沙县扁肉
    'wk_303ddcffab538b3e', // 煎饼果子
  },
  StapleType.congee: {
    'htc_196eab378a75e74f31', // 米粥
    'htc_8ad51751e8b63ae205', // 小米粥
    'htc_648523905ae1f65863', // 皮蛋瘦肉粥（电饭锅免人看管）
    'htc_5ab770d281369817bc', // 桂圆红枣粥（电饭锅免人看管）
  },
  StapleType.coarse: {
    'htc_853f4dcc16af4157d1', // 水煮玉米
    'htc_0f850528c9848307d3', // 牛奶燕麦
    'corn', // 旧离线目录蒸玉米兜底
  },
};

/// 判断某菜谱 ID 是否在其所属主食类型的自动推荐白名单内。
bool isWhitelistedAutoStapleId(String id, StapleType? type) =>
    type != null &&
    type != StapleType.none &&
    (autoStapleWhitelistIds[type]?.contains(id) ?? false);

final _noStapleRequest = RegExp(r'不吃主食|不要主食|不做主食|没有主食|低碳|生酮|戒碳水|不吃碳水');
final _negatedSpecificStaple = RegExp(
  r'(?:不想|不要|不爱|不喜欢|不吃|不做|不喝)(?:吃|喝)?(?:米饭|白米饭|面条|面食|面(?!包|粉|饼)|饺子|水饺|包子|馒头|饼|喝粥|吃粥|稀饭|玉米|杂粮|粗粮)[^，。；,;]{0,3}',
);

/// 从用户自由描述里识别明确的主食意图，供“未手动点过选择器时跟随文本”使用。
/// 没有明确主食词时返回 `null`（界面回落到默认米饭）。
StapleType? parseStapleTypeFromText(String text) {
  final compact = text.replaceAll(RegExp(r'\s+'), '');
  if (compact.isEmpty) return null;
  if (_noStapleRequest.hasMatch(compact)) return StapleType.none;
  final cleaned = compact.replaceAll(_negatedSpecificStaple, ' ');
  if (RegExp(r'粥|稀饭').hasMatch(cleaned)) return StapleType.congee;
  if (RegExp(r'杂粮|粗粮|玉米(?!排骨)|红薯|紫薯|燕麦').hasMatch(cleaned)) {
    return StapleType.coarse;
  }
  if (RegExp(r'馒头|花卷|小笼包|包子|饺子|水饺|蒸饺|煎饺|馄饨|抄手|扁肉|烧卖|汤圆|馅饼|煎饼|手抓饼|烙饼|锅贴').hasMatch(cleaned)) {
    return StapleType.dough;
  }
  if (RegExp(r'面条|吃面|想做面|来碗面|挂面|汤面|拌面|炒面|凉面|冷面|拉面|意面|意大利面|荞麦面|泡面|米粉|米线|河粉|螺蛳粉|酸辣粉|肠粉|凉皮').hasMatch(cleaned)) {
    return StapleType.noodle;
  }
  if (RegExp(r'米饭|白米饭|大米饭|蒸米饭|焖饭|炒饭|煲仔饭|盖饭|拌饭|咖喱饭').hasMatch(cleaned)) {
    return StapleType.rice;
  }
  return null;
}
