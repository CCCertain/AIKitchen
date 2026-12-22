# 更新日志

本文件记录「知味厨房 / Wechef 微厨」的主要版本与迭代内容。详细技术说明见 `docs/` 下对应文档。

## 2026-12-22（与 2026-12-21 合并迭代）

### 概览

- 端侧排程算法继续迭代：补齐辣味否定解析、多人并行开工、瓶颈诊断、多厨具数量接入、动态重排公平性与依赖校验，并新增厨师技能感知排程。
- AI 工程链路继续完善：新增结构化需求理解接口、手机端结构化意图接入、做饭助手（规划与做菜阶段）、语音输入输出封装、后端 API 配置模块和手机端「API 配置」页。
- 新增可复现的排程压力测试、语义推荐基准、需求意图基准及相应测试；后端限流调整为每小时 60 次。
- 本版本基于当前 `main` 上的 467 道菜谱与 Wechef v6 双端资源。

### 一、端侧排程与本地菜谱算法

#### 1. 辣味需求解析修复

- 口味解析新增正向需求提取：`_positiveRequest` 先剥离「不吃 / 不要 / 别放 / 忌口 / 拒绝」等否定短语，再把结果交给 `_asksForSpicy` 判断是否想吃辣。
- 否定表扩展为「否定词 + 程度词 + 辣味词」结构，覆盖「不要麻辣」「不吃麻辣」「不能吃麻辣」「忌麻辣」「不要香辣」「不要酸辣」「别放辣味」等表达。
- 处理「无辣不欢」不应被误判为忌口；修复负向表达被扩词后的正向表误命中问题。
- 结构化需求意图覆盖否定式辣味与「无辣(?!不欢)」边界，在线与离线路径共用本地硬过滤。

#### 2. 多人协同与并行开工

- 新增 `parallelStartLanes`：在前置依赖满足、资源空闲的候选中，为同一时刻可开始的多道工序做冲突消解，保留确定性选择。
- `frontend/planner.dart` 的 `_live` 输出新增 `parallelStart` / `parallelLanes`，网页端 `frontend/app.js` 据此显示并行开工步骤与占用通道。
- 手机端 `kitchen_scene.dart`、`cooking_step_list.dart` 支持按任务显示并行开工标签、高亮当前步骤，并显示自定义厨师/工位名称。
- 多备餐人不再只由单人串行执行；同准备好后可由不同备餐人并行推进。

#### 3. 瓶颈诊断与可执行建议

- `servingLowerBound` 统一排程下界口径：`max(关键路径, ceil(资源总忙时 / 通道数))`，支持 `includePostServe` 控制是否纳入出菜后清锅工序。
- `_bottleneckMessage` 的「加 1 个资源」估算修正为 `max(关键路径, ceil(当前忙时 / (通道数 + 1)))`，避免理论下界与实测重排结果矛盾。
- 瓶颈建议改为按当前菜单实际重排估算收益，区分理论下界、可提前的迟到分钟与跨度收益。

#### 4. 动态重排、公平性与输入校验

- 动态重排把已完成 / 进行中 / 暂停窗口及已投入工作量计入负载公平性，不再只看剩余任务。
- 保留已完成、进行中与暂停任务的固定窗口和资源占用；新任务不早于重排时刻开始。
- 补充后向排程依赖校验：已有后继（含已完成/进行中）不会因跳步或取消中间工序而被排到其之前，非法输入将被拒绝。
- 手动计时的工序在 `remainingMeal` 中使用 unscaled 时长，避免技能系数二次缩放。

#### 5. 搜索质量与多厨具数量

- 手机端多厨具数量配置真正传入排程资源池（灶口、蒸锅、电饭锅、烤箱、微波炉、切配台、水槽等）。
- 正排候选扩展为关键路径前缀 + 确定性多样候选；`thorough` 模式最多 12 次尝试，`fast` 模式 2 次。
- 时间预算保持 `thorough` 700ms、`fast` 200ms；评分向量扩展为 8 维字典序：
  `[迟到状态, 迟到分钟, 新鲜度惩罚, 总跨度, 忙时极差, 专长浪费分钟, 等待, 跨菜切换]`。

#### 6. 厨师技能感知调度（CookSkills）

