"""Offline, approximate kcal per serving, never measured nutrition.

Density and count tables are project inputs from the supplied Wechef
v10-501-tags-6dim generate_501_tags.py, not independently certified data.
Volume, yield, retained frying oil and portion sizes below are explicit
model assumptions for comparing recipes, not dietary recommendations.
"""
from __future__ import annotations

import re
from fractions import Fraction


KCAL_PER_100G: list[tuple[str, float]] = [
    # Oils & fats
    ("食用油", 899), ("植物油", 899), ("花生油", 899), ("菜籽油", 899),
    ("玉米油", 899), ("橄榄油", 884), ("芝麻油", 898), ("香油", 898),
    ("辣椒油", 850), ("红油", 850), ("葱油", 880), ("花椒油", 890),
    ("猪油", 897), ("牛油", 897), ("黄油", 717), ("色拉油", 899), ("油", 899),
    # Nuts & seeds
    ("花生米", 574), ("花生", 567), ("核桃", 654), ("腰果", 553),
    ("杏仁", 578), ("松子", 673), ("黑芝麻", 559), ("白芝麻", 559), ("芝麻", 559),
    ("花生酱", 594), ("芝麻酱", 618),
    # Sugars & sweets
    ("白砂糖", 400), ("白糖", 400), ("细砂糖", 400), ("绵白糖", 400),
    ("冰糖", 397), ("红糖", 389), ("糖浆", 300), ("麦芽糖", 331),
    ("蜂蜜", 321), ("炼乳", 332), ("炼奶", 332), ("淡奶", 140), ("黑白淡奶", 140),
    ("巧克力", 546), ("黑巧克力", 546), ("可可粉", 320),
    ("果酱", 250), ("豆沙", 240), ("枣泥", 260), ("蜜枣", 320), ("话梅", 150),
    ("糖", 400),
    # Dairy
    ("淡奶油", 345), ("稀奶油", 345), ("奶油", 345), ("芝士", 350),
    ("奶酪", 350), ("马苏里拉", 300), ("帕玛森", 420), ("奶粉", 484),
    ("椰浆", 230), ("椰奶", 150), ("酸奶", 72), ("纯牛奶", 64), ("全脂牛奶", 64),
    ("牛奶", 64), ("蛋黄酱", 680), ("沙拉酱", 550),
    # Pork & fatty meats
    ("五花肉", 395), ("肥肉", 637), ("梅花肉", 260), ("猪蹄", 260), ("猪脚", 260),
    ("肘子", 320), ("猪肘", 320), ("扣肉", 390), ("培根", 417), ("腊肉", 498),
    ("腊肠", 508), ("广式腊肠", 508), ("香肠", 350), ("火腿肠", 212), ("火腿", 330),
    ("午餐肉", 229), ("肉松", 396), ("大肠", 196), ("肥肠", 196), ("猪排", 278),
    ("排骨", 278), ("肋排", 278), ("猪骨", 230), ("大骨", 220), ("筒骨", 220),
    ("猪皮", 260), ("猪耳", 190), ("猪肝", 129), ("猪腰", 96), ("猪肚", 110),
    ("猪血", 55), ("里脊", 143), ("瘦肉", 143), ("猪肉末", 240), ("肉末", 240),
    ("肉馅", 240), ("猪肉", 250), ("肉丝", 180), ("肉片", 180),
    # Beef & lamb
    ("肥牛", 320), ("牛腩", 250), ("牛尾", 260), ("牛排", 190), ("牛肉", 125),
    ("牛腱", 118), ("牛肚", 72), ("毛肚", 72), ("牛百叶", 72), ("牛筋", 151),
    ("羊排", 280), ("肥羊", 290), ("羊肉", 203), ("羊腿", 180),
    # Poultry & eggs
    ("鸭肉", 240), ("烤鸭", 337), ("鸭腿", 210), ("鸭血", 58), ("鸭掌", 150),
    ("鸭", 240), ("鹅", 251), ("鸡爪", 254), ("鸡翅", 202), ("鸡腿", 181),
    ("鸡胸", 118), ("鸡胗", 118), ("鸡肝", 121), ("鸡肉", 167), ("乌鸡", 111),
    ("三黄鸡", 190), ("土鸡", 190), ("鸡", 167), ("兔肉", 102), ("兔", 102),
    ("咸鸭蛋", 190), ("皮蛋", 171), ("松花蛋", 171), ("鹌鹑蛋", 160),
    ("蛋黄", 328), ("蛋白", 48), ("鸡蛋", 144), ("鸭蛋", 180),
    # Seafood
    ("三文鱼", 139), ("鳗鱼", 181), ("秋刀鱼", 220), ("带鱼", 127), ("鳕鱼", 88),
    ("鲈鱼", 105), ("桂鱼", 117), ("鳜鱼", 117), ("鲤鱼", 109), ("鲫鱼", 108),
    ("草鱼", 113), ("黑鱼", 85), ("鲶鱼", 144), ("鳊鱼", 135), ("黄鱼", 97),
    ("鱼头", 115), ("鱼片", 105), ("鱼丸", 110), ("鱼", 110),
    ("小龙虾", 90), ("大虾", 93), ("明虾", 93), ("基围虾", 93), ("红虾", 93),
    ("罗氏虾", 93), ("虾仁", 85), ("虾滑", 105), ("虾米", 200), ("海米", 200),
    ("虾皮", 153), ("虾", 93), ("螃蟹", 103), ("梭子蟹", 95), ("蟹", 100),
    ("鱿鱼", 92), ("墨鱼", 83), ("章鱼", 82), ("花蛤", 62), ("蛤蜊", 62),
    ("生蚝", 73), ("牡蛎", 73), ("扇贝", 60), ("瑶柱", 264), ("干贝", 264),
    ("海参", 78), ("鲍鱼", 84), ("海带", 16), ("紫菜", 207), ("裙带菜", 25),
    # Grains, flour & noodles (dry -> cooked factor handled below)
    ("方便面", 472), ("油条", 386), ("手抓饼", 320), ("吐司", 265), ("面包", 265),
    ("面包糠", 390), ("饼干", 433), ("奥利奥", 480), ("蛋糕", 347), ("薯片", 548),
    ("木薯珍珠", 250), ("珍珠", 250),
    ("面粉", 350), ("低筋面粉", 350), ("高筋面粉", 350), ("中筋面粉", 350),
    ("糯米粉", 348), ("玉米淀粉", 355), ("土豆淀粉", 355), ("红薯淀粉", 355),
    ("淀粉", 355), ("生粉", 355), ("粘米粉", 350), ("澄粉", 350),
    ("燕麦", 367), ("荞麦面", 340), ("意大利面", 350), ("意面", 350),
    ("挂面", 348), ("碱水面", 280), ("拉面", 280), ("面条", 260), ("湿面", 240),
    ("米粉", 345), ("米线", 160), ("河粉", 145), ("粉条", 337), ("粉丝", 337),
    ("宽粉", 337), ("凉皮", 117), ("拉皮", 115), ("年糕", 154), ("糍粑", 220),
    ("饺子皮", 245), ("馄饨皮", 245), ("春卷皮", 260), ("大米", 346),
    ("糯米", 348), ("糙米", 348), ("小米", 358), ("紫米", 346), ("黑米", 333),
    ("米饭", 116), ("熟米饭", 116), ("剩米饭", 116), ("粥", 46), ("花卷", 217),
    ("馒头", 223), ("玉米面", 340), ("绿豆", 316), ("红豆", 309), ("黄豆", 359),
    ("鹰嘴豆", 364), ("赤小豆", 309), ("薏米", 357), ("西米", 358),
    ("芋圆", 220), ("汤圆", 310), ("烧仙草", 30), ("龟苓膏", 30), ("冰粉", 15),
    # Tofu & soy
    ("腐竹", 459), ("油豆皮", 409), ("油豆腐", 244), ("豆腐泡", 244),
    ("面筋", 141), ("烤麸", 130), ("干豆腐", 160), ("千张", 160), ("豆腐皮", 160),
    ("香干", 147), ("豆干", 140), ("臭豆腐", 130), ("日本豆腐", 72), ("玉子豆腐", 72),
    ("内酯豆腐", 50), ("嫩豆腐", 62), ("老豆腐", 98), ("北豆腐", 98), ("豆腐", 82),
    ("豆浆", 31),
    # Starchy vegetables & tubers
    ("红薯", 99), ("地瓜", 99), ("紫薯", 106), ("土豆", 77), ("马铃薯", 77),
    ("山药", 57), ("芋头", 81), ("莲藕", 70), ("藕", 70), ("玉米", 106),
    ("板栗", 214), ("栗子", 214), ("南瓜", 23), ("菱角", 98), ("荸荠", 61),
    ("马蹄", 61), ("百合", 162), ("莲子", 344),
    # Vegetables & mushrooms
    ("牛油果", 160), ("毛豆", 123), ("豌豆", 105), ("蚕豆", 104), ("青豆", 110),
    ("蒜苔", 61), ("蒜薹", 61), ("韭菜", 26), ("四季豆", 30), ("豆角", 30),
    ("荷兰豆", 27), ("豇豆", 30), ("西兰花", 34), ("花菜", 24), ("菜花", 24),
    ("胡萝卜", 39), ("洋葱", 40), ("茄子", 23), ("青椒", 22), ("彩椒", 25),
    ("甜椒", 25), ("尖椒", 28), ("辣椒", 35), ("小米辣", 40), ("线椒", 30),
    ("番茄", 19), ("西红柿", 19), ("黄瓜", 16), ("冬瓜", 12), ("丝瓜", 20),
    ("苦瓜", 19), ("西葫芦", 19), ("白萝卜", 21), ("萝卜", 21), ("白菜", 17),
    ("娃娃菜", 15), ("包菜", 24), ("卷心菜", 24), ("圆白菜", 24), ("紫甘蓝", 25),
    ("菠菜", 24), ("青菜", 15), ("油菜", 15), ("生菜", 14), ("油麦菜", 15),
    ("空心菜", 20), ("菜心", 18), ("芥蓝", 22), ("芹菜", 14), ("西芹", 14),
    ("芦笋", 22), ("秋葵", 33), ("豆芽", 18), ("绿豆芽", 18), ("黄豆芽", 44),
    ("春笋", 25), ("冬笋", 40), ("竹笋", 25), ("笋", 25), ("酸菜", 22),
    ("泡菜", 25), ("辣白菜", 28), ("梅干菜", 150), ("雪菜", 25), ("榨菜", 29),
    ("干香菇", 211), ("香菇", 26), ("金针菇", 32), ("杏鲍菇", 31), ("平菇", 24),
    ("口蘑", 24), ("茶树菇", 40), ("鸡枞", 35), ("牛肝菌", 35), ("松茸", 30),
    ("木耳", 27), ("黑木耳", 27), ("银耳", 200), ("蘑菇", 24), ("薄荷", 20),
    ("竹蔗", 45), ("白茅根", 25), ("甘草", 20), ("洛神花", 15), ("陈皮", 30),
    # Fruits
    ("榴莲", 147), ("香蕉", 93), ("芒果", 35), ("苹果", 53), ("雪梨", 51), ("梨", 51),
    ("柿子", 74), ("红枣", 264), ("大枣", 264), ("桂圆", 273), ("枸杞", 258),
    ("葡萄干", 341), ("山楂", 95), ("乌梅", 200), ("柠檬", 35), ("菠萝", 44),
    ("西柚", 33), ("柚子", 42), ("草莓", 32), ("蓝莓", 57), ("桃", 42),
    ("椰子", 241), ("椰肉", 241), ("荔枝", 70), ("橙", 47),
    # Sauces & condiments
    ("豆瓣酱", 180), ("郫县豆瓣", 180), ("甜面酱", 136), ("黄豆酱", 145),
    ("老干妈", 680), ("沙茶酱", 580), ("柱侯酱", 150), ("叉烧酱", 220),
    ("番茄酱", 85), ("番茄沙司", 110), ("咖喱块", 490), ("咖喱", 420),
    ("蚝油", 114), ("生抽", 60), ("老抽", 75), ("酱油", 65), ("味极鲜", 60),
    ("蒸鱼豉油", 65), ("料酒", 100), ("米酒", 120), ("啤酒", 43), ("白酒", 300),
    ("醪糟", 130), ("酒酿", 130), ("腐乳", 138), ("豆豉", 244), ("醋", 30),
    ("陈醋", 35), ("米醋", 20), ("黑胡椒", 250), ("孜然", 375), ("五香粉", 300),
    ("干辣椒", 318), ("花椒", 258), ("大蒜", 128), ("蒜", 128), ("姜", 41),
    ("葱", 30), ("香菜", 31), ("盐", 0), ("食盐", 0), ("海盐", 0),
    ("清水", 0), ("饮用水", 0), ("开水", 0), ("冷水", 0), ("温水", 0), ("沸水", 0),
    ("水", 0), ("冰块", 0), ("红茶", 0), ("绿茶", 0), ("乌龙茶", 0), ("砖茶", 0),
    ("茶叶", 0), ("咖啡粉", 0), ("咖啡", 2), ("香草精", 0), ("豆蔻", 0), ("肉桂", 0),
    ("鸡精", 200), ("味精", 260), ("小苏打", 0), ("泡打粉", 53), ("酵母", 325),
    ("八角", 337), ("桂皮", 247), ("香叶", 313), ("无", 0),
]

