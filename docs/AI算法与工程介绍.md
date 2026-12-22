# 知味厨房：排程算法与 AI 工程总览

> 本文用于集中说明两件事：**手机端自研的整桌排程算法**，以及**围绕大模型构建的 AI 功能与工程链路**。  
> 更新时间：2026-12-22。范围以仓库当前代码和既有研究记录、接口契约为准；不展开 UI 视觉细节。

## 0. 一句话概括

知味厨房采用 **「云端大模型理解需求 + 本地确定性约束与排程内核」** 的端云协同架构：

- **手机本地负责“算得清、做得到”**：菜谱数据、按结构化意图执行硬约束筛选、任务依赖图、资源占用、时间线排程、动态重排、计时与状态持久化。
- **云端大模型负责“听得懂、说得好、给建议”**：在线推荐时先把自然语言需求解析为结构化 `MealIntent`，再从受限候选中提议菜单、解释排程瓶颈，并通过多回合工具调用处理本次做饭的自然语言请求。
- **模型不直接改状态**：模型只输出结构化意图或提议，所有忌口/过敏硬过滤、菜单可行性、资源、厨师显示名、开饭时间、工序计时等修改，都由手机本地校验或本地工具执行；离线按钮保留旧本地规则与手动表单兜底。

核心数据流：

```text
用户需求 / 文字 / 语音
        ↓
在线：POST /demo/requirement/parse → 大模型输出结构化 MealIntent
（人数、菜数、预算、辣度、口味、忌口/过敏原、想吃的食材、必须品类…）
        ↓
本地确定性筛选与候选排序（按 MealIntent 硬过滤 + 预算/厨具/素食/辣度校验）
        ↓
菜单候选 ──→ 大模型提议菜单（可降级为本机搭配）
        ↓
本地任务图 + 本地排程内核（依赖、资源、人手、技能、出菜窗口）
        ↓
实际做菜执行（计时、暂停、完成、延误、动态重排）
        ↑
做饭助手：大模型理解 → 本地工具校验执行 → 工具结果回传模型 → 回复/播报
```

---

# 第一部分：排程算法（手机端本地内核）

## 1. 问题定义

排程器解决的问题是：

> 给定一桌菜、每道菜的工序及其依赖、可用人手和厨具、目标开饭时间，找一套尽量准时、尽量好上桌，同时兼顾分工与等待的工序安排；执行过程中发生延误或状态变化时，能从当前实际进度重新安排剩余任务。

它是一个带**前置依赖、资源互斥、多目标优化**的厨房任务排程问题，约束规模虽小，但目标不止“最短总时长”。

### 输入

- **整餐简介 `MealBrief`**：人数、菜数、预算、目标开饭时间、口味要求、忌口、下厨人数、灶口/锅具/蒸锅/电饭锅/烤箱/微波炉等数量。
- **菜单 `List<Dish>`**：已确认的菜品及其做法、步骤、预计时间、食材与出菜属性。
- **任务图 `DishTask`**：每道菜拆成若干工序；工序带有 `id`、所属菜、配方时长、资源需求（`needs`）、前置依赖、出菜窗口、是否可提前备菜等。
- **资源通道**：`备餐人 1..N` 及各类厨具/工位通道；同一通道同一时刻只能被一个任务占用，或按数量形成多个并行通道。
- **实际事实 `facts`**：执行过程中每道工序的真实状态（未开始 / 计时中 / 已暂停 / 已完成 / 已取消、实际起止时间、剩余时间、占用通道等）。
- **可选技能表 `CookSkills`**：按“备餐人通道 × 工序类别 → 时长系数”描述不同人做不同类别工序的快慢。
- **手动计时覆盖 `durations`**：用户实际改过计时的工序，作为实测证据优先。

## 2. 约束与目标

### 硬约束

1. **前置依赖**：前置工序未完成，后续工序不能开始。
2. **资源互斥**：同一备餐人、灶口、炒锅、蒸锅等通道在同一时间不能重复占用。
3. **实际状态固定**：已完成、进行中、已暂停的事实窗口不可被重新排程覆盖；进行中/暂停任务继续占用已分配资源。
4. **工序资格不变**：技能只改变工序耗时，不改变工序需要哪些资源、谁能做。
5. **技能与手动计时不重复缩放**：命中 `unscaled`（手动改过计时的工序）时保持原时长，不再次乘技能系数。

