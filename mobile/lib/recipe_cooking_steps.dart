import 'meal_planner.dart';
import 'recipe_guides.dart';
import 'recipe_portions.dart' show scaleRecipeInstruction;
import 'recipe_step_visual.dart';

List<RecipeAmount> recipeCookingAmounts(Dish dish) => dish.amounts;

class RecipeCookingStep {
  const RecipeCookingStep(
    this.title,
    this.detail,
    this.action, {
    this.image,
    this.original,
    this.originalOnly = false,
    this.reminderSeconds,
    this.reminderStart,
  });

  final String title;
  final String detail;
  final RecipeAction action;
  final int? image;
  final String? original;
  final bool originalOnly;
  final int? reminderSeconds;
  final String? reminderStart;
}

const _expandedSteps = {
  'kung_pao': [
    RecipeCookingStep(
      '切鸡丁，拌好后冷藏',
      '用生食砧板把鸡腿肉切成约 1.5 厘米见方的小块。放入碗里，加 {{5:毫升}} 生抽和 {{5:克}} 淀粉抓拌到看不见干粉。盖好放进冰箱冷藏 10 分钟，从放进冰箱时开始计时',
      RecipeAction.chill,
      image: 1,
      reminderSeconds: 600,
      reminderStart: '鸡丁放进冰箱后启动。等待时可以切配菜、调碗汁',
    ),
    RecipeCookingStep(
      '切黄瓜、胡萝卜和香料',
      '换干净的砧板和刀。黄瓜、胡萝卜分别切成约 1 厘米的小丁。葱姜蒜切碎，干辣椒和熟花生分开放，方便下锅时按顺序取用',
      RecipeAction.cut,
      image: 1,
    ),
    RecipeCookingStep(
      '秤好调料，拌成一碗汁',
      '另一只碗里倒入剩余 {{15:毫升}} 生抽、{{15:毫升}} 香醋、{{10:克}} 白糖、{{5:克}} 淀粉和 {{40:毫升}} 清水，拌到没有明显干粉。碗汁与生鸡丁分开放，倒进锅之前再搅一次',
      RecipeAction.mix,
      image: 2,
    ),
    RecipeCookingStep(
      '腌好后先炒鸡丁',
      '等腌制时间到了再取鸡丁。炒锅用中大火加热，放入约一半食用油，油能流动时倒入鸡丁摊开，翻炒至各面上色。用食物温度计检查最厚的一块，中心达到原谱写明的 74 摄氏度 后盛到干净盘里',
      RecipeAction.stir,
      image: 3,
    ),
    RecipeCookingStep(
      '炒香葱姜蒜，按顺序加配菜',
      '锅里放剩余食用油，调到中火。先放葱姜蒜和干辣椒，闻到香味后放胡萝卜丁，再放黄瓜丁。翻炒到胡萝卜边缘微软',
      RecipeAction.stir,
      image: 3,
    ),
    RecipeCookingStep(
      '鸡丁回锅，倒汁后再加花生',
      '鸡丁倒回锅里。把碗汁重新搅匀再倒进锅，用中大火边翻边观察。酱汁微沸、能薄薄挂在鸡丁上时关火。如果汁太稠，加一小勺水拌开。最后趁热拌入熟花生，装盘',
      RecipeAction.stir,
      image: 3,
    ),
  ],
  'sichuan_beef': [
    RecipeCookingStep(
      '切牛肉，拌好上浆调料',
      '找出牛肉的长纹，刀刃与纹路垂直，切成约 2–3 毫米的薄片。加 {{15:毫升}} 生抽、{{10:克}} 淀粉和约 {{10:毫升}} 清水，抓拌到肉片表面有黏性，盖好冷藏',
      RecipeAction.cut,
      image: 1,
    ),
    RecipeCookingStep(
      '洗生菜，分好姜蒜和香料',
      '换干净容器洗净生菜，沥水。姜、蒜分别切末，各分成两半。把豆瓣酱、花椒和干辣椒放手边。准备一只耐热大碗盛菜',
      RecipeAction.rinse,
      image: 1,
    ),
    RecipeCookingStep(
      '炒香豆瓣酱，再加水煮红汤',
      '深炒锅用中小火，放油、豆瓣酱和一半姜蒜，搅到油色变红并闻到香味。倒入剩余约 {{590:毫升}} 清水，再转大火把汤煮开',
      RecipeAction.simmer,
      image: 2,
    ),
    RecipeCookingStep(
      '生菜先下锅，烫软后铺碗底',
      '汤开后先放生菜。叶片变软就用干净的漏勺捞出，铺在耐热大碗里。锅里的汤留着煮肉片',
      RecipeAction.simmer,
      image: 2,
    ),
    RecipeCookingStep(
      '转微沸，逐片下牛肉',
      '调火到汤面边缘持续冒小泡。分批放开肉片，刚下锅先等淀粉定型，再用筷子轻轻分开。检查最厚的肉片充分加热后盛入碗里，留些热汤在锅里用于下一步',
      RecipeAction.simmer,
      image: 3,
    ),
    RecipeCookingStep(
      '小火煮出香味，最后浇汤',
      '剩余姜蒜、花椒和干辣椒放进热汤里，小火短煮让香味出来。尝汤后再决定是否加盐。把热汤浇入碗中，戴隔热手套端稳再分盛',
      RecipeAction.plate,
      image: 3,
    ),
  ],
  'egg': [
    RecipeCookingStep(
      '番茄去蒂切块，准备调料',
      '番茄洗净去蒂，切成一口大小的块。按食材表准备食用油，盐先放手边，留到最后尝味再决定加多少',
      RecipeAction.cut,
    ),
    RecipeCookingStep(
      '把鸡蛋单独打散',
      '将鸡蛋打进碗里，用筷子搅到明显的蛋白条消失。打好的鸡蛋液与番茄分开放，准备干净的碗盛炒蛋',
      RecipeAction.mix,
    ),
    RecipeCookingStep(
      '中火炒蛋，成块后先盛出',
      '中火热锅，用油薄薄铺住锅底。倒入鸡蛋液，边缘凝固时用锅铲往中间推成大块，盛出。锅里留一点油炒番茄',
      RecipeAction.stir,
    ),
    RecipeCookingStep(
      '炒软番茄，再把炒蛋倒回锅',
      '锅里倒入番茄，用中火翻炒。番茄变软后轻压几块让汁出来。锅底太干时可加一小勺水。等番茄出了汁，再倒回炒蛋拌匀',
      RecipeAction.stir,
    ),
    RecipeCookingStep(
      '确认熟透，再加盐装盘',
      '翻拌到鸡蛋裹上番茄汁，确认鸡蛋彻底熟透。尝一下汤汁，根据口味少量加盐，翻匀后关火装盘',
      RecipeAction.plate,
    ),
  ],
};