- `mobile/lib/serving_plan.dart` 新增 `CookSkills = Map<备餐人通道, Map<工序类别, 时长系数>>`。
- `taskSkillKind` 按任务资源推导工序类别：`wash` / `stir` / `steam` / `staple` / `bake` / `prep`。
- `taskMinutesFor` 按实际占用备餐人通道缩放时长并四舍五入，最短不少于 1 分钟；`_findSlot` 改为接收 `lengthFor` 回调，按「最早结束 → 最早开始 → 少交接 → 低负载」选通道。
- 三档技能系数：擅长 `0.75`、一般 `1.0`、生疏 `1.25`；仅当 `cooks >= 2` 时在设置页显示并按备餐人录入，持久化到 `cooking_session.dart`。
- `planTableForServing`、`table_cooking.dart`、`main.dart` 透传技能配置；`remainingMeal` 对手动计时使用 unscaled 口径。
- 下界函数用最快厨师分钟计算技能场景下界，并为新增「专长浪费」评分维度提供统一口径。

#### 7. 基准与压力测试

新增脚本：

- `mobile/tool/scheduler_stress_benchmark.dart`：30 个饱和压力用例（5 桌 8 菜 × 6 种厨房配置），最大 62 个工序，检查确定性、资源互斥、依赖、固定事实、技能时长、下界与评分一致性。
- `mobile/tool/menu_semantic_benchmark.dart`：59 个语义推荐用例、10 个类别、满分 100。
- `mobile/tool/requirement_intent_benchmark.dart`：12 个结构化需求意图用例。
- `mobile/tool/planner_benchmark.dart`：排程基线与下界对比。

本轮实测结论（详见 `docs/算法基准与压力测试报告_20261222.md`）：

- 排程确定性：30/30 用例静态与动态重复运行 0 次不一致，6 类硬约束不变量 0 违例。
- 性能：最大 62 工序时桌面 Dart VM 静态 p95 约 61–124ms、动态重排 p95 约 10–13ms，未接近 700ms 预算。
- 语义菜单基准：平均 88.1/100，严格硬约束通过 54/59，语义全部满足 48/59，排程可行 53/59。
- 结构化需求意图基准：12/12 通过，11/12 排程可行；1 例为排程器 unresolved。

### 二、AI 理解与做饭助手

#### 1. 需求理解 API 化

- 后端新增 `POST /demo/requirement/parse`：接收 `request`（≤800 字）与可选 `form`，调用模型输出结构化 `intent` 并做服务端规范化；空 `request` 直接返回 `source: "form"`，不消耗模型调用。
- `intent` 字段包括人数、菜数、预算、场景、辣度、口味、忌口/过敏原展开、想吃的食材、关键词、必须品类、时间、目标、澄清项与 `evidence`。
- 服务端规范化覆盖：类别展开（海鲜/水产→虾蟹贝鱼、坚果→花生芝麻、乳制品→牛奶、蛋类→鸡蛋、牛羊肉→牛肉羊肉、葱姜蒜→葱姜蒜）、矛盾消解（排除辣 / `spice_level=none`、`酸辣` 辣度提升、`vegan`→`meatless`、跳过主食/蔬菜、想吃的食材与排除项去重）以及显式表单优先。
- 手机端新增 `mobile/lib/requirement_intent.dart`，在线推荐先解析需求，再用结构化意图驱动本地硬过滤、排序、整桌搭配与排程；解析失败或离线时回退本地规则。
- `POST /demo/menu/propose` 的 `meal` 可携带 `intent`，候选菜摘要由手机端按排序裁剪为最多 26 道（后端接口上限 28 道），服务端与手机端双重校验保留菜、同主料唯一、预算、素食/蛋奶等硬约束。

#### 2. 做饭助手（规划阶段 + 做菜阶段）

- 新增 `mobile/lib/meal_assistant.dart`、`meal_assistant_sheet.dart`、`assistant_connection.dart` 与后端 `POST /demo/assistant/turn`。
- 助手为多回合工具调用闭环：模型返回 `reply` 与最多 3 个 `tool_calls`，手机端 `MealWorkspace` 在本地校验并执行，再把工具结果作为 `tool` 消息回传；单次提问最多 4 轮模型往返。
- 白名单共 15 个本地工具：
  - 规划阶段：`get_state`、`search_recipes`、`replace_dish`、`add_dish`、`remove_dish`、`rename_cook`、`adjust_resources`、`shift_serve_at`、`preview_change`、`undo`；
  - 做菜阶段：`start_step`、`pause_step`、`resume_step`、`complete_step`、`extend_step`；仍可在受限范围内调整下厨人数、开饭时间、预览变更与给厨师改名。
