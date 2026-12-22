# 知味厨房 PPT 技术底稿：从输入需求到开始做饭

> 版本 0.1（2026-12-22）。内容基于当前仓库代码与文档复核，用于 PPT 文案与配图统一口径；不展开 UI 视觉细节，不包含配图文件。

## 0. 一句话核心叙事

**知味厨房 = 云端大模型理解需求 + 手机本地确定性筛选/整桌搭配/排程 + 全程可降级兜底。**

模型负责“听得懂、给建议、请求工具”，手机本地负责“算得清、做得到、守住硬约束”；模型不直接改状态，离线或模型失败时仍可使用本机菜谱、离线搭配、本地排程与计时。

核心目标：

1. **听得懂**：自然语言 + 表单（人数、预算、忌口、时间）统一进入结构化需求。
2. **算得清**：忌口/过敏、预算、厨具、素食、辣度等硬约束本地确定性执行。
3. **做得成**：多菜并行、多厨师分工、厨具冲突、开饭时间、延误动态重排由本地排程器计算。
4. **可控制**：模型只输出意图/提议/建议/工具调用请求；所有状态修改由本地校验并执行；离线可降级。

---

## 1. 后端技术细节复核

### 1.1 架构边界

```text
手机端 Flutter
  ├─ 本地菜谱库：食材、步骤、价格、菜系、标签
  ├─ 本地状态：本次菜单、厨师显示名、厨具、计时、历史
  ├─ 本地规则筛选 / 整桌搜索 / 排程内核
  └─ 本地工具执行 MealWorkspace
          │
          │ HTTPS + JSON + Bearer 访问口令
          ▼
后端 demo_server.py（Python 标准库 HTTP，无第三方运行时依赖）
  ├─ 鉴权、请求大小限制、滑动窗口限流
  ├─ 模型调用代理、提示词、输出校验与规范化
  └─ API 配置模块 api_config.py
          │
          │ HTTPS + OpenAI 兼容 JSON 模式
          ▼
DeepSeek（默认 deepseek-flash，可配置模型名 / API 地址 / Key）
```

数据边界：后端不保存手机端菜谱库、照片和做饭会话状态；模型只接收手机裁剪后的需求、候选菜摘要、时间线摘要或助手上下文。模型不输出食材克数、营养数值和实际价格，份量与价格由手机本地计算。

### 1.2 接口清单

| 方法与路径 | 作用 | 鉴权 / 额度 | 关键限制与行为 |
| --- | --- | --- | --- |
| `GET /demo/health` | 部署探活 | 公开，不耗额度 | 返回 `status/configured/model`，不调用 DeepSeek |
| `GET /demo/connection` | 检查服务连接 | 访问口令，不耗额度 | 只确认服务可达、口令正确、已配置 Key；不真正请求 DeepSeek |
| `GET /demo/config` | 读取脱敏配置 | 访问口令，不耗额度 | 返回模型、API 地址、Key 掩码、每小时上限、来源、是否持久化 |
| `POST /demo/config` | 修改模型 API 配置 | 访问口令，不耗额度 | 支持 `api_key/model/base_url/hourly_limit`；Key 只提交不返回 |
| `DELETE /demo/config` | 恢复环境变量/默认配置 | 访问口令，不耗额度 | 清除全部运行时配置 |
| `DELETE /demo/config/key` | 只清除运行时 Key | 访问口令，不耗额度 | 若环境变量仍有 Key 会回退使用环境变量 |
| `POST /demo/requirement/parse` | 需求理解 | 访问口令，计模型额度 | 输入 `request`（≤800 字）+ `form`；空 `request` 直接返回 `source:"form"`，不调模型 |
| `POST /demo/menu/propose` | 模型提议整桌菜单 | 访问口令，计模型额度 | 手机端最多送 26 道候选，后端接口上限 28 道；校验 1–8 道、有效 ID、不重复、同主料唯一、预算、保留菜、素食/蛋奶硬约束 |
| `POST /demo/menu/rank` | 旧版排序接口 | 访问口令，计模型额度 | 保留兼容 |
| `POST /demo/plan/analyze` | 排程分析建议 | 访问口令，计模型额度 | 后端接受 1–80 项 `steps`，手机端截取前 60 项；只返回建议，不修改排程 |
| `POST /demo/assistant/turn` | 做饭助手单回合 | 访问口令，计模型额度 | `messages` 1–40 条、单条内容 ≤4000 字、`context` ≤16000 字符；每次最多 3 个工具调用，模型只能请求白名单内 15 个工具 |

