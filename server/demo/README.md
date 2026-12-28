# 知味厨房演示模型接口

这个演示服务与正式 API 草案并行。它先理解用户这餐的自然语言需求，再从受约束的菜谱候选中提议菜单，并复核用户明确指定的菜数。手机端复核忌口、预算和厨具，再计算时间线。

在本地创建 `server/.env`，填入 `DEEPSEEK_API_KEY`；也可以在启动后从手机 App 的「我的 → API 配置」保存。可以用 `AI_MODEL` 指定模型、`AI_BASE_URL` 指定兼容接口地址、`CLOUD_REQUESTS_PER_HOUR` 指定每小时请求上限，默认使用 `deepseek-flash` 和 60 次。`.env` 与运行时 `server/api_config.json` 都由 Git 忽略。Python 3.10 或更高版本即可运行，无须安装第三方库。

```powershell
py -3 server/demo/demo_server.py
```

`http://127.0.0.1:8765/demo/health` 返回服务状态，其中 `configured` 仅表示密钥存在。开着服务，通过 USB 调试连接手机，再从电脑执行：

```powershell
adb reverse tcp:8765 tcp:8765
```

打开手机端，描述需求后选择“推荐菜单”才请求模型（先 `/demo/requirement/parse` 解析结构化需求，再 `/demo/menu/propose` 提议菜单）。“离线搭配”与“本机规划”使用手机端规则。

## 联网试用

根目录 `render.yaml` 定义一个 Render HTTPS Web Service。使用仓库创建 Blueprint，在服务端录入 `KITCHEN_ACCESS_TOKEN`（32 到 128 位的随机字母、数字、下划线或短横线）；`DEEPSEEK_API_KEY` 可以录入环境变量，也可以启动后在手机 App「我的 → API 配置」填写，未配置密钥时服务仍可启动但模型端点返回 503。后端按托管平台提供的 `PORT` 监听。生成口令可用 `python -c "import secrets; print(secrets.token_urlsafe(32))"`，只在服务端和自己的 App 配置中使用，避免把它存入源码或发到群聊。

联网版 App 通过编译参数 `KITCHEN_API_URL` 指定服务根地址，并从手机应用私有存储读取访问口令。`GET /demo/connection` 可检查口令与服务配置。USB 本机联调时，在 `mobile` 目录运行 `flutter run --dart-define=KITCHEN_API_URL=http://127.0.0.1:8765`，并保持前面的 `adb reverse` 转发。

公开监听时要求口令，推荐端点接受 `Authorization: Bearer <推荐访问口令>`，并最多允许每个服务进程每小时发起 60 次模型请求（可由 `/demo/config` 或 `CLOUD_REQUESTS_PER_HOUR` 调整）。进程重启会重置计数。模型密钥只读取服务端环境变量或运行时配置文件，不进入 APK。`GET /demo/health` 用于部署平台探活。

### `/demo/config`（模型 API 配置管理）

新增独立配置模块 `backend/api_config.py`（`python_demo/backend/api_config.py` 为同步副本），配置优先级为“运行时配置文件 > 环境变量 > `.env` > 默认值”。配置端点使用同一访问口令，且不消耗每小时模型请求额度。

- `GET /demo/config`：返回脱敏状态（`configured`、`model`、`base_url`、`key_preview` 如 `***abcd`、`hourly_limit`、`sources`、`persisted`），不返回完整 Key；
- `POST /demo/config`：保存模型名、API 地址、API Key（留空不修改）、每小时上限；立即对所有模型端点生效，无需重启；
- `DELETE /demo/config/key`：只清除运行时 API Key（若环境变量仍提供 Key 则回退使用它）；
- `DELETE /demo/config`：清除全部运行时配置，回退环境变量 / `.env` / 默认值。

完整字段、校验规则和手机端「我的 → API 配置」页面说明见 `docs/API_CONFIG.md`。

### `POST /demo/requirement/parse`

与其它模型端点共享鉴权、24000 字节请求上限及每进程每小时 60 次请求额度（`/demo/config` 管理接口不计入）。请求包含 `request`（用户原话，≤800 字）和选填 `form`（`people`、`budget_cents`、`dish_count`、`scene`、`avoid`，用于显式表单优先）。模型只把原话翻译成结构化 `intent`：人数、菜数、预算、场景、辣度（none/mild/medium/hot）、口味、忌口/过敏原（服务端强制类别展开：海鲜→虾/蟹/贝/鱼等）、想吃的食材与关键词、必须品类、最短/最长与开饭时间、饮食目标、澄清项及原话依据 `evidence`；不返回菜谱或排程。`request` 为空时直接按 `form` 返回 `source: "form"`。完整字段、范围及手机端映射见 `docs/REQUIREMENT_INTENT.md`。

### `POST /demo/menu/propose`

