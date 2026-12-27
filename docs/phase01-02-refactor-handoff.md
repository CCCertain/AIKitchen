# Wechef 移动端 Phase 01 & Phase 02 重构交接文档

**基线版本**：`main` @ `9f9de79c3050eaa7674dc8218d18f5749e48f7a5`（含六维标签版本 `fa611ec` 与 1–3 人排程优化）  
**品牌名称**：`Wechef`  
**范围**：任务 01、02、03、04、05、07、08、14（完整移动端重构、数据链路打通、日夜视觉审核与自动化回归验证）

---

## 1. 架构与新增模块说明

本次重构严格保护既有核心资产（欢迎页、底部液态导航栏 `WcLiquidNavBar`、日夜流动渐变体系、501 道菜与六维标签、菜品/步骤图映射、1–3 人排程与厨具交接引擎 `serving_plan.dart` / `serving_search.dart`、暂停/恢复/延误重排、既有用户收藏/历史/膳食计划），并通过 4 个聚焦的新模块解耦新增能力：

1. **`mobile/lib/step_title_formatter.dart`**（任务 01）
   - 统一清理菜谱与排程步骤标题开头的重复序号（兼容 `1.`、`01.`、`1、`、`步骤1：`、`第1步：`、`（1）`、`(2)`、`Step 3:` 等格式），最多剥离两层。
   - 严格保留真实烹饪数据（如 `2分钟`、`3克盐`、`1.5勺生抽`、`180℃预热`、`2个鸡蛋`）。
   - 已全局接入 `kitchen_notes.dart`、`recipe_cooking.dart`、`cook_assignments.dart`、`cooking_step_list.dart`、`shared_cooking.dart`、`main.dart`、`meal_timing_page.dart`。

2. **`mobile/lib/crew_roster.dart`**（任务 05 & 07）
   - 定义 `CookMember`（稳定唯一 `id`、姓名、头像配色索引 `colorIndex`、技能档位 `skillTiers`、`isSelf`）、`CrewRoster` 持久化管理（`crew_roster` 与 `crew_selected`）、以及原创圆形首字徽章 `CookAvatarBadge`。
   - **身份与排程解耦**：底层排程引擎继续使用稳定资源通道 `备餐人 1`、`备餐人 2`、`备餐人 3`；通过 `CrewRoster.laneNames`、`laneSkills`、`mealSnapshot` 映射为真实姓名与不可变餐次快照（`cook_names` / `cook_members`）。
   - **成员变更安全迁移**：`CrewRoster.reconcileDishOwners` 支持按 `CookMember.id` 重映射自主分工，防止同名、改名、删人或调序导致身份错位；进行中的 `active_meal` 快照不受全局通讯录改名污染。

3. **`mobile/lib/meal_config_pages.dart`**（任务 04 & 05）
   - `MealDinersIngredientsPage`：独立二级页「用餐人数与食材」（人数步进+快捷人数、已有食材、忌口/过敏），与备餐人数完全分离。
   - `MealEquipmentPage`：独立二级页「本餐厨具」（灶口数量、炒锅/蒸锅/电饭锅/烤箱/微波炉开关与数量）。
   - `CrewManagementPage`：独立二级页「备餐人员」（常用备餐人勾选、默认含本人、顶部参与者徽章条、新增/编辑/删除成员、姓名右侧铅笔编辑图标、工序技能设置）。

4. **`mobile/lib/meal_timing_page.dart`**（任务 08）
   - 独立后置「开饭安排」页：位于整桌方案生成之后、开始跟做之前。
   - 提供 `parseRequestedServeTime`（自然语言时间识别，支持相对时间、今日/明日/后天、跨午夜滚动）与 `formatMealDateTime`。
   - **模式 A（现在开始）**：调用真实排程引擎输出当前时间、预计制作时长（圆形时长徽环）与预计开饭时间，不强制预约。
   - **模式 B（预约开饭）**：支持日历与时刻选择、快捷预约芯片、真实反向排程（建议开始时间、预计完成时间），严格区分 `ServingStatus.feasible`、`infeasible`、`unresolved`，不可行时诚实展示延误分钟数与真实可行恢复选项（顺延至最早完成、调整菜单、调整备餐人、调整厨具、接受延误并开始）。

---

## 2. 数据结构、兼容与迁移说明