公共约束：

- 请求体上限 24000 字节；JSON 格式；公开监听要求 `KITCHEN_ACCESS_TOKEN`（32–128 位字母、数字、下划线或短横线）。
- 公开部署按服务进程做滑动窗口限流，默认 60 次/小时（可配置）；`/demo/config` 管理接口不占额度；一次在线菜单生成通常消耗 2 次模型请求（需求解析 + 菜单提议）。
- 模型上游调用统一参数：JSON 输出模式、`thinking` 关闭、`temperature: 0.2`、`max_tokens: 1000`、上游超时 25 秒；并发信号量 `MODEL_SLOTS = 2`。
- 上游错误映射：401 密钥无效 / 402 余额不足 / 429 上游繁忙 → 502；超时 → 504；模型输出不合法 → 502。
- 手机端请求超时：`requirement/parse` 15 秒、`menu/propose` 12 秒、配置管理 15 秒、助手 30 秒。

### 1.3 API 配置模块

- 源码：`backend/api_config.py`、`python_demo/backend/api_config.py`。
- 优先级：`运行时配置 > 环境变量 > .env > 默认值`。
- 环境变量：`DEEPSEEK_API_KEY`、`AI_MODEL`、`AI_BASE_URL`、`CLOUD_REQUESTS_PER_HOUR`。
- 运行时文件：`server/api_config.json`（或 `DEMO_CONFIG_PATH`），已加入 `.gitignore`；`python_demo` 副本默认在其 `.env` 同目录。
- 校验：非本地地址必须 HTTPS；本地调试允许 `127.0.0.1/localhost/::1` 的 HTTP；模型名正则校验；每小时上限 1–1000；Key 长度 8–256 且不能含空白/控制字符；`base_url` 自动补 `/chat/completions`。
- 状态返回每项配置来源标记：`runtime/env/file/default`；完整 Key 只在服务端，接口只返回 `***` + 末四位。
- 公开部署启动只强制要求有效 `KITCHEN_ACCESS_TOKEN`，不强制启动时已有 `DEEPSEEK_API_KEY`；未配置 Key 时 `/demo/health` 显示 `configured:false`，模型端点返回 503，可在手机 App 的「我的 → API 配置」中填写。
- Render 默认临时文件系统，重启后运行时配置可能丢失；长期使用建议环境变量或持久磁盘。

### 1.4 需求理解服务端规范化规则

服务端在模型返回 `intent` 后做二次规范化：

- 字段范围：`people` 1–16；`dish_count` 1–8（模型输出 9–30 截为 8 并加澄清）；`budget_cents` 1–10,000,000；场景限“家常/朋友小聚/正式招待”；辣度限 `none/mild/medium/hot`；口味限“酸甜/酸辣/酱香/蒜香/咖喱/清淡”；`min_vegetables` 1–6；`max_minutes`/`serve_in_minutes` 5–480。
- 类别强制展开：海鲜/水产→虾、蟹、贝、鱼；坚果→花生、芝麻；乳制品/奶制品→牛奶；蛋类→鸡蛋；牛羊肉→牛肉、羊肉；葱姜蒜→葱、姜、蒜。
- 矛盾消解：排除项含“辣”或辣度为 `none` → 强制 `none` 并补排除“辣”；`tastes` 含“酸辣”但辣度不够 `medium/hot` → 移除；`vegan` → 强制 `meatless`；`skip_staple/skip_vegetable` → 移除对应必选品类；`must_have_courses` 含 `vegetable` 且未给数量 → `min_vegetables=1`；想吃的食材与排除项重叠 → 移除。
- 显式表单优先：`form.people/budget_cents/dish_count/scene` 覆盖模型值；`form.avoid` 中食物词/类别并入 `exclude_terms`。

---

## 2. 主流程图：从输入需求到开始做饭

