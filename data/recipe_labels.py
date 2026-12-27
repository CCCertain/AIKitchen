"""Reviewed culinary labels for the Wechef 501-recipe catalog.

The caller joins recipes to the review snapshot by stable ID and supplies the
cuisine separately. Use exact dish names for the exceptions so that, for
example, a 水煮鱼 decision cannot spread to every recipe containing 水煮.
"""

import re


# Classify the finished dish first. A meat topping does not turn a rice bowl
# into a side dish. Keep soups, including meat soups, in their own category.
_CATEGORY = {
    "主食": "羊排焖面 奶酪培根通心粉 台式卤肉饭 澳门湿版免治牛肉饭 米粥 小米粥 皮蛋瘦肉粥 银耳莲子粥 莴笋叶煎饼",
    "汤": "西红柿豆腐汤羹 鸡蛋花",
    "甜点": "拔丝土豆",
}

# 素菜 is a culinary category, not an allergy or vegan guarantee. Eggs and
# dairy count as vegetarian sides. Look for actual meat, seafood, animal fat
# and fish sauces in the ingredients, not substrings like 肉 in 肉香味 or
# 鱼 in 蒸鱼豉油. Stock of unknown origin is not reliable evidence of meat.
_MEAT = re.compile(
    r"五花肉|午餐肉|火腿|腊肠|腊肉|培根|肉末|肉馅|肉丝|肉片|肉丁|"
    r"[猪牛羊鸡鸭鱼蟹]肉|鸡胸|鸡腿|排骨|猪油|虾皮|虾仁|虾米|虾酱|鱼露"
)

# Meal suitability, not the hour of the day. Keep the breakfast-only staples
# distinct from dishes that can also be served for lunch or dinner.
_BREAKFAST = frozenset("嘎巴菜 济南甜沫 胡辣汤 煎饼果子 武汉面窝 牛奶燕麦 燕麦鸡蛋饼 美式松饼".split())
_BOTH = frozenset("""
    粘豆包 糊塌子 鸡蛋灌饼 山东煎饼 手抓饼 莴笋叶煎饼 茄子肉煎饼 蛋煎糍粑
    蒸花卷 鲜肉烧卖 水晶虾饺 醪糟小汤圆 宁波汤圆 鸡蛋三明治 烤包子
    米粥 小米粥 皮蛋瘦肉粥 桂圆红枣粥 银耳莲子粥
    太阳蛋 完美水煮蛋 溏心蛋 茶叶蛋 微波炉荷包蛋 美式炒蛋 日式厚蛋烧 鸡蛋花
    西红柿鸡蛋挂面 港式云吞面 刀削面 老友猪肉粉 南昌拌粉 九江萝卜饼
    三鲜豆皮 沙县扁肉 越南牛肉河粉 片儿川 嘉兴肉粽 炒肝
    无厨师机蜂蜜面包 港式菠萝包 西多士 英式司康
""".split())
_REGULAR = frozenset("""
    肉饼炖蛋 包菜炒鸡蛋粉丝 韩国麻药鸡蛋 麻辣减脂荞麦面 老干妈拌面
    微波炉蛋糕 耳朵眼炸糕
""".split())

# Review the dominant tastes of the specified recipe. Peppercorns, pepper,
# generic bean paste or a side of dipping sauce alone do not imply 偏辣.
# A small amount of sugar or ketchup likewise does not imply 甜口/酸甜口.
_FLAVORS = {
    "清淡": "完美水煮蛋 水煮玉米 鸡蛋花 炒青菜",
    "咸鲜": """
        杀猪菜 酸菜白肉 门钉肉饼 天津打卤面 瑞金牛肉汤 羊肉泡馍 水盆羊肉
        单县羊肉汤 鸭血粉丝汤 大理砂锅鱼 蚵仔煎 海蛎煎 田螺酿
        玛格丽特披萨 拉条子 刀削面 家常日本豆腐
    """,
    "咸鲜 五香": "南京盐水鸭 平遥牛肉 葫芦鸡",
    "咸鲜 椒盐": "干炸丸子",
    "咸鲜 黑椒": "牛排",
    "咸鲜 奶香": "美式炒蛋",
    "酱香": "炸酱面 酱炖蟹 板栗烧鸡 沙县拌面 番茄红酱",
    "酱香 五香": "德州扒鸡 酱排骨 梅菜扣肉",
    "酱香 咸鲜": "洋葱炒猪肉 澳门湿版免治牛肉饭 煎饼果子 鸡蛋灌饼 可乐炒饭",
    "酱香 甜口": "日式照烧鸡腿 照烧鸡腿饭",
    "酱香 蒜香": "炒肝",
    "葱香 咸鲜": "葱油桂鱼",
    "偏辣": "贵州辣子鸡 干锅花菜",
    "咸鲜 偏辣": "淮南牛肉汤 河南烩面",
    "偏辣 酱香": "台湾牛肉面 肉蟹煲 金针菇日本豆腐煲",
    "偏辣 蒜香": "烤茄子",
    "偏辣 孜然": "孜然牛肉",
    "偏辣 酸辣": "南宁柠檬鸭 傣味柠檬鸡 青木瓜沙拉",
    "酸甜口": "九转大肠 糖拌西红柿 乾隆白菜",
    "酸甜口 咸鲜": "话梅煮毛豆",
    "甜口": "粘豆包 蛋煎糍粑 朱雀汤",
    "甜口 奶香": "港式菠萝包 美式松饼",
    "甜口 咸鲜": "日式厚蛋烧",
}


def _by_name(groups: dict[str, str]) -> dict[str, str]:
    labels = {}
    for label, names in groups.items():
        for name in names.split():
            if name in labels:
                raise ValueError(f"Duplicate review for {name}")
            labels[name] = label
    return labels


_CATEGORY_BY_NAME = _by_name(_CATEGORY)
_FLAVORS_BY_NAME = _by_name(_FLAVORS)


def reviewed_labels(recipe: dict, original: dict) -> dict:
    """Return three reviewed dimensions without mutating the review snapshot."""
    name = recipe["name"]
    if original["name"] != name:
        raise ValueError(f"Recipe name changed for {recipe.get('id')}: {original['name']} → {name}")

    category = _CATEGORY_BY_NAME.get(name, original["category"])
    if category == "素菜" and any(
        _MEAT.search(item.get("name") or item.get("raw", ""))
        for item in recipe["ingredients"]
    ):
        category = "荤菜"

    periods = list(original["meal_periods"])
    if name in _BOTH:
        periods = ["早餐", "正餐"]
    elif name in _BREAKFAST:
        periods = ["早餐"]
    elif name in _REGULAR:
        periods = ["正餐"]

    flavors = list(original["flavors"])
    if name in _FLAVORS_BY_NAME:
        flavors = _FLAVORS_BY_NAME[name].split()
    if {"偏辣", "酸辣", "麻辣"}.intersection(flavors) and "清淡" in flavors:
        flavors.remove("清淡")
    return {"category": category, "meal_periods": periods, "flavors": flavors}
