"""Tests for server-side full-catalog proposal mode (no live provider calls)."""
import json
import unittest
from unittest.mock import patch

from backend.catalog_propose import (
    CATALOG_PATH,
    CatalogError,
    build_catalog_proposal_request,
    load_catalog_rows,
    repair_catalog_selection,
    row_staple_type,
    row_table_role,
)
from backend.demo_server import ServiceError, recommend_menu, validate_proposal


RESOURCES = {
    "cook": ["备餐人 1", "备餐人 2", "备餐人 3"],
    "burner": ["灶口 1", "灶口 2"],
    "wok": ["炒锅"],
    "steamer": ["蒸锅"],
    "rice_cooker": ["电饭锅"],
    "board": ["砧板"],
    "oven": [],
    "microwave": ["微波炉"],
}


def tomato_meal(**extra):
    meal = {
        "people": 3,
        "occasion": "家常",
        "budget_mode": "soft",
        "request_text": "冰箱里有西红柿，三个人吃",
        "excluded": [],
        "resources": RESOURCES,
        "inventory": ["番茄"],
        "locked_ids": [],
        "intent": {"include_ingredients": ["西红柿"], "keywords": [], "exclude_terms": []},
    }
    meal.update(extra)
    return meal


@patch("backend.demo_server.configuration", return_value=("test-key", "test-model"))
@patch("backend.demo_server.model_json")
class ServerCatalogProposeTests(unittest.TestCase):
    def test_real_catalog_has_501_published_rows(self, model, _):
        rows = load_catalog_rows(str(CATALOG_PATH))
        self.assertEqual(len(rows), 501)

    def test_pool_is_diverse_and_caps_single_ingredient(self, model, _):
        model_meal, model_pool, _ = build_catalog_proposal_request({"meal": tomato_meal()})
        self.assertGreaterEqual(len(model_pool), 44)
        tomato_primary = [r for r in model_pool if r["main_ingredient"] == "番茄"]
        self.assertLessEqual(len(tomato_primary), 4)
        roles = {r["table_role"] for r in model_pool}
        self.assertIn("荤菜", roles)
        self.assertIn("素菜", roles)
        self.assertIn("主食", roles)
        self.assertEqual(model_meal["inventory"], ["番茄"])
        encoded = json.dumps({"meal": model_meal, "candidates": model_pool}, ensure_ascii=False)
        self.assertNotIn("budget_cents", encoded)
        self.assertNotIn("total_cents", encoded)
        self.assertNotIn("price", encoded)

    def test_model_returning_four_tomato_dishes_gets_repaired(self, model, _):
        # 模拟模型即使执意返回四道番茄菜，服务端也会在不改变菜数下替换为其他主料。
        all_tomato_ids = [
            "htc_414f79bd9c044d7a0e",  # 西红柿鸡蛋汤
            "htc_d051be3bc11e466c62",  # 糖拌西红柿
            "htc_49e4e1e85bbfe8f859",  # 西红柿鸡蛋挂面
            "htc_2a19546cdca86a1a42",  # 西红柿豆腐汤羹
        ]
        model.return_value = {
            "dish_ids": all_tomato_ids,
            "reason": "冰箱里西红柿多，四道菜都用上。",
        }
        payload = {"mode": "catalog", "meal": tomato_meal(dish_count=4)}
        result = recommend_menu(payload, propose=True)
        self.assertEqual(result["source"], "deepseek")
        self.assertEqual(len(result["dish_ids"]), 4)
        self.assertEqual(len(set(result["dish_ids"])), 4)
        self.assertEqual(model.call_count, 1, "repair should avoid unnecessary retry calls")

        rows = {r["id"]: r for r in load_catalog_rows(str(CATALOG_PATH))}
        primaries = [rows[did]["primary_ingredient"] for did in result["dish_ids"]]
        self.assertEqual(len([p for p in primaries if p]), len(set(p for p in primaries if p)))
        main_sets = [set(rows[did]["main_ingredients"]) for did in result["dish_ids"]]
        for i in range(len(main_sets)):
            for j in range(i + 1, len(main_sets)):
                self.assertFalse(main_sets[i] & main_sets[j], f"dishes {i},{j} share main foods")
        tomato_name_count = sum("西红柿" in rows[did]["name"] or "番茄" in rows[did]["name"] for did in result["dish_ids"])
        self.assertLessEqual(tomato_name_count, 1)

        # 确认送给模型的请求来自全库候选且不含预算字段，meal 只含条件
        sent = model.call_args.args[1]
        self.assertIn("candidates", sent)
        self.assertGreater(len(sent["candidates"]), 40)
        self.assertNotIn("budget_cents", sent["meal"])
        self.assertIn("main_ingredient", model.call_args.args[0])

    def test_explicit_repeat_and_stale_reason(self, model, _):
        ids = ["htc_414f79bd9c044d7a0e", "htc_d051be3bc11e466c62"]
        quote = "想吃两道西红柿菜"
        model.return_value = {"dish_ids": ids, "reason": "两种番茄做法",
                              "repeat_ingredient": "番茄", "repeat_quote": quote}
        meal = tomato_meal(dish_count=2, request_text=quote)
        payload = {"mode": "catalog", "meal": meal}
        result = recommend_menu(payload, propose=True)
        self.assertEqual(set(result["dish_ids"]), set(ids))
        self.assertEqual(result["reason"], "两种番茄做法")
        meal["request_text"] = "冰箱里有西红柿，三个人吃"
        result = recommend_menu(payload, propose=True)
        self.assertNotEqual(set(result["dish_ids"]), set(ids))
        self.assertNotIn("番茄", result["reason"])

    def test_invalid_model_ids_trigger_single_retry(self, model, _):
        model.side_effect = [
            {"dish_ids": ["not-a-real-id"], "reason": "错"},
            {"dish_ids": ["kung_pao"], "reason": "家常下饭"},
        ]
        payload = {"mode": "catalog", "meal": tomato_meal(dish_count=1)}
        result = recommend_menu(payload, propose=True)
        self.assertEqual(result["dish_ids"], ["kung_pao"])
        self.assertEqual(model.call_count, 2)

    def test_persistent_invalid_model_output_raises_service_error(self, model, _):
        model.return_value = {"dish_ids": ["not-a-real-id"], "reason": "错"}
        payload = {"mode": "catalog", "meal": tomato_meal(dish_count=1)}
        with self.assertRaises(ServiceError):
            recommend_menu(payload, propose=True)
        self.assertEqual(model.call_count, 2)

    def test_exclusions_equipment_and_meatless_are_enforced(self, model, _):
        meal = tomato_meal(
            excluded=["花生", "虾"],
            meatless=True,
            intent={"include_ingredients": ["鱼"], "exclude_terms": ["花生"], "meatless": True},
        )
        _, pool, _ = build_catalog_proposal_request({"meal": meal})
        model.return_value = {"dish_ids": [pool[0]["id"]], "reason": "符合素食与忌口"}
        result = recommend_menu({"mode": "catalog", "meal": meal}, propose=True)
        rows = {r["id"]: r for r in load_catalog_rows(str(CATALOG_PATH))}
        for row in pool:
            self.assertEqual(row["animal_flesh"], False)
            self.assertNotIn("花生", row["ingredients"])
        self.assertEqual(result["dish_ids"], [pool[0]["id"]])

    def test_legacy_locked_dish_outside_501_is_supported(self, model, _):
        locked = {
            "id": "legacy_locked_dish",
            "name": "家传红烧肉",
            "family": "legacy_locked_dish",
            "table_role": "荤菜",
            "course": "荤菜",
            "category": "荤菜",
            "kind": "荤菜",
            "estimated_minutes": 40,
            "animal_flesh": True,
            "egg_dairy": False,
            "ingredient_names": ["五花肉"],
            "main_ingredients": ["五花肉"],
            "primary_ingredient": "五花肉",
            "required_resources": ["wok"],
            "tags": ["家常"],
        }
        meal = tomato_meal(locked_ids=["legacy_locked_dish"], dish_count=2)
        model.return_value = {"dish_ids": ["legacy_locked_dish", "bad_extra"], "reason": "红烧肉配青菜"}
        # bad_extra 不在候选池会触发修复前抛 ValueError；这里给合法候选 ID
        _, pool, _ = build_catalog_proposal_request({"meal": meal, "locked_candidates": [locked]})
        model.return_value = {
            "dish_ids": ["legacy_locked_dish", pool[1]["id"]],
            "reason": "红烧肉配时蔬，咸鲜下饭。",
        }
        result = recommend_menu(
            {"mode": "catalog", "meal": meal, "locked_candidates": [locked]},
            propose=True,
        )
        self.assertIn("legacy_locked_dish", result["dish_ids"])
        self.assertEqual(len(result["dish_ids"]), 2)

    def test_repair_respects_dish_count_and_locked(self, model, _):
        _, pool, _ = build_catalog_proposal_request({"meal": tomato_meal(dish_count=3)})
        fixed = repair_catalog_selection(
            {"dish_ids": [pool[0]["id"], pool[0]["id"]], "reason": "重复测试"},
            pool,
            {"dish_count": 3, "locked_ids": []},
        )
        self.assertEqual(len(fixed["dish_ids"]), 3)
        self.assertEqual(len(set(fixed["dish_ids"])), 3)
    def test_staple_type_noodle_independent_slot_repair_and_prompt(self, model, _):
        meal = tomato_meal(
            staple_type="noodle", dish_count=2,
            request_text="两个人想吃面条", inventory=[],
            intent={"include_ingredients": [], "keywords": [], "exclude_terms": []},
        )
        model_meal, pool, _ = build_catalog_proposal_request({"meal": meal})
        # dish_count 对模型表示含 1 份独立主食的总数 3，另附非主食菜数 2
        self.assertEqual(model_meal["dish_count"], 3)
        self.assertEqual(model_meal["non_staple_dish_count"], 2)
        self.assertEqual(model_meal["staple_type"], "noodle")
        # 候选池中所有非锁定主食都属于 noodle 且为白名单
        pool_staples = [r for r in pool if row_table_role(r) == "主食"]
        self.assertGreaterEqual(len(pool_staples), 8)
        for row in pool_staples:
            self.assertEqual(row_staple_type(row), "noodle")
        # 模拟模型漏选主食（只给 2 道非主食），服务端硬修复补足 1 份面条主食
        non_ids = [r["id"] for r in pool if row_table_role(r) != "主食"][:2]
        model.return_value = {"dish_ids": non_ids, "reason": "按口味配了两道下饭菜。"}
        result = recommend_menu({"mode": "catalog", "meal": meal}, propose=True)
        ids = result["dish_ids"]
        self.assertEqual(len(ids), 3)
        chosen = [dict(r, table_role=r.get("table_role")) for r in model_pool_rows(pool, ids)]
        non_chosen = [r for r in chosen if row_table_role(r) != "主食"]
        st_chosen = [r for r in chosen if row_table_role(r) == "主食"]
        self.assertEqual(len(non_chosen), 2)
        self.assertEqual(len(st_chosen), 1)
        self.assertEqual(row_staple_type(st_chosen[0]), "noodle")
        system_sent = model.call_args.args[0]
        self.assertIn("面条/粉", system_sent)
        self.assertIn("staple_type", system_sent)

    def test_staple_type_none_filters_and_validates(self, model, _):
        meal = tomato_meal(staple_type="none", dish_count=4)
        _, pool, _ = build_catalog_proposal_request({"meal": meal})
        pool_ids = {r["id"] for r in pool}
        # 小米粥（曾被当成汤）、手抓饼（曾被当成荤菜）都不再漏进池子
        self.assertNotIn("htc_8ad51751e8b63ae205", pool_ids)
        self.assertNotIn("htc_6bb8f801a8b8e8c2f2", pool_ids)
        non_ids = [r["id"] for r in pool if row_table_role(r) != "主食"][:4]
        model.return_value = {"dish_ids": non_ids, "reason": "四道清爽家常菜，不含主食。"}
        result = recommend_menu({"mode": "catalog", "meal": meal}, propose=True)
        self.assertEqual(len(result["dish_ids"]), 4)
        self.assertFalse(any(row_table_role(r) == "主食" for r in pool))
        # validate_proposal 对混入非保留主食的结果直接拒绝（单独构造含 1 道主食的候选集模拟模型直出）
        congee_row = next(r for r in load_catalog_rows(str(CATALOG_PATH)) if r["id"] == "htc_8ad51751e8b63ae205")
        extended_pool = [*pool, congee_row]
        bad_ids = [*result["dish_ids"][:3], congee_row["id"]]
        with self.assertRaises(ValueError):
            validate_proposal(
                {"dish_ids": bad_ids, "reason": "模型违规塞入主食"},
                extended_pool,
                {**meal, "dish_count": 4, "non_staple_dish_count": 4},
                "test-model",
            )

    def test_manual_button_rice_overrides_intent_skip_staple(self, model, _):
        meal = tomato_meal(
            staple_type="rice", skip_staple=True, dish_count=2,
            intent={"skip_staple": True, "keywords": [], "exclude_terms": []},
        )
        model_meal, pool, _ = build_catalog_proposal_request({"meal": meal})
        self.assertFalse(model_meal["skip_staple"])
        rice_staples = [r for r in pool if row_table_role(r) == "主食"]
        self.assertTrue(rice_staples, "手动选了米饭时即使 intent.skip_staple=true 也必须有米饭候选")
        for row in rice_staples:
            self.assertEqual(row_staple_type(row), "rice")
        non_ids = [r["id"] for r in pool if row_table_role(r) != "主食"][:2]
        model.return_value = {"dish_ids": non_ids, "reason": "配两道家常菜。"}
        result = recommend_menu({"mode": "catalog", "meal": meal}, propose=True)
        rows = {r["id"]: r for r in pool}
        chosen = [rows[i] for i in result["dish_ids"]]
        self.assertEqual(len(chosen), 3)
        self.assertEqual(len([r for r in chosen if row_table_role(r) == "主食"]), 1)
        self.assertEqual(row_staple_type([r for r in chosen if row_table_role(r) == "主食"][0]), "rice")

    def test_dough_whitelist_excludes_extreme_and_manual_locked_staple_respected(self, model, _):
        meal = tomato_meal(staple_type="dough", dish_count=2)
        _, pool, _ = build_catalog_proposal_request({"meal": meal})
        ids = {r["id"] for r in pool}
        self.assertNotIn("htc_2eb4a45a2e3ddd82b2", ids)  # 披萨饼皮 819 分钟
        self.assertNotIn("htc_c52f0bf257da0b3c73", ids)  # 手工水饺 86 分钟（非白名单）
        # 手动保留一道白名单内面条主食但指定面点：尊重保留主食，不额外加第二份主食
        locked_meal = tomato_meal(
            staple_type="dough", dish_count=2,
            locked_ids=["htc_920d017802b3b131e2"],
        )
        _, pool2, _ = build_catalog_proposal_request({"meal": locked_meal})
        non_ids = [r["id"] for r in pool2 if row_table_role(r) != "主食"][:2]
        model.return_value = {"dish_ids": non_ids, "reason": "保留汤面再加两个菜。"}
        result = recommend_menu({"mode": "catalog", "meal": locked_meal}, propose=True)
        self.assertEqual(len(result["dish_ids"]), 3)
        self.assertIn("htc_920d017802b3b131e2", result["dish_ids"])
        by_id = {r["id"]: r for r in pool2}
        staples = [by_id[i] for i in result["dish_ids"] if row_table_role(by_id[i]) == "主食"]
        self.assertEqual(len(staples), 1)

    def test_invalid_staple_type_rejected_with_400(self, model, _):
        with self.assertRaises(CatalogError) as ctx:
            build_catalog_proposal_request({"meal": tomato_meal(staple_type="pizza")})
        self.assertEqual(ctx.exception.status, 400)


def model_pool_rows(pool, ids):
    by_id = {r["id"]: r for r in pool}
    return [by_id[i] for i in ids]


if __name__ == "__main__":
    unittest.main()
