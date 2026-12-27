# Wechef 移动端 & 后端协作交接文档（GitHub 协作版）

- **交接日期**：2026-12-27
- **仓库地址**：`https://github.com/CCCertain/AIKitchen.git`（`origin`）
- **基线提交**：`main` @ `9f9de79c3050eaa7674dc8218d18f5749e48f7a5`（含六维标签 `fa611ec` 与 1–3 人排程优化）
- **当前状态**：已完成 Phase 01/02 重构、外观收尾治理、并发/时间对齐修复，以及 Codex 补充的 `budget_mode: "soft"` 端到端升级；所有改动目前位于本地工作区（尚未提交至 GitHub，下文附精确的防误传提交命令）。

---

## 一、全量需求状态核对表（01–18）

> 以下状态基于当前最新工作区代码、接口契约与实跑自动化测试逐项核对得出。

### 1.1 总览表

| 编号 | 修改需求 | 最新状态 | 核对结论与代码依据 |
| --- | --- | --- | --- |
| **01** | 删除重复步骤编号 | 🟢 **已解决** | 新增 `mobile/lib/step_title_formatter.dart`，统一清理 `1.`/`01.`/`1、`/`步骤1：`/`第1步：`/`（1）` 等重复前缀，保留 `2分钟`/`3克盐`/`1.5勺生抽`/`180℃`/`2个鸡蛋` 等真实参数；已接入全部 7 处步骤展示页面。 |
| **02** | 删除所有菜品价格和预算 | 🟢 **已解决** | 移动端已全面移除价格展示、预算输入、缺价弹窗与预算过滤。Codex 已进一步将移动端 AI 链路升级为 **`budget_mode: "soft"`**：客户端原样保留自然语言中的软性费用偏好（不误删「一共 20 块鸡肉」等食材量词），服务端忽略结构化价格字段、禁用硬性价格淘汰，同时兼容旧 `ignore_budget: true` 与旧 Web 端 `budget_cents`（详见 `docs/API_CONTRACT.md`）。 |
| **03** | 首页增加取消本餐按钮 | 🟢 **已解决** | 首页「继续本餐」卡片右上角新增轻量取消按钮：未开始支持快速取消+短时撤销，进行中二次确认并提醒热灶检查火源；`KitchenStore` 串行队列内已彻底修复并发写入误删新餐、撤销覆盖新餐、迟到计时/保存/完成回调回写及闹钟定向清理。 |
| **04** | 需求输入前置、设置独立跳转 | 🟢 **已解决** | `MealRequestPage` 重构为「需求输入」主焦点 + 已选菜品区 + 独立二级设置页（`MealDinersIngredientsPage` / `MealEquipmentPage` / `CrewManagementPage`），彻底移除原 `ExpansionTile` 表单、预算与过早的开饭时间输入。 |
| **05** | 选择备餐人、增加人员、修改姓名 | 🟢 **已解决** | 新增 `mobile/lib/crew_roster.dart` 与 `CrewManagementPage`：默认含本人、勾选/取消、新增/铅笔编辑/删除常用备餐人、技能设置、稳定 ID 映射与不可变餐次快照；用餐人数与备餐人数完全分离，真实姓名贯穿方案、分工、时间轴、跟做、3D 厨房与记录。 |
| **06** | 单人、双人、三人排程优化 | 🟢 **已解决** | 基线 `9f9de79` 已完成单人备菜并行、多人负载均衡与厨具交接；本轮进一步修复「现在开始」逐菜摘要与时间线一致，以及同分钟跨秒恢复零漂移。 |
| **07** | 合并双人厨房与自定义整桌排程 | 🟢 **已解决** | 首页已移除独立「双人做饭 · 选菜与分工」入口，统一为唯一主入口 **「定制一桌菜」**；根据备餐人数自动决定单人/双人/三人协同，并在选菜页与开饭安排页原生支持「智能分工 / 自主分工」及删人后分工校验。 |
| **08** | 预约开饭与预计完成时间重构 | 🟢 **已解决** | 新增后置独立 `mobile/lib/meal_timing_page.dart`：支持「现在开始」（首步即刻开工对齐、逐菜摘要与时间线完全一致）与「预约开饭」（反向排程、日历/跨午夜/过期校验、改人改厨具实时重算、自然语言时间预填），严格区分 `FEASIBLE` / `INFEASIBLE` / `UNRESOLVED`；已修复跟做恢复跨秒 `+1.079s` 漂移。 |
| **09** | 统一多人跟做视图、删除旧列表 | 🟡 **部分解决（待接手）** | `SharedCooking` 已解除 2 人硬编码、动态支持 2/3+ 人真实姓名，但 `CookingPage` 仍并存三套视图（步骤列表 / 3D 厨房 / 仅在自主分工 `dishOwners.isNotEmpty` 时显示的 `SharedCooking`），且进入前仍有「使用步骤列表 / 进入 3D 厨房」弹窗，旧列表未删除、多人跟做主视图未统一。 |
| **10** | 厨具详情常驻、图标及状态对应 | 🟡 **底层已改善，UI 未解决** | 底层资源互斥、连续占用与计时交接已通过压力测试；但 3D 厨房页尚未做「常驻厨具详情栏 + 统一厨具图标与实时状态（空闲/使用中/倒计时/到点）一一对应」的 UI 改版。 |
| **11** | 自动记录完成、一键返回首页 | 🔴 **未解决** | 当前全部步骤完成后（`allFinished`），底部仍显示手动按钮「结束本餐并记录」，点击后强制跳转 `MealFeedbackPage`（评分评价页），未改为「全部完成自动记录 + 一键返回首页」。 |
| **12** | 统一做菜页面 UI 风格 | 🔴 **未解决** | `CookingPage`、`SharedCooking`（当前为深色独立横屏分栏样式）、`MealFeedbackPage` 尚未与新版 Wechef 日夜微光玻璃体系统一。 |
| **13** | 多人并发与压力测试 | 🟢 **已解决（离线压测通过）** | `crew_stress 250`（1–3 人共 750 桌）与 `published_schedule_stress 100 --holdout=170613`（600 案例 / 13,664 步骤）均 `errors=0`。 |
| **14** | 个性签名自定义、取消自动签名 | 🟢 **已解决** | 移除系统自动默认签名，未设置时仅界面展示低强调度占位 `添加个性签名`（不入库）；支持编辑/清空/60 字符统计/Emoji/换行/按账号隔离持久化；旧默认文案自动迁移为空且保留用户手写内容。 |
| **15** | 放大厨房动态入口 | 🔴 **未解决** | 「厨房动态」目前仍仅为「我的」页右上角小圆形玻璃图标按钮（`wechef-topics-btn`），体量小、曝光弱，尚未放大或提升首页/显眼入口层级。 |
| **16** | 社区图片发布和评论 | 🟡 **仅本地图文动态，无评论/无社区服务** | `mobile/lib/kitchen_topics.dart` 目前仅支持本地单图发布/删除/系统分享 + 2 条内置静态话题示例，缺少评论区、互动列表、多图与后端社区服务接入。 |
| **17** | 搭配页增加整桌套餐 | 🟡 **已有基础套餐，待丰富** | `kitchen_hub.dart` 的 `_MealDesignStage` 目前仅有早/午/晚各 1 套默认 3 菜套餐（燕麦与茶叶蛋、宫保鸡丁套餐、白灼虾与时蔬），尚未扩充多人数/多主题/多场景整桌套餐库。 |
| **18** | 全流程回归验收 | 🟡 **自动化全绿，待最终验收与真机实测** | 最新版本自动化测试全量通过（见下文第三节）；需在完成 09/10/11/12/15/16/17 后再做终轮全流程回归与 Android 真机实测。 |

