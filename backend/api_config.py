"""Runtime configuration for the model API used by the kitchen demo server.

The store reads configuration in this order (highest priority first):
runtime config file -> environment variables -> .env file -> built-in defaults.
It never returns a full API key to callers; status output only contains a short
masked preview and the source of each value.
"""

from __future__ import annotations

from dataclasses import dataclass
import json
import os
from pathlib import Path
import re
from threading import RLock
from urllib.parse import urlparse

DEFAULT_MODEL = "deepseek-flash"
DEFAULT_MODEL_URL = "https://api.deepseek.com/chat/completions"
DEFAULT_HOURLY_LIMIT = 60

_MODEL_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._:/-]{0,79}$")
_ALLOWED_FIELDS = ("api_key", "model", "base_url", "hourly_limit")
_ENV_KEYS = {
    "api_key": "DEEPSEEK_API_KEY",
    "model": "AI_MODEL",
    "base_url": "AI_BASE_URL",
    "hourly_limit": "CLOUD_REQUESTS_PER_HOUR",
}
_LOCAL_HOSTS = {"127.0.0.1", "localhost", "::1"}


class ConfigError(ValueError):
    """Raised when a caller supplies an invalid API configuration value."""


@dataclass(frozen=True)
class ApiConfig:
    api_key: str
    model: str
    base_url: str
    hourly_limit: int
    sources: dict[str, str]
    persisted: bool


def _read_env_file(path: Path) -> dict[str, str]:
    values: dict[str, str] = {}
    if not path.is_file():
        return values
    try:
        text = path.read_text(encoding="utf-8-sig")
    except OSError:
        return values
    allowed = set(_ENV_KEYS.values())
    for line in text.splitlines():
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        name, sep, value = stripped.partition("=")
        name = name.strip()
        if sep and name in allowed:
            values[name] = value.strip().strip("'\"")
    return values


def validate_api_key(value) -> str:
    if not isinstance(value, str):
        raise ConfigError("API Key 格式有误。")
    key = value.strip()
    if len(key) < 8 or len(key) > 256:
        raise ConfigError("API Key 长度应在 8 到 256 个字符之间。")
    if any(char.isspace() or ord(char) < 32 for char in key):
        raise ConfigError("API Key 不能包含空白或控制字符。")
    return key


def validate_model(value) -> str:
    if not isinstance(value, str):
        raise ConfigError("模型名称格式有误。")
    model = value.strip()
    if not _MODEL_RE.fullmatch(model):
        raise ConfigError("模型名称格式有误，只允许字母、数字和 . _ : / -。")
    return model


def validate_base_url(value) -> str:
    if not isinstance(value, str):
        raise ConfigError("模型 API 地址格式有误。")
    text = value.strip()
    if not text or len(text) > 300:
        raise ConfigError("模型 API 地址格式有误。")
    try:
        parsed = urlparse(text)
        _ = parsed.port
    except ValueError:
        raise ConfigError("模型 API 地址中的端口或主机格式有误。") from None
    if (not parsed.hostname or parsed.username or parsed.password
            or parsed.query or parsed.fragment):
        raise ConfigError("模型 API 地址格式有误，不能包含账号、查询参数或锚点。")
    if parsed.scheme == "http":
        if parsed.hostname not in _LOCAL_HOSTS:
            raise ConfigError("模型 API 地址必须使用 https；本地调试可用 127.0.0.1 或 localhost。")
    elif parsed.scheme != "https":
        raise ConfigError("模型 API 地址必须使用 https；本地调试可用 127.0.0.1 或 localhost。")
    path = parsed.path.rstrip("/")
    if not path:
        path = "/chat/completions"
    elif path.endswith("/v1"):
        path += "/chat/completions"
    normalized = parsed._replace(path=path).geturl()
    if len(normalized) > 300:
        raise ConfigError("模型 API 地址过长。")
    return normalized


def validate_hourly_limit(value) -> int:
    if type(value) is not int or not 1 <= value <= 1000:
        raise ConfigError("每小时请求上限需为 1 到 1000 之间的整数。")
    return value


def _parse_limit(value) -> int | None:
    if type(value) is int:
        return value if 1 <= value <= 1000 else None
    if isinstance(value, str) and value.strip().isdigit():
        number = int(value.strip())
        return number if 1 <= number <= 1000 else None
    return None


def mask_key(key: str) -> str:
    if not key:
        return ""
    if len(key) <= 4:
        return "***"
    return f"***{key[-4:]}"


