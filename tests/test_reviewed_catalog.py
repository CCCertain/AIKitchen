import json
from pathlib import Path
import tempfile
import unittest

from backend.recipe_art import merged_asset
from backend.recipe_tags import apply_tags

ROOT = Path(__file__).resolve().parents[1]
MOBILE = ROOT / "mobile"


class ReviewedCatalogTests(unittest.TestCase):
    def test_shared_publication(self):
        asset = MOBILE / "assets/recipe_library.json"
        manifest = ROOT / "web/recipe_art/manifest.json"
        desktop = json.loads(merged_asset(asset, manifest))
        android = json.loads((asset.parent / "desktop" / asset.name).read_bytes())
        original_tags = [row["tags"] for row in desktop["recipes"]]
        apply_tags(desktop, MOBILE)
        self.assertEqual(original_tags, [row["tags"] for row in desktop["recipes"]])
        self.assertEqual(len(original_tags), 501)
        for a, b in zip(desktop["recipes"], android["recipes"], strict=True):
            for field in ("id", "name", "tags", "caloriesKcal", "calorieBasis", "calorieConfidence"):
                self.assertEqual(a[field], b[field], a["name"])
            tags = set(a["tags"])
            self.assertEqual(len(tags), len(a["tags"]))
            self.assertEqual(len(tags & {"减脂餐", "非减脂餐"}), 1)
            self.assertNotIn("大卡", "".join(tags))
        by_name = {r["name"]: r for r in desktop["recipes"]}
        for name in "上汤娃娃菜 麻婆豆腐 小龙虾 麻辣减脂荞麦面".split():
            self.assertIn("非减脂餐", by_name[name]["tags"], name)
        self.assertIn("减脂餐", by_name["清蒸鲈鱼"]["tags"])

    def test_mismatched_cuisine_fails_and_cache_invalidates(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            assets = root / "assets"
            assets.mkdir()
            source = assets / "recipe_library.json"
            source.write_text('{"recipes":[{"id":"x","name":"X","steps":[]}]}')
            manifest = root / "manifest.json"
            manifest.write_text('{"x":{"frames":[0],"signature":"test"}}')
            cuisines = root / "recipe_cuisines.json"
            labels = root / "recipe_tags.json"
            row = next(iter(json.loads((MOBILE / labels.name).read_bytes())["recipes"].values()))
            row["name"] = "X"
            labels.write_text(json.dumps({"recipes": {"x": row}}))
            cuisines.write_text(json.dumps({row["cuisine"]: {"x": "X"}}))
            merged_asset(source, manifest)
            cuisines.write_text('{"other":{"x":"X"}}')
            import os
            os.utime(cuisines, (1, 1))
            with self.assertRaisesRegex(ValueError, "x"):
                merged_asset(source, manifest)
