import http.client
import json
import os
from pathlib import Path
import tempfile
import threading
import unittest
from unittest.mock import patch

import backend.demo_server as demo
from backend.api_config import ApiConfigStore, ConfigError


class ApiConfigStoreTest(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        root = Path(self.temporary.name)
        self.env_path = root / "server" / ".env"
        self.config_path = root / "server" / "api_config.json"
        self.store = ApiConfigStore(self.env_path, self.config_path)

    def tearDown(self):
        self.temporary.cleanup()

    def test_defaults_and_env_file_fallback(self):
        with patch.dict(os.environ, {}, clear=True):
            status = self.store.status()
        self.assertFalse(status["configured"])
        self.assertEqual(status["model"], "deepseek-flash")
        self.assertEqual(status["base_url"], "https://api.deepseek.com/chat/completions")
        self.assertEqual(status["hourly_limit"], 60)
        self.assertEqual(status["key_preview"], "")
        self.assertEqual(status["sources"]["api_key"], "none")
        self.assertEqual(status["sources"]["model"], "default")

        self.env_path.parent.mkdir(parents=True, exist_ok=True)
        self.env_path.write_text(
            "DEEPSEEK_API_KEY=sk-file123456\n"
            "AI_MODEL=file-model\n"
            "AI_BASE_URL=https://example.com/v1\n"
            "CLOUD_REQUESTS_PER_HOUR=25\n",
            encoding="utf-8",
        )
        with patch.dict(os.environ, {}, clear=True):
            status = self.store.status()
        self.assertTrue(status["configured"])
        self.assertEqual(status["model"], "file-model")
        self.assertEqual(status["base_url"], "https://example.com/v1/chat/completions")
        self.assertEqual(status["hourly_limit"], 25)
        self.assertEqual(status["key_preview"], "***3456")
        self.assertEqual(status["sources"]["api_key"], "file")
        self.assertNotIn("sk-file123456", json.dumps(status))

    def test_runtime_config_overrides_environment_and_persists(self):
        with patch.dict(
            os.environ,
            {
                "DEEPSEEK_API_KEY": "sk-env123456",
                "AI_MODEL": "env-model",
                "AI_BASE_URL": "https://env.example.com",
                "CLOUD_REQUESTS_PER_HOUR": "15",
            },
            clear=True,
        ):
            initial = self.store.status()
            self.assertEqual(initial["sources"]["api_key"], "env")
            updated = self.store.update({
                "api_key": "sk-runtime123456",
                "model": "runtime-model",
                "base_url": "http://127.0.0.1:11434/v1",
                "hourly_limit": 5,
            })
            self.assertTrue(updated["persisted"])
            self.assertEqual(updated["model"], "runtime-model")
            self.assertEqual(updated["base_url"], "http://127.0.0.1:11434/v1/chat/completions")
            self.assertEqual(updated["hourly_limit"], 5)
            self.assertEqual(updated["key_preview"], "***3456")
            self.assertEqual(updated["sources"]["api_key"], "runtime")
            self.assertEqual(self.store.load().api_key, "sk-runtime123456")
            saved = json.loads(self.config_path.read_text(encoding="utf-8"))
            self.assertEqual(saved["model"], "runtime-model")
            self.assertNotIn("sk-runtime123456", json.dumps(updated))

            after_key_clear = self.store.clear("key")
            self.assertEqual(after_key_clear["sources"]["api_key"], "env")
            self.assertTrue(after_key_clear["configured"])
            after_all_clear = self.store.clear()
            self.assertEqual(after_all_clear["model"], "env-model")
            self.assertEqual(after_all_clear["sources"]["model"], "env")
            self.assertFalse(self.config_path.exists())

    def test_clear_restores_defaults_without_environment(self):
        with patch.dict(os.environ, {}, clear=True):
            self.store.update({"api_key": "sk-runtime123456", "hourly_limit": 10})
            cleared = self.store.clear()
        self.assertFalse(cleared["configured"])
        self.assertEqual(cleared["model"], "deepseek-flash")
        self.assertEqual(cleared["hourly_limit"], 60)
        self.assertEqual(cleared["sources"]["api_key"], "none")

    def test_validation_rejects_bad_values_and_unknown_fields(self):
        bad_payloads = [
            {},
            {"unknown": 1},
            {"api_key": "short"},
            {"api_key": "sk-bad key 123456"},
            {"model": "bad model"},
            {"model": ""},
            {"base_url": "http://example.com/chat/completions"},
            {"base_url": "ftp://example.com/chat/completions"},
            {"base_url": "https://user:pass@example.com/chat/completions"},
            {"base_url": "https://example.com/chat/completions?x=1"},
            {"hourly_limit": 0},
            {"hourly_limit": 1001},
            {"hourly_limit": "60"},
            {"hourly_limit": True},
        ]
        for payload in bad_payloads:
            with self.subTest(payload=payload), self.assertRaises(ConfigError):
                self.store.update(payload)


class _FakeResponse:
    def __enter__(self):
        return self

    def __exit__(self, *_args):
        return False

    def read(self):
        return json.dumps({
            "choices": [{
                "finish_reason": "stop",
                "message": {"content": json.dumps({"ok": True})},
            }]
        }).encode("utf-8")


class ApiConfigIntegrationTest(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        root = Path(self.temporary.name)
        self.store = ApiConfigStore(root / "server" / ".env", root / "server" / "api_config.json")
        self.previous_store = demo.api_store
        demo.api_store = self.store

    def tearDown(self):
        demo.api_store = self.previous_store
        self.temporary.cleanup()

    def test_model_json_uses_runtime_base_url(self):
        with patch.dict(os.environ, {}, clear=True):
            self.store.update({"base_url": "https://custom.example.com/v1"})
            with patch("backend.demo_server.urlopen", return_value=_FakeResponse()) as urlopen:
                result = demo.model_json("system", {}, "sk-test123456", "test-model")
        self.assertEqual(result, {"ok": True})
        request = urlopen.call_args.args[0]
        self.assertEqual(request.full_url, "https://custom.example.com/v1/chat/completions")

    def test_hourly_limit_reads_runtime_configuration(self):
        with patch.dict(os.environ, {}, clear=True):
            self.store.update({"api_key": "sk-test123456", "hourly_limit": 1})
        server = demo.MenuServer(("127.0.0.1", 0), demo.Handler, access_token="a" * 32)
        try:
            server.allow_model_request()
            with self.assertRaises(demo.ServiceError) as error:
                server.allow_model_request()
            self.assertEqual(error.exception.status, 429)
        finally:
            server.server_close()

    def test_http_config_routes_manage_without_counting_model_quota(self):
        server = demo.MenuServer(("127.0.0.1", 0), demo.Handler, access_token="a" * 32)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        headers = {"Authorization": "Bearer " + "a" * 32, "Content-Type": "application/json"}
        try:
            port = server.server_address[1]

            def call(verb, path, body=None):
                connection = http.client.HTTPConnection("127.0.0.1", port, timeout=5)
                connection.request(verb, path, body=body, headers=headers)
                response = connection.getresponse()
                data = json.loads(response.read())
                status = response.status
                connection.close()
                return status, data

            with patch.dict(os.environ, {}, clear=True):
                status, data = call("GET", "/demo/config")
                self.assertEqual(status, 200)
                self.assertFalse(data["configured"])

                payload = json.dumps({
                    "api_key": "sk-mobile123456",
                    "model": "deepseek-chat",
                    "hourly_limit": 12,
                }).encode("utf-8")
                status, data = call("POST", "/demo/config", payload)
                self.assertEqual(status, 200)
                self.assertTrue(data["configured"])
                self.assertEqual(data["key_preview"], "***3456")
                self.assertNotIn("sk-mobile123456", json.dumps(data))
                self.assertEqual(data["hourly_limit"], 12)

                status, data = call("DELETE", "/demo/config/key")
                self.assertEqual(status, 200)
                self.assertFalse(data["configured"])

                status, data = call("DELETE", "/demo/config")
                self.assertEqual(status, 200)
                self.assertEqual(data["model"], "deepseek-flash")
            self.assertEqual(len(server.cloud_requests), 0)
        finally:
            server.shutdown()
            server.server_close()
            thread.join(timeout=2)


if __name__ == "__main__":
    unittest.main()