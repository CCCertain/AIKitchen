# 后端 API 配置模块（`api_config.py` + `/demo/config`）

版本 0.1（2026-12-22）。手机 App 的「我的 → API 配置」页面用于自行配置推荐服务地址、访问口令，并在连接后管理服务端模型 API 配置；后端由 `backend/api_config.py` 与 `python_demo/backend/api_config.py` 统一管理。

## 配置优先级

`运行时配置文件 > 环境变量 > .env 文件 > 默认值`

| 字段 | 环境变量 / `.env` 键 | 默认值 | 说明 |
| --- | --- | --- | --- |
| `api_key` | `DEEPSEEK_API_KEY` | 空 | 模型服务密钥；状态接口只返回尾号掩码 |
| `model` | `AI_MODEL` | `deepseek-flash` | 模型名，只允许字母数字与 `._:/-` |
| `base_url` | `AI_BASE_URL` | `https://api.deepseek.com/chat/completions` | 必须是 `https`；本地调试允许 `http://127.0.0.1` / `localhost`；自动补全 `/chat/completions` |
| `hourly_limit` | `CLOUD_REQUESTS_PER_HOUR` | `60` | 公开部署时每进程每小时模型请求上限，1–1000 |

运行时配置文件默认位于服务端 `.env` 同目录的 `api_config.json`（`backend/demo_server.py` 为 `server/api_config.json`），已加入 `.gitignore`。可用 `DEMO_CONFIG_PATH` 环境变量指定其他路径。Render 默认文件系统为临时盘，重启后运行时配置可能丢失；长期使用建议同时在部署平台配置环境变量或挂载持久磁盘。

## 接口

配置端点需要与服务端相同的 `Authorization: Bearer <KITCHEN_ACCESS_TOKEN>`（公开部署时），且**不计入**每小时模型请求额度。

### `GET /demo/config`

返回脱敏状态，不返回完整 API Key：

```json
{
  "configured": true,
  "model": "deepseek-flash",
  "base_url": "https://api.deepseek.com/chat/completions",
  "key_preview": "***abcd",
  "hourly_limit": 60,
  "sources": {
    "api_key": "runtime",
    "model": "env",
    "base_url": "default",
    "hourly_limit": "default"
  },
  "persisted": true
}
```

`source` 可能为 `runtime`（App 保存的运行时配置）、`env`（环境变量）、`file`（`.env` 文件）、`default`（默认值）；`api_key` 未配置时为 `none`。如果服务端文件无法写入，`persisted` 为 `false` 且返回 `storage_warning`，配置仅在当前进程生效。

### `POST /demo/config`

只提交需要修改的字段；`api_key` 留空或省略表示不修改：

```json
{
  "api_key": "sk-...",
  "model": "deepseek-flash",
  "base_url": "https://api.deepseek.com/chat/completions",
  "hourly_limit": 60
}
```

- 未知字段、非法地址、超范围额度、格式错误的 Key 返回 `400` 和中文错误。
- 不支持的字段不会被静默忽略；空请求返回 `400`（“没有需要保存的修改。”）。
- 成功后立即对在线推荐、做饭助手、排程分析生效，无需重启服务；响应为脱敏后的最新状态（字段同 `GET`）。

### `DELETE /demo/config`

删除全部运行时配置，回退到环境变量 / `.env` / 默认值。

### `DELETE /demo/config/key`

只删除运行时 API Key；如果服务端环境变量或 `.env` 仍提供 Key，状态会继续显示 `configured: true` 且来源为该环境变量 / 文件。

## 安全约束

- 完整 API Key 只在服务端读写，状态接口只返回 `***` 加末四位；
- 模型 API 地址禁止包含账号密码、查询参数或锚点；非本机地址必须 `https`；
- 配置接口与普通业务接口使用同一个访问口令；本地未启用口令时仅适合本机调试；
- 公开部署启动只强制要求有效的 `KITCHEN_ACCESS_TOKEN`，没有密钥时服务可启动并通过 App 配置，模型接口在配置前返回 `503`。

## 手机端入口

`我的 → API 配置`（`mobile/lib/api_settings.dart`）：

1. 填写「后端服务地址」和「访问口令」，点「保存并连接」；本地 USB 调试可填 `http://127.0.0.1:8765` 且口令留空。
2. 连接后页面读取 `/demo/config`，显示模型、地址、Key 掩码、每小时上限和来源。
3. 在「模型 API 管理」修改模型、API 地址、新的 API Key、每小时上限，点「保存 API 配置」；Key 留空表示不修改。
4. 可点「读取当前配置」「测试连接」「清除已保存的 Key」「恢复默认配置」。
5. 手机本地只保存服务地址与访问口令（`model_connection`），不保存模型 API Key；配置后优先于编译时 `KITCHEN_API_URL` 与原生预置口令。

## 代码与测试入口

- 后端配置模块：`backend/api_config.py`、`python_demo/backend/api_config.py`
- 后端路由：`backend/demo_server.py`、`python_demo/backend/demo_server.py`
- 手机端页面与网络层：`mobile/lib/api_settings.dart`、`mobile/lib/model_connection.dart`、`mobile/lib/kitchen_hub.dart`
- 测试：`tests/test_api_config_server.py`、`mobile/test/api_settings_test.dart`