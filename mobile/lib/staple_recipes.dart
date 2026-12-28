import 'meal_planner.dart';

typedef _CuratedStep = ({
  String title,
  String detail,
  int minutes,
  List<String> needs,
  bool timer,
});

_CuratedStep _act(String title, String detail, int minutes, List<String> needs) =>
    (title: title, detail: detail, minutes: minutes, needs: needs, timer: false);

_CuratedStep _timer(String title, int minutes, List<String> needs) =>
    (title: title, detail: '', minutes: minutes, needs: needs, timer: true);

const _cookOnly = <String>['cook'];
const _cookBurner = <String>['cook', 'burner'];
const _burner = <String>['burner'];
const _cookWok = <String>['cook', 'burner', 'wok'];
const _steamStart = <String>['cook', 'burner', 'steamer'];
const _steamHold = <String>['burner', 'steamer'];
const _cookerStart = <String>['cook', 'rice_cooker'];
const _cookerOnly = <String>['rice_cooker'];

/// 白名单中需要重审工序的菜谱：替换原始解析中“煮面/煮粥也全程占人并绑炒锅 wok”
/// 或“把几十分钟家电运行拆成多段占人步骤”的步骤。
///
/// 约定（由测试逐项校验）：
/// - 所有非计时步骤 `needs` 均含 `cook`；每个计时步骤紧跟一个非计时启动步。
/// - 计时步 `needs` 不含 `cook` 且是启动步 `needs` 的子集，保证 `buildTableCooking`
///   生成 `timerAfter` 接力关系，且启动后释放双手。
/// - 计时步不会紧邻另一个计时步，也不会排在第一步。
final Map<String, List<_CuratedStep>> _curatedStapleSteps = {
  // ---------- 米饭 ----------
  'htc_65d4c06a5b4800be6a': [
    // 煮锅蒸米饭
    _act('淘米加水入锅', '按下方用量取大米淘洗两遍后倒入普通煮锅，加入没过米面约一指节高的清水。', 4, _cookOnly),
    _act('大火烧开调最小火', '开大火加热到水面沸腾冒泡后转小火，盖严锅盖保持锅内微沸。', 3, _cookBurner),
    _timer('小火焖煮米饭', 15, _burner),
    _act('关火焖饭并盛出', '关火后继续盖盖焖一会儿让水汽收匀，再用饭勺翻松按人数盛碗。', 3, _cookOnly),
  ],
  'htc_0e9866e5643e6ccd31': [
    // 蛋炒饭
    _act('备料打蛋松饭', '把米饭拨散成大粒，鸡蛋打散成蛋液，火腿或熟肉与黄瓜胡萝卜切小丁备用。', 5, _cookOnly),
    _act('炒蛋与配料', '炒锅烧热放油倒入蛋液快速划散，蛋液刚凝固时加入配料丁翻炒出香味。', 4, _cookWok),
    _act('下米饭炒匀调味', '倒入米饭转中火压散结块翻炒均匀，加盐和少许生抽调味，炒到饭粒热透松散。', 5, _cookWok),
    _act('撒葱装盘', '关火撒葱花拌匀，盛出装盘并确认灶火已关闭。', 2, _cookOnly),
  ],
  'htc_9e09ccc87f3f13a40c': [
    // 电饭煲三文鱼炊饭
    _act('洗米处理配菜', '大米淘洗两遍沥水，三文鱼擦干切成小块，金针菇去根洗净切段，鲜菇切片。', 6, _cookOnly),
    _act('入锅加水启动煮饭', '把米、三文鱼和配菜放入电饭锅内胆按刻度加水，淋少许食用油拌匀后合盖启动煮饭程序。', 2, _cookerStart),
    _timer('自动焖煮饭与鱼', 32, _cookerOnly),
    _act('拌匀焖味盛出', '确认程序结束后开盖用饭勺把饭和鱼块轻轻拌匀，再稍焖片刻盛出分碗。', 3, _cookOnly),
  ],

  // ---------- 面条/粉 ----------
  'htc_920d017802b3b131e2': [
    // 汤面
    _act('备好汤底配料', '碗里放入生抽、少许香油和盐调好底味，葱花切碎，青菜洗净沥干备用。', 3, _cookOnly),
    _act('烧水下面入锅', '锅中加足量清水大火烧开，放入面条轻轻拨散防止粘连成团。', 3, _cookBurner),
    _timer('中火煮面计时', 5, _burner),
    _act('捞面装碗上桌', '面条煮到刚熟无硬芯时捞起沥水装碗，加煮面热汤冲开碗底调料，放上青菜和葱花。', 2, _cookOnly),
  ],
  'wk_0253ad72e1f6cf6c': [
    // 阳春面
    _act('调碗底猪油酱汁', '碗底放入猪油、生抽、少许盐和胡椒粉，葱花切好放在一旁备用。', 3, _cookOnly),
    _act('烧水下细面', '锅中加足量水大火烧开，下入细面条用筷子拨散避免粘底。', 2, _cookBurner),
    _timer('煮面至刚熟', 4, _burner),
    _act('冲汤捞面撒葱', '舀入沸水冲开碗底猪油酱汁，捞出面条放入碗中，撒葱花即可上桌。', 2, _cookOnly),
  ],
  'htc_49e4e1e85bbfe8f859': [
    // 西红柿鸡蛋挂面
    _act('洗切番茄打蛋', '西红柿洗净切块，鸡蛋打入碗中加少许盐搅匀，葱花备好。', 4, _cookOnly),
    _act('炒蛋焖番茄臊子', '炒锅烧热放油先炒熟鸡蛋盛出，再下番茄炒出红汁加少许水煮几分钟，倒回鸡蛋拌匀成臊子。', 8, _cookWok),
    _act('烧水放入挂面', '锅中另加足量清水大火烧开，放入挂面拨散防止粘底。', 2, _cookBurner),
    _timer('煮挂面计时', 5, _burner),
    _act('浇臊子拌面装碗', '挂面煮至无硬芯后捞出装碗，浇上番茄鸡蛋臊子拌匀撒上葱花。', 2, _cookOnly),
  ],
  'htc_c638d9f85df8f09cf2': [
    // 酱拌荞麦面
    _act('切配菜调拌酱', '黄瓜洗净切丝，把生抽、香醋、少许糖和自己接受的酱料调成拌面汁备用。', 4, _cookOnly),
    _act('烧水放入荞麦面', '锅中加足量水大火烧开，放入荞麦面并用筷子拨散。', 2, _cookBurner),
    _timer('煮荞麦面计时', 8, _burner),
    _act('过凉拌酱装盘', '荞麦面捞出沥水过一遍凉水更清爽，加黄瓜丝和拌面汁拌匀装碟。', 3, _cookOnly),
  ],
  'htc_d916492c172d5d9ae5': [
    // 炸酱面
    _act('切丁备好酱料', '肉丁或肉末备好，黄瓜切丝，黄豆酱加适量清水澥开搅匀。', 5, _cookOnly),
    _act('炒香肉酱', '炒锅放油下肉丁炒散至变色出油，倒入酱料小火炒到油酱融合香气出来。', 8, _cookWok),
    _act('烧水煮挂面', '锅中加足量清水烧开后下面条拨散。', 2, _cookBurner),
    _timer('煮面计时', 5, _burner),
    _act('捞面浇酱', '面条煮熟后捞出装碗，浇上炒好的炸酱配黄瓜丝拌匀食用。', 2, _cookOnly),
  ],
  'wk_9fa061f83d2103b0': [
    // 沙县拌面
    _act('调顺滑花生酱', '碗里放花生酱、生抽、少许白糖和猪油，加两勺开水搅拌到顺滑不结块。', 3, _cookOnly),
    _act('烧水下细面', '锅中加水大火烧开，放入细面条快速搅散。', 2, _cookBurner),
    _timer('烫煮细面计时', 5, _burner),
    _act('趁热拌面装碗', '捞出面条沥掉多余水分放进酱汁碗，趁热充分拌匀后撒少许葱花。', 2, _cookOnly),
  ],
  'htc_d97323116a8251331c': [
    // 热干面
    _act('澥麻酱备配料', '芝麻酱用温开水少量多次澥开，备好酱油、萝卜丁、酸豆角和葱花。', 5, _cookOnly),
    _act('烧水焯烫碱水面', '锅中水烧开，放入碱水面快速拨散受热均匀。', 2, _cookBurner),
    _timer('煮碱水面计时', 4, _burner),
    _act('拌酱装碗', '面条捞出沥水装碗，依次加入芝麻酱、酱油和萝卜丁酸豆角，趁热拌匀。', 3, _cookOnly),
  ],
  'wk_4c15190641d3a19c': [
    // 延吉冷面
    _act('调酸甜冷面汤', '碗中加凉白开或冷高汤、醋、糖、盐和生抽搅匀成酸甜冷面汤，放冰箱冷藏备用。', 4, _cookOnly),
    _act('烧水下冷面', '冷面提前用冷水泡软，锅中水烧开后下冷面用筷子轻轻划散。', 2, _cookBurner),
    _timer('快煮冷面计时', 4, _burner),
    _act('过冰装碗码料', '捞出冷面用冷水冲凉冲透后放入冰汤碗，码上黄瓜丝和鸡蛋片即可。', 4, _cookOnly),
  ],

  // ---------- 面点（含饺子馄饨） ----------
  'htc_35820a0555d3e6826f': [
    // 蒸花卷
    _act('蒸锅加水摆花卷', '蒸屉铺上蒸笼纸或刷薄油，冷冻或生花卷间隔摆好留出膨胀空隙，蒸锅加足量水。', 3, _steamStart),
    _timer('上锅蒸花卷计时', 12, _steamHold),
    _act('关火出锅装盘', '关火后先稍焖再开盖防止回缩，用筷子把热花卷夹出装盘。', 2, _cookOnly),
  ],
  'htc_40b2e9e9786833ec95': [
    // 鸡蛋三明治
    _act('备吐司鸡蛋', '吐司片备好，鸡蛋打散成蛋液，备好喜欢的蔬菜叶并洗净擦干。', 3, _cookOnly),
    _act('少油煎熟蛋饼', '平底锅或煎锅置于灶口烧热刷薄油，倒入蛋液摊成蛋饼两面煎熟。', 5, _cookBurner),
    _act('夹馅切半装碟', '把蛋饼夹入两片吐司中间按口味挤少许酱，对角切成两份装碟。', 3, _cookOnly),
  ],
  'wk_16303117620f9519': [
    // 酸菜猪肉饺子
    _act('拌馅包饺子', '酸菜剁碎挤干与肉馅拌匀，加盐和少许香油调味，取饺子皮包馅捏紧收口。', 10, _cookOnly),
    _act('烧水下饺防粘', '锅中加足量水大火烧开，下饺子用锅铲背轻推防粘底，再次煮开。', 3, _cookBurner),
    _timer('中火煮熟饺子', 8, _burner),
    _act('捞出装碟', '饺子浮起且皮变熟鼓起后，用漏勺捞出沥水装碟配蘸料。', 2, _cookOnly),
  ],
  'wk_cb2f145a03d67661': [
    // 红油抄手
    _act('调馅调红油碗底', '肉馅加葱姜水搅打上劲，碗中调红油、生抽、香醋和少许蒜水作为碗底。', 5, _cookOnly),
    _act('包制抄手', '取抄手皮放入适量肉馅对折捏紧成元宝形，间隔摆在干盘里防粘。', 8, _cookOnly),
    _act('烧水下抄手', '锅中加足量水大火烧开，下抄手轻推散防粘在一起。', 2, _cookBurner),
    _timer('煮抄手计时', 5, _burner),
    _act('连汤盛入红油碗', '抄手浮起煮透后连半碗热汤捞入红油碗底，撒葱花拌匀。', 2, _cookOnly),
  ],
  'wk_c287c5e20fa2086e': [
    // 沙县扁肉
    _act('包扁肉备清汤碗', '肉馅加盐和生抽拌匀，用扁肉皮包成小扁肉，另备碗放清汤生抽香油和葱花。', 8, _cookOnly),
    _act('烧水下扁肉', '锅中加足量水大火烧开，分散放入扁肉防止互相粘连。', 2, _cookBurner),
    _timer('煮扁肉计时', 4, _burner),
    _act('捞入清汤碗', '扁肉浮起即熟，连适量热汤捞入清汤碗轻轻拌匀即可上桌。', 2, _cookOnly),
  ],
  'wk_303ddcffab538b3e': [
    // 煎饼果子
    _act('调面糊备配料', '面粉加适量清水搅成无颗粒稀面糊，鸡蛋备好，葱花和薄脆或油条段备好。', 4, _cookOnly),
    _act('摊饼定型', '平底锅烧热刷薄油转中小火，倒一勺面糊摊成薄圆饼煎至边缘微翘定型。', 4, _cookBurner),
    _act('加蛋抹酱卷起', '饼面磕入鸡蛋摊匀翻面，抹甜面酱撒葱花放薄脆，趁热卷起装碟。', 4, _cookBurner),
  ],

  // ---------- 粥 ----------
  'htc_196eab378a75e74f31': [
    // 米粥
    _act('淘米入锅加水', '大米淘洗两遍放入煮锅，加入约八倍体积的清水。', 4, _cookOnly),
    _act('大火烧沸调小火', '开大火加热至米汤沸腾，及时调成小火让锅保持微沸不溢汤。', 3, _cookBurner),
    _timer('小火熬白粥计时', 20, _burner),
    _act('搅松盛出', '粥熬到米粒开花汤变稠后用勺子搅松锅底，关火盛碗稍晾即可。', 2, _cookOnly),
  ],
  'htc_8ad51751e8b63ae205': [
    // 小米粥
    _act('淘洗小米加水', '小米用清水淘洗两遍放入煮锅，按小米八到十倍体积加入清水。', 3, _cookOnly),
    _act('烧沸后调小火', '大火烧开后撇去表面浮沫，转小火保持微沸状态。', 3, _cookBurner),
    _timer('小火熬小米粥', 20, _burner),
    _act('搅匀盛碗', '小米粥熬出米油变得浓稠后搅匀关火，盛入碗中稍晾至温热。', 2, _cookOnly),
  ],
  'htc_648523905ae1f65863': [
    // 皮蛋瘦肉粥
    _act('淘米加水入胆', '大米淘洗干净放入电饭锅内胆，按煮粥刻度加足清水并加几滴油防溢。', 4, _cookOnly),
    _act('备肉丝与皮蛋', '瘦肉切丝用少许盐和油抓匀腌一下，皮蛋去壳切成小块，姜切丝备用。', 5, _cookOnly),
    _act('启动煮粥程序', '内胆放入电饭锅合盖选择煮粥模式开始运转。', 2, _cookerStart),
    _timer('电饭锅自动煮粥', 30, _cookerOnly),
    _act('下肉丝皮蛋焖熟', '程序结束后开盖倒入肉丝和皮蛋快速搅匀，用再煮模式加热至肉丝全熟并调味盛出。', 6, _cookerStart),
  ],
  'htc_5ab770d281369817bc': [
    // 桂圆红枣粥
    _act('洗桂圆红枣淘米', '桂圆去壳洗净，红枣洗净去核剪小块，糯米淘洗两遍沥水。', 5, _cookOnly),
    _act('入锅加水启动', '糯米、桂圆和红枣放入电饭锅内胆加足清水，合盖选煮粥模式启动。', 2, _cookerStart),
    _timer('自动煲甜粥计时', 40, _cookerOnly),
    _act('搅匀盛碗', '程序结束后开盖搅拌一下让糯米更软糯，盛碗稍晾即可食用。', 2, _cookOnly),
  ],

  // ---------- 杂粮粗粮 ----------
  'htc_853f4dcc16af4157d1': [
    // 水煮玉米
    _act('剥叶洗净切段', '新鲜玉米剥去外叶和玉米须洗净，根据锅具大小切成合适段状。', 4, _cookOnly),
    _act('下锅加水烧沸', '玉米段放入锅中加没过玉米的清水，大火烧开。', 3, _cookBurner),
    _timer('中火煮玉米计时', 15, _burner),
    _act('捞出沥水装碟', '玉米煮透香气出来后用漏勺捞出，沥掉水分装盘即可。', 2, _cookOnly),
  ],
  'htc_0f850528c9848307d3': [
    // 牛奶燕麦
    _act('量取燕麦备奶', '量取即食或快煮燕麦片放入碗中，牛奶备好稍回温。', 2, _cookOnly),
    _act('烧水倒入燕麦', '锅中加适量清水烧开，倒入燕麦片搅匀防结团。', 2, _cookBurner),
    _timer('小火煮燕麦计时', 5, _burner),
    _act('冲奶装杯', '煮好的燕麦沥去多余汤水后倒入牛奶中拌匀，装杯即可。', 2, _cookOnly),
  ],
};

