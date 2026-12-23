"""Check the reviewed Android schedule independently of the Flutter build."""

import json
from pathlib import Path
import unittest

from backend.recipe_art import merged_asset
from mobile.sync_desktop_assets import android_catalog, apply_schedule_changes


ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / "mobile" / "assets"


class AndroidCatalogTests(unittest.TestCase):
    def test_sync_reproduces_catalog_and_preserves_all_frames(self):
        built = android_catalog()
        for name, payload in built.items():
            self.assertEqual((ASSETS / "desktop" / name).read_bytes() == payload, True, name)
        name = "recipe_library.json"
        desktop = merged_asset(ASSETS / name, ROOT / "web" / "recipe_art" / "manifest.json")
        source = json.loads(desktop)["recipes"]
        result = json.loads(built[name])["recipes"]
        self.assertEqual(len(source), len(result))
        for before, after in zip(source, result):
            self.assertEqual(before["id"], after["id"])
            self.assertEqual(before["name"], after["name"])
            self.assertEqual(
                [s["image"] for s in before["steps"] if "image" in s],
                [s["image"] for s in after["steps"] if "image" in s],
                after["name"],
            )

    def test_new_source_revision_cannot_receive_old_step_numbers(self):
        overrides = json.loads(
            (ROOT / "mobile" / "recipe_schedule_overrides.json").read_text(encoding="utf-8")
        )
        recipe_id, entry = next(iter(overrides.items()))
        edited = {"id": recipe_id, "name": entry["name"], "steps": [{"detail": "新步骤"}]}
        with self.assertRaisesRegex(ValueError, recipe_id):
            apply_schedule_changes(json.dumps({"recipes": [edited]}), {recipe_id: entry})