### 1.2 额外已完成项（交接保护项，请勿回退）

1. **外观设置收拢（固定微光 + 唯一昼夜切换入口）**：
   - 液态玻璃反光档位已固定为「微光」（`WechefGlassStyle.subtle`, `glassGloss = 0.35`），历史存储的非微光偏好在启动/重启/切换账号/切换昼夜后自动锁定为微光。
   - 设置页已整项删除「显示与动效」及其子入口。
   - 欢迎页与登录/注册表单页的昼夜切换入口已全部移除，全局日夜切换**唯一入口**统一收拢在首页右上角（`kitchen_hub.dart`），并支持重启记忆。
2. **Android 应用名统一**：
   - `mobile/android/app/src/main/AndroidManifest.xml` 中 `android:label` 已由 `Wechef 双人` 修正为 `Wechef`。

---

## 二、已解决 vs 未解决问题分组清单

### ✅ 已完全解决（10 项 + 外观收尾）
- **01** 删除重复步骤编号
- **02** 删除所有菜品价格和预算（含 Codex 端到端 `budget_mode: "soft"` 软预算升级与双端契约同步）
- **03** 首页增加取消本餐按钮（含并发队列防护、撤销与迟到回调拦截）
- **04** 需求输入前置、设置独立跳转
- **05** 选择备餐人、增加人员、修改姓名（ID 解耦与餐次快照）
- **06** 单人、双人、三人排程优化
- **07** 合并双人厨房与自定义整桌排程（「定制一桌菜」统一入口 + 智能/自主分工）
- **08** 预约开饭与预计完成时间重构（含即刻开工对齐、逐菜摘要一致、跨秒恢复防漂移）
- **13** 多人并发与压力测试（离线压测全 0 错误）
- **14** 个性签名自定义、取消自动签名
- **附加**：外观固定微光、移除「显示与动效」、唯一首页昼夜切换入口、`AndroidManifest` 应用名改为 `Wechef`

