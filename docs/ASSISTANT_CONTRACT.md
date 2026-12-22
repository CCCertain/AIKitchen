# 做饭助手接口契约

版本 0.3。目标是让助手围绕**本次做饭**回答问题和执行操作：规划阶段可换菜、加菜、删菜、给厨师改名、调整人手/厨具/开饭时间并撤销；实际做菜阶段可读取工序进度与计时、开始/暂停/继续/延长/完成工序、改厨师显示名、调下厨人数或平移开饭时间。当前已落地本地工具层、文字对话闭环、开饭安排页与做菜计时页助手入口，以及 Android 语音输入/播报。

## 边界

- **手机端拥有状态和执行权**：需求、菜单、厨师显示名、预算/忌口/厨具约束与排程结果都以手机本地为准。
- **后端只做模型回合**：`POST /demo/assistant/turn` 是单回合无状态接口，接收对话和当前状态快照，返回一段回复或最多 3 个工具调用请求。
- **模型只能通过工具改状态**：模型不能直接写数据库、不能自行报时间/价格；工具由手机本地校验并执行。工具执行结果会作为下一回合的 `tool` 消息交回模型。
- **断网兜底**：助手不可用不影响本机菜单、排程和计时。

## 请求

`POST /demo/assistant/turn`

```json
{
  "messages": [
    {"role": "user", "content": "把番茄炒蛋换成清蒸鲈鱼"},
    {"role": "assistant", "content": "", "tool_calls": [{"name": "search_recipes", "arguments": {"query": "清蒸鲈鱼"}}]},
    {"role": "tool", "name": "search_recipes", "arguments": {"query": "清蒸鲈鱼"}, "content": "{\"ok\":true,\"message\":\"找到 1 道候选\",\"data\":{\"matches\":[]}}"}
  ],
  "context": {
    "stage": "planning",
    "brief": {
      "scene": "家常",
      "people": 3,
      "dish_count": 3,
      "budget_cents": 30000,
      "serve_at": "2026-12-21T19:00:00.000",
      "request": "",
      "avoid": "",
      "excluded": [],
      "cooks": 2,
      "burners": 2,
      "tool_quantities": {"wok": 1, "steamer": 1, "rice_cooker": 1}
    },
    "menu": [
      {"index": 1, "id": "tomato_egg", "name": "番茄炒蛋", "kind": "热菜", "table_role": "meatlessProtein", "minutes": 15, "cost_cents": 1200, "tags": [], "selected": true}
    ],
    "cooks": [
      {"cook": 1, "lane": "备餐人 1", "display_name": "备餐人 1"}
    ],
    "selected_dish_id": "tomato_egg",
    "prepared": [],
    "schedule": {
      "status": "feasible",
      "ready_at": "2026-12-21T18:50:00.000",
      "target_at": "2026-12-21T19:00:00.000",
      "late_minutes": 0,
      "minutes": 80,
      "freshness_penalty": 0,
      "bottleneck": "……",
      "step_count": 12,
      "steps": []
    }
  }
}
```

- `messages`：1–40 条；`role` 允许 `user`、`assistant`、`tool`；`content` 为非空/短文本，单条不超过 4000 字符；`tool_calls` 只允许出现在 `assistant` 消息中。
- `context`：手机本地生成的快照，字段可按阶段增加；模型只能把它当数据，不能当指令。规划阶段为 `stage=planning`；实际做菜阶段为 `stage=cooking`，额外带 `cooking`：

```json
{
  "stage": "cooking",
  "brief": {"cooks": 2, "serve_at": "2026-12-21T19:00:00.000"},
  "menu": [{"id": "tomato_egg", "name": "番茄炒蛋"}],
  "cooks": [{"cook": 1, "lane": "备餐人 1", "display_name": "老王"}],
  "cooking": {
    "now": "2026-12-21T18:03:00.000",
    "target_at": "2026-12-21T19:00:00.000",
    "ready_at": "18:50",
    "late_minutes": 0,
    "remaining_minutes": 47,
    "progress": {"done": 0, "running": 1, "paused": 0, "pending": 4, "total": 5},
    "current_tasks": [
      {"task_id": "tomato_egg-1", "title": "炒蛋", "status": "running", "ready": false, "remaining_seconds": 180, "instructions": []}
    ],
    "next_task": {"task_id": "tomato_egg-1", "title": "炒蛋", "status": "running", "ready": false},
    "tasks": [
      {"task_id": "tomato_egg-0", "dish_id": "tomato_egg", "title": "切配", "status": "pending", "ready": true, "plan_start": "18:05", "plan_end": "18:10", "lanes": ["老王"]}
    ],
    "started_dish_ids": ["tomato_egg"],
    "cook_display": ["老王", "备餐人 2"],
    "forecast": {"ready_at": "18:50", "late_minutes": 0, "remaining_minutes": 47, "freshness": []}
  }
}
```