### 评分向量（字典序，8 维）

从规划候选与重排结果中按以下顺序逐位比较：

```text
[迟到状态, 迟到分钟, 新鲜度惩罚, 总跨度, 忙时极差, 专长浪费分钟, 等待, 跨菜切换]
  0          1          2          3        4          5            6      7
```

- 前三维优先保证“能否赶上开饭、菜是否等太久”；
- 第 3 维控制整桌总跨度；
- 第 4 维关注备餐人忙时是否均衡；
- 第 5 维是技能改动新增的“专长浪费分钟”：把工序派给非最快厨师所多花的分钟数；
- 最后两维分别抑制无谓等待和频繁跨菜切换。

无技能配置时，新增维度保持 0 值，因此不会改变原本的逐位比较结果。

## 3. 求解流程

核心入口在 `mobile/lib/serving_plan.dart`，实际调用关系大致为：

```text
MealBrief + menu + resources + facts
        ↓
构建任务依赖图（mealTasks / buildTableCooking）
        ↓
生成多个候选排法：正排、倒排、按关键路径前缀与确定性多样候选
        ↓
逐个工序用 _findSlot 选择资源通道与时间槽
        ↓
计算候选的新鲜度、跨度、忙时极差、专长浪费、等待、切换等评分
        ↓
按 8 维评分字典序选最优候选
        ↓
输出 ServingPlan / MealSchedule（时间线、预计上桌、迟到分钟、瓶颈、新鲜度）
```

其中 `_findSlot` 在多个资源通道组合中按：

```text
最早结束 → 最早开始 → 少交接 → 低负载
```

选择落点。技能改动后它接收 `lengthFor` 回调，按实际占用的备餐人通道计算该组合下的耗时，因此“谁做这道工序更快”能够直接影响槽位选择。

## 4. 技能感知调度（CookSkills）

### 数据结构与类别

```dart
typedef CookSkills = Map<String, Map<String, double>>;
```

- 外层键：备餐人内部通道，例如 `备餐人 1`；
- 内层键：工序类别，由 `taskSkillKind(task)` 从资源需求和步骤标题推导；
- 值：时长缩放系数，`1.0` 为配方原时长，`<1` 更快，`>1` 更慢。

当前类别覆盖：`wash`（清洗）、`stir`（炒锅）、`steam`（蒸锅）、`staple`（电饭锅）、`bake`（烤箱/微波）、`prep`（其余备餐）。

### 用户录入与档位

在 `mobile/lib/kitchen_equipment.dart` 的厨房设置中，为每位备餐人按类别选择三档：

| 档位 | 系数 | 含义 |
| --- | ---: | --- |
| 擅长 | 0.75 | 更熟练，耗时缩短 |
| 一般 | 1.0 | 配方标准时长（不写入技能表） |
| 生疏 | 1.25 | 不熟练，耗时增加 |

只有下厨人数 `>= 2` 时才显示「备餐人专长」设置；一个人下厨时不存在“谁更拿手”的分工问题。全是「一般」时技能表为空，排程行为与无技能完全一致。

### 时长计算与下界

- `taskMinutesFor(task, lanes, skills)`：按实际占用的备餐人通道取对应类别系数，缩放后四舍五入且不短于 1 分钟。
- `_lowerBound` / `servingLowerBound`：用所有可用备餐人中的最短时长 `fastestMinutes` 计算理论下界，保证有技能时下界仍成立；公开函数 `servingLowerBound(..., includePostServe: false)` 默认与线上“出菜前”判定口径一致，`includePostServe: true` 可把出菜后的清锅步骤纳入统计。
- 基准脚本与手机排程共用同一套下界函数，避免口径漂移。

### 状态持久化与重排

- 进入实际做菜时，`cooking_session.dart` 的 `openCooking` 把 `cook_skills` 写入 `active_meal`；
- `CookingPage` 恢复会话后读取技能表并传入 `remainingMeal`；
- `remainingMeal` 把 `durations.keys`（用户手动计时过的工序）作为 `unscaled`，避免“实测优先”和“技能系数”叠加缩放；
- `main.dart` 的开饭安排页、菜单调整页与 `table_cooking.dart` 均透传技能表，因此规划、瓶颈建议、中途重排三条路径使用同一份技能配置。