**新版手机端（`mode: "catalog"`）**：请求只带 `meal`（人数、可选菜数 `dish_count`、`request_text`、`inventory` 库存食材、`excluded`、`resources`、`locked_ids`、`intent`、`budget_mode: "soft"` 等条件）和可选 `locked_candidates`（锁定菜摘要，仅用于保留不在 501 道正式菜库内的菜），不传 `candidates`。服务端从 `data/published_recipes.json`（与手机端 501 道正式菜谱同源，由 `dart run tool/export_server_catalog.dart` 导出）按忌口、厨具、素食等硬约束筛选全库，按角色配额与单主食材上限（每池同一第一主料至多 4 道、池约 48 道）生成候选池后调用 DeepSeek。`inventory` 库存食材只作温和加分并在提示词中说明“优先消化一两道、其余均衡搭配”；服务端对模型返回结果做主食材去重替换后校验返回。模型选择失败最多重试一次，软预算模式请求不携带价格或预算字段。

`meal.staple_type`（可选）：`rice` / `noodle` / `dough` / `congee` / `coarse` 表示独立配 1 份该类型主食（不占 `dish_count` 的菜/汤道数，服务端会在给模型的 `meal.dish_count` 上加上主食份数并附带 `non_staple_dish_count`，`repair_catalog_selection` 与 `validate_proposal` 硬保证主食类型与份数，非保留主食仅从白名单候选中选取）；`none` 表示不要主食（非保留主食硬过滤，且优先于 `intent.skip_staple` 的反向值）。不传 `staple_type` 时保持旧版总菜数语义。

**旧版客户端兼容模式**：请求包含 `meal` 和 `candidates`。`meal` 提供描述、人数、预算、厨具、开饭时间、库存和偏好；在线路径还会带 `intent`（上一步 `requirement/parse` 的结构化结果，冲突时模型以 `intent` 为准）。`candidates` 只包含当前条件允许的菜谱，并提供菜品编号、同主料分组、参考价格及步骤时长。

当用户表示还没想好吃什么时，`meal` 可带 `cooking_history`。它只包含已完成烹饪的菜品编号、名称、类别、标签和次数，用于推荐类似菜或搭配菜。普通请求省略该字段。

新版客户端另外传递 `saved_taste`（已保存口味）和候选的 `course`（主食、蔬菜、蛋白质菜、汤或其他）。本餐描述中的口味优先，排除条件始终生效。分类用于搭配，不能用于计算营养素。份量由手机先估算整桌备料量，再按菜品类别和原方用量分配。模型不输出食材克数。只做一道菜时沿用人数换算。

用户明确指定菜数时，客户端传递 `dish_count` 并核对结果。其他情况由模型选择菜数。候选菜带 `tastes`。近期已做餐次的聚合味型和近期推荐菜品 ID 可以分别作为 `history_tastes` 与 `recent_suggestions` 参与推荐。返回 `dish_ids`、`reason` 和 `source`。`dish_ids` 的长度即模型建议的菜数，例如 `{"dish_ids":["rice","egg","cucumber"],"reason":"两人晚饭，主食配两道下饭菜。","source":"deepseek"}`。菜单须满足 1 到 8 道、候选中的有效编号、无重复菜或同主料菜、总预算、以及从相册主动选择复做时需要保留的菜。无法通过校验时提示重试。旧的 `/demo/menu/rank` 仍供旧版客户端使用。


### `POST /demo/plan/analyze`

与菜单端点共享鉴权及用量限制。请求 `timing` 为本机排程计算的状态、开始及目标上桌时间等摘要，`steps` 为至多 80 项菜名、任务、起止分钟及资源名称。响应包含 `source` 和 `advice`。客户端将分析作为建议展示，时间线与可执行状态取自本机排程器。饮食历史以聚合菜名和次数参与推荐，口味线索在手机本地确认。

### `POST /demo/assistant/turn`

与其它模型端点共享鉴权及用量限制，是做饭助手的单回合无状态入口。请求包含 `messages`（最多 40 条的用户/助手/工具对话）与 `context`（手机本地生成的本次做饭快照：规划阶段的菜单、厨师显示名、约束和排程摘要，或实际做菜阶段的工序、计时与剩余排程预测）。响应包含 `source`、`model`、`reply` 和最多 3 个 `tool_calls`。模型只提出工具调用请求，不直接修改状态或计算时间；手机端在本地校验预算、忌口、厨具、排程并执行工具，再把结果作为下一条 `tool` 消息交回模型。完整字段和工具表见 `docs/ASSISTANT_CONTRACT.md`。

个人演示手机由维护者将既有演示访问凭据一次性写入 App 私有存储，或者由旧版已保存的相同 HTTPS 服务凭据迁移。正式分发需要账号或每设备凭据，APK 仅包含服务 URL。
