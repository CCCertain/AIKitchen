# Render 后端部署交接文档（给负责 Render 的同学）· 2026-12-30

> **转发说明（给转交人）**：本文档可整篇直接发给负责 Render 部署的同学，无需附带其他上下文。对方只需要有 Render 控制台里 `zhiwei-kitchen-api` 所在 Workspace 的操作权限，以及（验收第 3 步需要的）该服务的 `KITCHEN_ACCESS_TOKEN`。

## 1. 一句话任务与背景

代码已经推送到 GitHub 仓库的 `main` 分支，但 Render 上的 Web Service **`zhiwei-kitchen-api`** 配置了**关闭自动部署**（`render.yaml` 中 `autoDeployTrigger: "off"`），所以 **push 到 `main` 不会自动上线**。需要在 Render 控制台**手动部署一次 `main` 最新代码**，并确认环境变量未丢失。

### 为什么现在必须重新部署

线上当前运行的仍是旧版后端代码。手机端（v12.5 / v12.6 及之后的包）在 AI 在线选菜时会发送：

- `mode: "catalog"`：让服务端直接从仓库自带的 **501 道服务端全库目录**（`data/published_recipes.json`）检索候选并调用 DeepSeek 组菜，不再要求手机端把候选菜列表塞进请求体。
- `meal.staple_type`：主食类型硬约束，取值见第 5 节。

旧后端不认识 `mode: "catalog"` 和 `staple_type`，会按旧参数规则校验失败并返回 **HTTP 400**，手机端捕获后**静默回退到本地选菜**——表现就是「App 能出菜单，但没走线上 AI 全库选菜，主食类型约束也没按服务端规则执行」。

本次随 `main` 一起上线的新后端配套数据还包括：重导后的 `data/published_recipes.json`（修正了菜品预计时长 `estimated_minutes`、厨具需求 `required_resources`、主料名 `main_ingredients` / `primary_ingredient`、食材名清洗与对应 `animal_flesh` 标记，与手机端计算口径完全一致）。

> **好消息**：数据文件 `data/published_recipes.json` 已提交在 Git 仓库里，代码会按仓库根目录相对路径自动读取，**不需要手动上传任何数据文件，也不需要改构建命令**。

## 2. 部署对象与版本信息

| 项目 | 值 |
| --- | --- |
| GitHub 仓库 | `https://github.com/CCCertain/AIKitchen` |
| 部署分支 | `main` |
| 最低必须包含的功能提交 | `88a2d06`（目录、主食约束修复、菜谱字段同步所在提交） |
| 推荐部署目标 | **Deploy latest commit**（直接部署 `main` 最新提交即可，后续只有交接文档类提交，代码与数据一致） |
| Render 服务名 | `zhiwei-kitchen-api`（Web Service） |
| 线上基础地址 | `https://zhiwei-kitchen-api.onrender.com` |
| 配置文件 | 仓库根目录 `render.yaml` |

## 3. 控制台参数核对（Settings → Build & Deploy）

如果该服务是在 Render 里手动创建的 Web Service（而非纯 Blueprint 管理），打开 **Settings → Build & Deploy** 核对以下项；若与表格不同请改成一致后保存：

| 配置项 | 正确值 | 说明 |
| --- | --- | --- |
| Branch | `main` | 不要指向其他分支 |
| Root Directory | **留空**（仓库根目录） | 代码和 `data/` 都在根目录下 |
| Runtime | `Python` | 标准 Python 运行时 |
| Build Command | `python -m compileall -q backend server/demo` | 仅做语法编译检查，无第三方 pip 依赖需要安装 |
| Start Command | `python server/demo/demo_server.py --host 0.0.0.0` | 入口脚本会把仓库根目录加入 `sys.path` 并调用 `backend.demo_server.main()` |
| Health Check Path | `/demo/health` | 与 `render.yaml` 一致 |
| Auto-Deploy | **关闭（off）** | 项目约定手动部署，避免每次文档提交都触发重建 |
| Plan | Free（免费版） | 免费版闲置约 15 分钟会休眠，属预期现象 |

## 4. 环境变量核对（Environment）——含一条会导致服务起不来的硬规则