```text
[用户输入]
文字/语音转写 + 人数/预算/忌口/时间 + 锁定菜
+ 下厨人数/厨具/库存/收藏/做菜历史
        │
        ▼
  是否明确指定菜名？
        │是                         │否
        ▼                            ▼
  本地精确匹配菜谱          在线「推荐菜单/生成做饭计划」
  → 单个菜谱/指定菜单             │                │离线「离线搭配/本机规划」
        │                         ▼                ▼
        │              [1] 在线需求理解       [1'] 本地规则解析
        │                  POST /demo/requirement/parse   （不请求网络）
        │                  DeepSeek 输出结构化 intent
        │                  服务端规范化/类别展开/表单优先
        │                         │                │
        │                         └───────┬────────┘
        │                                 ▼
        │                   [2] 合并生成 MealBrief
        │                       显式表单 > intent > 默认值；计算 serveAt
        │                       若模型判断“尚未想好吃什么”→ 先让用户选搭配方向
        │                                 ▼
        │                   [3] 本地确定性硬过滤 candidates
        │                       忌口/过敏原、辣度/素食、预算、厨具、锁定菜
        │                                 ▼
        │                   [4] 本地候选排序 shortlistRecipes
        │                       口味/辣度、食材/关键词、必须汤/主食/蔬菜、时间、收藏、历史
        │                                 ▼
        │                   [5] 在线模型菜单提议
        │                       POST /demo/menu/propose（meal.intent + 最多 26 道候选）
        │                       DeepSeek → dish_ids + reason
        │                       服务端校验 → 手机端再校验 + 整桌结构修正
        │                       （模型失败/离线 → 本地 chooseMenu 整桌搜索兜底）
        │                                 ▼
        └───────────────────────────────► [6] 本地整桌排程
                                            planTableForServing：
                                            任务依赖图 + 人手/厨具通道 + 厨师技能
                                            + 出菜窗口 + 新鲜度 → 时间线预览
                                            不可行/结构不合 → 修正或回退本机搭配
                                                      │
                                                      ▼
                                            [7] 确认菜单 → openCooking
                                            写入本机 active_meal
                                            开始做饭（计时页/并行时间线）
                                                      │
                                           做菜中：开始/暂停/继续/完成/延长/延误
                                                      ▼
                                           remainingMeal 动态重排剩余任务
```

降级原则：在线需求解析失败 → 手机端继续用本地规则理解需求，再尝试模型菜单；模型菜单失败 → 本地 `chooseMenu`；整桌排程不可行 → 修正菜单或回退本机搭配；离线按钮完全不调用模型，结果标注“本机理解/本机规划”。

---

## 3. AI 运用详细流程

### 3.1 四类 AI 能力与本地裁决

| AI 能力 | 模型输入 | 模型输出 | 手机 / 服务端裁决 |
| --- | --- | --- | --- |
| 需求理解 | 用户原话 + 显式表单 | 结构化 `intent`：人数、菜数、预算、场景、辣度、口味、忌口/过敏原展开、想吃的食材、关键词、必须品类、时间、目标、澄清项、`evidence` | 服务端校验词表/范围/类别展开/表单优先；手机端 `RequirementIntent` 二次解析并作为硬过滤与排序主输入；失败回退本地规则 |
| 菜单提议 | `meal`（含 `intent`）+ 排序后的候选菜摘要 | `dish_ids` + 简短 `reason` | 服务端校验结构/候选/预算/保留菜/同主料/素食；手机端再校验并用 `improveMenuBalance` / `chooseMenu` 修正；失败或离线用本地搭配 |
| 排程分析 | 本地时间线摘要 `timing` + 前 60 步 | 一条中文建议 `advice` | 只展示建议；时间线、可行性与资源占用始终由手机本地排程器计算 |
| 做饭助手 | 最近最多 40 条对话 `messages` + 当前状态快照 `context` | `reply` + 最多 3 个 `tool_calls` | 手机本地 `MealWorkspace` 校验并执行工具，结果作为 tool 消息回传；多回合工具循环最多 4 轮；修改持久化到本地 |

### 3.2 做饭助手多回合工具闭环

```text
用户文字 / 语音转写
        ↓
MealAssistantSheet → MealAssistantAgent.ask()
        ↓
MealWorkspace.snapshot() 生成当前菜单/厨师/厨具/工序/计时 context
        ↓
POST /demo/assistant/turn {messages, context}
        ↓
DeepSeek 返回 {reply, tool_calls}
        ↓
有 tool_calls？───是──► 逐个调用本地 MealWorkspace.handleTool()
        │                     校验预算/忌口/厨具/排程，修改状态并持久化
        │                     工具结果追加为 tool 消息
        │                     回到 POST /demo/assistant/turn（最多 4 轮）
        │否
        ▼
回复文本显示 + Android TTS 语音播报
```

