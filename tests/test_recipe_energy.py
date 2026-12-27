import json
from pathlib import Path
import unittest

from data.recipe_energy import estimate_energy


def estimate(*names, servings=1, category="荤菜", step=""):
    return estimate_energy({
        "servings": servings,
        "ingredients": [{"name": name} for name in names],
        "steps": [{"detail": step}],
    }, category)


class RecipeEnergyTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        root = Path(__file__).resolve().parents[1] / "mobile"
        library = json.loads((root / "assets/desktop/recipe_library.json").read_text("utf-8"))
        cls.recipes = {entry["name"]: entry for entry in library["recipes"]}
        cls.tags = json.loads((root / "recipe_tags.json").read_text("utf-8"))["recipes"]

    def test_servings_and_no_category_clipping(self):
        self.assertEqual(estimate("五花肉500g", servings=2)["calories_kcal"], 990)
        self.assertEqual(estimate("五花肉500g", servings=4)["calories_kcal"], 490)
        self.assertEqual(estimate("白萝卜100g", category="汤")["calories_kcal"], 20)
        self.assertEqual(estimate("猪肉200g")["calorie_confidence"], "中")

    def test_unit_equivalence_and_per_person_formula(self):
        for weight in ("半斤", "5两", "0.25kg", "250克", "200-300g", "200g～300g"):
            with self.subTest(weight=weight):
                result = estimate("肉量=份数 * " + weight, servings=3)
                self.assertEqual(result["calories_kcal"], 630)
                self.assertIn("每人", result["calorie_basis"])
        self.assertEqual(estimate("鸡蛋1/2个")["calories_kcal"], 40)
        self.assertEqual(estimate("鸡蛋2个（约100g）")["calories_kcal"], 140)
        self.assertEqual(estimate("鸡蛋2个（每个约50g）")["calories_kcal"], 140)
        self.assertEqual(estimate("米：100ml-200ml/人")["calories_kcal"], 420)

    def test_water_and_oil(self):
        self.assertEqual(estimate("鸡蛋1个", "水1500ml", servings=0)["calories_kcal"], 80)
        self.assertEqual(estimate("酱油10ml", "蚝油10ml", "油麦菜200克")["calories_kcal"], 50)
        self.assertEqual(estimate("猪肉100克", step="加入份数 * 8ml油")["calories_kcal"], 320)
        self.assertEqual(estimate("猪肉100克", "食用油8ml", step="加入8ml油")["calories_kcal"], 320)
        bath = estimate("猪肉100克", "食用油1L", step="油炸至金黄")
        self.assertEqual(bath["calories_kcal"], 320)
        self.assertIn("留油", bath["calorie_basis"])
        actual = estimate("猪肉100克", "食用油1L（实际消耗约20ml）", step="油炸至金黄")
        self.assertEqual(actual["calories_kcal"], 420)
        self.assertEqual(actual["calorie_confidence"], "低")

    def test_practical_outliers(self):
        pepper = estimate_energy(self.recipes["辣椒炒肉"], "荤菜")
        yugan = estimate_energy(self.recipes["余干辣椒炒肉"], "荤菜")
        self.assertEqual(pepper["calories_kcal"], 420)  # 200 g lean pork, plus step oil
        self.assertIn("步骤用油", pepper["calorie_basis"])
        self.assertEqual(yugan["calories_kcal"], 530)
        self.assertIn("180克", yugan["calorie_basis"])
        for name in ("虎皮肘子", "巴基斯坦牛肉咖喱"):
            result = estimate_energy(self.recipes[name], "荤菜")
            self.assertIn("补估主料", result["calorie_basis"])
            self.assertEqual(result["calorie_confidence"], "低")

    def test_complete_catalog(self):
        self.assertEqual(len(self.recipes), 501)
        for name, recipe in self.recipes.items():
            with self.subTest(name=name):
                category = self.tags[recipe["id"]]["category"]
                result = estimate_energy(recipe, category)
                value = result["calories_kcal"]
                self.assertGreater(value, 0)
                self.assertEqual(value % 10, 0)
                self.assertEqual(result["calorie_tag"], f"约{value}大卡")
                self.assertTrue(result["calorie_basis"])
                self.assertIn(result["calorie_confidence"], ("低", "中"))
                # No dependency on cached kcal or accidental old labels.
                altered = dict(recipe, caloriesKcal=9999, tags=["约9999大卡"])
                self.assertEqual(estimate_energy(altered, category), result)