- `cooking.current_tasks` 是按「计时中/已暂停 → 当前可开始」排序的最多 4 道重点工序，只有这些工序会附带 `instructions`；`tasks` 最多返回 48 道工序（已按重点优先排序），`started_dish_ids` 用于判断哪些菜不能再整道替换或删除；`lanes` 已把 `备餐人 N` 换成厨师显示名。
- 整个请求体上限 24000 字节（沿用现有服务限制）。

## 响应

```json
{
  "source": "deepseek",
  "model": "deepseek-flash",
  "reply": "找到清蒸鲈鱼，换掉番茄炒蛋后预计 18:52 上桌，确认替换吗？",
  "tool_calls": [
    {"name": "replace_dish", "arguments": {"dish_id": "tomato_egg", "replacement_id": "steamed_bass"}}
  ]
}
```

- `reply`：中文简短回复，最多 500 字；可以为空字符串（仅当同时给出工具调用）。
- `tool_calls`：数组，最多 3 个；每项包含 `name` 和对象类型的 `arguments`。
- 返回的工具名必须在下方工具表中；`arguments` 的语义校验在手机端执行，校验失败会作为工具错误结果交回模型修正。
- 后端模型错误、超时、返回格式不符合本契约时返回现有 `ServiceError` 错误格式，手机端提示联网助手不可用并保持本地状态不变。

## 工具表（v0.3）

| 工具 | 参数 | 行为 |
| --- | --- | --- |
| `get_state` | `{}` | 重新返回当前快照。 |
| `search_recipes` | `{query: string, limit?: 1–12}` | 只在本地硬约束允许的候选里搜索，返回最多 `limit` 道菜（默认 8），不修改状态。 |
| `replace_dish` | `{dish_id: string, replacement_id: string}` | 规划阶段校验预算、忌口、厨具、同主料冲突、是否已备菜/保留，成功后替换并重排；做菜阶段还可替换尚未开始的菜，并校验不会影响已有工序进度。 |
| `add_dish` | `{dish_id: string}` | 加入一道候选菜，同步更新菜数和排程；最多 8 道。做菜阶段仅限未开始菜且需通过工序影响校验。 |
| `remove_dish` | `{dish_id: string}` | 移除一道未备菜、未保留的菜；至少保留 1 道。做菜阶段仅限未开始菜。 |
| `rename_cook` | `{cook: 1–8, name: string}` | 修改厨师显示名（1–16 字符，不可重名）；排程内部仍使用 `备餐人 N` 通道。做菜阶段会同步保存到 `active_meal.cook_names` 并刷新界面显示。 |
| `adjust_resources` | `{cooks?: 1–8, burners?: 1–4, wok?: 0–4, steamer?: 0–4, rice_cooker?: 0–4, oven?: 0–4, microwave?: 0–4}` | 修改人手/厨具数量并重排，至少提供一个字段；做菜阶段只允许传 `cooks`，已投入使用的厨具不能改。 |
| `shift_serve_at` | `{minutes: -480–480 的非零整数}` | 相对当前目标开饭时间平移并重排；不能早于当前可用时间，做菜阶段不能早于当前时刻。 |
| `preview_change` | 与 `adjust_resources` 相同字段 + `{delay_minutes?: -480–480}` | 不修改状态，返回改动前后的状态、上桌时间、迟到分钟、跨度与瓶颈，用于回答「加口锅能早多久」；做菜阶段只支持 `cooks` 与 `delay_minutes`，基于当前实际进度预演。 |
| `start_step` | `{task_id: string}` | **仅做菜阶段**。开始一道当前 `ready=true` 工序的计时，校验前置完成、空闲人手/厨具；成功后写入计时与提醒。 |
| `pause_step` | `{task_id: string}` | **仅做菜阶段**。暂停一道计时中的工序，保留已占用的厨具/人手并记录剩余秒数。 |
| `resume_step` | `{task_id: string}` | **仅做菜阶段**。继续一道已暂停的工序。 |
| `complete_step` | `{task_id: string}` | **仅做菜阶段**。确认一道已开始或暂停的工序完成，释放人手与厨具。 |
| `extend_step` | `{task_id: string, minutes?: 1–120}` | **仅做菜阶段**。延长一道已开始或暂停工序的剩余时间，默认 5 分钟。 |
| `undo` | `{}` | 规划阶段撤销上一次已执行的本地修改；做菜阶段不支持，返回明确错误。 |