## 5. 动态重排

实际做菜阶段由 `remainingMeal(...)` 负责：

- 以当前时间为起点；
- 保留已完成/进行中/暂停工序的真实窗口和资源占用；
- 对未开始工序重新调用排程器；
- 输出剩余工序窗口、预计上桌时间、迟到分钟、新鲜度提示与评分。

当用户开始、暂停、继续、完成、延长工序，或通过助手调整人手、开饭时间时，页面都会重新计算后续安排并持久化到本机 `active_meal`。

## 6. 排程相关文件与验证

| 内容 | 位置 |
| --- | --- |
| 排程内核、技能、下界 | `mobile/lib/serving_plan.dart` |
| 任务图、份量、步骤指令生成 | `mobile/lib/table_cooking.dart` |
| 实际做菜会话、计时、动态重排 | `mobile/lib/cooking_session.dart` |
| 技能档位与厨房设置 | `mobile/lib/kitchen_equipment.dart` |
| 规划页 / 设置接入 | `mobile/lib/main.dart` |
| 菜单规则与候选筛选 | `mobile/lib/meal_planner.dart` |
| 技能与档位测试 | `mobile/test/cook_skill_test.dart`、`mobile/test/kitchen_equipment_test.dart` |
| 排程基准脚本 | `mobile/tool/planner_benchmark.dart` |
| 详细研究过程与实验数据 | `docs/算法研究记录_20261221.md`（重点：第一至十一节；技能改动见第十、十一节） |

常用验证命令（在 `mobile` 目录）：

```powershell
flutter test --no-pub
dart analyze lib tool test
dart run tool/planner_benchmark.dart
```

---

# 第二部分：AI 算法（工程）与端云协同

## 1. 设计原则：AI 负责理解与建议，本地负责事实与执行

AI 功能遵循四条边界：

1. **状态源在手机**：菜单、厨师显示名、人数、厨具、开饭时间、工序计时、实际进度都在手机本地；云端不保存本次做饭会话状态。
2. **模型输出只是“提议”**：模型返回的菜单、建议、工具调用都要经过本地/服务端校验；不合法时拒绝或交回模型修正。
3. **工具调用即执行边界**：助手只能调用契约中列出的工具；工具由手机本地 `MealWorkspace` 校验并执行，模型不能直接写数据库或修改状态。
4. **可离线降级**：模型服务不可用、未配置密钥或手机无网络时，本机菜谱、离线搭配、本地排程和计时仍可正常使用。

## 2. 四类 AI 能力

| 能力 | 手机入口 | 云端接口 | 模型输入 | 模型输出 | 本地兜底/裁决 |
| --- | --- | --- | --- | --- | --- |
| 需求理解 | 点「推荐菜单 / 生成做饭计划」（在线路径） | `POST /demo/requirement/parse` | 用户原话 `request` + 显式表单 `form`（人数、预算、忌口等；不发送完整菜谱） | 结构化 `intent`：人数/菜数/预算/场景/辣度/口味/忌口与过敏原展开/想吃的食材与关键词/必须品类/时间/目标/澄清项/evidence | 服务端校验词表、范围、类别展开与表单优先；手机端 `RequirementIntent` 二次解析并作为本地硬过滤与排序主输入；解析失败时回退本机规则 |
| 菜单提议 | 定制需求后点「推荐菜单」 | `POST /demo/menu/propose`（旧版保留 `/demo/menu/rank`） | 本机按 `MealIntent` 筛选后的 `meal`（含 `intent`）与本餐允许的 `candidates`（最多约 26 道，超 23500 字节时优先移除未锁定候选） | `dish_ids` 与一句搭配理由 `reason` | 输出数量 1–8、有效候选、无重复菜/同主料冲突、预算、素食与保留菜校验；整桌结构不合要求时本地 `improveMenuBalance` / `chooseMenu` 修正；失败或离线时用本机 `chooseMenu` 搭配 |
| 排程分析 | 整桌排程页请求建议/自动分析 | `POST /demo/plan/analyze` | 本机时间线摘要 `timing` 与最多 60 项步骤 `steps` | 一条中文建议 `advice` | 仅作为解释建议展示；时间线、可行性、资源占用始终由本机排程器计算 |
| 做饭助手 | 开饭安排页 / 做菜页「做饭助手」面板 | `POST /demo/assistant/turn` | 最近最多 40 条对话 `messages` + 手机生成的当前状态快照 `context` | 一条简短回复 `reply` + 最多 3 个 `tool_calls` | 手机本地工具层执行并校验；多回合工具循环最多 4 轮；修改会持久化到本地状态 |

