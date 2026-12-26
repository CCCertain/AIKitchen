const recipeGuides =
    <String, ({String? source, List<({String title, String detail})> steps})>{
      "rice": (
        source: null,
        steps: [
          (
            title: "淘洗大米，按电饭锅内胆刻度和说明加水。",
            detail: "用电饭锅自带量杯确认米量。轻轻淘洗两三遍，倒去浮水，再按相应刻度补水。",
          ),
          (title: "启动煮饭", detail: "擦干内胆外侧再放入锅内，选常用煮饭模式。中途不频繁开盖。"),
          (
            title: "焖好再翻松",
            detail: "程序结束后检查米粒是否软熟，用饭勺从边缘向中间翻松。不能按排程分钟数判断程序已经结束。",
          ),
        ],
      ),
      "noodle": (
        source: "https://thewoksoflife.com/soy-scallion-noodles-cong-ban-mian/",
        steps: [
          (title: "备葱段和面条", detail: "洗葱后彻底擦干，切成约一指长的段。另备食用油、生抽，调料可从少量开始。"),
          (title: "小火熬葱油", detail: "凉锅放油和葱段，小火加热至葱段变金褐并散发葱香。颜色变深很快，变褐即停火。"),
          (title: "煮面后拌匀", detail: "水沸后按面条包装时间煮到无明显硬芯。沥水后分次加葱油和生抽拌匀，先尝再加。"),
        ],
      ),
      "fish": (
        source: "https://thewoksoflife.com/cantonese-steamed-fish/",
        steps: [
          (
            title: "处理鲈鱼",
            detail: "请鱼贩去鳞和内脏。检查腹腔与鳃部，擦干表面，在蒸盘铺姜片，将鱼摆正。生鱼用过的板和刀及时洗净。",
          ),
          (title: "上汽后蒸", detail: "先烧水，蒸锅冒足汽后再放蒸盘。蒸制时间随鱼的大小和厚度变化，出锅前检查背部最厚处。"),
          (
            title: "调味上桌",
            detail: "鱼肉熟后会从骨边容易分开。小心拿出蒸盘，倒掉一部分积水，放葱丝，沿盘边淋蒸鱼豉油。吃时留意鱼刺。",
          ),
        ],
      ),
      "pan_fish": (
        source: "https://thewoksoflife.com/pan-fried-fish/",
        steps: [
          (title: "把鱼擦干", detail: "用厨房纸吸干鱼皮水分，在两面薄薄抹盐，姜切丝。先检查配菜和盘子是否已备好。"),
          (title: "中火煎第一面", detail: "热锅加薄层油，从远离身体一侧放鱼。刚下锅时少挪动，等贴锅一面定型、可轻推时再翻。"),
          (
            title: "煎另一面后检查",
            detail: "换面后继续中火煎，可盖一会儿让厚处受热。最厚处熟后再撒姜丝，装盘时用宽锅铲托住鱼身。",
          ),
        ],
      ),
      "chicken": (
        source: null,
        steps: [
          (title: "切鸡腿肉和香菇", detail: "去骨鸡腿切成约两厘米的块。香菇擦洗后切块，姜切片。生熟餐具分开放。"),
          (title: "先炒鸡肉再加菇", detail: "热锅加少量油，用中火煸姜片。鸡肉摊开，表面变色后加入香菇翻匀。沿锅边加热水，烧开后盖盖转小火。"),
          (title: "加水焖煮", detail: "留在厨房，留意汤汁，避免烧干。"),
          (title: "检查并收汁", detail: "鸡肉最厚处熟透后揭盖收汁，汁刚能挂在肉上即可出锅。"),
        ],
      ),
      "ribs": (
        source: null,
        steps: [
          (
            title: "准备排骨和调味",
            detail: "把排骨切成易翻动的小段。冷水下锅煮开，撇沫后捞出沥水。准备姜片、糖和醋，调味先少量。",
          ),
          (title: "焖到肉软", detail: "炒香姜片，放排骨和调味，加热水至接近排骨高度。煮沸后改小火盖盖。"),
          (title: "小火焖排骨", detail: "留在厨房，留意水量，水量不足时补热水。"),
          (title: "尝味再收汁", detail: "排骨熟透且肉可从骨边轻松分开后，开盖收汁。如果汁已浓而肉还硬，补一点热水继续焖。"),
        ],
      ),
      "beef": (
        source: "https://thewoksoflife.com/beef-vegetable-stir-fry/",
        steps: [
          (
            title: "逆纹切肉和切椒",
            detail: "观察牛肉纤维走向，横着纹理切薄片。青椒去籽切条，蒜切碎。牛肉片可用少量盐、淀粉和油抓匀。",
          ),
          (
            title: "分开炒制",
            detail: "热锅加少量油，牛肉平铺翻炒，确认切开的肉片达到合适熟度后盛出。另放蒜和青椒翻到青椒微软。",
          ),
          (title: "回锅翻匀", detail: "倒回牛肉，少量调味，快速翻匀便装盘。锅小或肉多时分批炒，避免肉片堆在一起出水。"),
        ],
      ),
      "egg": (
        source: "https://thewoksoflife.com/stir-fried-tomato-and-egg/",
        steps: [
          (
            title: "番茄洗净切块，鸡蛋打散。",
            detail: "番茄去蒂后切成一口大小。鸡蛋液用筷子打到明显蛋白条消失，蛋液与番茄分碗。",
          ),
          (title: "中火先炒蛋", detail: "食用油薄薄铺锅底，倒入蛋液，边缘凝固后用锅铲往中间推成大块。盛出，保留锅里余油。"),
          (
            title: "炒番茄并回锅",
            detail: "用中火把番茄炒软，轻压几块让汁出来。锅太干可加一小勺水。倒回炒蛋，翻拌到裹汁，确认蛋彻底熟透，再尝味加盐。",
          ),
        ],
      ),
      "tofu": (
        source: null,
        steps: [
          (title: "备豆腐与香菇", detail: "豆腐切大块沥水，香菇切厚片，蒜切细。锅铲翻豆腐时尽量从底部托起。"),
          (title: "炒香菇再放豆腐", detail: "中火把香菇炒香，放蒜末短炒，加入豆腐和少量热水，铺开让每块都接触汤汁。"),
          (title: "小火焖到入味", detail: "盖盖煮几分钟，晃锅代替猛翻。豆腐完全热透后揭盖，稍收汁盛盘。"),
        ],
      ),
      "greens": (
        source: "https://thewoksoflife.com/chinese-vegetables-fungi/",
        steps: [
          (title: "洗叶并沥水", detail: "生菜逐叶清洗，折成容易翻动的大段，沥去表面明显水滴。蒜切末放一边。"),
          (title: "先蒜后叶", detail: "锅热后放油，中火把蒜炒香。加入生菜并快速翻动，让下面的菜翻到上面。锅小可以分两批。"),
          (title: "叶片刚软就起锅", detail: "菜梗稍透明、叶片刚变软时加盐翻匀。锅里若积水多，沥去再装盘。"),
        ],
      ),
      "broccoli": (
        source: "https://thewoksoflife.com/chinese-vegetables-fungi/",
        steps: [
          (title: "切花和菜梗", detail: "沿分枝把西兰花掰成小朵。粗梗去皮切薄片，花和梗分开放，姜切片。"),
          (title: "先炒厚的部分", detail: "热锅放油炒姜。先下菜梗，再下花朵。用少量水辅助受热，盖半分钟后开盖翻动。"),
          (title: "试吃最粗的一段", detail: "菜色变亮后试一小块菜梗，达到想要的软硬再加盐起锅。水还很多时先开盖蒸发。"),
        ],
      ),
      "steamed_broccoli": (
        source: "https://thewoksoflife.com/chinese-vegetables-fungi/",
        steps: [
          (title: "花朵等大摆盘", detail: "西兰花切成大小相近的小朵，梗去厚皮切片。平铺在蒸盘，尽量避免堆很厚。"),
          (title: "水开才放入", detail: "等蒸锅稳定上汽再放盘，盖盖蒸。用筷子试最粗的梗，能插入而仍有韧性即可。"),
          (title: "小心端出调味", detail: "开盖时避开蒸汽方向。取盘沥去积水，再加盐或少量合适的调味。"),
        ],
      ),
      "corn": (
        source: null,
        steps: [
          (title: "剥叶并分段", detail: "保留完整玉米粒，去外叶和明显玉米须，用清水冲净。大根可掰成两段。"),
          (title: "蒸盘留出空隙", detail: "蒸锅加足水，水开后放入玉米，玉米间留缝让蒸汽流动。"),
          (title: "检查靠芯的玉米粒", detail: "粒变饱满后用筷子取一粒，稍凉再试软硬。夹出后先冷却，避免拿湿热的芯。"),
        ],
      ),
      "cucumber": (
        source: "https://thewoksoflife.com/smashed-asian-cucumber-salad/",
        steps: [
          (title: "洗净黄瓜并准备拌汁", detail: "使用干净刀板。黄瓜冲洗后擦干，拍裂切成一口长的段。准备蒜末和香醋。"),
          (title: "先去掉多余水分", detail: "黄瓜装碗，拌一点盐后静置片刻，倒掉渗出的水。蒜、香醋按口味加。"),
          (title: "临上桌拌匀", detail: "把拌汁沿碗边倒入，用筷子翻匀。暂不吃时盖好冷藏，临上桌再搅一次。"),
        ],
      ),
      "peanut": (
        source: null,
        steps: [
          (title: "挑洗花生", detail: "挑去有霉斑、气味不正常的花生。剩下的淘洗干净，放进能留出防溢空间的锅。"),
          (title: "加水慢煮", detail: "用水没过花生，加少量盐，大火煮沸后转小火。"),
          (title: "小火慢煮", detail: "留意水量和溢锅。煮的时间随浸泡时间和颗粒大小变化。"),
          (title: "取一粒试软硬", detail: "夹一粒放凉后尝口感，达到偏脆或软糯的目标后沥水装盘。有花生忌口的餐桌请分开处理。"),
        ],
      ),
      "cold_tofu": (
        source: null,
        steps: [
          (title: "确认豆腐适合凉拌", detail: "查看包装上的食用说明。不能直接吃的豆腐先按说明充分加热，再放到干净容器降温。"),
          (title: "切块并分装调料", detail: "用清洁刀板切大块。葱洗净沥干切末，少量盐或生抽单独放碗搅开。"),
          (title: "拌好即食", detail: "沿豆腐边浇上调味，轻轻拌，不要大力搅碎。稍后吃就先冷藏。"),
        ],
      ),
      "shrimp": (
        source: null,
        steps: [
          (title: "提前剥虾备蒜", detail: "生虾去壳、去虾线并拍干。蒜切细，准备干净的熟食盘，生虾盘不要直接拿来装熟虾。"),
          (title: "中火分批炒", detail: "热锅放少量油，蒜末炒香即下虾。让虾尽量贴锅，翻面后继续炒到虾肉变为不透明。"),
          (title: "检查厚处后出锅", detail: "挑最厚的一只切开核对熟度。虾已熟就离火，避免一直在热锅里变老。"),
        ],
      ),
      "soup": (
        source: "https://thewoksoflife.com/tomato-egg-drop-soup/",
        steps: [
          (title: "备番茄和蛋液", detail: "番茄去蒂切小块。鸡蛋打散，放在方便细流倒出的碗里。盐或其它汤底调味提前备好。"),
          (title: "熬出番茄汤底", detail: "锅热后少量油炒软番茄，加水到想要的汤量，煮到汤有番茄色。尝味后加盐。"),
          (title: "细流淋蛋", detail: "汤保持小沸，缓缓绕圈淋入蛋液，等其定型后轻推一次。蛋花全部凝固再关火。"),
        ],
      ),
      "steam_egg": (
        source: "https://thewoksoflife.com/steamed-egg/",
        steps: [
          (
            title: "把蛋液兑匀",
            detail: "打散鸡蛋，按蛋液体积加入约等量到一倍半温水，先少量加盐。用细筛去泡或撇掉表面泡沫，倒入浅耐热碗。",
          ),
          (title: "小火隔水蒸", detail: "蒸锅上汽后放碗，碗上盖一个耐热盘挡水滴。"),
          (title: "隔水蒸蛋", detail: "留意水量，保持稳定蒸汽，避免猛沸把表面蒸成蜂窝。"),
          (
            title: "轻晃检查中心",
            detail: "用隔热手套稍晃碗，中心没有流动蛋液才出锅。开盖朝远离身体的一侧，表面调味后趁温吃。",
          ),
        ],
      ),
      "snow_chicken": (
        source: "https://thewoksoflife.com/chicken-snow-peas-stir-fry/",
        steps: [
          (title: "分别备鸡肉和荷兰豆", detail: "鸡腿肉斜切薄片，用少量盐与淀粉抓匀。荷兰豆去两端和老筋，洗后沥水。"),
          (title: "鸡肉先入锅", detail: "中火热油，肉片下锅后用锅铲划散，翻到各面变色。加入蒜和荷兰豆，快炒至豆荚变亮。"),
          (title: "检查并调味收汁", detail: "核对最大肉片的厚处已经熟透。若锅干就加一小勺水，烧至汁少后再尝味出锅。"),
        ],
      ),
      "eggplant": (
        source: "https://thewoksoflife.com/chinese-eggplant-garlic-sauce/",
        steps: [
          (title: "切茄子和蒜", detail: "茄子洗净后切约一指粗的条，蒜切末。准备一点生抽和醋调匀。"),
          (
            title: "少油把茄条炒软",
            detail: "中火热锅后薄薄放油，茄条平铺分批煎，用锅铲翻到几面变软。锅干可加少量水盖一会儿。",
          ),
          (title: "回锅挂汁", detail: "炒香一部分蒜末，再放回茄条和料汁。翻到茄肉吸汁、没有硬芯时出锅。"),
        ],
      ),
      "veg_spinach": (
        source: "https://thewoksoflife.com/chinese-vegetables-fungi/",
        steps: [
          (title: "先洗薄叶再分梗叶", detail: "菠菜根部容易藏沙，逐棵洗净。沥水后切段，菜梗与叶子分开放。"),
          (title: "先炒菜梗", detail: "食用油热后放蒜末和菜梗，快速翻炒，菜梗开始变软时下叶片。"),
          (title: "叶片熟软再装盘", detail: "继续翻炒至叶片均匀软下来，按口味加少量盐。盛盘时不要把积水一起倒进去。"),
        ],
      ),
      "golden_tofu": (
        source: null,
        steps: [
          (title: "印干老豆腐", detail: "老豆腐切成约一厘米厚片，用干净厨房纸轻压掉表面水，盐先撒很薄一层。"),
          (title: "等底面定型才翻", detail: "不粘锅用中火加少油，把豆腐片留缝放下。小心翻动，等底面能轻推再翻。"),
          (title: "另一面煎黄并装盘", detail: "两面金黄、内部热透后取出。另加蒜末和少量盐调味，酱汁可放碟里蘸着吃。"),
        ],
      ),
      "corn_soup": (
        source: "https://thewoksoflife.com/chicken-corn-egg-drop-soup/",
        steps: [
          (title: "备鸡肉、玉米和蛋液", detail: "鸡肉剁成小块。玉米粒与打散鸡蛋分碗。肉和碗分别使用，不把生肉板拿来摆成品。"),
          (title: "鸡肉和玉米煮成汤", detail: "锅放水和玉米，煮开后下鸡肉，搅开不让肉结团。用小火继续煮到鸡肉熟透，再尝盐。"),
          (title: "小沸时淋蛋", detail: "调小火，让汤面只冒小泡，沿汤面缓缓淋蛋液，确认蛋花凝固后再关火。"),
        ],
      ),
      "veg_cabbage": (
        source: "https://thewoksoflife.com/chinese-vegetables-fungi/",
        steps: [
          (title: "手撕卷心菜", detail: "摘掉外层坏叶，洗净沥水后撕成一口大，粗茎另切薄片。准备蒜末和少量醋。"),
          (title: "热锅先炒厚梗", detail: "中火热油放蒜，再下厚梗翻一会儿，加入其他菜叶。水汽积在锅里时先开盖。"),
          (title: "淋醋立即装盘", detail: "菜叶边缘微卷、仍有脆感时沿锅边加一点醋，翻匀再尝盐。"),
        ],
      ),
      "carrot_potato": (
        source: null,
        steps: [
          (title: "把两种蔬菜切成细丝", detail: "土豆和胡萝卜洗净去皮，切成相近粗细的丝，土豆丝清水冲掉表面淀粉后充分沥干。"),
          (title: "先炒胡萝卜", detail: "热锅放少量油和蒜末，再炒胡萝卜丝。微软后下土豆丝，保持中火翻动。"),
          (title: "尝一根土豆丝", detail: "土豆丝中心没有生硬口感再加盐，喜欢清爽可以沿锅边加少量醋。拌匀即起锅。"),
        ],
      ),
      "vegetable_congee": (
        source: null,
        steps: [
          (title: "备米和胡萝卜", detail: "大米按电饭锅量杯取量，淘米。胡萝卜切小丁。内胆用适合煮粥的米水刻度。"),
          (
            title: "启动煮粥模式",
            detail: "米、胡萝卜和水加入后选煮粥，按设备说明留出防溢空间。没有煮粥模式时按设备安全说明选择做法。",
          ),
          (title: "检查米粒是否开花", detail: "程序结束后先搅匀，从勺底看米粒是否软烂。若太稠，适量加热水，补煮后再调味。"),
        ],
      ),
      "veg_mushroom": (
        source: "https://thewoksoflife.com/chinese-vegetables-fungi/",
        steps: [
          (title: "切匀杏鲍菇", detail: "擦净杏鲍菇，纵向切厚片再切条，蒜切薄片。菇表面水多时先吸干。"),
          (title: "平铺翻炒", detail: "热锅加油，下杏鲍菇平铺，微微上色先翻面。分批处理会比堆在一起更容易上色。"),
          (title: "加蒜和调味", detail: "最后放蒜片，少量加盐，菇条整体变软且热透后装盘。喜欢更柔软可加极少量水短焖。"),
        ],
      ),
    };