工具类别：

- 通用：`get_state`、`search_recipes`。
- 规划阶段：`replace_dish`、`add_dish`、`remove_dish`、`rename_cook`、`adjust_resources`、`shift_serve_at`、`preview_change`、`undo`。
- 做菜阶段：`start_step`、`pause_step`、`resume_step`、`complete_step`、`extend_step`；以及受限的 `adjust_resources`（只允许调下厨人数）、`shift_serve_at`、`preview_change`、`rename_cook`。

语音说明：语音识别与 TTS 使用 Android 系统能力（`SpeechRecognizer` + `TextToSpeech`，通过 MethodChannel `zhiwei/kitchen`），不是云端语音大模型；识别文本先填回输入框，用户确认或修改后再发送。

---

## 4. 算法流程图

### 4.1 本地菜单筛选与整桌搭配算法

```text
MealBrief.candidates()
  ├─ 硬过滤：忌口/过敏原 + 辣度/素食 + 预算 + 厨具 + 锁定菜
  └─ 得到候选池
        ↓
shortlistRecipes(brief, candidates, limit)
  单菜评分：
    discoveryFit（想吃的食材/关键词/必须品类/时间）
    + tasteFit（口味/辣度/目标）
    + 场景标签 + 收藏 + 做菜历史
    + 偏好排序分 ×2 - 近期重复惩罚
  按 TableRole 保留前 2 名 + 最便宜项 + 菜谱目录项 + 其余高分项
  锁定菜始终排在前面
        ↓
chooseMenu(brief, candidates)
  ├─ 保留菜校验：不能与约束冲突、同主料不能重复、数量不能超过菜数
  ├─ 预算后缀 DP 下界剪枝
  ├─ 整桌结构惩罚 _mixPenalty：荤/素/主食/汤/蛋白类别缺口与过量
  ├─ 回溯搜索：家庭主料唯一；按“先最小化结构惩罚，再最大化综合分”
  └─ 综合分 = 偏好/历史分 + 荤素互补 + 菜品类别多样性
               + 核心品类覆盖 - 重复主料 - 多主食 + 正式招待鱼加分
        ↓
输出排序后的整桌菜单（凉菜/主菜/热菜/蔬菜/汤/主食）
```

### 4.2 排程算法与动态重排

```text
菜单 + MealBrief + 厨师/厨具配置
        ↓
mealTasks(menu) 构建任务依赖图
  每个工序：时长、needs 资源、前置依赖、出菜窗口、是否可提前备菜
        ↓
资源建模：备餐人 1..N + 灶口/炒锅/蒸锅/电饭锅/烤箱/微波炉/切配台/水槽…
厨师技能 CookSkills：擅长 0.75 / 一般 1.0 / 生疏 1.25（按工序类别缩放时长）
        ↓
候选排法生成
  ├─ 正排（多次不同偏好起点，thorough 模式最多 12 次尝试）
  ├─ 右移调整
  └─ 倒排（以目标开饭时间 / 当前最早可完成时间为锚点）
  时间预算：thorough 700ms，快速 200ms
        ↓
每个工步用 _findSlot 选资源通道与时间槽：
  最早结束 → 最早开始 → 少交接 → 低负载
  （按实际占用备餐人通道的 lengthFor 计算技能缩放后的时长）
        ↓
8 维评分向量字典序比较：
  [迟到状态, 迟到分钟, 新鲜度惩罚, 总跨度,
   忙时极差, 专长浪费分钟, 等待, 跨菜切换]
        ↓
下界函数 servingLowerBound：
  max(关键路径, ceil(资源总忙时 / 通道数))
  技能场景按“最快厨师”计算下界，保证下界仍成立
  默认只统计出菜前工序；includePostServe=true 可纳入出菜后清锅
        ↓
输出 ServingPlan：步骤时间线、预计上桌、迟到分钟、瓶颈、新鲜度、可行性

实际做菜阶段：
开始/暂停/继续/完成/延长/延误 → remainingMeal()
  保留已完成/进行中/暂停窗口与资源占用
  未开始工序重新排程
  手动计时覆盖的工序 unscaled，不重复乘技能系数
  输出剩余时间线并持久化 active_meal
```

---

## 5. PPT 建议页序与配图结构

