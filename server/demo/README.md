# 知味厨房演示模型接口

这个演示服务与正式 API 草案并行。它从受约束的菜谱候选中提议一份菜单，菜数由模型选出的菜品数确定。手机端复核忌口、预算和厨具，再计算时间线。

在本地创建 `server/.env`，填入 `DEEPSEEK_API_KEY`。可以用 `AI_MODEL` 指定模型，默认使用 `deepseek-flash`。该文件由 Git 忽略。Python 3.10 或更高版本即可运行，无须安装第三方库。

```powershell
py -3 server/demo/demo_server.py
```

`http://127.0.0.1:8765/demo/health` 返回服务状态，其中 `configured` 仅表示密钥存在。开着服务，通过 USB 调试连接手机，再从电脑执行：

```powershell
adb reverse tcp:8765 tcp:8765
```

打开手机端，描述需求后选择“推荐菜单”才请求模型。“离线试用”会用本机规则演示推荐流程。部署到有认证和 HTTPS 的正式服务后，可以在编译时通过 `--dart-define=KITCHEN_API_URL=https://服务地址` 指定服务地址。

### `POST /demo/menu/propose`

请求包含 `meal` 和 `candidates`。`meal` 提供描述、人数、预算、厨具、开饭时间、库存和偏好。`candidates` 只包含当前条件允许的菜谱，并提供菜品编号、同主料分组、参考价格及步骤时长。

当用户表示还没想好吃什么时，`meal` 可带 `cooking_history`。它只包含已完成烹饪的菜品编号、名称、类别、标签和次数，用于推荐类似菜或搭配菜。普通请求省略该字段。

模型收到的请求没有预设菜数。返回 `dish_ids`、`reason` 和 `source`。`dish_ids` 的长度即模型建议的菜数，例如 `{"dish_ids":["rice","egg","cucumber"],"reason":"两人晚饭，主食配两道下饭菜。","source":"deepseek"}`。菜单须满足 1 到 8 道、候选中的有效编号、无重复菜或同主料菜、总预算、以及从相册主动选择复做时需要保留的菜。无法通过校验时提示重试。旧的 `/demo/menu/rank` 仍供旧版客户端使用。
