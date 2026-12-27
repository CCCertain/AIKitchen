"""Checks for reviewed meal periods, categories and flavors in the Android catalog."""

import json
import unittest
from pathlib import Path

from data.recipe_labels import reviewed_labels


MOBILE = Path(__file__).resolve().parents[1] / "mobile"


class RecipeLabelTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        recipes = json.loads((MOBILE / "assets/desktop/recipe_library.json").read_bytes())["recipes"]
        tags = json.loads((MOBILE / "recipe_tags.json").read_bytes())["recipes"]
        cls.labels = {
            recipe["name"]: reviewed_labels(recipe, tags[recipe["id"]])
            for recipe in recipes
        }

    def test_catalog_labels(self):
        self.assertEqual(len(self.labels), 501)
        allowed = set("偏辣 咸鲜 甜口 清淡 酱香 酸甜口 奶香 麻辣 五香 酸辣 蒜香 咖喱 葱香 孜然 椒盐 黑椒".split())
        for name, labels in self.labels.items():
            with self.subTest(name=name):
                self.assertIn(labels["category"], ("荤菜", "主食", "素菜", "甜点", "汤", "饮品"))
                self.assertIn(labels["meal_periods"], (["早餐"], ["正餐"], ["早餐", "正餐"]))
                tastes = labels["flavors"]
                self.assertIn(len(tastes), (1, 2))
                self.assertEqual(len(tastes), len(set(tastes)))
                self.assertTrue(set(tastes) <= allowed)
                if "清淡" in tastes:
                    self.assertFalse({"偏辣", "酸辣", "麻辣"}.intersection(tastes))

    def test_category_uses_dish_role_and_actual_ingredients(self):
        for category, names in {
            "荤菜": "干锅花菜 手撕包菜 炒茄子 上汤娃娃菜 家常日本豆腐 韩式辣白菜",
            "素菜": "清炒花菜 白灼菜心 日式厚蛋烧 干煸四季豆",
            "主食": "台式卤肉饭 羊排焖面 皮蛋瘦肉粥 奶酪培根通心粉",
            "汤": "西红柿豆腐汤羹 羊肉汤",
            "甜点": "拔丝土豆",
        }.items():
            for name in names.split():
                self.assertEqual(self.labels[name]["category"], category, name)

    def test_breakfast_matches_dishes_not_character_fragments(self):
        for name in "武汉面窝 热干面 三鲜豆皮 米粥 美式松饼 西红柿鸡蛋挂面".split():
            self.assertIn("早餐", self.labels[name]["meal_periods"], name)
        for name in "米粥 小米粥 皮蛋瘦肉粥 完美水煮蛋 鲜肉烧卖".split():
            self.assertEqual(self.labels[name]["meal_periods"], ["早餐", "正餐"], name)
        for name in "肉饼炖蛋 包菜炒鸡蛋粉丝 微波炉蛋糕".split():
            self.assertEqual(self.labels[name]["meal_periods"], ["正餐"], name)

    def test_spice_and_sweetness_are_recipe_specific(self):
        for name in "完美水煮蛋 水煮玉米 酸菜白肉 南京盐水鸭 德州扒鸡 炸酱面 天津打卤面".split():
            self.assertFalse({"偏辣", "麻辣", "酸辣"}.intersection(self.labels[name]["flavors"]), name)
        for name in "水煮鱼 水煮肉片 水煮牛肉".split():
            self.assertIn("麻辣", self.labels[name]["flavors"], name)
        for name in "可乐炒饭 济南甜沫 新疆咸奶茶 台湾牛肉面".split():
            self.assertFalse({"甜口", "酸甜口"}.intersection(self.labels[name]["flavors"]), name)
        for name in "港式菠萝包 粘豆包 美式松饼".split():
            self.assertIn("甜口", self.labels[name]["flavors"], name)

    def test_review_does_not_mutate_original_or_read_historical_tags(self):
        recipe = {"name": "测试菜", "ingredients": [{"name": "猪肉末"}], "tags": ["甜口"]}
        original = dict(name="测试菜", category="素菜", flavors=["清淡", "偏辣"], meal_periods=["正餐"])
        revised = reviewed_labels(recipe, original)
        self.assertEqual(revised["category"], "荤菜")
        self.assertEqual(revised["flavors"], ["偏辣"])
        self.assertEqual(original["flavors"], ["清淡", "偏辣"])
        self.assertEqual(original["category"], "素菜")
        with self.assertRaises(ValueError):
            reviewed_labels(dict(recipe, name="改名"), original)