DRY_GRAINS = ("面粉", "低筋面粉", "高筋面粉", "中筋面粉", "糯米粉", "大米", "糯米", "糙米", "小米", "紫米", "黑米", "挂面", "意大利面", "意面", "荞麦面", "米粉", "粉条", "粉丝", "燕麦", "绿豆", "红豆", "黄豆", "鹰嘴豆", "薏米", "西米")

UNIT_GRAMS_BY_FOOD: list[tuple[str, float]] = [
    ("鸡蛋", 55), ("鸭蛋", 65), ("咸鸭蛋", 65), ("皮蛋", 60), ("松花蛋", 60),
    ("鹌鹑蛋", 12), ("土豆", 180), ("马铃薯", 180), ("番茄", 160), ("西红柿", 160),
    ("洋葱", 180), ("茄子", 200), ("黄瓜", 180), ("胡萝卜", 120), ("白萝卜", 350),
    ("玉米", 220), ("青椒", 70), ("彩椒", 120), ("甜椒", 120), ("小米辣", 5),
    ("干辣椒", 2), ("辣椒", 15), ("大蒜", 35), ("蒜", 5), ("姜", 20), ("葱", 15),
    ("红枣", 8), ("桂圆", 5), ("苹果", 180), ("梨", 200), ("香蕉", 120),
    ("芒果", 220), ("柠檬", 70), ("吐司", 40), ("花卷", 65), ("馒头", 90),
    ("糍粑", 70), ("豆腐", 300), ("鸡腿", 180), ("鸡翅", 45), ("鸡爪", 35),
    ("虾", 22), ("鱼", 450), ("排骨", 40), ("香肠", 50), ("腊肠", 50),
    ("培根", 25), ("八角", 1.5), ("香叶", 0.5), ("桂皮", 3),
]