### 🚧 待队友继续完成（8 项，建议按优先级分两阶段推进）

#### 优先级 P1：做菜跟做闭环重构（09、10、11、12）
> 涉及核心文件：`mobile/lib/cooking_session.dart`、`mobile/lib/shared_cooking.dart`、`mobile/lib/cooking_step_list.dart`、`mobile/lib/kitchen_equipment.dart`

1. **任务 09｜统一多人跟做视图、删除旧列表**
   - 现状：`openCooking()` 进入前仍弹「使用步骤列表 / 进入 3D 厨房」弹窗；`CookingPage` 内同时维护 `_kitchenView`（3D 厨房）、步骤列表和 `_shared`（`SharedCooking`，且仅在 `brief.dishOwners.isNotEmpty` 才出现按钮）。
   - 建议改动：梳理单人/多人统一跟做视图策略，决定保留的唯一主跟做界面（如 3D 厨房 + 统一分工时间线/跟做卡），移除冗余旧步骤列表及进入前的冗余二选一弹窗，并让智能分工和自主分工都能直达统一多人跟做体验。
2. **任务 10｜厨具详情常驻、图标及状态对应**
   - 现状：底层 `_facts`、`_resources` 和 `activeResources` 已实时维护每个厨具/灶口的状态，但 UI 未常驻显示。
   - 建议改动：在跟做主界面顶部或侧边增加常驻「厨具状态条/详情面板」，将灶口、炒锅、蒸锅、电饭煲、烤箱、微波炉的图标与实时状态（空闲 / 使用中+菜名+剩余倒计时 / 到点待检查）一一对应，点击可快速定位当前步骤。
3. **任务 11｜自动记录完成、一键返回首页**
   - 现状：`CookingPage` 中 `allFinished == true` 时仍需用户手动点击底部「结束本餐并记录」，随后跳转至 `MealFeedbackPage`。
   - 建议改动：当最后一道工序标记完成触发 `allFinished` 时，自动调用 `_finish` 的落盘逻辑（通过 `kitchen.completeActiveMealIfMatches` 写入 `cooked` 历史并清理 `active_meal` 与闹钟，注意防重复触发），展示清爽的完工完成态卡片，提供「一键返回首页」（可选轻量反馈入口，不再强制阻断跳转）。
4. **任务 12｜统一做菜页面 UI 风格**
   - 现状：`SharedCooking` 仍为旧深色横屏样式，`CookingPage` 和完成态页面未完全接入新版 `WechefAtmosphereBackdrop` + `WcCard` 微光玻璃体系。
   - 建议改动：统一日间/夜间两套视觉主题与微光玻璃材质，复用 `wechef_theme.dart`、`wechef_atmosphere.dart` 与 `wechef_icons.dart`，注意不要新增或改动反光档位（必须维持锁定「微光」）。

#### 优先级 P2：内容丰富与社区化（15、16、17）
> 涉及核心文件：`mobile/lib/kitchen_hub.dart`、`mobile/lib/kitchen_topics.dart`、`backend/demo_server.py`（若接真后端）

5. **任务 15｜放大厨房动态入口**
   - 现状：目前仅在「我的」页顶栏右上角放了一个小圆形图标按钮（`ValueKey('wechef-topics-btn')`）。
   - 建议改动：在首页或「我的」页为「厨房动态」提供高辨识度的卡片/入口区块（注意保持首页「定制一桌菜」第一视觉重心，且不要改动已保护的底部导航栏结构）。
6. **任务 16｜社区图片发布和评论**
   - 现状：`kitchen_topics.dart` 仅支持本地存储单图动态（`kitchen_posts`）和系统分享，没有评论数据结构与 UI。
   - 建议改动：先明确是「本地模拟社区 + 持久化评论」还是「新增后端 API 联调」；为动态补齐多图/单图预览、评论列表与发表/删除评论能力，并同步更新 `docs/DATA_SCHEMA.md` 与 `docs/API_CONTRACT.md`。