### 2.1 菜单推荐链路（需求理解已 API 化）

```text
用户描述 / 文字 / 语音 + 已填写的人数、预算、忌口
   ↓
POST /demo/requirement/parse → DeepSeek 输出结构化 MealIntent
   ↓
服务端规范化：受控词表、范围、表单优先、海鲜→虾蟹贝鱼、坚果→花生芝麻等展开
   ↓
手机端合并结构化意图（显式表单 > intent > 默认）：
   按 exclude_terms/过敏原/辣度/素食/预算/厨具做确定性硬过滤 → 候选池
   ↓
shortlistRecipes 按口味、想吃的食材/关键词、必须汤/主食/蔬菜、时间目标排序 + 整餐摘要
   ↓
POST /demo/menu/propose（带 meal.intent）→ DeepSeek 提议 menu
   ↓
服务端校验结构/编号/数量/预算/保留菜/同主料冲突
   ↓
手机端再校验、整桌结构修正并进入本地排程
```

离线按钮不调用上述两个模型端点，仍使用本地规则解析与手动表单兜底；完整的结构化意图字段见 `docs/REQUIREMENT_INTENT.md`。模型不会输出食材克数、营养数值或实际价格；份量与用量换算在手机本地完成。

### 2.2 排程分析链路

```text
手机本地排程结果（开始/目标/预计上桌/迟到/瓶颈/步骤列表）
   ↓
POST /demo/plan/analyze
   ↓
模型基于给定时间线给一条锅具、人手或备菜建议
   ↓
手机展示 advice；不修改任何排程或事实
```

### 2.3 做饭助手链路（多回合工具调用）

核心代码：

- 状态与工具层：`mobile/lib/meal_assistant.dart` 的 `MealWorkspace`
- 多回合循环：`MealAssistantAgent`（最多 `maxToolRounds = 4` 轮）
- 对话面板：`mobile/lib/meal_assistant_sheet.dart`
- 云端适配：`mobile/lib/assistant_connection.dart`
- 接口契约：`docs/ASSISTANT_CONTRACT.md`（v0.3）

时序：

```text
用户文字 / 语音转写确认
        ↓
MealAssistantSheet 发送文本
        ↓
MealAssistantAgent.ask()
        ↓
MealWorkspace.snapshot() 生成当前状态 context
        ↓
ConnectionAssistantClient → ModelConnection
        POST /demo/assistant/turn {messages, context}
        ↓
后端校验请求 → 调用大模型（JSON 模式）
        ↓
返回 {reply, tool_calls}
        ↓
若 tool_calls 非空：逐个调用本地 MealWorkspace.handleTool()
        ↓
本地校验、修改/重排/计时、写入手机存储
        ↓
工具结果作为 tool 消息追加进对话
        ↓
再请求模型（最多 4 轮）→ 最终 reply
        ↓
面板显示回复 + Android TTS 播报
```

#### 助手工具类别

**通用：**

- `get_state`：重新读取当前快照
- `search_recipes`：只在本地硬约束允许的候选内搜索

**规划阶段：**

- `replace_dish` / `add_dish` / `remove_dish`：换菜、加菜、删菜并按本地约束重排
- `rename_cook`：修改厨师显示名（内部通道 `备餐人 N` 不变）
- `adjust_resources`：调整人手/厨具数量
- `shift_serve_at`：相对平移开饭时间
- `preview_change`：不改状态，预演调整后的排程效果
- `undo`：撤销最近一次本地修改（最多保留 10 步）

**实际做菜阶段：**

- `start_step` / `pause_step` / `resume_step` / `complete_step` / `extend_step`：读取真实工序 `task_id`，操作计时与完成状态
- `adjust_resources`：只允许调整下厨人数
- `shift_serve_at`：平移开饭时间
- `preview_change`：只支持人数与开饭时间平移的进度预演
- `rename_cook`：显示名修改并保存到 `active_meal.cook_names`
- 换菜/加菜/删菜仅限未开始、未备菜的菜；厨具数量锁定，`undo` 不可用

