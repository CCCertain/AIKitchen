"""Regenerate the reviewed menu from raw published recipes, never from its own output."""
import argparse
import csv
import io
import json
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from backend.recipe_art import merged_asset
from backend.recipe_tags import cuisines
from data.recipe_energy import estimate_energy
from data.recipe_labels import reviewed_labels
from mobile.sync_desktop_assets import android_catalog

MOBILE = ROOT / "mobile"
REPORT = ROOT / "docs/meal-flow/catalog/reviewed-6dim.csv"

# Conservative product shortlist. Energy alone cannot qualify a dish.
CANDIDATES = set("""
清蒸生蚝 鲤鱼炖白菜 鳊鱼炖豆腐 酱牛肉 清蒸鲈鱼 清蒸武昌鱼 龙井虾仁
傣味柠檬鸡 傣味香茅草烤鱼 青木瓜沙拉 清炒花菜 清蒸南瓜 炒青菜
完美水煮蛋 溏心蛋 微波炉荷包蛋 微波炉蒸蛋 茶叶蛋 凉拌木耳 凉拌金针菇
凉拌黄瓜 菠菜炒鸡蛋 蒜蓉西兰花 蚝油生菜 西葫芦炒鸡蛋 东北老虎菜
蒜泥茄子 剁椒蒸芋头 蒜蓉炒芥蓝 醋溜白菜 南京素什锦 清炒藕带
普罗旺斯炖菜 白灼菜心 藜蒿炒香干 凉拌马兰头 蕨菜炒香干
水煮玉米 燕麦鸡蛋饼 牛奶燕麦 小米粥 皮蛋瘦肉粥 米粥 西红柿鸡蛋挂面
莜面栲栳栳 越南牛肉河粉 勾芡香菇汤 昂刺鱼豆腐汤 番茄牛肉蛋花汤
白萝卜丝清汤 紫菜蛋花汤 西红柿鸡蛋汤 西红柿豆腐汤羹 汽锅鸡
""".split())


def diet(recipe, item):
    foods = " ".join(i["name"] for i in recipe["ingredients"])
    steps = "".join(s["detail"] for s in recipe["steps"])
    if re.search("午餐肉|火腿|五花|肥肉|猪油|黄油|奶油|培根|腊肉|火锅底料|香肠", foods):
        return "非减脂餐", "含加工肉、脂肪较多的原料或浓油底料"
    if re.search("油炸|复炸|炸至|过油|宽油", steps):
        return "非减脂餐", "含油炸或过油步骤"
    if item["calories_kcal"] > 360:
        return "非减脂餐", "超出本产品候选单份估值范围"
    if recipe["name"] in CANDIDATES:
        return "减脂餐", "入选轻食候选，按参考份量搭配"
    return "非减脂餐", "未入选轻食候选"


def build():
    raw = merged_asset(MOBILE / "assets/recipe_library.json",
                       ROOT / "web/recipe_art/manifest.json", enrich=False)
    recipes = json.loads(raw)["recipes"]
    source = {r["id"]: r for r in recipes}
    seeds = json.loads((ROOT / "data/recipe_label_seeds.json").read_bytes())
    mapping = cuisines(MOBILE)
    if len(source) != len(recipes) or source.keys() != seeds.keys() or source.keys() != mapping.keys():
        raise ValueError("Recipe IDs differ across the source, label review and cuisines")
    rows = {}
    report = io.StringIO()
    writer = csv.writer(report, lineterminator="\n")
    writer.writerow("编号 菜名 类别 菜系 餐次 减脂属性 每份估算大卡 估算口径 置信度 口味 推荐依据 菜谱ID".split())
    for number, (key, seed) in enumerate(seeds.items(), 1):
        recipe = source[key]
        name, cuisine = mapping[key]
        if name != recipe["name"]:
            raise ValueError(f"Review cuisine for {key}")
        row = dict(name=name, cuisine=cuisine, **reviewed_labels(recipe, seed))
        row.update(estimate_energy(recipe, row["category"]))
        row["diet_fit"], row["diet_basis"] = diet(recipe, row)
        rows[key] = row
        writer.writerow([number, name, row["category"], cuisine, "、".join(row["meal_periods"]),
                         row["diet_fit"], row["calories_kcal"], row["calorie_basis"],
                         row["calorie_confidence"], "、".join(row["flavors"]), row["diet_basis"], key])
    data = dict(version="501-6dim-r2", calorie_note="按食材和份量估算，仅供参考", recipes=rows)
    return json.dumps(data, ensure_ascii=False, indent=2) + "\n", report.getvalue()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    labels, csv_text = build()
    for path, text, encoding in [(MOBILE / "recipe_tags.json", labels, "utf8"),
                                 (REPORT, csv_text, "utf-8-sig")]:
        if args.check:
            if path.read_text(encoding) != text:
                raise SystemExit(f"Stale labels: {path}")
        else:
            path.write_bytes(text.encode(encoding))
    snapshot = MOBILE / "assets/desktop/recipe_library.json"
    content = android_catalog()[snapshot.name]
    if args.check:
        if snapshot.read_bytes() != content:
            raise SystemExit(f"Stale snapshot: {snapshot}")
    else:
        snapshot.write_bytes(content)
    print("Reviewed", len(json.loads(labels)["recipes"]), "recipes")