进入 **Environment** 核对以下变量。**Render 重新部署默认保留已有环境变量，通常只需看一眼确认还在，不要顺手重填或修改已有口令值**：

| 变量名 | 是否必填 | 要求与默认值 | 配错的后果 |
| --- | --- | --- | --- |
| `DEEPSEEK_API_KEY` | **必填** | DeepSeek 平台的 API Key（`render.yaml` 中为 `sync: false`，真实值只存在 Render 后台，不在仓库里） | 缺失时 `/demo/health` 返回 `configured: false`；调用 AI 选菜返回 **503** `推荐服务还未开通，可以先用本机菜谱。` |
| `KITCHEN_ACCESS_TOKEN` | **必填** | **必须严格匹配正则 `[A-Za-z0-9_-]{32,128}`**（32–128 位，只能包含英文字母、数字、下划线 `_`、短横线 `-`） | 服务以 `--host 0.0.0.0` 启动时属于公网模式，**启动时硬校验该正则，不符合会打印 `Public hosting requires a valid KITCHEN_ACCESS_TOKEN environment variable.` 并直接退出进程，导致部署失败 / 健康检查超时**。中文、空格、太短或太长的口令都会起不来 |
| `AI_MODEL` | 可选 | 默认 `deepseek-flash`。若设置，须匹配 `^[A-Za-z0-9][A-Za-z0-9._:/-]{0,79}$` | 若原服务能正常跑，**保持原值不动**；乱填不存在的模型名会导致模型调用失败（返回 502） |
| `AI_BASE_URL` | 可选 | 默认 `https://api.deepseek.com/chat/completions` | 一般无需设置 |
| `CLOUD_REQUESTS_PER_HOUR` | 可选 | 默认 `60`（每实例每小时模型调用上限） | 超出后 POST 返回 JSON 429 `联网推荐已达到每小时用量…` |
| `PORT` | **不要手动设置** | Render 会自动注入并路由到该端口，启动代码自动读取 | 手动写死可能与 Render 路由端口不一致 |
| `DEMO_CONFIG_PATH` | **不要设置** | 仅用于本地测试覆盖配置文件路径 | 云端文件系统是临时的，不需要配置文件覆盖 |

补充说明密钥读取优先级（`backend/api_config.py`）：运行时配置文件 `server/api_config.json` → **环境变量（Render 走这里）** → `.env` 文件 → 内置默认值。`server/api_config.json` 和 `.env` 均被 Git 忽略，Render 上正常只有环境变量生效。如果服务原本能跑通 AI，**最安全的做法是只核对、不修改任何环境变量**。

## 5. 部署操作步骤（约 3–5 分钟）

1. 打开 Render 控制台：https://dashboard.render.com/ ，确认左上角当前 Workspace 是 `zhiwei-kitchen-api` 所在的那个账号/团队。
2. 点击 Web Service **`zhiwei-kitchen-api`** 进入详情页。
3. 按第 3 节核对一下 Branch（应为 `main`），按第 4 节确认 `DEEPSEEK_API_KEY` 和 `KITCHEN_ACCESS_TOKEN` 存在（**保持原值**）。
4. 点击页面右上角 **Manual Deploy → Deploy latest commit**。
   - 如果下拉菜单里显示的 commit 明显落后于 `main`（比如不是最近两天的提交），先刷新网页；仍不对则用 **Manual Deploy → Deploy a specific commit**，填入 `main` 最新提交哈希或 `88a2d06` 之后的提交哈希。
5. 进入 **Events** 和 **Logs** 标签页观察本次部署，正常的日志标志依次是：
   - Build 成功：`python -m compileall -q backend server/demo` 无报错退出；
   - 进程启动成功：出现一行 `Kitchen demo API listening on 0.0.0.0:<端口号>`；
   - 状态变为 **Live**，探活检查 `GET /demo/health` 通过。
6. 如果 Logs 里出现 `Public hosting requires a valid KITCHEN_ACCESS_TOKEN environment variable.`：说明 `KITCHEN_ACCESS_TOKEN` 格式不合规，按第 4 节正则修正（或恢复原值）后重新点 **Manual Deploy**。
   - **特别提醒**：若是**恢复原值后重部署**，只要改回原来的 `KITCHEN_ACCESS_TOKEN`，手机端存的口令就不用变；若是换了新口令，必须通知所有用手机 App 的人同步更新口令。