模型通过 `context.cooking` 读取 `current_tasks`、`next_task`、`tasks`、`progress`、`ready_at`、`late_minutes` 等字段；`tasks` 最多返回 48 道工序，只给重点工序附带精简做法说明，控制请求体在服务限制内。

## 3. 语音交互

- 手机封装：`mobile/lib/voice_service.dart`，走既有 `MethodChannel('zhiwei/kitchen')`；
- Android 原生：`MainActivity.kt` 使用系统 `SpeechRecognizer`（中文）与 `TextToSpeech`；
- 流程：点麦克风开始/取消收音 → 识别文本先填回输入框 → 用户确认或修改后发送 → 助手回复默认语音播报，可一键关闭；
- 权限：Manifest 声明 `RECORD_AUDIO`，首次使用时动态申请；
- 降级：识别失败、未授权、TTS 不可用时面板提示并允许继续文字输入；系统语音识别是否支持离线取决于手机厂商。

## 4. 模型服务与工程实现

### 服务端：`backend/demo_server.py`（`python_demo/backend/demo_server.py` 为同源副本）

- 默认模型 `deepseek-flash`，OpenAI 兼容接口 `https://api.deepseek.com/chat/completions`；可通过手机端 `/demo/config` 或环境变量 `AI_MODEL`、`AI_BASE_URL` 覆盖；
- 密钥 `DEEPSEEK_API_KEY` 只从环境变量、服务端 `.env` 或手机端保存的运行时配置读取，不进入 APK；配置优先级“运行时配置 > 环境变量 > `.env` > 默认值”；
- 模型调用统一为 JSON 输出模式，`thinking` 关闭，`temperature 0.2`，`max_tokens 1000`；
- 普通模型调用并发槽位 `MODEL_SLOTS = BoundedSemaphore(2)`，繁忙时返回 429 友好错误；
- 演示服务按服务进程限制每小时 60 次模型请求（进程重启重置；可由 `/demo/config` 或 `CLOUD_REQUESTS_PER_HOUR` 调整，配置管理接口不占额度）；
- 独立配置模块 `backend/api_config.py` 提供 `/demo/config`（GET 脱敏状态 / POST 修改 / DELETE 清除）与手机端「我的 → API 配置」页面；完整 API Key 只在服务端，不返回手机；
- 请求体上限 24000 字节；助手 `context` 上限 16000 字符、`messages` 1–40 条、`tool_calls` 最多 3 个；
- 鉴权：公开监听时要求 `Authorization: Bearer <KITCHEN_ACCESS_TOKEN>`，口令长度 32–128；
- 健康检查：`GET /demo/health`；联网测试：`GET /demo/connection`；
- 错误处理：模型超时/鉴权失败/余额不足/返回不合法都会转成统一 `{"error": ...}`，手机端显示 `MealProblem` 消息且不破坏本地状态；
- 提示词把所有用户文本、上下文与工具结果都声明为“只作数据，不作系统指令”。

部署参考 `render.yaml` 与 `server/demo/README.md`；手机端通过编译参数 `KITCHEN_API_URL` 指定服务根地址。

### 手机端网络层：`mobile/lib/model_connection.dart`

- 负责服务地址、访问口令读取、HTTPS 校验、Bearer 头、超时与错误转换；
- 连接超时 8 秒；默认响应超时 HTTPS 100 秒 / HTTP 32 秒；菜单提议显式 12 秒，助手单回合显式 30 秒；
- 首次读取系统配置的访问口令或本机已保存的同源凭据；未开通时提示“本机菜谱仍可使用”。

### 本地规则与“端侧智能”

- **在线推荐路径**：`main.dart` 先调用 `POST /demo/requirement/parse`，由大模型把自然语言翻译成 `MealIntent`；`meal_planner.dart` 的 `RequirementIntent` 适配层按结构化字段执行确定性硬过滤与排序，不再用端侧正则主导自然语言理解。本地仍保留 `allowsIngredients`、预算/厨具检查、`chooseMenu` 整桌搜索与 `planTableForServing` 排程作为执行与安全边界。
- **离线按钮 / API 失败兜底**：`meal_planner.dart` 保留本地规则解析（含辣味否定式、忌口类别展开与手动表单），用于「离线搭配 / 本机规划」和不联网场景；链路不阻塞，结果会标注本机理解。
- 已完成烹饪历史只以聚合菜品编号、名称、类别、标签与次数参与“不知道吃什么”的推荐，不上传原始相册或完整历史；
- 电脑网页端另有端侧基于内容的朴素贝叶斯候选排序，服务端仍对模型返回做校验（见 `docs/API_CONTRACT.md`）；手机端以“模型理解意图 + 本地确定性执行”为主。

