"""Reviewed publication tags shared by Android and the desktop server."""
import json
import re

CATEGORIES = set("主食 甜点 汤 荤菜 素菜 饮品".split())
FLAVORS = set("甜口 酸甜口 偏辣 清淡 咸鲜 酱香 蒜香 酸辣 麻辣 奶香 五香 咖喱 葱香 孜然 椒盐 黑椒".split())
DIETS = {"减脂餐", "非减脂餐"}


def cuisines(directory):
    groups = json.loads((directory / "recipe_cuisines.json").read_bytes())
    result = {}
    for cuisine, dishes in groups.items():
        for key, name in dishes.items():
            if key in result:
                raise ValueError(f"Duplicate cuisine: {key}")
            result[key] = (name, cuisine)
    return result


def apply_tags(document, directory):
    mapping = cuisines(directory)
    entries = json.loads((directory / "recipe_tags.json").read_bytes())["recipes"]
    stale = CATEGORIES | FLAVORS | DIETS | {"早餐", "正餐", "辣", "酸甜"}
    stale.update(cuisine for _, cuisine in mapping.values())
    for recipe in document["recipes"]:
        key = recipe["id"]
        row = entries.pop(key, None)
        if not row or row["name"] != recipe["name"] or (
                row["name"], row["cuisine"]) != mapping.pop(key, None):
            raise ValueError(f"Review recipe name or cuisine: {key}")
        flavors, meals = row["flavors"], row["meal_periods"]
        kcal = row["calories_kcal"]
        if (row["category"] not in CATEGORIES or row["diet_fit"] not in DIETS
                or meals not in (["早餐"], ["正餐"], ["早餐", "正餐"])
                or not 1 <= len(flavors) <= 2 or len(set(flavors)) != len(flavors)
                or not set(flavors) <= FLAVORS
                or "清淡" in flavors and set(flavors) & {"偏辣", "麻辣", "酸辣"}
                or type(kcal) is not int or kcal <= 0 or row["calorie_tag"] != f"约{kcal}大卡"):
            raise ValueError(f"Invalid labels: {key}")
        keep = [t for t in recipe.get("tags", []) if t not in stale
                and not re.fullmatch(r"约?\s*\d+\s*大卡", t)]
        recipe["tags"] = list(dict.fromkeys([
            *keep, row["category"], row["cuisine"], *meals, row["diet_fit"], *flavors,
        ]))
        recipe["caloriesKcal"] = kcal
        recipe["calorieConfidence"] = row["calorie_confidence"]
        recipe["calorieBasis"] = row["calorie_basis"]
    if entries or mapping:
        raise ValueError(f"Unpublished recipes: {sorted(entries.keys() | mapping.keys())}")
