# 知味厨房 Python 与 SQLite 演示

本目录演示 Python 如何用 SQL 保存一份晚餐菜单，再把查询结果显示在控制台或浏览器。示例使用米饭、番茄炒蛋和清炒青菜三道菜。课堂演示使用明示的固定样例，查询连接实际生成的 SQLite 文件。现有安卓 App 的 SQLite 数据仍由手机端管理。复制的联网推荐服务可以单独讲解。

## 在 PyCharm 中运行

1. 打开 PyCharm，选择 **File → Open**，打开 `D:\GitCode\AIKitchen\python_demo`。
2. 如果尚未配置解释器，按 `Ctrl+Alt+S`，搜索 **Python Interpreter**，选择 **Add Interpreter → Add Local Interpreter**。选已有的 Python 解释器。根据界面，入口可能叫 **System Interpreter** 或 **Existing**。
3. 选择本机安装的 Python 3.10 或更高版本。演示使用 Python 标准库。

4. 左侧找到 `run_demo.py`，右键选择 **Run 'run_demo'**。底部 **Run** 窗口会打印实际生成的数据库路径和查询结果。也可以双击 `run_demo.cmd` 直接运行。

示例输出如下。

```text
写入成功  家常晚餐 · 2 人份
从 SQLite 查询到的菜单明细
  1. 米饭（2 人份）
  2. 番茄炒蛋（2 人份）
  3. 清炒青菜（2 人份）
共查到 3 道菜。
```

## 向老师展示 Python 与数据库怎样配合

1. 打开 `schema.sql`，指出 `recipes` 是菜品、`menus` 是菜单、`menu_items` 是菜单里有哪几道菜。`menu_items` 的外键关联两个表。
2. 运行 `run_demo.py`。它通过 `database.py` 执行 SQL，在 `runtime` 下生成 `kitchen_demo.sqlite3`。PyCharm 中点项目目录可刷新看到这个文件。
3. 打开 `queries.sql`，指出 `JOIN` 把菜单份量、菜名和菜品顺序拼成一张查询结果。控制台显示的就是此次真实查询结果。
4. 把 `run_demo.py` 顶部的 `PEOPLE = 2` 改成 `PEOPLE = 4`，再运行一次。三行都会变成 4 人份。同一份菜单按编号更新，反复运行一次只保留一套该编号的菜单明细。
5. 如果老师想看 HTTP 接口，右键运行 `serve_demo.py`，保持运行，再用浏览器打开下面两个地址。服务只监听本机。这个查询读取同一个 SQLite 文件，课堂查询无需联网或调用大模型。

- [查看服务状态](http://127.0.0.1:8766/demo/health)
- [查看数据库返回的菜单 JSON](http://127.0.0.1:8766/classroom/menu)

`configured` 为 `false` 表示演示服务没有配置模型密钥。数据库查询接口仍可使用。如果 8766 已被其他程序占用，在 PyCharm 的运行配置参数填入 `--port 8776`，打开相应端口的地址。

手机会把「一家三口」识别为 3 人，并把本餐描述和已保存口味分开传给推荐服务。多菜同桌时，Android 端先估算整桌备料量，按菜品角色和原方食材份量计算每盘。菜数增加会重新分配整桌备料额度，可量化的汤底单独计算。推荐可参考近期反复做的味型和推荐记录，并校验用户指定的菜数。课堂的 SQLite 样例查询展示整餐人数，`people` 表示用餐人数。

## 文件怎样管理

| 文件 | 平时改什么 |
| --- | --- |
| `run_demo.py` | 调整演示人数、菜单名和样例菜品。 |
| `schema.sql` | 管理表、字段和约束。`CREATE TABLE IF NOT EXISTS` 只负责首次建表，已有数据的表结构升级要写迁移。课堂练习可用新的空数据库文件。 |
| `queries.sql` | 管理老师要看的 SQL 查询。 |
| `database.py` | 管理 Python 对 SQLite 的读写和事务。保存菜单与明细时，任一步失败会一起回滚。 |
| `serve_demo.py` | 管理本机课堂接口，复用已有的后端 HTTP 服务。 |
| `backend/demo_server.py` | 当前项目 Python 推荐服务的源码副本。`/demo/requirement/parse`、`/demo/menu/propose`、`/demo/plan/analyze` 和 `/demo/assistant/turn` 是模型请求入口，调用它们需要配置模型密钥；`requirement/parse` 只输出结构化需求意图，助手只返回回复与本地工具调用请求。 |
| `backend/api_config.py` | 模型 API 配置模块同步副本；与 `demo_server.py` 的 `/demo/config` 一起管理模型名、API 地址、密钥和每小时请求上限。 |
| `runtime/kitchen_demo.sqlite3` | 实际生成的本机数据库。把建表 SQL、查询和样例提交到 Git，运行数据留在本机。 |

课堂代码随仓库的 `main` 分支更新。推荐后端以 `backend/demo_server.py` 为源，独立课堂使用的 `backend/demo_server.py` 与其同步。调度和推荐时长由 Android 端计算。

[PyCharm 官方解释器配置说明](https://www.jetbrains.com/help/pycharm/configuring-python-interpreter.html)