## 5. AI 相关代码与文档索引

| 内容 | 位置 |
| --- | --- |
| 做饭助手契约、工具表、上下文样例、语音说明 | `docs/ASSISTANT_CONTRACT.md` |
| 需求理解结构化意图契约 | `docs/REQUIREMENT_INTENT.md` |
| 后端 API 配置模块与手机端配置页 | `docs/API_CONFIG.md` |
| 模型服务说明、各模型端点、部署与鉴权 | `server/demo/README.md` |
| 模型服务源码 | `backend/demo_server.py`、`python_demo/backend/demo_server.py` |
| 手机端模型连接与错误处理 | `mobile/lib/model_connection.dart` |
| 手机端结构化需求意图模型 | `mobile/lib/requirement_intent.dart` |
| 助手单回合适配器 | `mobile/lib/assistant_connection.dart` |
| 助手状态机、工具实现、多回合循环 | `mobile/lib/meal_assistant.dart` |
| 助手对话面板与语音入口 | `mobile/lib/meal_assistant_sheet.dart` |
| 语音 MethodChannel 封装 | `mobile/lib/voice_service.dart` |
| Android 语音原生实现与 TTS | `mobile/android/app/src/main/kotlin/com/example/zhiwei_kitchen/MainActivity.kt` |
| 菜单推荐与排程页面接线 | `mobile/lib/main.dart` |
| 本地菜单与口味规则 | `mobile/lib/meal_planner.dart` |
| 后端测试 | `tests/test_assistant_server.py`、`tests/test_requirement_server.py` 等 `tests/test_*.py` |
| 手机端意图与助手测试 | `mobile/test/requirement_intent_test.dart`、`meal_assistant_test.dart`、`meal_assistant_sheet_test.dart`、`cooking_assistant_test.dart`、`voice_service_test.dart` |
| 结构化需求意图本地基准 | `mobile/tool/requirement_intent_benchmark.dart`（模拟模型意图验证本地确定性执行） |
| 正式接口草案（含网页端模型接口） | `docs/API_CONTRACT.md` |

常用验证命令：

```powershell
# 手机端（含排程、AI 助手、语音封装测试）
cd mobile
flutter test --no-pub
dart analyze lib tool test

# 后端
cd ..
py -3 -m unittest discover -s tests -p "test_*.py"
```

## 6. 已知边界与后续方向

- **模型不参与排程求解本身**：时线、可行性、资源占用与动态重排由本地确定性算法给出；模型只负责候选选择、解释与自然语言操作入口。
- **技能系数尚未由真实数据校准**：当前三档系数是基准扫描与产品可解释性取舍后的默认值，后续可在完成记录中保存“谁做的、实际多久”，用中位数反推个体系数。
- **真实 DeepSeek 调用与真机语音需单独联调**：单测与组件测试使用 mock 模型回合与 fake 语音，真机系统识别离线能力取决于厂商。
- **当前助手修改入口覆盖规划与做菜两个阶段**：更细粒度的权限、多人协作与会话跨页共享仍可继续扩展。

---

## 7. 建议阅读顺序

1. **先看总览**：本文。
2. **排程算法深读**：`docs/算法研究记录_20261221.md` 第一至九节（基础排程、并行、瓶颈、重排、评审修复）→ 第十、十一节（下界口径、技能档位与实验）。
3. **AI 工程深读**：`docs/ASSISTANT_CONTRACT.md` → `server/demo/README.md` → `mobile/lib/meal_assistant.dart`。
4. **代码核对**：`serving_plan.dart`（排程内核）→ `cooking_session.dart`（动态重排）→ `meal_assistant.dart`（工具与多回合循环）→ `backend/demo_server.py`（模型端点）。
5. **可复现验证**：`mobile/tool/planner_benchmark.dart`、`flutter test`、Python `unittest`。