| 存储键 / 接口字段 | 变更内容 | 兼容与迁移策略 |
|---|---|---|
| `MealBrief.budgetCents` / `active_meal.budget` | 移动端新建餐次不再写入 `budget` / `budget_cents` / `total_cents`，且完全停止预算过滤与价格排序 | 旧本地记录若含 `budget` 字段，`_restoreBrief` 自动安全容错读取（缺省 `0`）；`backend/demo_server.py` 将 `budget_cents` 降级为可选（仅当旧 Web 客户端显式传正值时校验） |
| `user_profile` & `user_profiles_by_account` | 移除自动填充的默认签名，未设置时存 `""`，界面纯展示占位文案 `添加个性签名`（永不入库）；支持按账号隔离 | `WechefProfile.fromJson` 检测旧系统默认文案 `三餐四季，把寻常烟火做成期待。` 且未标记 `signature_custom: true` 时一次性迁移为空字符串；任何用户手写内容完整保留 |
| `crew_roster` & `crew_selected` | 新增常用备餐人列表与默认勾选 ID | 首次读取自动初始化当前用户本人（`id: 'self'`）；若旧厨房配置有 `cookTiers` 仍可自动合并 |
| `active_meal` / `cooked` / `meal_calendar` | 新增可选 `cook_names` 与 `cook_members` 快照 | 旧餐次与旧记录缺省时自动平滑降级显示，不影响既有收藏、历史和膳食计划 |
| `cancelActiveMeal`（内存取消防护 `_cancelledMealIds`） | 首页「继续本餐」右上角新增独立取消动作 | 取消时逐一撤销该餐所有系统闹钟、清除 `active_meal`、拦截残余异步 `_save`/`_updateAlarm` 写回，绝不写入 `cooked` 或污染饮食偏好 |

---

## 3. 完整业务流程（重构后）

1. **首页**：
   - 进行中餐次优先展示「继续本餐」卡片（含进行中工位与备餐人姓名、右上角轻量取消按钮：未开始可快速取消并撤销，运行中/热灶二次确认并提醒检查火源）。
   - 统一唯一主入口 **「定制一桌菜」**（已彻底移除独立「双人做饭 · 选菜与分工」按钮）。
2. **需求输入页（`MealRequestPage`）**：
   - 首屏焦点为「需求输入」玻璃容器 + 已选菜品区 + 3 项独立配置摘要入口（用餐人数与食材 / 本餐厨具 / 备餐人员），彻底移除 `ExpansionTile` 表单、预算控件与过早的开饭时间输入。
   - 用户手动调整的参数优先于自然语言识别结果；进入二级页返回后需求文本与已选菜品不丢失。
3. **这桌菜单页（`_MealRecipesPage`）**：
   - 按选中备餐人数自动决定模式（1 人单人多菜并行、2 人双人协同、3 人三人协同）。
   - 2 人及以上原生集成「智能分工 / 自主分工」切换与逐菜指派（使用真实姓名），可随时改菜、换菜、加菜或加入膳食计划。
4. **开饭安排页（`MealTimingPage`）**：
   - 确认「现在开始」或「预约开饭」，实时联动修改备餐人、厨具与分工并重算真实时长，可打开做饭助手或查看整桌时间线，点击「开始做饭」进入步骤跟做 / 多人分屏 `SharedCooking`（动态支持 2、3 及以上人数） / 3D 厨房。

---

## 4. 后续迭代建议与已知限制

1. **Web 端（`frontend/planner.dart`）与 `python_demo/`**：
   - 本次聚焦移动端与公共接口兼容层，`backend/demo_server.py` 与 `docs/API_CONTRACT.md` 已完成无预算兼容；Web 端暂未做 UI 改版，仍可正常工作；`python_demo/` 课堂演示库独立，不受影响。
2. **真机与物理设备实测**：
   - 已完成 Windows 本地 Flutter 测试环境下的多屏幕尺寸（`360×800`、`390×844`、`412×915`）、大字体（`1.3x`）与日/夜间高分辨率 PNG 截图审查；尚未在物理中端 Android 设备上测量真实帧率、输入法键盘弹出避让和系统返回手势，建议发版前在真机走查一遍。
3. **多人分屏（3 人及以上）横屏体验**：
   - `SharedCooking` 已解除 2 人硬编码，动态支持 3 人及以上真实姓名与同步多指操作；在极窄竖屏下 3 列已支持紧凑排版，建议后续 Phase 03 针对 3–4 人横屏/平板视口增加专门布局优化。