1. **封面 / 一句话架构**：知味厨房 = 云端理解需求 + 本地确定性执行。
2. **问题与目标**：从自然语言到一桌可执行饭菜的四个目标。
3. **端云协同与数据边界（图 1）**：左手机本地、右后端 + DeepSeek，中间标 JSON/HTTPS/Bearer 和“模型只提议、本地裁决”。
4. **后端技术架构与接口清单**：接口表、统一模型参数、限流/鉴权、配置模块。
5. **需求到开饭主流程（图 2）**：用户 / 手机本地 / 后端 / DeepSeek 四条泳道；标在线、离线、失败回退分支。
6. **AI 运用详细流程（图 3）**：四类 AI 能力表 + 做饭助手 `tool_calls → 本地工具 → 回传` 闭环。
7. **菜单推荐算法（图 4）**：硬过滤 → shortlist → 模型提议 / 本地 `chooseMenu` → 校验与整桌修正。
8. **排程与动态重排算法（图 5）**：任务图 → 候选排法 → `_findSlot` → 8 维评分 → `remainingMeal`。
9. **降级、安全与配置管理（图 6，可选）**：离线兜底、硬约束本地校验、`/demo/config` 与「我的 → API 配置」。
10. **验证与结论**：后端 32 项测试、Flutter 116 项测试通过；结构化意图基准 12/12 通过（排程可行 11/12，1 例为排程器 unresolved）。

---

## 6. 复核发现的细节口径与风险

1. **`/demo/plan/analyze` 步数**：文档写“最多 60 项”，实际是手机端截取前 60 项，后端接口接受 1–80 项；PPT 建议写“手机端上传最多 60 项”。
2. **候选菜数量**：手机端最多发送 26 道，后端接口上限 28 道；PPT 写“手机端按排序选最多 26 道候选”。
3. **`/demo/connection` 语义**：只检查服务连接、访问口令和“已配置 Key”，不真正调用 DeepSeek 验证 Key 有效性；Key 错误需实际模型请求返回 401 才暴露。
4. **超时预算不一致风险**：手机端 `menu/propose` 响应超时 12 秒，后端上游模型超时 25 秒；模型慢时手机端可能先超时并回退本地搭配。需求解析/配置管理 15 秒，助手 30 秒；后续可统一超时预算。
5. **公开部署启动条件**：只强制有效 `KITCHEN_ACCESS_TOKEN`，不强制启动时已有 `DEEPSEEK_API_KEY`；未配置时模型端点返回 503，可在 App 配置页保存。
6. **模型调用次数**：在线菜单生成 = 需求解析 1 次 + 菜单提议 1 次；做饭助手每轮最多 4 次模型往返；排程分析另算 1 次；`/demo/config` 不占模型额度。

---

## 7. 代码与文档来源

| 内容 | 位置 |
| --- | --- |
| 后端模型服务与路由 | `backend/demo_server.py`、`python_demo/backend/demo_server.py`、`server/demo/demo_server.py` |
| 后端 API 配置模块 | `backend/api_config.py`、`python_demo/backend/api_config.py` |
| 手机端 API 配置页与网络层 | `mobile/lib/api_settings.dart`、`mobile/lib/model_connection.dart` |
| 需求结构化意图 | `mobile/lib/requirement_intent.dart`、`mobile/lib/meal_planner.dart`、`mobile/lib/main.dart` |
| 排程内核与动态重排 | `mobile/lib/serving_plan.dart`、`mobile/lib/cooking_session.dart`、`mobile/lib/table_cooking.dart` |
| 做饭助手状态机与工具层 | `mobile/lib/meal_assistant.dart`、`mobile/lib/meal_assistant_sheet.dart`、`mobile/lib/assistant_connection.dart` |
| 技术总览 | `docs/AI算法与工程介绍.md` |
| 需求意图契约 | `docs/REQUIREMENT_INTENT.md` |
| API 配置模块说明 | `docs/API_CONFIG.md` |
| 做饭助手契约 | `docs/ASSISTANT_CONTRACT.md` |
| 后端测试 | `tests/test_api_config_server.py`、`tests/test_requirement_server.py`、`tests/test_assistant_server.py`、`tests/test_recipe_search.py`、`tests/test_recipe_art.py` |
| 手机端测试 | `mobile/test/api_settings_test.dart`、`mobile/test/requirement_intent_test.dart`、`mobile/test/widget_test.dart` 等 |