GENERIC_UNIT_GRAMS: dict[str, float] = {
    "克": 1.0, "g": 1.0, "千克": 1000.0, "kg": 1000.0,
    "斤": 500.0, "两": 50.0,
    "ml": 1.0, "mL": 1.0, "毫升": 1.0, "l": 1000.0, "L": 1000.0, "升": 1000.0,
    "勺": 13.0, "汤匙": 15.0, "大勺": 15.0, "小勺": 5.0, "茶匙": 5.0,
    "杯": 220.0, "碗": 220.0, "盒": 250.0, "罐": 200.0, "瓶": 330.0,
    "块": 120.0, "片": 15.0, "根": 100.0, "条": 180.0, "只": 150.0,
    "个": 80.0, "颗": 15.0, "粒": 3.0, "瓣": 5.0, "段": 30.0,
    "把": 45.0, "小把": 20.0, "朵": 25.0, "张": 35.0, "节": 120.0, "包": 100.0,
}

CN_NUM = {"半": 0.5, "一": 1, "二": 2, "两": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9, "十": 10}


# Aliases and count estimates are local assumptions. Match long names before
# substrings, e.g. 油麦菜, 酱油 and 蚝油 must not be charged as cooking oil.
_DENSITY = dict(KCAL_PER_100G)
_DENSITY.update({
    "肉量": 250, "前腿肉": 250, "肉沫": 240, "米": 346, "面量": 348,
    "冷饭": 116, "剩饭": 116, "熟饭": 116, "菜椒": 22, "豉油": 65,
    "油麦": 15, "小米椒": 40, "红椒": 35, "红薯粉": 337, "生粉": 355,
    "生菜油": 899, "无盐黄油": 717, "无糖酸奶": 72, "鸡蛋黄": 328,
    "干红辣椒": 318, "黄酒": 100, "白醋": 30, "辣酱": 180, "藤椒油": 890,
    "姜片": 41, "香葱": 30, "蒜瓣": 128, "胡椒": 250, "辣椒粉": 318,
    "猪前肘": 320, "红豆腐乳": 138, "羊后腿肉": 180, "排骨肉": 278, "大排": 278,
    "小米面": 358, "面类材料": 260, "通心粉": 350, "菜类": 24, "青口贝": 62,
    "蔬菜": 24, "螺丝椒": 22, "灯笼椒": 25, "高汤": 15, "蛋清": 48,
    "泡面": 472, "快熟面": 472, "细面": 280, "手擀面": 240, "碱面": 280,
    "溏心蛋": 144, "蛋挞皮": 390, "白葡萄酒": 85, "可乐": 43,
    "五花": 395, "红肠": 350, "小薄饼": 265, "烧卖皮": 245, "莜面": 350,
    "猪脊骨": 230, "鲜海蛎": 73, "蛏子": 62, "干榛蘑": 211, "豆花": 62,
    "卤牛舌": 190, "鲜切面": 240, "木薯粉": 348, "混合坚果": 574,
    "法棍": 265, "汉堡胚": 265, "叉烧肉": 260, "鸡汤": 15, "肉汤": 15,
    "骨汤": 15, "牛肉汤": 15, "鸡高汤": 15, "鱼汤": 15,
})
_FOODS = sorted(_DENSITY, key=len, reverse=True)
_COUNTS = dict(UNIT_GRAMS_BY_FOOD)
_COUNTS.update({
    "包菜": 500, "圆白菜": 500, "卷心菜": 500, "生菜": 200, "青菜": 120,
    "鸡": 900, "鸭": 1250, "三黄鸡": 900, "土鸡": 900, "乌鸡": 900,
    "鸡胸": 180, "香菇": 20, "小米椒": 5, "红椒": 30, "线椒": 15,
    "蒜瓣": 5, "蛋黄": 18, "蛋白": 35, "冰糖": 4, "火腿": 50, "尖椒": 30,
    "大虾": 30, "明虾": 30, "基围虾": 22, "虾仁": 10, "青口贝": 20, "荷兰豆": 5,
    "雪梨": 200, "枸杞": .5, "螺丝椒": 30, "蛋清": 35, "蛋挞皮": 20,
    "苦瓜": 200, "花椒": .2, "猪前肘": 1200, "猪肘": 1200, "肘子": 1200,
    "火腿肠": 45, "泡面": 90, "快熟面": 90, "方便面": 90,
})
_FALLBACK_GRAMS = {
    "枸杞": 5, "芝麻": 5, "白芝麻": 5, "黑芝麻": 5, "花生": 15, "花生米": 20,
    "花生酱": 10, "芝麻酱": 10, "蜂蜜": 10, "酵母": 3, "黄油": 15, "料酒": 10,
    "干辣椒": 5, "辣椒": 15, "小米辣": 10, "花椒": 2, "桂皮": 3, "香叶": 1,
    "高汤": 500, "银耳": 10, "洋葱": 100, "粉条": 50, "鸡蛋": 55,
    "牛肉": 250, "猪肉": 250, "鸡肉": 250, "生粉": 8, "水": 200,
}
_EDIBLE_PART = {"排骨": .7, "肋排": .7, "猪肘": .75, "猪前肘": .75, "肘子": .75,
                "猪蹄": .65, "猪脚": .65, "鸡": .7, "鸭": .7, "虾": .65, "鱼": .7}
