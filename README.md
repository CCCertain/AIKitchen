# Wechef 微厨（知味厨房）

知味厨房提供 Android 应用和电脑网页，可按场合、人数、预算和忌口推荐整桌菜单，根据开饭时间、人手和厨具安排烹饪步骤。执行过程中可以计时，并在延误后重新安排剩余任务。内置菜谱支持离线查阅和分步跟做。

## 当前进度 · 2026-12-30

- [Render 后端部署交接（转给负责 Render 部署的同学：手动部署步骤、环境变量硬规则、线上验收命令与回滚）](docs/RENDER_DEPLOY_HANDOFF_20261230.md)
- [Wechef v12.5 源码交接（做饭中入口与人员管理、本地测试与 analyze 全绿、固定分工减人、主料与素食识别修正、v12.6 APK 打包记录）](docs/HANDOFF_20261230.md)
- [Wechef v12.3 源码交接（含主食选择、单人多人统一做饭与 Render 部署说明）](docs/HANDOFF_20261228.md)
- [安卓菜单推荐与双人做菜交接](docs/安卓菜单推荐与双人做菜交接.md) · [三个离线交互原型和 501 道菜样例](docs/meal-flow) · [安卓 v9 排程与验收](docs/安卓v9排程与验收交接.md)。新交互和推荐方案待接入应用。

- [项目计划书 v5.0](docs/Wechef_微厨_项目计划书_v5.0_技术详解版.docx) · [PDF 预览](docs/Wechef_微厨_项目计划书_v5.0_技术详解版_预览.pdf) · [实验复核包](docs/Wechef_微厨_v5.0_实验复核材料.zip)
- [答辩演示](docs/Wechef_微厨_答辩PPT.zip) · [演示源文件](docs/presentation/index.html) · [算法交互演示](docs/Wechef_微厨_算法交互演示_v4.2.html)
- 网页端与安卓端统一使用做饭助手版本。双端收录 501 道菜，每道都有成品封面，共有 2900 张步骤图。没有完整价格时需复核预算。
- 菜谱和配图通过 `mobile/sync_desktop_assets.py` 同步到安卓。自动测试与实际下厨记录分开统计。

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
- [更新日志](CHANGELOG.md)
- [排程算法与 AI 工程总览](docs/AI算法与工程介绍.md)
- [PPT 技术底稿：从输入需求到开始做饭](docs/PPT_技术底稿.md)
- [2026-12-21 算法研究记录](docs/算法研究记录_20261221.md)
- [2026-12-22 算法基准与压力测试报告](docs/算法基准与压力测试报告_20261222.md)
- [做饭助手接口契约](docs/ASSISTANT_CONTRACT.md)
- [需求理解结构化意图契约](docs/REQUIREMENT_INTENT.md)
- [后端 API 配置模块与手机端 API 配置页](docs/API_CONFIG.md)
- [菜谱数据、图片来源和许可](data/README.md)
- [项目目标和验收范围](PROJECT_CONTEXT.md)
- [正式接口草案](docs/API_CONTRACT.md)和[数据格式草案](docs/DATA_SCHEMA.md)
- [历史计划书 v3.1](docs/reference/知味厨房最终计划书.docx)
- [GitHub 仓库入门指南](docs/知味厨房%20GitHub%20仓库入门指南.docx)
- [Python 和 SQLite 课堂演示](python_demo/README.md)及[可编辑的 Word 指南](python_demo/知味厨房%20Python%20和%20SQLite%20课堂演示指南.docx)

API 密钥、本机数据库、用户照片和构建产物保存在本地或服务端运行环境中。环境变量参照 `.env.example`。

安卓多人排程修复及接手验证见 [v8 交接说明](docs/安卓v8排程修复交接.md)。
