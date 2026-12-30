"""Regression checks for the Chinese directions shipped with the app."""
import json
import re
from pathlib import Path
import unittest


ASSETS = Path(__file__).resolve().parents[1] / "mobile" / "assets"


def load(asset):
    return json.loads((ASSETS / asset).read_bytes())


class RecipeCopyTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.published = load("desktop/recipe_library.json")["recipes"]
        cls.legacy = load("recipe_library.json")["recipes"]
        cls.translations = load("recipe_localizations.json")

    def test_chinese_directions(self):
        for recipe in self.published + self.legacy:
            if recipe["collection"] == "国际菜谱":
                continue
            for index, step in enumerate(recipe["steps"], 1):
                context = (recipe["id"], index)
                for field in ("title", "detail"):
                    self.assertRegex(step[field], r"[一-龥]", context)
                    self.assertNotRegex(step[field], r"[A-Za-z$]|大卸八块|衣服脱光", context)
                text = step["detail"]
                remainder = re.sub(r"{{\d+(?:\.\d+)?:[一-龥]+}}", "", text)
                self.assertNotRegex(remainder, r"[{}]", context)

    def test_localized_steps_align_with_sources(self):
        for recipe in self.legacy:
            if recipe["collection"] != "国际菜谱":
                continue
            rid = recipe["id"]
            translated = self.translations[rid]["steps"]
            count = sum(s["title"] != "清洗炒锅" for s in recipe["steps"])
            self.assertEqual(len(translated), count, rid)
            for index, text in enumerate(translated, 1):
                self.assertRegex(text, r"[一-龥]", (rid, index))
                self.assertNotRegex(text, r"[A-Za-z$]|酱盆|库存|华氏度|英寸|英尺|夸脱|盎司|磅", (rid, index))

    def test_specific_directions(self):
        recipes = {r["name"]: r["steps"] for r in self.published}
        tomato = recipes["糖拌西红柿"]
        self.assertIn("表皮", tomato[2]["detail"])
        self.assertIn("切成 8 块", tomato[3]["detail"])
        soup = recipes["排骨山药玉米汤"]
        self.assertTrue(any("慢炖 40 分钟" in s["detail"] for s in soup))
        self.assertFalse(any(s["detail"].endswith("：") for s in soup))
        self.assertEqual(sum("瓦" in s["detail"] for s in recipes["微波炉蒸蛋"]), 1)
        self.assertTrue(any("9 至 12 倍" in s["detail"] for s in recipes["米粥"]))