- 支持围绕本次做饭的自然语言请求，例如「把这道菜换成另一道菜」「加一道素菜」「把厨师 1 命名为……」「调整开饭时间」「开始/暂停/完成某一步」「多做 5 分钟」。
- 模型不直接写状态；所有预算、忌口、厨具、依赖与排程校验均在本地完成并持久化。
- 助手请求限制：`messages` 1–40 条、单条内容 ≤4000 字、`context` ≤16000 字符；手机端请求超时 30 秒。

#### 3. 语音入口

- 新增 `mobile/lib/voice_service.dart`，通过 Android `SpeechRecognizer` / `TextToSpeech`（MethodChannel `zhiwei/kitchen`）实现语音转写与播报；不是云端语音大模型。
- Android 端增加 `RECORD_AUDIO` 权限及 `RecognitionService` / `TTS_SERVICE` 查询声明；`MainActivity.kt` 实现语音识别与播报桥接。
- 识别文本回填输入框，用户确认或修改后再发送请求；开饭安排页与做菜计时页均提供文字/语音助手入口。

### 三、后端与配置管理

#### 1. 每小时额度调整为 60 次

- `CLOUD_REQUESTS_PER_HOUR` 默认值由 30 调整为 60；仅公开部署设置 `KITCHEN_ACCESS_TOKEN` 时启用。
- 按服务进程滑动 1 小时窗口、所有用户共享，进程重启清零；`/demo/config` 管理接口不计入模型额度。
- 一次在线菜单生成通常消耗 2 次模型请求（需求解析 + 菜单提议），约可生成 30 次/小时。

#### 2. 后端 API 配置模块

- 新增 `backend/api_config.py`（`python_demo/backend/api_config.py` 为同步副本）。
- 新增接口：
  - `GET /demo/config`：返回模型名、API 地址、Key 掩码（`***` + 末四位）、每小时上限、来源与持久化状态；
  - `POST /demo/config`：保存 `api_key` / `model` / `base_url` / `hourly_limit`，Key 留空不修改，立即生效；
  - `DELETE /demo/config/key`：只清除运行时 Key；
  - `DELETE /demo/config`：清除全部运行时配置，回退环境变量 / `.env` / 默认值。
- 配置优先级：运行时配置 > 环境变量 > `.env` > 默认值。
- 校验：模型名格式校验；Key 8–256 位且无空白/控制字符；非本地地址必须 HTTPS，本地允许 `127.0.0.1` / `localhost` / `::1` 的 HTTP；`base_url` 自动补 `/chat/completions`；`hourly_limit` 1–1000。
- 公开启动只强制要求 `KITCHEN_ACCESS_TOKEN`，不强制启动时已有 `DEEPSEEK_API_KEY`；未配置 Key 时模型端点返回 503，可启动后在 App 内配置。
- `server/api_config.json` 与 `python_demo/api_config.json` 加入 `.gitignore`；接口不返回完整 Key，写文件失败时内存生效并返回 `storage_warning` / `persisted=false`。

#### 3. 手机端「API 配置」页

- 新增 `mobile/lib/api_settings.dart`，入口位于「我的 → API 配置」。
- 可保存服务地址与访问口令，管理模型名、API 地址、API Key 与每小时上限，支持测试连接、清除 Key、恢复默认。
- `mobile/lib/model_connection.dart`：用户保存的连接优先于编译时默认地址与原生预置口令；校验 HTTPS/本地 HTTP、口令格式与来源地址；请求层支持 `DELETE`。
- 本地调试支持 `http://127.0.0.1` / `localhost` 免口令连接。

#### 4. 现有接口口径补充

- `GET /demo/health` 公开、不耗额度、不调用 DeepSeek；`GET /demo/connection` 只检查服务可达、访问口令与已配置 Key，不实际验证 Key 有效性。
- `POST /demo/plan/analyze` 手机端上传前 60 项步骤，后端接口接受 1–80 项；只返回建议，不改排程。
- 模型统一参数：默认 `deepseek-flash`、OpenAI 兼容 `/chat/completions`、JSON 模式、`thinking` 关闭、`temperature: 0.2`、`max_tokens: 1000`、上游超时 25 秒、并发槽 2。
- 错误映射：401/402/429 → 502，超时 → 504，输出不合法 → 502，`finish_reason != stop` 视为无效。
- 手机端请求超时：需求解析 15 秒、菜单提议 12 秒、配置管理 15 秒、排程分析与助手 30 秒。