## 6. 部署后线上验收（按顺序执行）

### 验收 1：健康检查与 DeepSeek 配置（不需要口令）

浏览器或命令行访问：

```
https://zhiwei-kitchen-api.onrender.com/demo/health
```

- 预期返回 HTTP 200，JSON 形如：
  ```json
  {"status":"ok","configured":true,"model":"..."}
  ```
- 关键看 **`"configured": true`**（表示 `DEEPSEEK_API_KEY` 已加载）；`"model"` 与原来一致即可。
- **两种容易误判的正常/非代码现象**：
  1. 打开后是 Render 的 *Application loading / Service waking up* 转圈页：免费实例休眠唤醒中，冷启动约 30–60 秒，等一会刷新即可。
  2. 收到纯文本 `Too Many Requests`（不是 JSON）：后端 `/demo/health` 代码本身**没有任何限流逻辑**，纯文本 429 来自 Render 平台边缘网关对当前出口 IP 的临时限流（使用代理共享 IP 时常见）。稍等 1–2 分钟重试、或换网络访问即可；只要 Render Events 里显示 Live 且 health check passed，服务本身是正常的。

### 验收 2：鉴权拦截正常（不需要口令）

不带 `Authorization` 头直接请求 `POST /demo/menu/propose`，预期返回 **HTTP 401**，JSON `{"error": "这台手机未开通推荐或访问权限已失效。"}`。
这证明公网访问口令校验已启用（如果裸请求返回 200，说明 `KITCHEN_ACCESS_TOKEN` 没配，必须停下来检查，不要留裸奔服务）。

PowerShell（Windows 自带）快速测：

```powershell
try {
  Invoke-RestMethod -Uri "https://zhiwei-kitchen-api.onrender.com/demo/menu/propose" -Method Post -ContentType "application/json" -Body '{"mode":"catalog","meal":{"people":3}}'
} catch {
  $_.Exception.Response.StatusCode.value__   # 预期输出 401
}
```

### 验收 3：全库 AI 选菜与主食约束端到端（需要 `KITCHEN_ACCESS_TOKEN`）

请求接口：`POST https://zhiwei-kitchen-api.onrender.com/demo/menu/propose`

**请求体规则**（`backend/catalog_propose.py` 校验）：
- `mode` 必须为字符串 `"catalog"`（触发服务端全库模式；旧后端会在这里报 400）。
- `meal` 必须是 JSON 对象，其中：
  - `people`：**必填整数**，范围 `1`–`16`（注意 JSON 里写数字 `3`，不要写成字符串 `"3"`）；
  - `dish_count`：可选整数，`1`–`8`，**含义是最终返回的总道数（含主食）**；
  - `staple_type`：可选字符串，合法枚举只有 6 个值：
    | 值 | 含义 | 服务端行为 |
    | --- | --- | --- |
    | `rice` | 米饭类 | 选入符合米饭类的主食，不混入其他类型主食 |
    | `noodle` | 面条/粉类 | 选入面条/粉类主食（如各类汤面、拌面、米粉等，具体以 `staple_type` 标注为准） |
    | `dough` | 面点类 | 选入馒头、包子、饼等面点类主食 |
    | `congee` | 粥类 | 选入粥类主食 |
    | `coarse` | 杂粮粗粮类 | 选入玉米、红薯、杂粮等粗粮主食 |
    | `none` | 不要主食 | 不选任何非保留的主食（`locked_ids` 里用户点名保留的主食除外） |
  - `request_text`：可选字符串，用户的自然语言需求（如 `"今晚三个人吃饭，清淡一点"`）；
  - `locked_ids`：可选字符串数组，用户锁死必须保留的菜 ID；
  - `budget_mode`：可选字符串，传 `"soft"` 时按软预算偏好处理（服务端无实时价格数据，会剥离数值价格字段按相对成本给模型参考）。
