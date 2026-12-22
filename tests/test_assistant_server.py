import unittest
from unittest.mock import patch

from backend.demo_server import ServiceError, assistant_turn


def payload():
    return {
        "messages": [{"role": "user", "content": "把厨师 1 改名叫老王"}],
        "context": {
            "stage": "planning",
            "brief": {"people": 3, "cooks": 2},
            "menu": [{"id": "tomato_egg", "name": "番茄炒蛋"}],
            "cooks": [{"cook": 1, "lane": "备餐人 1", "display_name": "备餐人 1"}],
        },
    }


class AssistantTurnTest(unittest.TestCase):
    def test_returns_structured_tool_calls_from_model(self):
        with patch("backend.demo_server.configuration", return_value=("key", "deepseek-flash")), \
             patch("backend.demo_server.model_json") as model_json:
            model_json.return_value = {
                "reply": "好的，把厨师 1 改名叫老王。",
                "tool_calls": [{"name": "rename_cook", "arguments": {"cook": 1, "name": "老王"}}],
            }
            result = assistant_turn(payload())
        self.assertEqual(result["source"], "deepseek")
        self.assertEqual(result["model"], "deepseek-flash")
        self.assertEqual(result["reply"], "好的，把厨师 1 改名叫老王。")
        self.assertEqual(result["tool_calls"], [{"name": "rename_cook", "arguments": {"cook": 1, "name": "老王"}}])
        system, sent, key, model = model_json.call_args.args
        self.assertIn("手机本地", system)
        self.assertIn("preview_change", system)
        self.assertEqual(key, "key")
        self.assertEqual(model, "deepseek-flash")
        self.assertIn("tools", sent)
        self.assertIn("rename_cook", {tool["name"] for tool in sent["tools"]})
        self.assertEqual(sent["messages"][0]["content"], "把厨师 1 改名叫老王")

    def test_accepts_tool_history_and_rejects_unknown_tool_names(self):
        data = payload()
        data["messages"] = [
            {"role": "user", "content": "把番茄炒蛋换成清蒸鲈鱼"},
            {"role": "assistant", "content": "", "tool_calls": [{"name": "search_recipes", "arguments": {"query": "清蒸鲈鱼"}}]},
            {"role": "tool", "name": "search_recipes", "arguments": {"query": "清蒸鲈鱼"}, "content": '{"ok":true}'},
        ]
        with patch("backend.demo_server.configuration", return_value=("key", "model")), \
             patch("backend.demo_server.model_json", return_value={"reply": "找到了。", "tool_calls": []}):
            self.assertEqual(assistant_turn(data)["reply"], "找到了。")
        data["messages"][2]["name"] = "delete_everything"
        with self.assertRaises(ServiceError):
            assistant_turn(data)

    def test_accepts_cooking_stage_step_tools(self):
        data = payload()
        data["context"]["stage"] = "cooking"
        data["messages"] = [{"role": "user", "content": "开始第一步"}]
        with patch("backend.demo_server.configuration", return_value=("key", "deepseek-flash")), \
             patch("backend.demo_server.model_json") as model_json:
            model_json.return_value = {
                "reply": "开始计时。",
                "tool_calls": [{"name": "start_step", "arguments": {"task_id": "egg-0"}}],
            }
            result = assistant_turn(data)
        self.assertEqual(result["tool_calls"], [{"name": "start_step", "arguments": {"task_id": "egg-0"}}])
        system, sent, _, _ = model_json.call_args.args
        tool_names = {tool["name"] for tool in sent["tools"]}
        self.assertTrue({"start_step", "pause_step", "resume_step", "complete_step", "extend_step"}.issubset(tool_names))
        self.assertIn("start_step", system)
        self.assertIn("stage 是 cooking", system)

    def test_rejects_invalid_request_shapes(self):
        cases = [
            {"messages": [], "context": {}},
            {"messages": [{"role": "system", "content": "x"}], "context": {}},
            {"messages": [{"role": "user", "content": "   "}], "context": {}},
            {"messages": [{"role": "user", "content": "x"}], "context": []},
        ]
        for data in cases:
            with self.subTest(data=data), self.assertRaises(ServiceError):
                assistant_turn(data)

    def test_rejects_invalid_model_output_and_missing_key(self):
        with patch("backend.demo_server.configuration", return_value=("", "model")):
            with self.assertRaises(ServiceError) as missing:
                assistant_turn(payload())
        self.assertEqual(missing.exception.status, 503)

        bad_outputs = [
            {"reply": "x", "tool_calls": [{"name": "format_disk", "arguments": {}}]},
            {"reply": "x", "tool_calls": "no"},
            {"reply": "", "tool_calls": []},
            {"reply": 1, "tool_calls": []},
        ]
        for output in bad_outputs:
            with self.subTest(output=output), \
                 patch("backend.demo_server.configuration", return_value=("key", "model")), \
                 patch("backend.demo_server.model_json", return_value=output):
                with self.assertRaises(ServiceError) as error:
                    assistant_turn(payload())
                self.assertEqual(error.exception.status, 502)


if __name__ == "__main__":
    unittest.main()