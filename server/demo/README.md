# 知味厨房演示模型接口

这个小服务只做菜单候选排序，和正式 API 的接口草案并行。手机端负责展示结果，限制食材、预算和厨房资源，再计算时间线。

在本地创建 `server/.env`，填入 `DEEPSEEK_API_KEY`。可以用 `AI_MODEL` 指定模型，默认使用 `deepseek-flash`。该文件由 Git 忽略。Python 3.10 或更高版本即可运行，无须安装第三方库。

```powershell
py -3 server/demo/demo_server.py
```

`http://127.0.0.1:8765/demo/health` 返回服务状态，其中 `configured` 仅表示密钥存在。开着服务，通过 USB 调试连接手机，再从电脑执行：

```powershell
adb reverse tcp:8765 tcp:8765
```

打开手机端并选择“智能搭配”后才请求模型。服务回传模型建议，手机端据预算及厨具规则选菜。按“本地安排”可以离线计算。部署到有认证和 HTTPS 的正式服务后，可编译时通过 `--dart-define=KITCHEN_API_URL=https://服务地址` 指定服务地址。

正式接口可以沿用 `docs/API_CONTRACT.md`。此处的 `POST /demo/menu/rank` 接收 `meal` 与 `candidates`，返回排序过的 `ranked_ids`、建议说明和来源。正式菜谱数据、账号及数据库可独立接入。
