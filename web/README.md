# 知味厨房电脑网页

在 Windows 中双击 [start.cmd](start.cmd)，默认浏览器会打开知味厨房。程序需要 Python 3.10 或更高版本，以及已经安装并加入 PATH 的 Flutter 或 Dart。第一次启动时会编译浏览器排程代码，并用同一套菜谱生成后端检索索引。

也可从仓库根目录运行：

```powershell
py -3 web/server.py --open
```

浏览器地址为 [127.0.0.1:8770](http://127.0.0.1:8770/)。窗口关闭后可重新运行启动命令。使用 `--port 8771` 可以指定另一个端口。

## 演示流程

1. 选择「填入三人晚餐示例」，点击「生成菜单和计划」。查阅四道菜的食材、整桌份量与采购清单。
2. 点击「查看排程」，在整桌时间线上点一道工序。时间标线会移动，下面会列出当时同时进行的工序、各自用时与占用的厨具。
3. 点击「开始做饭」，从「可开始」的步骤跟做。展开「怎么做」查看洗切、下锅、调味与装盘说明。适合一起准备的菜会共用一个工序，仍分别标明每道菜用量。
4. 下方厨具各有使用中的动效。点菜板、灶口或锅具，先看到剩余时间和计时按钮，再展开做法。计时到点亮起红色感叹号。检查后确认完成，步骤会移出待做队列，厨具随即释放。
5. 刷新页面恢复计时。结束后在「烹饪记录」查看这顿饭的菜单和执行记录。

「菜谱库」支持搜索、查看做法和选入本餐。在自动搭配菜单时，网页先校验忌口、预算和厨具，后端再从同一个菜谱库检索食材、口味和做法。菜单卡片的「菜谱依据」展示实际库内字段。配置本机 `server/.env` 中的 `DEEPSEEK_API_KEY` 后，可以试用联网搭配。模型超时或推荐未通过校验时会使用本机菜单。自选整桌菜时直接排程。菜谱详情里的「少推荐这道」和收藏可调整后续候选顺序。

## 日常使用

首页可搜索菜谱，也可以点选菜品摆上餐桌，再点击「安排这桌菜」将所选菜品带入做饭计划。「三餐搭配」可以把固定搭配加入指定日期的膳食计划。「我的厨房」保存口味、厨房条件和量勺容量，可查看收藏、相册与烹饪记录。菜谱支持调整人数和逐步跟做，也可单独计时。动态保存在本机，可复制文字或下载照片用于分享。

成品照片存于当前浏览器，SQLite 保存动态及照片编号。使用同一浏览器和地址才能恢复该浏览器保存的照片。

## 三个源码目录

| 层 | 代码 | 演示时打开 |
| --- | --- | --- |
| 前端 | [frontend](../frontend) | [index.html](../frontend/index.html) 是页面结构，[style.css](../frontend/style.css) 是样式和动效，[app.js](../frontend/app.js) 管理操作和请求，[planner.dart](../frontend/planner.dart) 调用手机版共用的份量与排程算法并编译给浏览器执行。[cooking_tasks.dart](../frontend/cooking_tasks.dart) 从菜谱组织跟做步骤、共同备菜和厨具占用。 |
| 后端 | [backend](../backend) | [desktop.py](../backend/desktop.py) 用 Python 标准库提供网页、JSON 接口和工作台存取，[demo_server.py](../backend/demo_server.py) 调用 DeepSeek 菜单接口。可在 PyCharm 中右键运行 `desktop.py`。 |
| 数据库 | [database](../database) | [schema.sql](../database/schema.sql) 建表，[workspace.py](../database/workspace.py) 读写 SQLite，[queries.sql](../database/queries.sql) 查询保存记录，[check_database.py](../database/check_database.py) 用独立临时库现场验证写入、读回和查询。 |

浏览器通过 HTTP 和 JSON 与 Python 通信。刷新后，后端按工作台编号读回 SQLite 中的状态。排程在浏览器内运行。运行库默认放在 `web/runtime/kitchen.sqlite3`，实际照片存于浏览器 IndexedDB。正式登录、跨设备同步和全库配图核对仍待完成。

在仓库根目录运行 `py -3 -X utf8 database/check_database.py`，或在 PyCharm 右键运行该文件。查询使用真实 SQLite 临时库和明示的样例数据。现场演示时，可以先在网页生成菜单、开始计时、刷新验证恢复，再切到 PyCharm 示范建表和查询。健康接口位于 [本机后端状态](http://127.0.0.1:8770/demo/health)。

[python_demo](../python_demo) 保留独立的课堂菜单表与关联查询样例。
