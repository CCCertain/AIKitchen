# 知味厨房演示模型接口

这个演示服务与正式 API 草案并行。它从受约束的菜谱候选中提议菜单，并复核用户明确指定的菜数。手机端复核忌口、预算和厨具，再计算时间线。

在本地创建 `server/.env`，填入 `DEEPSEEK_API_KEY`。可以用 `AI_MODEL` 指定模型，默认使用 `deepseek-flash`。该文件由 Git 忽略。Python 3.10 或更高版本即可运行，无须安装第三方库。

```powershell
py -3 server/demo/demo_server.py
```

`http://127.0.0.1:8765/demo/health` 返回服务状态，其中 `configured` 仅表示密钥存在。开着服务，通过 USB 调试连接手机，再从电脑执行：

```powershell
adb reverse tcp:8765 tcp:8765
```

打开手机端，描述需求后选择“推荐菜单”才请求模型。“离线搭配”与“本机规划”使用手机端规则。

## 联网试用

根目录 `render.yaml` 定义一个 Render HTTPS Web Service。使用仓库创建 Blueprint，在服务端录入 `DEEPSEEK_API_KEY` 与 `KITCHEN_ACCESS_TOKEN`，后者应是 32 到 128 位的随机字母、数字、下划线或短横线。后端按托管平台提供的 `PORT` 监听。生成口令可用 `python -c "import secrets; print(secrets.token_urlsafe(32))"`，只在服务端和自己的 App 配置中使用，避免把它存入源码或发到群聊。

联网版 App 通过编译参数 `KITCHEN_API_URL` 指定服务根地址，并从手机应用私有存储读取访问口令。`GET /demo/connection` 可检查口令与服务配置。USB 本机联调时，在 `mobile` 目录运行 `flutter run --dart-define=KITCHEN_API_URL=http://127.0.0.1:8765`，并保持前面的 `adb reverse` 转发。

公开监听时要求口令，推荐端点接受 `Authorization: Bearer <推荐访问口令>`，并最多允许每个服务进程每小时发起 30 次请求。进程重启会重置这一计数。模型密钥只读取服务端环境变量。`GET /demo/health` 用于部署平台探活。

### `POST /demo/menu/propose`

请求包含 `meal` 和 `candidates`。`meal` 提供描述、人数、预算、厨具、开饭时间、库存和偏好。`candidates` 只包含当前条件允许的菜谱，并提供菜品编号、同主料分组、参考价格及步骤时长。

当用户表示还没想好吃什么时，`meal` 可带 `cooking_history`。它只包含已完成烹饪的菜品编号、名称、类别、标签和次数，用于推荐类似菜或搭配菜。普通请求省略该字段。

新版客户端另外传递 `saved_taste`（已保存口味）和候选的 `course`（主食、蔬菜、蛋白质菜、汤或其他）。本餐描述中的口味优先，排除条件始终生效。分类用于搭配，不能用于计算营养素。份量由手机先估算整桌备料量，再按菜品类别和原方用量分配。模型不输出食材克数。只做一道菜时沿用人数换算。

用户明确指定菜数时，客户端传递 `dish_count` 并核对结果。其他情况由模型选择菜数。候选菜带 `tastes`。近期已做餐次的聚合味型和近期推荐菜品 ID 可以分别作为 `history_tastes` 与 `recent_suggestions` 参与推荐。返回 `dish_ids`、`reason` 和 `source`。`dish_ids` 的长度即模型建议的菜数，例如 `{"dish_ids":["rice","egg","cucumber"],"reason":"两人晚饭，主食配两道下饭菜。","source":"deepseek"}`。菜单须满足 1 到 8 道、候选中的有效编号、无重复菜或同主料菜、总预算、以及从相册主动选择复做时需要保留的菜。无法通过校验时提示重试。旧的 `/demo/menu/rank` 仍供旧版客户端使用。


### `POST /demo/plan/analyze`

与菜单端点共享鉴权及用量限制。请求 `timing` 为本机排程计算的状态、开始及目标上桌时间等摘要，`steps` 为至多 80 项菜名、任务、起止分钟及资源名称。响应包含 `source` 和 `advice`。客户端将分析作为建议展示，时间线与可执行状态取自本机排程器。饮食历史以聚合菜名和次数参与推荐，口味线索在手机本地确认。

个人演示手机由维护者将既有演示访问凭据一次性写入 App 私有存储，或者由旧版已保存的相同 HTTPS 服务凭据迁移。正式分发需要账号或每设备凭据，APK 仅包含服务 URL。