- 请求体原始字节大小必须在 **1–24000 字节（约 24 KB）**之间，否则返回 413。用 `catalog` 模式不要塞手机端那种几百道菜的 `candidates` 大数组（服务端自己读 `data/published_recipes.json`）。

**PowerShell 验收命令**（把 `<TOKEN>` 替换为 Render 环境变量 `KITCHEN_ACCESS_TOKEN` 的原值）：

```powershell
$h = @{ Authorization = "Bearer <TOKEN>"; "Content-Type" = "application/json" }

# 1) 指定面条/粉主食（noodle）
$b1 = '{"mode":"catalog","meal":{"people":3,"dish_count":4,"staple_type":"noodle","request_text":"今晚三人吃饭","budget_mode":"soft"}}'
$r1 = Invoke-RestMethod -Uri "https://zhiwei-kitchen-api.onrender.com/demo/menu/propose" -Method Post -Headers $h -Body ([System.Text.Encoding]::UTF8.GetBytes($b1))
$r1 | ConvertTo-Json -Depth 5

# 2) 指定不要主食（none）
$b2 = '{"mode":"catalog","meal":{"people":3,"dish_count":4,"staple_type":"none","request_text":"今晚三人吃饭，不要主食","budget_mode":"soft"}}'
$r2 = Invoke-RestMethod -Uri "https://zhiwei-kitchen-api.onrender.com/demo/menu/propose" -Method Post -Headers $h -Body ([System.Text.Encoding]::UTF8.GetBytes($b2))
$r2 | ConvertTo-Json -Depth 5
```

> 注：PowerShell 5.1 直接传中文 JSON 字符串容易按 Latin-1 编码导致中文乱码，上面特意用了 `[System.Text.Encoding]::UTF8.GetBytes(...)`，请整段复制运行。

**curl 验收命令**（macOS / Linux / Windows Git Bash）：

```bash
TOKEN='<填入KITCHEN_ACCESS_TOKEN>'
curl -sS -X POST "https://zhiwei-kitchen-api.onrender.com/demo/menu/propose" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json; charset=utf-8" \
  -d '{"mode":"catalog","meal":{"people":3,"dish_count":4,"staple_type":"noodle","request_text":"今晚三人吃饭","budget_mode":"soft"}}'
```

**合格判定标准**：
1. 两次请求都返回 **HTTP 200**，返回 JSON **顶层带 `"source": "deepseek"`**（手机端靠这个字段确认是在线 AI 结果），并包含非空数组 `dish_ids` 和非空中文推荐理由 `reason`（服务端会截断到 180 字以内）。
2. `dish_ids` 长度等于请求的 `dish_count`（上面例子为 4）且无重复，全部是仓库内合法菜品 ID。
3. `staple_type: "noodle"` 的结果中包含符合面条/粉类型的主食，且不混入米饭/面点等其他类型主食；`staple_type: "none"` 的结果中**不含任何非保留的主食**。
4. 返回的 `reason` 不是本地兜底固定模板，且整体耗时符合一次真实大模型请求的时间（通常几秒到二十几秒；DeepSeek 首次冷连接可能稍慢）。

### 常见错误码速查表

| 状态码 | 返回内容 / 现象 | 原因与处理 |
| --- | --- | --- |
| `401` | `这台手机未开通推荐或访问权限已失效。` | `Authorization: Bearer <TOKEN>` 的口令与 Render 环境变量不一致（常见是多空格、改了新口令但客户端还用旧的）。修正口令重试 |
| `400` | `用餐人数有误。` / `主食类型有误。` / `菜品候选或用餐信息有误。` 等 | 请求体格式问题（如 `people` 写成了字符串、传了非法 `staple_type`、或**没传 `mode: "catalog"`** 导致走了旧候选池分支——旧分支要求请求体自带 `candidates` 数组，不传 `candidates` 就会报 `菜品候选或用餐信息有误。`）。**特别注意：部署旧代码时发 `mode: "catalog"` 也会落入旧分支报这个 400，所以如果确认 JSON 没写错仍报此 400，先检查 Render Events 里部署的 commit 是否真的是新版** |
| `413` | `请求大小超限。` | 请求体超过 24 KB。`catalog` 模式不需要传 `candidates` 大列表 |
| `429`（JSON） | `联网推荐已达到每小时用量（60 次）…` 或 `模型正在处理其他请求…` | 触发了服务自身限流（每小时默认 60 次、并发模型调用槽位 2 个）。等一会儿再测，不要在脚本里密集循环打 |
| `503` | `推荐服务还未开通，可以先用本机菜谱。` | `DEEPSEEK_API_KEY` 为空或格式被服务端校验过滤掉了，检查 Render Environment 里的 Key 是否完整无多余空格 |
| `502` | `模型这次没有给出符合条件的菜单，请重试。` | DeepSeek 返回了多次不合规结果或上游调用异常。先看 Render Logs 里的异常栈；若刚改过 `AI_MODEL` / `AI_BASE_URL`，恢复原默认配置再试 |
| 纯文本 `Too Many Requests` | 非 JSON 纯文本 | Render 边缘网关对当前出口 IP 限流，不是后端应用返回的。换网络或稍候重试 |