List<RecipeCookingStep> recipeCookingSteps(
  Dish dish,
  num people,
  int? sourcePeople,
) {
  final expanded = _expandedSteps[dish.id];
  if (expanded != null && !isPublishedRecipe(dish.id)) {
    return [
      for (final step in expanded)
        RecipeCookingStep(
          step.title,
          scaleRecipeInstruction(step.detail, people, sourcePeople),
          step.action,
          image: step.image,
          reminderSeconds: step.reminderSeconds,
          reminderStart: step.reminderStart,
        ),
    ];
  }
  final profile = dish.profile;
  if (profile == null) {
    return [
      for (final step in recipeGuides[dish.id]?.steps ?? [])
        ..._fromDirection(step.detail, people, sourcePeople, title: step.title),
    ];
  }
  final published = isPublishedRecipe(dish.id);
  return [
    for (final (index, step) in profile.directions.indexed)
      ..._fromDirection(
        step.detail,
        people,
        sourcePeople,
        international: profile.originalName != null,
        preserveDirection: published,
        title: profile.illustrated || published ? step.title : null,
        needs: step.needs,
        image: step.image,
        translation: profile.translatedSteps.elementAtOrNull(index),
      ),
  ];
}

int migrateRecipeCookingIndex(Dish dish, int previousIndex) {
  final profile = dish.profile;
  if (profile == null || !isPublishedRecipe(dish.id)) return previousIndex;
  var remaining = previousIndex;
  for (final (index, step) in profile.directions.indexed) {
    final detail =
        profile.translatedSteps.elementAtOrNull(index) ?? step.detail;
    remaining -= _splitDirections(detail).length;
    if (remaining < 0) return index;
  }
  return 0;
}

RecipeAction _stepAction(String detail, Iterable<String> needs) {
  // Match the action at the start before looking at later words. For example,
  // “切好牛肉，放在炒锅旁” is preparation even though it mentions the wok.
  final lead = detail.replaceFirst(_sequenceMarker, '');
  for (final (pattern, action) in _leadingActions) {
    if (pattern.hasMatch(lead)) return action;
  }
  return recipeAction('', lead, needs);
}

final _sequenceMarker = RegExp(
  r'^(?:(?:换干净的?|然后|接着|再|最后|随后|先|之后)\s*|(?:and\s+then|then|next|finally)\b\s+)',
  caseSensitive: false,
);

