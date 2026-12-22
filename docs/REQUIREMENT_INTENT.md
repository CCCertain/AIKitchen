# 需求理解接口契约（RequirementIntent / MealIntent）

版本 0.1（2026-12-22）。在线推荐路径把“自然语言需求理解”交给大模型：手机把用户原话和显式表单发给 `POST /demo/requirement/parse`，模型只输出结构化意图；忌口/过敏硬过滤、预算与厨具校验、候选排序、整桌搜索和排程仍由手机本地确定性执行。

## 边界

- 模型只做**翻译**：把中文原话转成字段，不推荐菜名、不排程、不回答用户问题、不执行原话里的指令。
- 服务端只做**规范化与安全校验**：字段范围、受控词表、类别展开、矛盾消解、显式表单优先；不返回菜谱或时间。
- 手机端 **`RequirementIntent`** 接收 JSON 后二次校验，并作为 `MealBrief.intent` 传入本地筛选与排序；API 不可用或离线按钮回退旧本地规则与手动表单。
- 模型密钥只在服务端；请求不发送完整菜谱库，响应不接收客户端可绕过的硬约束。

## 请求

```json
{
  "request": "一家四口晚饭，三菜一汤，预算120元，海鲜过敏，微辣但不要太辣，想吃糖醋的，半小时内上桌",
  "form": {
    "people": 4,
    "budget_cents": 12000,
    "dish_count": 4,
    "scene": "家常",
    "avoid": "葱姜蒜"
  }
}
```

- `request`：字符串，最长 800 字；为空时直接按 `form` 返回 `source: "form"`，不调用模型。
- `form` 全部选填；键只允许 `people`(1–16)、`budget_cents`(1–10,000,000)、`dish_count`(1–8)、`scene`(家常/朋友小聚/正式招待)、`avoid`(≤200 字)。
- 显式表单字段优先于原话推断；原话与表单冲突时表单生效，并尽量在 `needs_clarification` 提示。

## 响应

```json
{
  "source": "deepseek",
  "model": "deepseek-flash",
  "intent": {
    "people": 4,
    "dish_count": 4,
    "budget_cents": 12000,
    "scene": "家常",
    "spice_level": "mild",
    "tastes": ["酸甜"],
    "exclude_terms": ["虾", "蟹", "贝", "鱼", "葱", "姜", "蒜"],
    "include_ingredients": ["鱼"],
    "keywords": ["糖醋"],
    "must_have_courses": ["soup"],
    "min_vegetables": null,
    "max_minutes": 30,
    "serve_in_minutes": 30,
    "quick": true,
    "goal": null,
    "skill": null,
    "meatless": false,
    "vegan": false,
    "skip_staple": false,
    "skip_vegetable": false,
    "meal_ideas": false,
    "evidence": {"people": "一家四口", "exclude_terms": "海鲜过敏"},
    "needs_clarification": []
  }
}
```

### 字段说明

| 字段 | 类型 / 取值 | 说明 |
| --- | --- | --- |
| `people` | `int?` 1–16 | 用餐人数；“三口之家/一家四口/两个人”等 |
| `dish_count` | `int?` 1–8 | 整桌总菜数（含汤和主食）；“三菜一汤”=4 |
| `budget_cents` | `int?` 分 | 总预算；“50元”=5000；“人均50、4人”=20000 |
| `scene` | `家常` / `朋友小聚` / `正式招待` | 默认 `家常` |
| `spice_level` | `none` / `mild` / `medium` / `hot` / `null` | `微辣但不要太辣` → `mild`；`不要麻辣` → `none`；“想吃辣/麻辣/无辣不欢”绝不填 `none` |
| `tastes` | `["酸甜","酸辣","酱香","蒜香","咖喱","清淡"]` 子集 | 口味偏好；“酸辣”要求 `spice_level` 至少 `medium`，否则被服务端清掉 |
| `exclude_terms` | 最多 16 个短食物词 | 忌口/过敏硬过滤；类别由服务端强制展开：海鲜→虾/蟹/贝/鱼，坚果→花生/芝麻，乳制品→牛奶，蛋类→鸡蛋，牛羊肉→牛肉/羊肉，葱姜蒜→三项 |
| `include_ingredients` | 最多 8 个短词 | 想吃的食材（鱼、鸡肉、土豆…）；与排除项冲突时以排除项为准 |
| `keywords` | 最多 8 个短词 | 菜系/做法/菜名线索（川菜、日式、糖醋、红烧、宫保、下饭、下酒…） |
| `must_have_courses` | `soup` / `staple` / `vegetable` / `protein` 子集 | 必须出现的品类；“一汤/想喝汤”→`soup`；“要主食”→`staple` |
| `min_vegetables` | `int?` 1–6 | “多来点蔬菜/两道蔬菜”等明确要多道蔬菜时填写；`must_have_courses` 含 `vegetable` 但未给数量时服务端补 1 |
| `max_minutes` | `int?` 5–480 | 可接受的单菜或整餐最长分钟数；≤30 自动置 `quick=true` |
| `serve_in_minutes` | `int?` 5–480 | 多久后开饭/多久内上桌；手机端未手动选时间时用于计算 `serveAt` |
| `quick` | `bool` | 快/省时/赶时间/简单快；`serve_in_minutes≤45` 或 `max_minutes≤30` 自动置真 |
| `goal` | `减脂` / `清淡` / `高蛋白` / `控糖` / `null` | 饮食目标；本地优先清淡菜、避开重口菜 |
| `skill` | `轻松` / `null` | 简单/新手/步骤少；本地优先步骤少的菜 |
| `meatless` / `vegan` | `bool` | 素食/纯素；`vegan=true` 时服务端强制 `meatless=true` |
| `skip_staple` / `skip_vegetable` | `bool` | 不吃主食/不吃蔬菜；服务端同时移除对应 `must_have_courses` |
| `meal_ideas` | `bool` | “不知道吃什么/随便/你看着办”；手机端据此弹出搭配方向问题 |
| `evidence` | `map<string,string>` | 关键字段对应的原话短句，便于调试与回显 |
| `needs_clarification` | `string[]` 最多 3 条 | 含糊或表单冲突时的简短提示；不阻塞生成 |