## 7. 手机 App 端联调确认（部署上线后由手机端同学做）

1. 安装包含本轮改动的最新 APK（当前最新为 `Wechef-Team-v12.6.apk`，与 v12.5 同为包名 `com.example.zhiwei_kitchen.team`、同一调试签名，可直接覆盖安装，无需卸载旧包）。
2. 打开 App →「我的」→「API 配置」（模型连接设置）：
   - 服务地址确认为 `https://zhiwei-kitchen-api.onrender.com`（末尾带不带 `/` 都可以，客户端会自动拼 `/demo/...`；**但不能带 `/demo` 或其他路径**，客户端 `ModelConnection` 会直接把带非根路径的地址判为无效）；
   - 访问口令确认为 Render 的 `KITCHEN_ACCESS_TOKEN` 原值并保存。
3. 回到首页需求输入框输入「今晚三个人吃饭」，分别把主食选择器切到「米饭 / 面条·粉 / 面点 / 粥 / 杂粮粗粮 / 不要主食」各生成一次菜单。
4. **预期**：直接返回在线 AI 生成的菜单，主食类型与所选一致。若线上未部署新代码或口令不对，App 会退回本地 `chooseMenu` 兜底出菜（功能可用，但不是服务端 AI 结果）。

## 8. 出问题时的回滚方案

如果新版部署后线上异常且短时间排查不完：

1. 打开 Render Dashboard → `zhiwei-kitchen-api` → **Deploys**（或 **Events**）。
2. 找到上一次正常运行的部署记录，点右侧 **⋯** 菜单（或进入该条部署详情）选择 **Rollback to this deploy**。
3. 等状态回到 Live 后访问 `/demo/health` 确认恢复。
4. 回滚期间手机 App 会自动回退本地选菜，不会卡死或无法出菜单。回滚后请把现象和 Render Logs 里的报错段发回项目组。

## 9. 部署完成后请回填以下信息发回项目组

复制下面模板填好即可（**不要贴 `DEEPSEEK_API_KEY` 和 `KITCHEN_ACCESS_TOKEN` 的明文值**）：

```text
【Render 部署回填】
- 部署时间：
- 部署的 commit（完整或前 7 位）：
- 部署状态：Live / 已回滚
- GET /demo/health 返回：（可贴 JSON，里面不含密钥）
- 无口令 POST /demo/menu/propose 状态码：（预期 401）
- 带口令验收结果：noodle → HTTP ?（列一下返回菜名）；none → HTTP ?（列一下返回菜名）
- 遇到的问题与处理：
```

## 10. 安全红线

- `DEEPSEEK_API_KEY` 与 `KITCHEN_ACCESS_TOKEN` **绝不写入 Git 仓库、commit message、Issue、PR 描述或公开群聊**，也不要截图发在公开渠道。
- 验收测试只在个人电脑命令行临时使用口令；测试记录发回项目组时把命令里的口令删掉。
- 若怀疑口令泄露，在 Render 后台重新生成一个符合 `[A-Za-z0-9_-]{32,128}` 的新口令并触发一次 Manual Deploy，同时通知手机端用户更新口令即可，无需改代码。