_UNITS = {key.lower(): value for key, value in GENERIC_UNIT_GRAMS.items()}
_UNITS.update({"公克": 1, "公斤": 1000, "枚": 55, "头": 35, "棵": 150, "尾": 450})
_WEIGHT = {"g", "克", "公克", "斤", "两", "kg", "千克", "公斤"}
_VOLUME = {"ml", "毫升", "l", "升"}
_NUMBER = r"(?:\d+/\d+|\d+(?:\.\d+)?|[半一二两三四五六七八九十])"
_UNIT = "(?:" + "|".join(sorted(_UNITS, key=len, reverse=True)) + ")"
_MEASURE = re.compile(rf"({_NUMBER})(?:({_UNIT})?[-~～至到—]({_NUMBER}))?({_UNIT})")
_PORTION = {"荤菜": 180, "素菜": 180, "汤": 300, "饮品": 300, "主食": 250, "甜点": 90}


def _number(value):
    return CN_NUM[value] if value in CN_NUM else float(Fraction(value))


def _food(name):
    if re.fullmatch(r"肉(?:\s*\d.*)?", name):
        return "猪肉"
    return next((key for key in _FOODS if key in name), "")


def _convert(food, n, unit):
    if unit in _WEIGHT:
        return n * _UNITS[unit]
    if unit in _VOLUME or unit in ("勺", "汤匙", "大勺", "小勺", "茶匙", "杯", "碗"):
        density = 1
        if _DENSITY.get(food, 0) >= 850:
            density = .92
        elif food in ("大米", "米", "糯米"):
            density = .8
        elif food in ("米饭", "冷饭", "剩饭", "熟饭", "熟米饭"):
            density = .65
        return n * _UNITS[unit] * density
    if unit == "片" and food in ("姜", "姜片", "蒜", "大蒜"):
        return n * 3
    if unit == "片" and food == "香叶":
        return n * .5
    if unit == "把" and food in ("芝麻", "黑芝麻", "白芝麻"):
        return n * 8
    if unit == "瓣" or (unit == "粒" and food in ("蒜", "大蒜", "蒜瓣")):
        return n * 5
    if unit in ("个", "棵", "颗", "枚", "条", "只", "根", "块", "尾", "粒", "头"):
        return n * _COUNTS.get(food, _UNITS[unit])
    return n * _UNITS[unit]


