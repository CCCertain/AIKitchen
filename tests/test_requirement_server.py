import http.client
import json
import threading
import unittest
from unittest.mock import patch

from backend.demo_server import Handler, MenuServer, ServiceError, parse_requirement


class RequirementParseTest(unittest.TestCase):
    def test_returns_structured_intent_and_expands_safety_terms(self):
        with patch("backend.demo_server.configuration", return_value=("key", "deepseek-flash")), \
             patch("backend.demo_server.model_json") as model_json:
            model_json.return_value = {
                "people": 4,
                "dish_count": 4,
                "budget_cents": 12000,
                "scene": "家常",
                "spice_level": "mild",
                "tastes": ["酸甜", "酸辣", "不存在的口味"],
                "exclude_terms": ["海鲜", "葱姜蒜", "牛肉"],
                "include_ingredients": ["鱼", "虾仁", "土豆"],
                "keywords": ["糖醋", "红烧", "bad,keyword"],
                "must_have_courses": ["soup", "staple", "unknown"],
                "min_vegetables": 2,
                "max_minutes": 30,
                "serve_in_minutes": 30,
                "quick": False,
                "goal": "清淡",
                "skill": "简单",
                "meatless": False,
                "vegan": False,
                "skip_staple": False,
                "skip_vegetable": False,
                "meal_ideas": False,
                "evidence": {"people": "一家四口", "spice_level": "微辣但不要太辣"},
                "needs_clarification": ["是否需要把汤也算一道菜？"],
            }
            result = parse_requirement({
                "request": "一家四口晚饭，三菜一汤，预算120元，海鲜过敏，微辣但不要太辣，想吃糖醋的，半小时内上桌",
                "form": {},
            })
        self.assertEqual(result["source"], "deepseek")
        self.assertEqual(result["model"], "deepseek-flash")
        intent = result["intent"]
        self.assertEqual(intent["people"], 4)
        self.assertEqual(intent["dish_count"], 4)
        self.assertEqual(intent["budget_cents"], 12000)
        self.assertEqual(intent["spice_level"], "mild")
        self.assertEqual(intent["tastes"], ["酸甜"])
        self.assertEqual(intent["exclude_terms"], ["虾", "蟹", "贝", "鱼", "葱", "姜", "蒜", "牛肉"])
        self.assertEqual(intent["include_ingredients"], ["土豆"])
        self.assertEqual(intent["keywords"], ["糖醋", "红烧"])
        self.assertEqual(intent["must_have_courses"], ["soup", "staple"])
        self.assertEqual(intent["min_vegetables"], 2)
        self.assertTrue(intent["quick"])
        self.assertEqual(intent["skill"], "轻松")
        self.assertEqual(intent["evidence"], {"people": "一家四口", "spice_level": "微辣但不要太辣"})
        self.assertEqual(intent["needs_clarification"], ["是否需要把汤也算一道菜？"])
        system, sent, key, model = model_json.call_args.args
        self.assertIn("只把用户这餐的自然语言原话翻译成结构化 JSON", system)
        self.assertIn("海鲜/水产/海鲜过敏/不吃海鲜", system)
        self.assertIn("微辣但不要太辣", system)
        self.assertIn("三菜一汤", system)
        self.assertEqual(key, "key")
        self.assertEqual(model, "deepseek-flash")
        self.assertEqual(sent["form"], {})
        self.assertIn("海鲜过敏", sent["request"])

    def test_explicit_form_fields_override_model_and_merge_avoid(self):
        with patch("backend.demo_server.configuration", return_value=("key", "test-model")), \
             patch("backend.demo_server.model_json", return_value={
                 "people": 2,
                 "dish_count": 3,
                 "budget_cents": 5000,
                 "scene": "家常",
                 "spice_level": "hot",
                 "exclude_terms": ["虾"],
                 "needs_clarification": ["原话人数与表单不一致，已按表单为准。"],
             }) as model_json:
            result = parse_requirement({
                "request": "两个人吃，预算50，来点辣",
                "form": {
                    "people": 4,
                    "dish_count": 5,
                    "budget_cents": 20000,
                    "scene": "正式招待",
                    "avoid": "葱姜蒜、海鲜、不吃辣",
                },
            })
        intent = result["intent"]
        self.assertEqual(intent["people"], 4)
        self.assertEqual(intent["dish_count"], 5)
        self.assertEqual(intent["budget_cents"], 20000)
        self.assertEqual(intent["scene"], "正式招待")
        self.assertEqual(intent["spice_level"], "none")
        for term in ("虾", "蟹", "贝", "鱼", "葱", "姜", "蒜", "辣"):
            self.assertIn(term, intent["exclude_terms"])
        self.assertEqual(intent["needs_clarification"], ["原话人数与表单不一致，已按表单为准。"])
        sent = model_json.call_args.args[1]
        self.assertIn("avoid", sent["form"])
        self.assertEqual(sent["form"]["people"], 4)

    def test_normalizes_contradictions_and_bounds(self):
        with patch("backend.demo_server.configuration", return_value=("key", "model")), \
             patch("backend.demo_server.model_json", return_value={
                 "people": 99,
                 "dish_count": 12,
                 "budget_cents": -5,
                 "spice_level": "hot",
                 "tastes": ["酸辣", "酸甜", "酸甜"],
                 "exclude_terms": ["辣", "海鲜"],
                 "include_ingredients": ["虾仁", "土豆"],
                 "must_have_courses": ["vegetable", "staple"],
                 "min_vegetables": None,
                 "vegan": True,
                 "skip_staple": True,
                 "skip_vegetable": False,
                 "needs_clarification": ["a", "b", "c", "d"],
             }):
            intent = parse_requirement({"request": "十道菜全素", "form": {}})[ "intent" ]

        self.assertIsNone(intent["people"])
        self.assertEqual(intent["dish_count"], 8)
        self.assertIn("一桌最多按 8 道菜安排。", intent["needs_clarification"])
        self.assertEqual(len(intent["needs_clarification"]), 3)
        self.assertIsNone(intent["budget_cents"])
        self.assertEqual(intent["spice_level"], "none")
        self.assertEqual(intent["tastes"], ["酸甜"])
        self.assertEqual(intent["exclude_terms"], ["辣", "虾", "蟹", "贝", "鱼"])
        self.assertEqual(intent["include_ingredients"], ["土豆"])
        self.assertTrue(intent["vegan"])
        self.assertTrue(intent["meatless"])
        self.assertTrue(intent["skip_staple"])
        self.assertEqual(intent["must_have_courses"], ["vegetable"])
        self.assertEqual(intent["min_vegetables"], 1)

    def test_form_only_request_skips_model(self):
        with patch("backend.demo_server.configuration") as configuration:
            result = parse_requirement({
                "request": "   ",
                "form": {"people": 3, "budget_cents": 8000, "avoid": "不要香菜"},
            })
        configuration.assert_not_called()
        self.assertEqual(result["source"], "form")
        intent = result["intent"]
        self.assertEqual(intent["people"], 3)
        self.assertEqual(intent["budget_cents"], 8000)
        self.assertEqual(intent["scene"], "家常")
        self.assertEqual(intent["exclude_terms"], ["香菜"])

    def test_mobile_ignore_budget_strips_budget_and_preserves_other_constraints(self):
        with patch("backend.demo_server.configuration", return_value=("key", "model")), \
             patch("backend.demo_server.model_json", return_value={
                 "people": 3,
                 "dish_count": 3,
                 "budget_cents": 5000,
                 "scene": "家常",
                 "tastes": ["清淡"],
                 "exclude_terms": ["香菜"],
                 "include_ingredients": ["鸡蛋", "西红柿"],
                 "evidence": {
                     "people": "三个人吃",
                     "budget_cents": "预算50元",
                     "exclude_terms": "不吃香菜",
                 },
             }) as mock_model:
            result = parse_requirement({
                "request": "三个人吃，不吃香菜，预算50元，清淡家常菜",
                "ignore_budget": True,
                "form": {"people": 3, "budget_cents": 5000, "avoid": "香菜"},
            })

        intent = result["intent"]
        self.assertNotIn("budget_cents", intent)
        self.assertNotIn("budget_cents", intent["evidence"])
        self.assertEqual(intent["people"], 3)
        self.assertEqual(intent["tastes"], ["清淡"])
        self.assertEqual(intent["exclude_terms"], ["香菜"])
        self.assertEqual(intent["include_ingredients"], ["鸡蛋", "西红柿"])
        # Confirm form.budget_cents was also stripped before forwarding to model
        forwarded_payload = mock_model.call_args.args[1]
        self.assertNotIn("budget_cents", forwarded_payload["form"])

    def test_rejects_invalid_payload_and_model_outputs(self):
        cases = [
            {"request": "x" * 801},
            {"request": 1},
            {"request": "x", "form": []},
            {"request": "x", "form": {"people": 0}},
            {"request": "x", "form": {"dish_count": 9}},
            {"request": "x", "form": {"budget_cents": True}},
            {"request": "x", "form": {"scene": "路边摊"}},
            {"request": "x", "form": {"avoid": 1}},
        ]
        for data in cases:
            with self.subTest(data=data), self.assertRaises(ServiceError) as error:
                parse_requirement(data)
            self.assertEqual(error.exception.status, 400)

        with patch("backend.demo_server.configuration", return_value=("", "model")):
            with self.assertRaises(ServiceError) as error:
                parse_requirement({"request": "两个人吃饭"})
        self.assertEqual(error.exception.status, 503)

        with patch("backend.demo_server.configuration", return_value=("key", "model")), \
             patch("backend.demo_server.model_json", return_value=["not", "a", "dict"]):
            with self.assertRaises(ServiceError) as error:
                parse_requirement({"request": "两个人吃饭"})
        self.assertEqual(error.exception.status, 502)


class RequirementRouteTest(unittest.TestCase):
    def test_http_route_returns_structured_intent(self):
        server = MenuServer(("127.0.0.1", 0), Handler)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            port = server.server_address[1]
            connection = http.client.HTTPConnection("127.0.0.1", port, timeout=5)
            body = json.dumps(
                {"request": "", "form": {"people": 2, "avoid": "不要香菜"}},
                ensure_ascii=False,
            ).encode("utf-8")
            connection.request(
                "POST",
                "/demo/requirement/parse",
                body=body,
                headers={"Content-Type": "application/json"},
            )
            response = connection.getresponse()
            data = json.loads(response.read())
            connection.close()
        finally:
            server.shutdown()
            server.server_close()
            thread.join(timeout=2)
        self.assertEqual(response.status, 200)
        self.assertEqual(data["source"], "form")
        self.assertEqual(data["intent"]["people"], 2)
        self.assertEqual(data["intent"]["exclude_terms"], ["香菜"])


if __name__ == "__main__":
    unittest.main()