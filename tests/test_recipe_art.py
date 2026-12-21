import json
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

from backend.demo_server import ServiceError
from backend.recipe_art import apply_recipe_art, art_path, check_updated_menu, merged_asset, refresh_index, step_signature


class RecipeArtTests(unittest.TestCase):
    def setUp(self):
        self.recipe = {
            "id": "dish",
            "steps": [{"title": title, "detail": title, "minutes": 1, "needs": ["cook"]}
                      for title in ("洗菜", "切菜", "炒菜", "清洗炒锅")],
        }
        self.library = {"recipes": [self.recipe]}

    def test_gap_does_not_shift_and_cover_is_separate(self):
        overlay = {"dish": {"signature": step_signature(self.recipe["steps"]), "frames": [0, 1, 3]}}
        recipe = apply_recipe_art(self.library, overlay)["recipes"][0]
        self.assertEqual([s.get("image") for s in recipe["steps"]], [1, None, 3, None])
        self.assertNotIn("image", self.recipe["steps"][0])

    def test_changed_original_does_not_get_stale_pictures(self):
        overlay = {"dish": {"signature": step_signature(self.recipe["steps"]), "frames": [0, 1]}}
        self.recipe["steps"][0]["detail"] = "完全不同的操作"
        self.assertIs(apply_recipe_art(self.library, overlay)["recipes"][0], self.recipe)

    def test_revised_steps_supply_the_new_numbering(self):
        steps = [*self.recipe["steps"][:2], self.recipe["steps"][1], self.recipe["steps"][2]]
        overlay = {"dish": {"signature": step_signature(self.recipe["steps"]), "frames": [0, 4], "steps": steps}}
        recipe = apply_recipe_art(self.library, overlay)["recipes"][0]
        self.assertEqual(recipe["steps"][3]["image"], 4)

    def test_existing_cover_and_step_urls_load_independently(self):
        with TemporaryDirectory() as folder:
            root = Path(folder)
            for name in ("dish-0.jpg", "dish-2.jpg", "egg-0.jpg"):
                (root / name).write_bytes(b"sample")
            self.assertEqual(art_path(root, "recipe_covers/dish.jpg"), root / "dish-0.jpg")
            self.assertEqual(art_path(root, "recipe_steps/dish-2.jpg"), root / "dish-2.jpg")
            self.assertIsNone(art_path(root, "recipe_steps/dish-1.jpg"))
            self.assertEqual(art_path(root, "recipe_steps/dish-0.jpg"), root / "dish-0.jpg")
            self.assertEqual(art_path(root, "recipe-egg.jpg"), root / "egg-0.jpg")

    def test_recommendation_uses_resources_from_current_correction(self):
        steps = [{"title": "烘烤", "detail": "入烤箱", "minutes": 25, "needs": ["cook", "oven"]}]
        with TemporaryDirectory() as folder:
            root = Path(folder)
            library, manifest, index = (root / f"{name}.json" for name in ("base", "art", "index"))
            library.write_text(json.dumps(self.library))
            manifest.write_text(json.dumps({"dish": {
                "signature": step_signature(self.recipe["steps"]), "frames": [0, 1], "steps": steps,
            }}))
            index.write_text(json.dumps([{"id": "dish", "resources": ["cook"]}, {"id": "old"}]))
            refresh_index(index, library, manifest)
            self.assertEqual(json.loads(index.read_text(encoding="utf-8")), [{
                "id": "dish", "resources": ["cook", "oven"], "methods": ["烘烤"], "minutes": 25,
            }])


    def test_web_assets_exclude_unpublished_recipes(self):
        with TemporaryDirectory() as folder:
            root = Path(folder)
            covers = root / "recipe_covers.json"
            manifest = root / "manifest.json"
            covers.write_text(json.dumps({"old": {"generated": True}}))
            manifest.write_text(json.dumps({"new": {"frames": [0, 1]}}))
            updated = json.loads(merged_asset(covers, manifest))
            self.assertTrue(updated["new"]["team_updated"])
            self.assertEqual(set(updated), {"new"})
            library = root / "recipe_library.json"
            library.write_text(json.dumps({"recipes": [{"id": "old"}, {"id": "new", "steps": []}]}))
            manifest.write_text(json.dumps({"new": {"frames": [0, 1], "signature": step_signature([])}}))
            self.assertEqual([row["id"] for row in json.loads(merged_asset(library, manifest))["recipes"]], ["new"])
            localizations = root / "recipe_localizations.json"
            localizations.write_text(json.dumps({"new": {"name": "new"}, "old": {"name": "old"}}))
            self.assertEqual(set(json.loads(merged_asset(localizations, manifest))), {"new"})

    def test_web_publishes_text_recipes_with_no_art_or_mobile_changes(self):
        with TemporaryDirectory() as folder:
            root = Path(folder)
            library = root / "recipe_library.json"
            covers = root / "recipe_covers.json"
            artwork = root / "manifest.json"
            additions = root / "additional_recipes.json"
            base = {**self.library, "version": 1}
            library.write_text(json.dumps(base))
            covers.write_text("{}")
            artwork.write_text(json.dumps({"dish": {
                "signature": step_signature(self.recipe["steps"]), "frames": [0, 1]
            }}))
            text_recipe = {**self.recipe, "id": "text"}
            additions.write_text(json.dumps({"recipes": [text_recipe]}))
            effective = json.loads(merged_asset(library, artwork))["recipes"]
            self.assertEqual([recipe["id"] for recipe in effective], ["dish", "text"])
            self.assertEqual(effective[1], text_recipe)
            self.assertEqual(json.loads(merged_asset(covers, artwork))["text"],
                             {"team_updated": True, "text_only": True})
            self.assertEqual(json.loads(library.read_text()), base)
            check_updated_menu({"meal": {"locked_ids": ["text"]}, "eligible_ids": ["text"],
                                "fallback_ids": ["text"]}, artwork)

    def test_web_can_add_art_to_a_previously_text_only_recipe(self):
        with TemporaryDirectory() as folder:
            root = Path(folder)
            library = root / "recipe_library.json"
            covers = root / "recipe_covers.json"
            artwork = root / "manifest.json"
            additions = root / "additional_recipes.json"
            library.write_text(json.dumps(self.library))
            covers.write_text("{}")
            added = {**self.recipe, "id": "extra"}
            additions.write_text(json.dumps({"recipes": [added]}))
            artwork.write_text(json.dumps({"extra": {
                "signature": step_signature(added["steps"]), "frames": [0, 2]
            }}))
            recipe, = json.loads(merged_asset(library, artwork))["recipes"]
            self.assertEqual(recipe["id"], "extra")
            self.assertEqual([step.get("image") for step in recipe["steps"]],
                             [None, 2, None, None])
            self.assertEqual(json.loads(merged_asset(covers, artwork))["extra"],
                             {"generated": True, "team_updated": True})

    def test_web_menu_rejects_older_ids_in_each_input(self):
        with TemporaryDirectory() as folder:
            manifest = Path(folder) / "manifest.json"
            manifest.write_text(json.dumps({"updated": {"frames": [0, 1]}, "no_cover": {"frames": [1]}}))
            valid = {"meal": {"locked_ids": ["updated"]}, "eligible_ids": ["updated"],
                     "ranked_ids": ["updated"], "fallback_ids": ["updated"]}
            check_updated_menu(valid, manifest)
            for field in ("eligible_ids", "ranked_ids", "fallback_ids", "meal"):
                value = {"locked_ids": ["no_cover"]} if field == "meal" else ["no_cover"]
                with self.subTest(field=field), self.assertRaises(ServiceError) as error:
                    check_updated_menu({**valid, field: value}, manifest)
                self.assertEqual(error.exception.status, 422)


if __name__ == "__main__":
    unittest.main()
