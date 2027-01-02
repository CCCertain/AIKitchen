"""List published recipe steps that need an attendance and dependency review.

This is a read-only screening tool. A keyword hit is not permission to change
the recipe or to mark a wait as hands-free.
"""

import argparse
import csv
import json
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from backend.recipe_art import step_signature


REST = re.compile(
    r"冷藏|冷冻|静置|醒发|发酵|腌制|浸泡|泡发|放凉|晾凉|凝固|风干|晾干|解冻|回温|过夜|过宿"
    r"|\b(?:chill|freeze|rest|rise|proof|marinate|soak|cool|refrigerate)\b",
    re.I,
)
HEAT = re.compile(
    r"(?:焖|炖|蒸|烤|煮|烧|卤|煲|加热|微波).{0,12}(?:\d+\s*(?:分钟|小时)|至|到)"
    r"|\b(?:simmer|steam|bake|roast|microwave).{0,36}\d+\s*(?:minutes?|hours?)\b",
    re.I,
)
TIME = re.compile(r"\d+\s*(?:[～~—–-]\s*\d+\s*)?(?:分钟|小时|秒|minutes?|hours?|seconds?)", re.I)
FOLLOWUP = re.compile(r"(?:后|再|然后|取出|捞出|切|搓|拌|装盘|脱模|冲洗|翻面|关火|收汁|勾芡)")


def rows(catalog="published"):
    manifest = ROOT / "web/recipe_art/manifest.json"
    published_asset = ROOT / "mobile/assets/desktop/recipe_library.json"
    base_asset = ROOT / "mobile/assets/recipe_library.json"
    additions = json.loads(manifest.with_name("additional_recipes.json").read_text(encoding="utf-8"))
    added = {recipe["id"] for recipe in additions["recipes"]}
    recipes = json.loads((published_asset if catalog == "published" else base_asset).read_text(encoding="utf-8"))["recipes"]
    for recipe in recipes:
        source = ("mobile/assets/recipe_library.json" if catalog == "base" else
                  "web/recipe_art/additional_recipes.json" if recipe["id"] in added else
                  "web/recipe_art/manifest.json")
        for number, step in enumerate(recipe["steps"], 1):
            description = f"{step['title']}。{step['detail']}"
            signals = []
            if REST.search(description):
                signals.append("rest_or_cold")
            if HEAT.search(description):
                signals.append("heating_interval")
            if step.get("waitAfter"):
                signals.append("existing_timer")
            if TIME.search(description) and FOLLOWUP.search(description):
                signals.append("timed_followup")
            review_needed = ("rest_or_cold" in signals or "heating_interval" in signals)
            if step.get("waitAfter"):
                screening = "existing_timer"
            elif "cook" not in step["needs"]:
                screening = "already_passive"
            elif review_needed:
                screening = "inspect"
            else:
                screening = "no_new_signal"
            yield {
                "recipe_id": recipe["id"],
                "recipe_name": recipe["name"],
                "step_number": number,
                "source": source,
                "step_signature": step_signature([step]),
                "title": step["title"],
                "detail": step["detail"],
                "minutes": step["minutes"],
                "needs": ",".join(step["needs"]),
                "signals": ",".join(signals),
                "screening": screening,
            }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--catalog", choices=("published", "base"), default="published")
    parser.add_argument("--output", type=Path, help="Write a UTF-8 CSV; otherwise print totals only")
    args = parser.parse_args()
    records = list(rows(args.catalog))
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        with args.output.open("w", newline="", encoding="utf-8-sig") as output:
            writer = csv.DictWriter(output, fieldnames=records[0])
            writer.writeheader()
            writer.writerows(records)
    print(f"{len({r['recipe_id'] for r in records})} recipes; {len(records)} steps; "
          f"{sum(r['screening'] == 'inspect' for r in records)} steps flagged for review")


if __name__ == "__main__":
    main()