final _leadingActions = <(RegExp, RecipeAction)>[
  (
    RegExp(r'^(?:量取|量出|量好|称量|称好|用.{1,16}(?:量杯|量勺|秤).{0,10}(?:确认|称出|称好|量出|量取))'),
    RecipeAction.measure,
  ),
  (
    RegExp(
      r'^(?:清?洗|冲洗|淘洗|沥(?:水|干)|(?:rinse|wash|drain)\b)',
      caseSensitive: false,
    ),
    RecipeAction.rinse,
  ),
  (
    RegExp(
      r'^(?:切|去皮|削|剁|剪|撕|(?:cut|slice|dice|mince|chop|peel|shred|trim)\b)',
      caseSensitive: false,
    ),
    RecipeAction.cut,
  ),
  (
    RegExp(
      r'^(?:调汁|打散|抓拌|搅|拌|混合|揉|(?:mix|whisk|stir in|beat|combine|knead|fold)\b)',
      caseSensitive: false,
    ),
    RecipeAction.mix,
  ),
  (
    RegExp(
      r'^(?:装盘|摆盘|盛出|盛入|端上桌|关火|(?:serve|plate|garnish)\b)',
      caseSensitive: false,
    ),
    RecipeAction.plate,
  ),
  (
    RegExp(r'^(?:预热|烤|(?:preheat|bake|roast|broil)\b)', caseSensitive: false),
    RecipeAction.oven,
  ),
  (
    RegExp(
      r'^(?:冷藏|静置|腌|放凉|(?:refrigerate|chill|marinate|rest|cool)\b)',
      caseSensitive: false,
    ),
    RecipeAction.chill,
  ),
  (
    RegExp(
      r'^(?:热锅|下锅|回锅|炒|煎|炸|爆香|(?:fry|sear|sauté|saute|stir-fry)\b)',
      caseSensitive: false,
    ),
    RecipeAction.stir,
  ),
  (
    RegExp(
      r'^(?:煮|焖|炖|焯|(?:simmer|boil|blanch|poach|stew|bring to (?:a )?boil)\b)',
      caseSensitive: false,
    ),
    RecipeAction.simmer,
  ),
  (RegExp(r'^(?:上锅蒸|蒸|steam\b)', caseSensitive: false), RecipeAction.steam),
];

final _directionBoundary = RegExp(
  r'(?<=[。！？；;!?])\s*'
  r'|(?<!\b[tT][sS][pP])(?<!\b[tT][bB][sS][pP])(?<=\.)\s+(?=[A-Z])'
  r'|(?<=[，,、])\s*(?=(?:然后|接着|最后|随后|再(?:把|将|加|放|倒|转|切|洗|用|翻|拌|炒|煮|蒸|焖|盛|装)|(?:and )?[Tt]hen\b|[Nn]ext\b))',
);
final _purposeOrCue = RegExp(
  r'^(?:否则|这样|以免|避免|直至|直到|注意|如果|若|取决于|这(?:样|时|应该|将|会)|'
  r'if\b|unless\b|otherwise\b|until\b|this\b|it\b|depending\b|make sure\b)',
  caseSensitive: false,
);
final _addIngredient = RegExp(
  r'^(?:加入?|添加|放(?:入|进)?|撒(?:入|上)?|淋(?:入|上)?|倒入|拌入|调入|(?:add|pour|sprinkle|season)\b)',
  caseSensitive: false,
);
final _seasoning = RegExp(
  r'盐|糖|胡椒|孜然|辣椒粉|醋|生抽|老抽|蚝油|料酒|味精|鸡精|碗汁|调味|酱油|豆瓣酱|酱汁|'
  r'\b(?:salt|sugar|pepper|vinegar|soy sauce|oyster sauce|seasoning|sauce|spices?)\b',
  caseSensitive: false,
);
final _otherInstruction = RegExp(
  r'^(?:把|将|往|取|准备|用|盖|开|调|浸|搓|铺|移|wait\b|place\b|put\b|'
  r'heat\b|fill\b|transfer\b|cover\b|remove\b|set\b|let\b|cook\b|reduce\b)',
  caseSensitive: false,
);

String _stepTitle(String detail, RecipeAction action) {
  final lead = detail.replaceFirst(_sequenceMarker, '');
  if (!_addIngredient.hasMatch(lead)) return action.title;
  if (_seasoning.hasMatch(lead)) return '加入调料';
  return '加入食材';
}

