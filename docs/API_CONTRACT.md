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
