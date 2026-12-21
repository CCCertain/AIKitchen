import 'package:material_ui/material_ui.dart';

import 'meal_planner.dart' show isPublishedRecipe;
import 'wechef_brand.dart' show desktopAssetDirectory;

enum RecipeAction {
  rinse('rinse', '清洗沥水', '先备清洁容器。原谱要求沥干时，等食材表面没有明显积水再进行下一步。'),
  cut('cut', '切配食材', '在平稳案板上按原谱给出的形状切配。同一种食材尽量切得大小一致，分别放好。'),
  measure('measure', '备好食材', '按当前人数的用量表提前分装。先把这一步用到的食材和工具放到手边。'),
  mix('mix', '拌匀或调汁', '把这一阶段的配料放在碗里混合，根据原谱要求确认没有干粉或分层。'),
  stir('stir', '炒锅烹调', '下锅前先备齐配料。照步骤调整火力，翻动时留意上色与收汁，按食材检查熟度。'),
  simmer('simmer', '水煮或焖煮', '先看原谱要求煮沸还是微沸。微沸时锅边有连续小泡，过程中留意水量。'),
  steam('steam', '蒸锅加热', '检查锅中水量，按原谱时机放入蒸盘。开盖时让蒸汽远离脸和手。'),
  oven('oven', '烤箱烹调', '核对原谱温度单位和烤盘位置。取出烤盘时用隔热手套，按步骤检查上色和内部状态。'),
  plate('plate', '装盘上桌', '准备干净容器，把处理好的食材按原谱要求摆放或拌匀。'),
  chill('chill', '冷藏或静置', '照原谱要求选择冷藏或静置，设好计时。腌制生食材时盖好并与即食食物分开。'),
  microwave('microwave', '微波加热', '确认容器可微波，按原谱功率和时间设置。开盖时避开蒸汽。'),
  rice('rice', '电饭锅烹调', '按电饭锅说明核对刻度，确认内胆摆正后启动合适的程序。');

  const RecipeAction(this.asset, this.title, this.hint);
  final String asset;
  final String title;
  final String hint;
}

final _signals = <(RegExp, RecipeAction)>[
  (RegExp(r'微波炉|\bmicrowave\b'), RecipeAction.microwave),
  (RegExp(r'电饭[锅煲]|\brice cooker\b'), RecipeAction.rice),
  (
    RegExp(r'烤箱|预热|烘烤|烤制|\b(oven|bake|preheat|roast|broil)\b'),
    RecipeAction.oven,
  ),
  (RegExp(r'蒸锅|隔水蒸|上汽|上锅蒸|\b(steamer|steam)\b'), RecipeAction.steam),
  (
    RegExp(r'冷藏|放凉|冰箱|腌制|静置|\b(refrigerate|chill|marinate|rest)\b'),
    RecipeAction.chill,
  ),
  (
    RegExp(
      r'热锅|回锅|下锅|爆香|翻炒|煸炒|煎|烹调|\b(fry|sear|sauté|saute|skillet|stir-fry)\b',
    ),
    RecipeAction.stir,
  ),
  (
    RegExp(r'煮沸|水煮|微沸|水开|焯水|煮|焖|炖|\b(simmer|boil|blanch|poach|stew)\b'),
    RecipeAction.simmer,
  ),
  (RegExp(r'装盘|上桌|盛出|摆盘|\b(serve|plate|garnish)\b'), RecipeAction.plate),
  (
    RegExp(r'切|去皮|剁|削|掰|\b(cut|slice|dice|mince|chop|peel|shred)\b'),
    RecipeAction.cut,
  ),
  (RegExp(r'洗净|冲洗|清洗|淘洗|沥水|\b(rinse|wash|drain)\b'), RecipeAction.rinse),
  (
    RegExp(r'打散|调汁|拌|混合|搅|揉|\b(mix|whisk|stir|beat|combine|knead|fold)\b'),
    RecipeAction.mix,
  ),
];

RecipeAction recipeAction(String title, String detail, Iterable<String> needs) {
  final text = '$title $detail'.toLowerCase();
  for (final (pattern, action) in _signals) {
    if (pattern.hasMatch(text)) return action;
  }
  if (needs.contains('rice_cooker')) return RecipeAction.rice;
  if (needs.contains('oven')) return RecipeAction.oven;
  if (needs.contains('microwave')) return RecipeAction.microwave;
  if (needs.contains('steamer')) return RecipeAction.steam;
  if (needs.contains('wok')) return RecipeAction.stir;
  return RecipeAction.measure;
}

final _englishCues = <(RegExp, String)>[
  (RegExp(r'\bgolden(?: brown)?\b'), '原谱提示出锅状态为表面金黄。'),
  (RegExp(r'\btranslucent\b'), '原谱提示食材会变得微微透明。'),
  (RegExp(r'\buntil (?:it |the .*? )?thickens?\b'), '原谱要求把汤汁煮到变稠。'),
  (RegExp(r'\bfork[- ]tender\b'), '原谱要求煮到能用叉子轻松戳入。'),
  (RegExp(r'(?<!medium-)(?<!medium )\blow heat\b'), '火候用小火。'),
  (RegExp(r'\bmedium[- ]low heat\b'), '火候用中小火。'),
  (RegExp(r'\bmedium heat\b'), '火候用中火。'),
  (RegExp(r'\bmedium[- ]high heat\b'), '火候用中大火。'),
  (RegExp(r'(?<!medium-)(?<!medium )\bhigh heat\b'), '火候用大火。'),
  (RegExp(r'\bfinely chop(?:ped)?\b|\bmince(?:d)?\b'), '原谱要求把相应食材切碎。'),
  (RegExp(r'\bthinly slic(?:e|ed)\b|\bthin slices\b'), '原谱要求切薄片。'),
];

String recipeStepHint(RecipeAction action, String detail) {
  final text = detail.toLowerCase();
  final cues = [
    for (final (pattern, cue) in _englishCues)
      if (pattern.hasMatch(text)) cue,
  ];
  return [action.hint, ...cues.take(2)].join(' ');
}

class RecipeStepVisual extends StatelessWidget {
  const RecipeStepVisual({super.key, required this.action});
  final RecipeAction action;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.asset(
          'assets/recipe_actions/${action.asset}.jpg',
          height: 144,
          fit: BoxFit.cover,
          cacheWidth: 560,
          semanticLabel: '${action.title}操作示意图',
        ),
      ),
      const SizedBox(height: 4),
      Text(
        '操作示意 · ${action.title}',
        style: Theme.of(context).textTheme.labelSmall,
      ),
    ],
  );
}

class RecipeImage extends StatelessWidget {
  const RecipeImage(this.id, this.frame, {super.key, this.height = 160});
  final String id;
  final int frame;
  final double height;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(12),
    child: Image.asset(
      '${isPublishedRecipe(id) ? desktopAssetDirectory : 'assets/recipe_steps'}/$id-$frame.jpg',
      width: double.infinity,
      height: height,
      fit: BoxFit.cover,
    ),
  );
}