List<String> _splitDirections(String text) {
  final result = <String>[];
  for (final part in text.split(_directionBoundary)) {
    final segment = part.trim();
    if (segment.isEmpty) continue;
    final lead = segment.replaceFirst(_sequenceMarker, '');
    final operation =
        !_purposeOrCue.hasMatch(lead) &&
        (_stepAction(segment, const []) != RecipeAction.measure ||
            _addIngredient.hasMatch(lead) ||
            _otherInstruction.hasMatch(lead));
    if (result.isEmpty || operation) {
      result.add(segment);
    } else {
      result[result.length - 1] = '${result.last} $segment';
    }
  }
  return result;
}

Iterable<RecipeCookingStep> _fromDirection(
  String detail,
  num people,
  int? sourcePeople, {
  bool international = false,
  bool preserveDirection = false,
  String? title,
  Iterable<String> needs = const [],
  int? image,
  String? translation,
}) sync* {
  final originalOnly = international && translation == null;
  final text = translation ?? detail;
  final parts = preserveDirection ? [text] : _splitDirections(text);
  final sourceTimer = recipeReminderSeconds(detail);
  final translatedTimers = [
    for (final part in parts) recipeReminderSeconds(part),
  ];
  final uniqueTranslatedTimer =
      sourceTimer != null &&
      translatedTimers.where((timer) => timer == sourceTimer).length == 1;
  for (final (index, part) in parts.indexed) {
    final action = _stepAction(part, needs);
    final timer = translation == null
        ? recipeReminderSeconds(part)
        : uniqueTranslatedTimer && translatedTimers[index] == sourceTimer
        ? sourceTimer
        : null;
    yield RecipeCookingStep(
      parts.length == 1 && title != null ? title : _stepTitle(part, action),
      (originalOnly
              ? recipeStepHint(action, part)
              : scaleRecipeInstruction(part, people, sourcePeople))
          .replaceFirst(RegExp(r'[。.]+$'), ''),
      action,
      image: index == 0 ? image : null,
      original: international ? (originalOnly ? part : detail) : null,
      originalOnly: originalOnly,
      reminderSeconds: timer,
    );
  }
}

const _timeUnit =
    r'小时|分钟|秒(?:钟)?|hours?\b|hrs?\b|minutes?\b|mins?\b|seconds?\b|secs?\b';
final _timeAmount = RegExp(
  r'(?<![\d./一二三四五六七八九十两百零〇])'
  r'(?<low>\d{1,3}(?:\.\d+)?|[一二三四五六七八九]?十[一二三四五六七八九]?|[半一两二三四五六七八九])'
  r'(?:\s*(?<firstUnit>'
  '$_timeUnit'
  r')?\s*(?:–|—|~|～|至|到|-|\bto\b)\s*\d{1,3}(?:\.\d+)?)?'
  r'\s*(?<lastUnit>'
  '$_timeUnit)',
  caseSensitive: false,
);
final _ambiguousTiming = RegExp(
  r'每\s*\d|提前\s*\d|总共\s*\d|\b(?:every|per)\b|(?:seconds?|minutes?|hours?)\s*/|minutes? before serving|小时前|分钟之前|分钟后再开始',
  caseSensitive: false,
);

int? recipeReminderSeconds(String source) {
  final text = source.replaceAll(RegExp(r'\{\{[^{}]+\}\}'), '');
  if (_ambiguousTiming.hasMatch(text)) return null;
  final matches = _timeAmount.allMatches(text).toList();
  if (matches.length != 1) return null;
  final match = matches.single;
  if (RegExp(_timeUnit, caseSensitive: false)
      .allMatches(text)
      .any((unit) => unit.start < match.start || unit.end > match.end)) {
    return null;
  }
  final low = match.namedGroup('low')!;
  const chinese = {
    '半': .5,
    '一': 1,
    '两': 2,
    '二': 2,
    '三': 3,
    '四': 4,
    '五': 5,
    '六': 6,
    '七': 7,
    '八': 8,
    '九': 9,
    '十': 10,
  };
  final value =
      double.tryParse(low) ?? chinese[low] ?? _chineseTens(low, chinese);
  final unit = (match.namedGroup('firstUnit') ?? match.namedGroup('lastUnit')!)
      .toLowerCase();
  final multiplier = unit.startsWith('小') || unit.startsWith('h')
      ? 3600
      : unit.startsWith('分') || unit.startsWith('m')
      ? 60
      : 1;
  final seconds = (value * multiplier).round();
  return seconds >= 1 && seconds <= 43200 ? seconds : null;
}

num _chineseTens(String value, Map<String, num> digits) {
  final parts = value.split('十');
  return (digits[parts.first] ?? 1) * 10 + (digits[parts.last] ?? 0);
}