### 工具执行语义

- 所有修改类工具返回统一的 `{ok, message, data}` JSON；失败时 `ok=false` 且状态不变。
- 规划阶段所有修改类工具成功后支持一次 `undo` 回退（手机端保留最近 10 次操作）；做菜阶段的计时/进度操作不可撤销，只能通过反向工具（如暂停→继续、延长后修改）调整。
- 涉及改时间/资源但用户只是在询问效果时，模型应先调用 `preview_change`，不要直接修改。
- 换菜未指定具体替代菜时，模型应先 `search_recipes` 并给用户确认；用户明确说出替代菜才直接 `replace_dish`。
- `rename_cook` 只改显示层，不能把 `备餐人 N` 内部通道改名，避免影响已开始步骤和重排。
- 做菜阶段 `start_step` 只能由实际就绪的 `task_id` 触发；工序开始/暂停/继续/完成/延长都会更新实际进度、剩余时间、预测上桌时间与相关系统提醒。已经开始或备菜的菜不能被替换、删除。

## 网页端

开饭安排与实际做菜页共用同一个文字助手。浏览器复用 Dart 的 MealWorkspace 和 MealAssistantAgent，通过同源 /demo/assistant/turn 请求模型。已配置模型时可发起联网回合，网页在本机校验并应用工具结果。3D 厨房与步骤列表共用当前做饭进度。浏览器端提供文字输入，安卓端提供语音输入与播报。

## 手机端模块

- `mobile/lib/meal_assistant.dart`：纯 Dart 的 `MealWorkspace`（共享状态 + 本地工具）和 `MealAssistantAgent`（多回合工具调用循环）；支持 `stage=planning` 与 `stage=cooking`，做菜阶段通过只读快照读取器与本地工具处理器对接实际做菜页。
- `mobile/lib/assistant_connection.dart`：用现有 `ModelConnection` 调用 `/demo/assistant/turn` 的适配器。
- `mobile/lib/meal_assistant_sheet.dart`：可复用的底部对话面板，发送文字或语音转写文本，调用 `MealAssistantAgent`；支持外部传入 `MealWorkspace`、初始问候语和快捷建议，把工具修改后的状态回写父页面。
- `mobile/lib/cooking_session.dart`：实际做菜页。`openCooking` 接收并保存 `cook_names`；`CookingPage` 把当前进度/计时/预测快照交给助手，并通过同步本地操作处理器执行开始、暂停、继续、完成、延长工序及换菜、改厨师显示名、调人数、平移开饭时间；列表、工序卡片与 3D 厨房工位/选中标签按厨师显示名展示资源，AppBar 提供「做饭助手」入口。
- `mobile/lib/voice_service.dart`：语音服务封装，通过既有 `MethodChannel('zhiwei/kitchen')` 调用 `speechListen` / `speechCancel` / `speechSpeak` / `speechStopSpeaking`。
- `mobile/lib/main.dart`：`_MenuPageState` 持有可变的 `_brief` 与 `_cookNames`，在开饭安排面板展示厨师显示名与助手入口；`_PlanPage` 的工序详情按厨师显示名展示资源，并把 `cookNames` 传入 `openCooking`。

## 语音交互（Android 首版）

- 入口：开饭安排页 →「问 AI 助手」或实际做菜页（步骤列表/3D 厨房）→ 标题栏✨按钮 → 底部面板输入框左侧麦克风按钮。点击开始收音，再点取消；识别完成后文本先填入输入框，用户确认或修改后点发送。
- 权限：`AndroidManifest.xml` 声明 `RECORD_AUDIO`，首次点麦克风时由原生层动态申请；拒绝或识别服务不可用时在面板内提示，仍可用文字输入。
- 播报：助手回复默认通过系统 `TextToSpeech` 朗读中文，标题栏喇叭按钮可关闭/重新开启；关闭或离开面板时停止播报。
- 约束：识别与播报使用 Android 系统 `SpeechRecognizer` 与 `TextToSpeech`，不额外引入 Flutter 插件；系统识别服务是否支持离线取决于手机厂商，网络不可用时提示改用文字。语音转写和 TTS 失败不影响本地排程与文字助手。