def _grams(ingredient, food, raw):
    """Prefer a stated weight to count units and a range midpoint to an endpoint."""
    raw = re.sub(r"每\d+(?:g|克)[^，、]*?(?=[+或加\d])", "", raw)
    matches = list(_MEASURE.finditer(raw.replace("二分之一", "半")))
    if matches:
        match = next((m for m in matches if m[4] in (_WEIGHT | _VOLUME) - {"斤", "两"}), matches[0])
        first, unit, second, last = match.groups()
        grams = _convert(food, _number(first), unit or last)
        if second:
            grams = (grams + _convert(food, _number(second), last)) / 2
        if match != matches[0] and "每" in raw[matches[0].end():match.start()]:
            grams *= _number(matches[0][1])
        return grams, last not in _WEIGHT | _VOLUME or bool(second)
    unit = ingredient.get("unit", "").lower()
    if unit in _UNITS and ingredient.get("quantity") is not None:
        return _convert(food, float(ingredient["quantity"]), unit), unit not in _WEIGHT | _VOLUME
    factor = re.search(r"份数[*×](\d+(?:\.\d+)?)", raw)
    if factor and food in _COUNTS:
        return float(factor[1]) * _COUNTS[food], True
    if food in _FALLBACK_GRAMS:
        return _FALLBACK_GRAMS[food], True
    if _DENSITY.get(food, 0) >= 850:
        return 8, True
    if ingredient.get("seasoning") or re.search(
        r"适量|少量|少许|蒜|姜|葱|盐|调料|酱|糖|椒粉|香料|醋|料酒|抽|淀粉|生粉|八角|豆豉|香菜|香叶", raw
    ):
        return 5, True
    return _COUNTS.get(food, 100 if food else 30), True