7. **任务 17｜搭配页增加整桌套餐**
   - 现状：`kitchen_hub.dart` `_MealDesignStage._defaultsFor` 仅硬编码早/午/晚各 1 套 3 菜默认套餐。
   - 建议改动：基于现有 501 道菜与六维标签体系，按场景/人数/风格扩充多套高质量整桌套餐（如快手工作餐、周末家庭聚餐、减脂轻食、两人小酌、宴客四菜一汤等），支持套餐卡片切换、一键载入「定制一桌菜」或直接进入开饭安排。

#### 优先级 P3：收官验证（18）
8. **任务 18｜全流程回归验收**
   - 在完成 09–17 后，全量复跑 Flutter 测试、Python 后端测试、1–3 人排程压力测试，并补充 **Android 真机实测**（冷启动、软键盘避让、系统返回键、本地闹钟/通知权限、真实后端 HTTP 联调、360×800 / 390×844 / 412×915 及大字体适配）。

---

## 三、当前最新版本实测基线（2026-12-27 16:42 实跑核验）

交接前已在当前最新工作区（含 Codex 修改后）实跑全套自动化验证，全部通过：

| 检查项 | 命令 | 实测结果 |
| --- | --- | --- |
| Flutter 全量单元与组件测试 | `cd mobile && flutter test --no-pub -r compact` | **193 / 193 通过**（含 `phase01_02_refactor_test`、`phase02_polish_verification_test`、`budget_phrases_test`、`meal_handoff_test`、`confirmed_plan_test`、`wechef_redesign_audit_test` 等） |
| Flutter 静态分析 | `cd mobile && flutter analyze --no-pub` | **0 errors, 0 warnings**（仅余 5 条原有基线 info） |
| Python 后端全量单测 | `python -m unittest discover -s tests -v` | **58 / 58 通过**（含 `test_mobile_no_budget.py` 软预算与旧兼容全用例） |
| 1–3 人排程压测 | `cd mobile && dart tool/crew_stress.dart 250` | **通过**（1/2/3 人各 250 桌，`errors=0`） |
| 公开菜谱 Holdout 压测 | `cd mobile && dart tool/published_schedule_stress.dart 100 --holdout=170613` | **通过**（600 案例，501 菜，13,664 步骤，`errors=0`） |

> **注意**：尚未在 Android/iOS 真机上安装 APK 做端到端实测，也未连接线上实时 LLM 做真实 HTTP 全链路走查。

---

## 四、本轮代码改动文件清单（建议纳入 GitHub 提交）

### 修改文件（33 个）
- **后端 & 接口契约 & 后端测试**：
  - `backend/demo_server.py`
  - `python_demo/backend/demo_server.py`
  - `docs/API_CONTRACT.md`
  - `tests/test_requirement_server.py`
- **移动端核心代码**：
  - `mobile/android/app/src/main/AndroidManifest.xml`
  - `mobile/lib/main.dart`
  - `mobile/lib/kitchen_hub.dart`
  - `mobile/lib/kitchen_store.dart`
  - `mobile/lib/kitchen_notes.dart`
  - `mobile/lib/cooking_session.dart`
  - `mobile/lib/cooking_step_list.dart`
  - `mobile/lib/shared_cooking.dart`
  - `mobile/lib/cook_assignments.dart`
  - `mobile/lib/meal_planner.dart`
  - `mobile/lib/meal_assistant.dart`
  - `mobile/lib/meal_calendar.dart`
  - `mobile/lib/meal_team.dart`
  - `mobile/lib/menu_adjustments.dart`
  - `mobile/lib/recipe_cooking.dart`
  - `mobile/lib/requirement_intent.dart`
  - `mobile/lib/serving_plan.dart`
  - `mobile/lib/table_cooking.dart`
  - `mobile/lib/wechef_atmosphere.dart`
  - `mobile/lib/wechef_auth.dart`
  - `mobile/lib/wechef_profile.dart`
- **移动端既有测试更新**：
  - `mobile/test/calendar_handoff_test.dart`
  - `mobile/test/cuisine_recommendation_test.dart`
  - `mobile/test/meal_assistant_test.dart`
  - `mobile/test/meal_handoff_test.dart`
  - `mobile/test/meal_planner_test.dart`
  - `mobile/test/team_flow_test.dart`
  - `mobile/test/wechef_redesign_audit_test.dart`
  - `mobile/test/widget_test.dart`

### 新增文件（12 个）
- **移动端新增业务模块**：
  - `mobile/lib/step_title_formatter.dart`
  - `mobile/lib/crew_roster.dart`
  - `mobile/lib/meal_config_pages.dart`
  - `mobile/lib/meal_timing_page.dart`