### 四、文档与契约

新增/更新文档：

- `docs/AI算法与工程介绍.md`：排程算法与 AI 工程总览。
- `docs/算法研究记录_20261221.md`：问题定位、七轮算法研究、同行评审 P1/P2/P3 修复与技能调度。
- `docs/算法基准与压力测试报告_20261222.md`：排程确定性、饱和压力与语义推荐基准。
- `docs/REQUIREMENT_INTENT.md`：需求解析接口与手机端结构化意图契约。
- `docs/ASSISTANT_CONTRACT.md`：做饭助手接口、上下文与 15 个工具白名单。
- `docs/API_CONFIG.md`：后端配置模块与手机端配置页契约。
- `docs/PPT_技术底稿.md`：面向 PPT 的技术复核、流程图与配图结构。
- `server/demo/README.md`、`python_demo/README.md`、根 `README.md` 同步更新配置、接口与资料索引。

### 五、测试与验证

| 验证项 | 结果 |
| --- | --- |
| `python -m unittest discover -s tests -v` | 34 项全部通过（含新增 API 配置、需求解析、做饭助手服务端测试、既有菜谱/检索测试及最新菜谱资源测试） |
| `flutter test --no-pub` | 117 项全部通过 |
| `dart analyze lib test tool` | 仅剩既有 `lib/meal_assistant.dart:97` 的 `prefer_initializing_formals` info 提示 |
| 结构化需求意图基准 | 12/12 通过，11/12 排程可行 |
| 排程压力基准 | 30 个用例、最大 62 工序；确定性与 6 类不变量 0 违例 |
| 语义菜单基准 | 平均 88.1/100；严格硬约束 54/59；语义全满足 48/59；排程可行 53/59 |

新增测试文件：

- `mobile/test/`：`taste_intent_test.dart`、`cook_skill_test.dart`、`kitchen_equipment_test.dart`、`parallel_start_test.dart`、`parallel_cooking_ui_test.dart`、`serving_balance_test.dart`、`bottleneck_test.dart`、`dynamic_replan_test.dart`、`cooking_assistant_test.dart`、`meal_assistant_test.dart`、`meal_assistant_sheet_test.dart`、`voice_service_test.dart`、`api_settings_test.dart`、`requirement_intent_test.dart`，以及 `widget_test.dart` 的助手入口回归。
- `tests/`：`test_api_config_server.py`、`test_assistant_server.py`、`test_requirement_server.py`。

### 六、部署与使用说明

- 本次改动包含新的后端端点、模型协议字段和 Android 语音权限，**使用前需要重新部署后端并重新构建 APK**。
- 公开部署需设置 `KITCHEN_ACCESS_TOKEN`；`DEEPSEEK_API_KEY` 可在服务端环境变量中配置，也可部署后在「我的 → API 配置」填写。
- 部分托管平台（如 Render）默认临时文件系统，重启后运行时 `api_config.json` 可能丢失；长期配置建议使用环境变量或持久磁盘。
- 网页端和安卓端均使用本次并行开工与厨师显示名展示；网页端菜谱资源以 `origin/main` 最新同步的 467 道菜为准。

### 七、已知限制

- 离线语义推荐基准仍保留 5 个旧失败用例：`scene-1`、`taste-1`、`taste-4`、`taste-8`、`adv-1`（旧离线兜底路径）。
- 语义菜单基准显示忌口复合表达、菜数短语、部分口味/食材召回仍是主要改进方向。
- 手机端 `menu/propose` 响应超时 12 秒小于后端上游超时 25 秒，模型较慢时可能手机端先超时回退本地搭配，下一轮可统一超时预算。
- `GET /demo/connection` 不真正调用 DeepSeek 验证 API Key 有效性，Key 无效需由真实模型请求返回 401 暴露。
- 模型输出只作为理解、提议或建议；最终菜谱硬约束、排程与状态修改始终由手机端本地校验与计算。