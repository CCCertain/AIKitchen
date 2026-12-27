"""Tests at the model boundary with no live provider calls."""
import json
from pathlib import Path
import unittest
from unittest.mock import patch

from backend.demo_server import ServiceError, _without_price, assistant_turn, parse_requirement, recommend_menu


class PricePhraseTests(unittest.TestCase):
    def test_shared_mobile_examples(self):
        path = Path(__file__).resolve().parents[1] / "mobile/test/budget_phrases.json"
        for raw, expected in json.loads(path.read_text(encoding="utf8")).items():
            with self.subTest(raw=raw):
                self.assertEqual(_without_price(raw), expected)
                self.assertEqual(_without_price(expected), expected)


@patch("backend.demo_server.configuration", return_value=("test-key", "test-model"))
@patch("backend.demo_server.model_json")
class MobileNoBudgetTests(unittest.TestCase):
    def test_parser_scrubs_text_and_old_form_before_validation(self, model, _):
        model.return_value = {
            "people": 3, "budget_cents": 5000,
            "evidence": {"people": "三人，预算五十元"},
        }
        result = parse_requirement({
            "ignore_budget": True,
            "request": "预算五十元，三人用餐，一共20块鸡肉，不吃辣，买菜别超过50元",
            "form": {"budget_cents": False, "avoid": "香菜"},
        })
        sent = model.call_args.args[1]
        self.assertNotIn("budget_cents", sent["form"])
        self.assertNotIn("五十元", sent["request"])
        self.assertNotIn("50元", sent["request"])
        self.assertIn("20块鸡肉", sent["request"])
        self.assertIn("三人用餐", sent["request"])
        self.assertIn("不吃辣", sent["request"])
        self.assertEqual(sent["form"]["avoid"], "香菜")
        self.assertNotIn("budget_cents", result["intent"])
        self.assertEqual(result["intent"]["evidence"]["people"], "三人")

    def test_mobile_recommendation_ignores_legacy_prices_and_budget(self, model, _):
        model.return_value = {"dish_ids": ["egg"], "reason": "符合忌口"}
        meal = {
            "people": 2, "dish_count": 1, "ignore_budget": True,
            "budget_cents": 1, "request_text": "买菜别超过50元，少盐",
            "intent": {"budget_cents": 1, "evidence": {"budget_cents": "预算1元"}},
        }
        candidate = {"id": "egg", "family": "egg", "total_cents": 999999, "cost_cents": 999999}
        self.assertEqual(recommend_menu({"meal": meal, "candidates": [candidate]}, propose=True)["dish_ids"], ["egg"])
        sent = model.call_args.args[1]
        self.assertNotIn("budget_cents", sent["meal"]["intent"])
        self.assertEqual(sent["meal"]["request_text"], "少盐")
        self.assertEqual(sent["candidates"], [{"id": "egg", "family": "egg"}])

    def test_legacy_web_proposal_keeps_budget_constraint(self, model, _):
        model.return_value = {"dish_ids": ["egg"], "reason": "热菜"}
        meal = {"people": 2, "dish_count": 1, "budget_cents": 100}
        payload = {"meal": meal, "candidates": [{"id": "egg", "family": "egg", "total_cents": 200}]}
        with self.assertRaises(ServiceError):
            recommend_menu(payload, propose=True)
        system, sent, *_ = model.call_args.args
        self.assertIn("总估价不得超过 budget_cents", system)
        self.assertEqual(sent["meal"]["budget_cents"], 100)

    def test_assistant_scrubs_history_context_and_tool_data(self, model, _):
        model.return_value = {"reply": "可以用鸡肉做菜。", "tool_calls": []}
        assistant_turn({
            "context": {
                "brief": {"ignore_budget": True, "people": 3, "intent": {"budget_cents": 5000}},
                "menu": [{"id": "egg", "total_cents": 200}],
            },
            "messages": [
                {"role": "user", "content": "预算五十元，一共20块鸡肉"},
                {"role": "tool", "name": "search_recipes", "arguments": {"price": 3, "query": "买菜3块豆腐"},
                 "content": '{"id":"egg","price_cents":200,"note":"三人，预算100元以内，不吃辣"}'},
            ],
        })
        sent = model.call_args.args[1]
        self.assertEqual(sent["messages"][0]["content"], "一共20块鸡肉")
        self.assertEqual(sent["messages"][1]["arguments"], {"query": "买菜3块豆腐"})
        self.assertEqual(json.loads(sent["messages"][1]["content"])["note"], "三人，不吃辣")
        self.assertNotIn("price_cents", sent["messages"][1]["content"])
        self.assertEqual(sent["context"]["brief"]["people"], 3)
        self.assertEqual(sent["context"]["brief"]["intent"], {})
        self.assertEqual(sent["context"]["menu"], [{"id": "egg"}])

    def test_soft_budget_preserves_words_and_model_choice(self, model, _):
        raw = "四人，预算80元，想吃鱼，清淡，40分钟，适合带饭"
        model.return_value = {"people": 4, "budget_cents": 8000, "max_minutes": 40}
        parsed = parse_requirement({"request": raw, "budget_mode": "soft", "form": {}})
        self.assertEqual(model.call_args.args[1]["request"], raw)
        self.assertIn("软偏好", model.call_args.args[0])
        self.assertNotIn("budget_cents", parsed["intent"])
        meal = {"people": 4, "dish_count": 1, "budget_mode": "soft",
                "budget_cents": 1, "request_text": raw, "intent": parsed["intent"]}
        candidates = [{"id": "egg", "family": "egg"},
                      {"id": "fish", "family": "fish", "total_cents": 9000}]
        model.return_value = {"dish_ids": ["fish"], "reason": "清淡鱼菜，方便带饭"}
        payload = {"meal": meal, "candidates": candidates}
        self.assertEqual(recommend_menu(payload, propose=True)["dish_ids"], ["fish"])
        system, data, *_ = model.call_args.args
        self.assertEqual(data["meal"]["request_text"], raw)
        self.assertIn("相对成本", system)
        self.assertIn("标签未覆盖", system)
        self.assertNotIn("忽略自由描述", system)
        self.assertNotIn("budget_cents", data["meal"])
        self.assertNotIn("total_cents", data["candidates"][1])
        model.return_value = {"dish_ids": ["invented"], "reason": "无效"}
        with self.assertRaises(ServiceError):
            recommend_menu(payload, propose=True)

    def test_soft_assistant_keeps_followup(self, model, _):
        model.return_value = {"reply": "可以搭配豆腐。", "tool_calls": []}
        assistant_turn({
            "context": {"brief": {"budget_mode": "soft", "request": "预算80元", "price": 1}},
            "messages": [{"role": "user", "content": "改成人均30块，买菜3块豆腐"}],
        })
        system, data, *_ = model.call_args.args
        self.assertIn("软偏好", system)
        self.assertEqual(data["context"]["brief"]["request"], "预算80元")
        self.assertNotIn("price", data["context"]["brief"])
        self.assertEqual(data["messages"][0]["content"], "改成人均30块，买菜3块豆腐")