- **新增测试与样例数据**：
  - `mobile/test/budget_phrases.json`
  - `mobile/test/budget_phrases_test.dart`
  - `mobile/test/phase01_02_refactor_test.dart`
  - `mobile/test/phase01_02_visual_audit_test.dart`
  - `mobile/test/phase02_polish_verification_test.dart`
  - `tests/test_mobile_no_budget.py`
- **新增交接文档**：
  - `docs/phase01-02-refactor-handoff.md`
  - `docs/TEAMMATE_HANDOFF_20261227.md`（本文件）

---

## 五、GitHub 仓库协作与提交指南（重要！）

> **⚠️ 严禁执行 `git add .` 或 `git add -A`！**  
> 当前本地根目录及 `docs/` 下存在大量未跟踪的答辩 PPT、项目计划书 `.docx`/`.pdf`、压缩包、`图片/` 及 Office 临时锁文件（`~$*.docx`）等非代码文件，直接全量 `git add .` 会严重污染 GitHub 仓库体积。

### 5.1 交出方（你）推送当前稳定版本到 GitHub

建议先从 `main` 切出一个清晰的功能/交接分支提交并推送（也可经 PR 合入 `main`）：

```powershell
Set-Location D:\GitCode\AIKitchen

# 1. 创建并切换到交接分支（或确认直接在 main 提交）
git checkout -b feat/wechef-phase01-02-handoff

# 2. 仅暂存代码、测试与交接文档（切勿 git add .）
git add `
  backend/demo_server.py `
  python_demo/backend/demo_server.py `
  docs/API_CONTRACT.md `
  docs/phase01-02-refactor-handoff.md `
  docs/TEAMMATE_HANDOFF_20261227.md `
  tests/test_requirement_server.py `
  tests/test_mobile_no_budget.py `
  mobile/android/app/src/main/AndroidManifest.xml `
  mobile/lib/ `
  mobile/test/

# 3. 核对暂存清单（确认没有 .docx / .pdf / .zip / ~$ 临时文件）
git status --short

# 4. 提交并推送至 GitHub
git commit -m "feat(mobile,backend): complete Phase 01-02 refactor, soft budget mode, and polish fixes"
git push -u origin feat/wechef-phase01-02-handoff
```

> 若确认直接推 `main` 供队友拉取：把第 1 步去掉、第 4 步改为 `git push origin main`；或者在 GitHub 网页上将 `feat/wechef-phase01-02-handoff` 合并进 `main` 后通知队友拉取。

### 5.2 接手方（队友）拉取与开发规范

```bash
# 1. 拉取最新代码并基于交接分支新建个人开发分支
git fetch origin
git checkout -b feat/phase03-cooking-and-community origin/feat/wechef-phase01-02-handoff
# （若已合入 main，则改为 origin/main）

# 2. 先跑一遍环境基线确认（必须全绿后再开工）
cd mobile && flutter pub get && flutter test --no-pub -r compact
cd .. && python -m unittest discover -s tests -v
```

### 5.3 队友开发期间的保护红线（请勿破坏）

1. **排程与并发基线**：不得修改/放宽 `serving_plan.dart` / `serving_search.dart` 的资源互斥、计时交接和 `crew_stress` / `published_schedule_stress` 校验阈值；不要跳过或删除已有 193 条 Flutter 测试与 58 条 Python 测试。
2. **外观与导航保护**：保留欢迎页、底部液态玻璃导航栏 `WcLiquidNavBar`、日夜流动渐变背景；玻璃反光保持固定「微光」，不要在设置页或欢迎/登录页重新放回反光调节或昼夜切换按钮。
3. **取消/完成并发边界**：修改任务 11（自动记录完成）时，**必须继续调用 `kitchen.completeActiveMealIfMatches(...)` 并保留 `_cancelledMealIds` 防护**，确保已取消餐次的迟到回调绝不会误写 `cooked` 历史或覆盖新餐。
4. **无预算 / 软预算约定**：移动端所有新建请求继续传 `budget_mode: "soft"`、不传 `budget_cents` / 价格字段、不在客户端做价格展示与估价淘汰。
5. **备餐人身份解耦**：修改任务 09/10/12（统一跟做视图与 UI）时，继续通过 `cook_names` / `cook_members` 快照展示真实姓名，不要回退到硬编码 `备餐人 1 / 2 / 3`，也不要把姓名当作底层资源通道 ID。
6. **提交习惯**：推荐按「做菜视图重构（09–12）」与「动态社区与套餐（15–17）」拆成两个独立 PR，每个 PR 附 `flutter test`、`flutter analyze`、`python -m unittest` 结果及日/夜截图。
