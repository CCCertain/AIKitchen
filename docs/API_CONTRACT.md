# 首版接口契约草案

版本 0.1，此文档定义待实现的正式接口。现有 `/demo` 接口见 [演示服务说明](../server/demo/README.md)。字段变化需同步更新样例与调用方。

## 统一约定

前缀 `/api/v1`；JSON；时间ISO 8601含时区，内部排程相对秒数；时长秒；金额整数分、币种CNY。服务端根据登录凭据确定请求所属的用户。

成功响应包含 `data`、`request_id`；错误响应包含 `error.code`、`error.message`、`error.details`、`request_id`。支持字段缺失、条件不满足、旧版本冲突和模型失败等明确错误。

## 端点

| 方法与路径 | 输入 | 输出 |
|---|---|---|
| GET /health | 无 | 服务状态 |
| POST /menus/propose | request_text、人数、预算、场合、resources、available_from、serve_at、已确认偏好 | 菜品、费用依据、缺失信息、校验状态 |
| POST /plans | 已确认菜品/任务、resources、available_from、serve_at | plan_id、schedule_version、solver_status、tasks、issues |
| GET /sessions/{id} | 路径ID | 本人会话、当前版本、实际事件与计划 |
| POST /sessions/{id}/events | event_id、expected_version、task_id、type、occurred_at、remaining_sec（如适用） | 新版本、实际状态、计划与变更原因 |

偏好、校准、反馈和照片使用独立端点，待补充。

`expected_version`过期返回409；重复`event_id`不重复执行。事件只写入本人会话，需校验前置任务和资源状态。后台模型或求解失败时不覆盖上一份有效计划。

## 结果含义

`solver_status`保留OPTIMAL、FEASIBLE、INFEASIBLE、UNKNOWN、MODEL_INVALID。只对有解状态返回可执行计划；无解、超时、输入错误分别解释。无法证明的瓶颈标成诊断建议，不伪造求解证明。

示例 `data/demo_cases.json` 为手工测试数据，含已手工核对的可行安排；它不是已实现接口的返回结果，也不是求解器输出。

## 模块边界

HTTP 层负责身份校验、请求与响应。业务模块提供菜单提议、排程和状态转换。数据访问层负责存储和事务，手机端通过接口显示菜单、时间线和计时状态。
## 当前电脑网页推荐接口

新版客户端可随请求发送 `ranked_ids`，最多 24 个、无重复，且属于本餐的 `eligible_ids`。列表由端侧基于内容的朴素贝叶斯生成，服务端仍按菜谱数据校验资源、预算和忌口，再把有序候选交给 DeepSeek。客户端不上传为本次排序收集的收藏、少推荐或历史反馈原始记录。旧客户端可继续使用现有字段。

`POST /web/recommend-menu` 接收 `meal`（保留桌面已确认的人数、菜数、场合、预算、忌口、厨具和描述）及 `eligible_ids`（共用算法筛选后的菜品编号）、`fallback_ids`（本机已排出的备用菜单）和 `use_model`（是否尝试联网）。可选的 `preferred_ids` 和 `less_liked_ids` 只影响检索排序。仓库的菜谱数据提供食材、做法、资源和价格估算。服务端仅将命中的候选及其依据传给模型。

网页菜谱由带封面帧的已发布基础菜谱和补充菜谱组成。基础库与补充库均可按菜谱编号关联封面和步骤图。服务端检索索引使用同一发布范围，仅收录具备价格数据的条目。文字菜谱使用默认占位样式。

两个推荐入口均可接收可选布尔字段 `meal.meatless` 与 `meal.vegan`。例如「今天不想吃肉」由客户端发送 `meatless: true`。新版候选使用 `table_role` 区分荤菜、素菜、蛋豆类、主食和汤，使用 `animal_flesh` 和 `egg_dairy` 检查材料。需要对应饮食限制时，候选缺少分类依据也会被排除。两端还会用同一组规则复核整桌搭配。

成功时返回 `dish_ids`、`reason`、`evidence` 和 `candidate_count`。`evidence` 每行含 `recipe_id` 及来自库内记录的 `facts`，依据由后端按模型返回的菜谱编号读取，字段来自本机菜谱记录。模型输出校验指定菜数、保留菜和同类菜冲突；若旧客户端显式传入正整数 `budget_cents` 仍兼容校验，移动端通过 budget_mode=soft 表达费用偏好，浏览器与移动端照常按本餐份量和真实厨具生成、校验排程。模型不可用、返回错误或候选无法执行时，使用本机方案。

例如两人晚餐可提交 `meal: {people: 2, dish_count: 2, budget_mode: "soft", request_text: "预算80元，番茄，少辣", locked_ids: []}`（旧网页端传入的 `budget_cents` 字段仍可选兼容），其中保留本次从做饭表单读到的 `resources` 和 `excluded`。具体 `eligible_ids` 由前端筛选后提交。手机继续调用现有的 `/demo/menu/propose` 与 `/demo/requirement/parse`。

移动端在需求解析根对象、菜单推荐的 meal 和做饭助手的 context.brief 传入 `budget_mode: "soft"`。保留用户原话，包括金额、食材数量与时间。模型结合候选食材和人数推断相对经济性与标签外偏好，不承诺实际费用。服务端忽略旧结构化费用字段，客户端不按估价淘汰菜品。离线规划不保证满足消费偏好。旧版 `ignore_budget: true` 仍清理金额，旧网页显式预算仍参与硬校验。

## Android 厨房动态与本机分享

本轮采用本机动态墙。发帖、评论、看图、删除和完餐均不调用 HTTP 接口，不上传本机照片、账号键或评论。持久化示例见 [数据结构](DATA_SCHEMA.md)。推荐和排程沿用原有请求，移动端继续使用 `budget_mode: "soft"`。

仅用户点击分享时，客户端经 `zhiwei/kitchen` 的 `sharePost` 通道打开系统选择器。兼容旧版的 `path` 单图及纯文本参数，多图按 `paths` 的顺序传递。只授权接收方读取所选图片，不分享作者账号键或评论。

```json
{"text":"周末晚餐\n\n两道菜一起出锅。","path":"/app/photos/a.jpg","paths":["/app/photos/a.jpg","/app/photos/b.jpg"]}
```