/// 是否为已做结构化工序覆盖的白名单主食。
bool isCuratedStapleOverrideId(String id) => _curatedStapleSteps.containsKey(id);

/// 全部覆盖菜谱 ID，供一致性测试遍历。
Iterable<String> get curatedStapleOverrideIds => _curatedStapleSteps.keys;

/// 把白名单菜谱替换为已审核的线性工序与配套展示说明，其他菜谱原样返回。
Dish applyStapleRecipeOverride(Dish dish) {
  final spec = _curatedStapleSteps[dish.id];
  final old = dish.profile;
  if (spec == null || old == null) return dish;

  final steps = <RecipeStep>[];
  final directions = <RecipeDirection>[];
  final waitSteps = <int, int>{};
  final attendance = <int, Attendance>{};

  for (final item in spec) {
    final index = steps.length;
    if (item.timer) {
      steps.add((title: item.title, minutes: item.minutes, needs: item.needs));
      waitSteps[index] = 0;
      attendance[index] = item.needs.contains('burner')
          ? Attendance.light
          : Attendance.handsFree;
    } else {
      steps.add((title: item.title, minutes: item.minutes, needs: item.needs));
      directions.add((
        title: item.title,
        detail: item.detail,
        minutes: item.minutes,
        needs: item.needs,
        image: null,
      ));
    }
  }

  final profile = RecipeProfile(
    old.collection,
    old.source,
    old.license,
    old.servings,
    old.amounts,
    directions,
    illustrated: old.illustrated,
    originalName: old.originalName,
    origins: old.origins,
    waitSteps: waitSteps,
    attendance: attendance,
  );

  return Dish(
    dish.id,
    dish.name,
    dish.kind,
    dish.priceForFour,
    dish.tags,
    dish.ingredients,
    steps,
    profile: profile,
    caloriesKcal: dish.caloriesKcal,
  );
}

