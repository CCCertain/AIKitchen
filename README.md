# Wechef 微厨（知味厨房）

知味厨房提供 Android 应用和电脑网页，可按场合、人数、预算和忌口推荐整桌菜单，根据开饭时间、人手和厨具安排烹饪步骤。执行过程中可以计时，并在延误后重新安排剩余任务。内置菜谱支持离线查阅和分步跟做。

## 当前进度 · 2026-12-14

- [项目计划书 v5.0](docs/Wechef_微厨_项目计划书_v5.0_技术详解版.docx) · [PDF 预览](docs/Wechef_微厨_项目计划书_v5.0_技术详解版_预览.pdf) · [实验复核包](docs/Wechef_微厨_v5.0_实验复核材料.zip)
- [答辩演示](docs/Wechef_微厨_答辩PPT.zip) · [演示源文件](docs/presentation/index.html) · [算法交互演示](docs/Wechef_微厨_算法交互演示_v4.2.html)
- 网页菜谱库有 411 道菜，其中原有 152 道配图菜谱，另外 259 道为新增文字菜谱。原有配图包括 152 张封面和 989 张步骤图，仍有 14 个步骤缺图。没有完整价格时需复核预算。
- 复测入口为 `tests/test_recipe_art.py`、`tests/test_recipe_search.py`、`tests/updated_menu_web_check.mjs` 和 `tests/shared_meal_algorithm_check.dart`。程序结果与真实下厨记录分开统计。安卓端未同步本轮网页改动。

## 电脑网页

Windows 双击 `web/start.cmd` 启动，浏览器打开 [知味厨房](http://127.0.0.1:8770/)。流程包括按人分配整桌份量、共同备菜与厨具排程、按步骤计时、延误重排及烹饪记录。操作说明见 [电脑网页](web/README.md)。网页源码分为 [前端](frontend)、[后端](backend) 和 [数据库](database)。

## 运行项目

在安装 Flutter 和 Android SDK 后，从仓库根目录进入 `mobile`，启动模拟器或连接安卓手机。

```powershell
cd mobile
flutter pub get
flutter run
```

联网推荐由 Python 演示服务调用 DeepSeek。启动、配置和部署方法见 [模型服务说明](server/demo/README.md)。

## 项目资料

- [手机端功能和调试](mobile/README.md)
- [菜谱数据、图片来源和许可](data/README.md)
- [项目目标和验收范围](PROJECT_CONTEXT.md)
- [正式接口草案](docs/API_CONTRACT.md)和[数据格式草案](docs/DATA_SCHEMA.md)
- [历史计划书 v3.1](docs/reference/知味厨房最终计划书.docx)
- [GitHub 仓库入门指南](docs/知味厨房%20GitHub%20仓库入门指南.docx)
- [Python 和 SQLite 课堂演示](python_demo/README.md)及[可编辑的 Word 指南](python_demo/知味厨房%20Python%20和%20SQLite%20课堂演示指南.docx)

API 密钥、本机数据库、用户照片和构建产物保存在本地或服务端运行环境中。环境变量参照 `.env.example`。
