import unittest

from backend.demo_server import ServiceError
from backend.recipe_search import retrieve_recipes, verify_with_evidence


def dish(recipe_id, name, ingredients, *, course="蛋白质菜", resources=("cook", "wok")):
    return {
        "id": recipe_id, "name": name, "family": recipe_id, "course": course,
        "minutes": 12, "price_for_four": 40, "ingredients": ingredients,
        "flavors": [], "tags": [], "origins": [], "methods": ["切配后烹调"], "resources": resources,
    }


class GroundedMenuTest(unittest.TestCase):
    def setUp(self):
        self.catalog = {
            "egg": dish("egg", "番茄炒蛋", ["番茄", "鸡蛋"]),
            "tofu": dish("tofu", "家常豆腐", ["豆腐"]),
            "cold": dish("cold", "拌豆腐", ["豆腐"], resources=("cook",)),
            "nut": dish("nut", "花生拌菜", ["花生"], resources=("cook",)),
        }
        self.meal = {
            "people": 2, "dish_count": 1, "budget_cents": 2500,
            "request_text": "想吃番茄，不吃花生", "excluded": ["花生"], "locked_ids": [],
            "resources": {"cook": ["备餐人"], "wok": ["炒锅"]},
        }

    def retrieve(self, **preferences):
        return retrieve_recipes({
            "meal": self.meal, "eligible_ids": [*self.catalog, "unknown"], **preferences,
        }, self.catalog)

    def test_canonical_records_and_constraints(self):
        self.assertEqual(self.retrieve()[0]["id"], "egg")
        self.assertNotIn("nut", [row["id"] for row in self.retrieve()])
        self.meal["resources"]["wok"] = []
        self.assertEqual([row["id"] for row in self.retrieve()], ["cold"])

    def test_feedback_does_not_override_named_dish(self):
        self.meal["request_text"] = "不知道晚饭吃什么"
        self.assertEqual(self.retrieve(preferred_ids=["tofu"], less_liked_ids=["cold"])[0]["id"], "tofu")
        self.meal["request_text"] = "今天想吃番茄炒蛋"
        self.assertEqual(self.retrieve(less_liked_ids=["egg"])[0]["id"], "egg")

    def test_cooking_history_affects_unspecified_requests(self):
        self.catalog["cold"]["flavors"] = ["清爽"]
        self.catalog["tofu"]["flavors"] = ["咸香"]
        self.meal["request_text"] = "不知道吃什么"
        self.meal["cooking_history"] = [{"id": "tofu", "meals": 2, "tags": ["未验证标签"]}]
        self.assertEqual(self.retrieve()[0]["id"], "tofu")

    def test_device_rank_does_not_bypass_constraints(self):
        self.meal["request_text"] = "不知道吃什么"
        results = self.retrieve(ranked_ids=["nut", "tofu", "cold"])
        self.assertEqual(results[0]["id"], "tofu")
        self.assertNotIn("nut", [row["id"] for row in results])
        with self.assertRaises(ServiceError):
            self.retrieve(ranked_ids=["tofu", "tofu"])
        with self.assertRaises(ServiceError):
            self.retrieve(ranked_ids=["not-a-candidate"])

    def test_evidence_comes_from_record(self):
        result = {"dish_ids": ["egg"], "reason": "番茄有现成食材。"}
        verified = verify_with_evidence(result, self.retrieve(), self.meal, "test-model")
        self.assertEqual(verified["evidence"], [{"recipe_id": "egg", "facts": ["食材：番茄、鸡蛋", "做法：切配后烹调", "厨具：炒锅"]}])
        result["dish_ids"] = ["invented"]
        with self.assertRaises(ValueError):
            verify_with_evidence(result, self.retrieve(), self.meal, "test-model")

    def test_meatless_and_vegan_retrieval_require_ingredient_evidence(self):
        self.catalog["egg"].update(animal_flesh=False, egg_dairy=True, table_role="蛋豆类")
        self.catalog["tofu"].update(animal_flesh=False, egg_dairy=False, table_role="蛋豆类")
        self.catalog["fish"] = dish("fish", "清蒸鱼", ["鱼"])
        self.catalog["fish"].update(animal_flesh=True, egg_dairy=False, table_role="荤菜")
        self.meal["meatless"] = True
        self.assertEqual({row["id"] for row in self.retrieve()}, {"egg", "tofu"})
        self.meal["vegan"] = True
        self.assertEqual([row["id"] for row in self.retrieve()], ["tofu"])

    def test_excluded_locked_dish_and_over_budget_fail(self):
        self.meal["locked_ids"] = ["nut"]
        with self.assertRaises(ServiceError):
            self.retrieve()
        self.meal.update(locked_ids=[], dish_count=2, budget_cents=3900)
        output = {"dish_ids": ["egg", "tofu"],
                  "reason": "测试菜单"}
        with self.assertRaises(ValueError):
            verify_with_evidence(output, self.retrieve(), self.meal, "test-model")


if __name__ == "__main__":
    unittest.main()