/// 校验覆盖规格满足计时接力与索引对齐约束，返回问题列表（空列表即通过）。
List<String> validateCuratedStapleSpec(String id) {
  final spec = _curatedStapleSteps[id];
  if (spec == null) return ['未找到覆盖规格：$id'];
  final problems = <String>[];
  if (spec.length < 2) problems.add('步骤少于 2 步');
  for (final (index, step) in spec.indexed) {
    if (step.minutes < 1 || step.minutes > 720) {
      problems.add('第 $index 步时长越界');
    }
    if (step.needs.toSet().length != step.needs.length ||
        step.needs.any((n) => !kitchenResourceNames.containsKey(n))) {
      problems.add('第 $index 步资源非法');
    }
    if (step.timer) {
      if (index == 0) {
        problems.add('第 0 步不能是计时步');
        continue;
      }
      if (needsCook((title: step.title, minutes: step.minutes, needs: step.needs))) {
        problems.add('计时步 $index 包含 cook');
      }
      final prev = spec[index - 1];
      if (prev.timer) {
        problems.add('计时步 $index 紧邻前一个计时步');
      } else {
        if (!prev.needs.contains('cook')) problems.add('计时步 $index 的启动步不含 cook');
        for (final need in step.needs) {
          if (!prev.needs.contains(need)) {
            problems.add('计时步 $index 的 $need 不在启动步中');
          }
        }
      }
    } else if (!step.needs.contains('cook')) {
      problems.add('非计时步 $index 不含 cook');
    }
  }
  return problems;
}