def estimate_energy(recipe: dict, category: str) -> dict:
    """Sum ingredient kcal first, then divide by recipe servings or inferred yield."""
    total = mass = oil = water = 0.
    uncertain = per_person = retained_oil = missing_main = False
    steps = "".join(s.get("detail", "") for s in recipe.get("steps", []))
    ingredients = list(recipe.get("ingredients", []))
    if any("兔肉斤数" in i["name"] for i in ingredients) and not any(
        i["name"].startswith("兔肉") for i in ingredients
    ):
        ingredients.append({"name": "兔肉", "quantity": 500, "unit": "克"})
        uncertain = True
    # Some source lists contain only spice quantities or spoon conversions.
    # Infer a missing protein only if both title and directions support it.
    for title, food in (("肘子", "猪肘"), ("牛肉", "牛肉")):
        if title in recipe.get("name", "") and food in steps and not any(
            title in i["name"] or food in i["name"] or "猪前肘" in i["name"] or
            (food == "牛肉" and re.search("牛腩|牛腱|牛排|牛里脊", i["name"]))
            for i in ingredients
        ):
            ingredients.append({"name": food})
            missing_main = True
    for item in ingredients:
        raw = re.sub(r"\s+", "", item.get("raw") or item["name"]).lower()
        if re.search("份数|每人|每份|/人|一个人可以食用", raw):
            per_person = True
        if re.search(r"米和水放在|水的体积是|碗容量|冷藏时间|最[早晚]时间|油的质量mo|^1[汤茶]匙=|体积可忽略", raw):
            continue
        name = re.split(r"[=（(，,：:]", item["name"])[0]
        food = _food(name)
        if food in ("肉量", "猪肉") and "猪瘦肉" in steps:
            food = "瘦肉"
        kcal = _DENSITY.get(food, 65)
        if "/" in name:
            alternatives = [_food(v) for v in name.split("/")]
            if all(alternatives):
                kcal = sum(_DENSITY[v] for v in alternatives) / len(alternatives)
                uncertain = True
        consumed = re.search(r"实际(?:消耗|用量)约?(\d+(?:\.\d+)?(?:ml|毫升|克|g))", raw)
        grams, approximate = _grams(item, food, consumed[1] if consumed else raw)
        if food in _EDIBLE_PART and not re.search(r"去骨|去壳|去皮|净重", raw):
            grams *= _EDIBLE_PART[food]
            uncertain = True
        uncertain |= approximate or not food or "约" in raw
        if kcal >= 850:
            oil += grams
            retained_oil |= bool(consumed)
            continue
        if not kcal and ("水" in food or "冰块" in food):
            water += grams
            continue
        total += grams * kcal / 100
        # The yield factor changes portions only, never dry ingredient calories.
        yield_ratio = 1.
        if category == "主食":
            if food in DRY_GRAINS + ("米", "面量", "莜面", "通心粉"):
                yield_ratio = 2.4
            elif food in ("碱面", "面条", "拉面", "手擀面", "泡面", "方便面", "快熟面"):
                yield_ratio = 1.6
        mass += grams * yield_ratio

    oil_note = "，按实际耗油量" if retained_oil else ""
    if not oil and re.search(r"热油|放油|倒油|下油|加油|深炸|(?:放入|倒入|加入|锅中).{0,12}(?:食用油|一层油|[毫升克gLl]油)", steps):
        amount = re.search(r"(\d+(?:\.\d+)?)\s*(ml|毫升|克|g)\s*(?:食用)?油", steps.lower())
        oil = _convert("油", float(amount[1]), amount[2]) if amount else 8
        oil_note = "，含步骤用油" if amount else "，补估用油"
        uncertain = True
    if not retained_oil and mass and oil > 45 and (oil > .3 * mass or re.search("油炸|复炸|炸至|捞出控油", steps)):
        # Frying baths are not eaten in full. Model 8 g carried per 100 g food.
        oil = min(oil, mass * .08)
        oil_note = "，按留油估算"
        uncertain = True
    total += oil * 8.99
    mass += oil
    if category in ("汤", "饮品"):
        # Missing broth would otherwise model a soup as its solids alone.
        if (not water and (category == "汤" or "汤" in recipe.get("name", ""))
                and not any("汤" in i["name"] for i in ingredients)):
            water = mass * 2
        mass += water
    if per_person:
        servings, basis = 1, "按食谱每人用量"
    elif recipe.get("servings", 0) and recipe["servings"] > 0:
        servings = recipe["servings"]
        basis = f"按食谱{servings}人份均分"
    else:
        portion = _PORTION[category]
        servings = max(1., mass / portion)
        basis = f"按约{portion}克一份折算" if servings > 1 else "按整份食材估算"
        uncertain = True
    rounded = int(total / servings / 10 + .5) * 10
    return {
        "calories_kcal": rounded,
        "calorie_tag": f"约{rounded}大卡",
        "calorie_basis": basis + ("，补估主料" if missing_main else "") + oil_note,
        "calorie_confidence": "低" if uncertain else "中",
    }
