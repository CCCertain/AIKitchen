# 知味厨房

知味厨房是一个 Android 应用，可按场合、人数、预算和忌口推荐整桌菜单，根据开饭时间、人手和厨具安排烹饪步骤。执行过程中可以计时，并在延误后重新安排剩余任务。内置菜谱支持离线查阅和分步跟做。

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
- [最终计划书](docs/reference/知味厨房最终计划书.docx)
- [GitHub 仓库入门指南](docs/知味厨房%20GitHub%20仓库入门指南.docx)
- [Python 和 SQLite 课堂演示](python_demo/README.md)及[可编辑的 Word 指南](python_demo/知味厨房%20Python%20和%20SQLite%20课堂演示指南.docx)

API 密钥、本机数据库、用户照片和构建产物保存在本地或服务端运行环境中。环境变量参照 `.env.example`。