class ApiConfigStore:
    """Thread-safe runtime API config store with env/.env fallback."""

    def __init__(self, env_path, config_path=None):
        self.env_path = Path(env_path)
        if config_path is not None:
            self.path = Path(config_path)
        else:
            override = os.environ.get("DEMO_CONFIG_PATH", "").strip()
            self.path = Path(override) if override else self.env_path.parent / "api_config.json"
        self._lock = RLock()
        self._fallback: dict = {}
        self._persist_failed = False

    def _read_runtime(self) -> dict:
        if not self.path.is_file():
            return {}
        try:
            data = json.loads(self.path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            return {}
        if not isinstance(data, dict):
            return {}
        runtime: dict = {}
        for field in _ALLOWED_FIELDS:
            if field in data:
                value = data[field]
                if field == "api_key" and isinstance(value, str) and value.strip():
                    runtime[field] = value.strip()
                elif field == "model" and isinstance(value, str) and _MODEL_RE.fullmatch(value.strip()):
                    runtime[field] = value.strip()
                elif field == "base_url" and isinstance(value, str):
                    try:
                        runtime[field] = validate_base_url(value)
                    except ConfigError:
                        pass
                elif field == "hourly_limit" and _parse_limit(value) is not None:
                    runtime[field] = _parse_limit(value)
        return runtime

    def _write_runtime(self, runtime: dict) -> None:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        temporary = self.path.with_name(self.path.name + ".tmp")
        temporary.write_text(
            json.dumps(runtime, ensure_ascii=False, indent=2),
            encoding="utf-8",
        )
        try:
            os.chmod(temporary, 0o600)
        except OSError:
            pass
        temporary.replace(self.path)

    def load(self) -> ApiConfig:
        with self._lock:
            runtime = self._read_runtime()
            if self._fallback:
                runtime.update(self._fallback)
            env_values = os.environ
            file_values = _read_env_file(self.env_path)
            sources: dict[str, str] = {}

            api_key = ""
            sources["api_key"] = "none"
            for name, value in (
                ("runtime", runtime.get("api_key")),
                ("env", env_values.get(_ENV_KEYS["api_key"])),
                ("file", file_values.get(_ENV_KEYS["api_key"])),
            ):
                if isinstance(value, str) and value.strip():
                    try:
                        api_key = validate_api_key(value)
                    except ConfigError:
                        continue
                    sources["api_key"] = name
                    break

            model = DEFAULT_MODEL
            sources["model"] = "default"
            for name, value in (
                ("runtime", runtime.get("model")),
                ("env", env_values.get(_ENV_KEYS["model"])),
                ("file", file_values.get(_ENV_KEYS["model"])),
            ):
                if isinstance(value, str) and value.strip():
                    try:
                        model = validate_model(value)
                    except ConfigError:
                        continue
                    sources["model"] = name
                    break

            base_url = DEFAULT_MODEL_URL
            sources["base_url"] = "default"
            for name, value in (
                ("runtime", runtime.get("base_url")),
                ("env", env_values.get(_ENV_KEYS["base_url"])),
                ("file", file_values.get(_ENV_KEYS["base_url"])),
            ):
                if isinstance(value, str) and value.strip():
                    try:
                        base_url = validate_base_url(value)
                    except ConfigError:
                        continue
                    sources["base_url"] = name
                    break

            hourly_limit = DEFAULT_HOURLY_LIMIT
            sources["hourly_limit"] = "default"
            for name, value in (
                ("runtime", runtime.get("hourly_limit")),
                ("env", env_values.get(_ENV_KEYS["hourly_limit"])),
                ("file", file_values.get(_ENV_KEYS["hourly_limit"])),
            ):
                parsed_limit = _parse_limit(value)
                if parsed_limit is not None:
                    hourly_limit = parsed_limit
                    sources["hourly_limit"] = name
                    break

            persisted = self.path.is_file() and not self._fallback
            return ApiConfig(
                api_key=api_key,
                model=model,
                base_url=base_url,
                hourly_limit=hourly_limit,
                sources=sources,
                persisted=persisted,
            )

    def _status_for(self, config: ApiConfig, persisted: bool | None = None) -> dict:
        status = {
            "configured": bool(config.api_key),
            "model": config.model,
            "base_url": config.base_url,
            "key_preview": mask_key(config.api_key),
            "hourly_limit": config.hourly_limit,
            "sources": config.sources,
            "persisted": config.persisted if persisted is None else persisted,
        }
        if self._persist_failed and not status["persisted"]:
            status["storage_warning"] = "服务端配置文件无法写入，当前配置只在本次进程内生效，重启后会丢失。"
        return status

    def status(self) -> dict:
        return self._status_for(self.load())

    def update(self, payload) -> dict:
        if not isinstance(payload, dict):
            raise ConfigError("配置格式有误。")
        unknown = set(payload) - set(_ALLOWED_FIELDS)
        if unknown:
            raise ConfigError("存在不支持的配置项。")
        changes: dict = {}
        if "api_key" in payload and payload["api_key"] not in (None, ""):
            changes["api_key"] = validate_api_key(payload["api_key"])
        if "model" in payload:
            changes["model"] = validate_model(payload["model"])
        if "base_url" in payload:
            changes["base_url"] = validate_base_url(payload["base_url"])
        if "hourly_limit" in payload:
            changes["hourly_limit"] = validate_hourly_limit(payload["hourly_limit"])
        if not changes:
            raise ConfigError("没有需要保存的修改。")

        with self._lock:
            runtime = self._read_runtime()
            if self._fallback:
                runtime.update(self._fallback)
            runtime.update(changes)
            persisted = True
            try:
                self._write_runtime(runtime)
                self._fallback = {}
                self._persist_failed = False
            except OSError:
                # Keep the change usable for the current process even when the
                # hosting filesystem is read-only; status reports the limitation.
                self._fallback = dict(runtime)
                self._persist_failed = True
                persisted = False
            config = self.load()
        return self._status_for(config, persisted=persisted)

    def clear(self, field: str | None = None) -> dict:
        if field not in (None, "key"):
            raise ConfigError("不支持的清除项。")
        with self._lock:
            runtime = self._read_runtime()
            if self._fallback:
                runtime.update(self._fallback)
            if field == "key":
                runtime.pop("api_key", None)
            else:
                runtime = {}
            persisted = True
            if runtime:
                try:
                    self._write_runtime(runtime)
                    self._fallback = {}
                    self._persist_failed = False
                except OSError:
                    self._fallback = dict(runtime)
                    self._persist_failed = True
                    persisted = False
            else:
                try:
                    if self.path.is_file():
                        self.path.unlink()
                    self._fallback = {}
                    self._persist_failed = False
                except OSError:
                    self._fallback = {}
                    self._persist_failed = True
                    persisted = False
            config = self.load()
        return self._status_for(config, persisted=persisted)