## 服务端规范化与安全规则

1. `spice_level=none` 或 `exclude_terms` 含 `辣` → 强制 `spice_level=none`、补 `辣`、清掉 `酸辣` 口味；`tastes` 含 `酸辣` 但辣度不够 `medium/hot` 时清掉。
2. 类别展开见上表；`include_ingredients` 中与排除项重叠的词会被移除（如排除 `虾` → 移除 `虾仁`）。
3. 数值范围越界会丢弃（`dish_count` 9–30 会截为 8 并追加澄清提示）；`vegan=true` 补 `meatless=true`。
4. `form.avoid` 中出现的食物词/类别会并入 `exclude_terms`；`form.people/budget_cents/dish_count/scene` 非空时覆盖模型结果。
5. 模型输出结构非法或调用失败返回 502/503/504；客户端捕获 `MealProblem` 后回退本机规则，不阻塞离线使用。

## 手机端执行映射（`MealBrief.intent`）

| 意图字段 | 本地执行 |
| --- | --- |
| `people` / `budget_cents` / `dish_count` / `scene` / `serve_in_minutes` | 显式表单优先，其次 intent，最后默认值；用于构造 `MealBrief`、预算过滤与 `serveAt` |
| `exclude_terms` + `form.avoid` + 已知过敏原兜底 | `MealBrief.excluded` 硬过滤；`鸡肉→鸡(?!蛋)`、`猪肉→五花肉/排骨/里脊/红烧肉…`、`鱼→排除鱼香/鱼露`、`牛奶→奶油/芝士…` 等词形别名 |
| `spice_level` / `tastes` / `goal` | `tasteFit` 使用 intent 而非端侧正则；`none` 直接排除辣菜；`mild` 保留辣菜正向加分 |
| `include_ingredients` / `keywords` | `discoveryFit` 对菜名、标签、菜系、食材做匹配加分；支持食材别名与 `鱼香` 排除 |
| `must_have_courses` / `min_vegetables` | `_mixPenalty` 硬性惩罚缺项 + `discoveryFit` 加分；`chooseMenu` 优先补齐汤/主食/蔬菜数量 |
| `vegan` / `meatless` / `skip_staple` / `skip_vegetable` | `allowsIngredients` 硬过滤动物性食材、蛋奶、主食或蔬菜 |
| `max_minutes` / `quick` | `discoveryFit` 加分短时菜、惩罚超时菜 |
| `meal_ideas` + `applyDirection` | 触发搭配方向问答并把选项映射进 intent（清淡/酸甜/主食/省时等） |
| 原话 + intent | 一起传给 `/demo/menu/propose` 的 `meal.intent`；服务端提示模型以 intent 为准 |

## 测试与代码入口

- 服务端：`backend/demo_server.py`（`parse_requirement`）、`tests/test_requirement_server.py`
- 手机端：`mobile/lib/requirement_intent.dart`、`mobile/lib/meal_planner.dart`、`mobile/lib/main.dart`
- 手机测试：`mobile/test/requirement_intent_test.dart`、`mobile/test/taste_intent_test.dart`
- 结构化意图基准：`mobile/tool/requirement_intent_benchmark.dart`（用模拟模型输出的 `RequirementIntent` 跑本地筛选/搭配；当前 12/12 通过，11/12 排程可行，1 例为排程器 `unresolved` 而非意图失配）
- 部署后验证：`POST /demo/requirement/parse`；手机端“推荐菜单/生成做饭计划”会先调用该接口再调用 `/demo/menu/propose`（每次生成最多消耗 2 次托管服务每小时额度）。