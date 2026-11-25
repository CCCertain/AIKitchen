# 知味厨房手机端

主责：A。已实现需求填写与预览，并提供三项餐食菜单、时间线和延误操作的固定样例。

## 本机运行

本机使用纯英文项目路径 D:\GitCode\AIKitchen。旧目录 D:\软创\GitCode\AIKitchen 保留作备份，请勿在两份目录同时开发。

启动 Android Studio 中的模拟器，然后在 mobile 目录运行：

```powershell
$env:FLUTTER_STORAGE_BASE_URL = "https://storage.flutter-io.cn"
flutter pub get
flutter devices
flutter run -d emulator-5554
```

设备编号以 flutter devices 的实际结果为准。首次下载可能较慢。

## 本次验证（2026-11-17）

- 已安装 NDK 28.2.13676358 和 Android SDK Platform 36。
- Gradle 下载使用华为云镜像，并使用 Gradle 官方 SHA-256 校验。
- Android 项目优先使用阿里云依赖镜像，保留原仓库作为后备。
- 英文路径下 flutter run --no-resident --no-pub 编译、安装、启动成功（Android 16 x86_64 模拟器）。
- 中文路径虽然能跳过 Gradle 检查，但 aapt 仍不能正常读取安装包，因此采用英文路径，不依赖跳过检查。

以上验证的是基础示例工程，不代表菜单、排程、AI或后端功能已经实现。
## 2026-11-19需求页面

支持自由文字、人数、两位小数预算、未来开饭时间和厨具描述；验证必填项后进入需求预览，返回修改保留输入。当前数据仅留在页面内存，退出App后不保证保存，不声称已提交后端或生成菜单。展示名称集中在 lib/main.dart 的 appDisplayName 常量。

验证：flutter analyze --no-pub 无问题；flutter test --no-pub 两项交互测试通过；在PLA AL10 Android 12手机编译、安装、启动成功。

## 2026-11-24 核心流程演示

1. 填写人数、预算、开饭时间、厨具和选填要求，点击“检查这顿饭的需求”。
2. 核对输入后，点击“体验示例菜单”，再打开“查看示例时间线”。
3. 点击“开始模拟做饭”。先完成淘米和启动设备。在设备等待期间，可以同时开始备菜。
4. 设备等待步骤进行中时，连续点击两次“延误5分钟”。示例的预计开饭时间从开始后30分钟变为33分钟。炒锅的第二次使用需等待第一道炒菜、洗锅与青菜准备完成。
5. 依次确认各项完成，直到顶部显示“全部步骤已完成”。

这套固定菜单使用仓库三项餐食样例。示例时间从零开始，状态和延误只在本次模拟中生效。页面可核对自由输入，菜单和计划暂由测试样例提供。测试样例的时长不作为实际烹饪指导。Android 安装包由源码生成，本机位于 `mobile/build/app/outputs/flutter-apk/app-debug.apk`。

后续协作请从 GitHub 的 `feature/mobile-meal-request` 分支获取此版本。A 继续维护手机端。B 接入真实接口和保存，C 替换样例的固定资源顺序与延误传播，D 接入按需求生成的菜单和菜谱数据。各模块按已确认的契约联调；八菜、真实计时、持久化和个性化属于后续完善项。

手机端打包的 `assets/demo_cases.json` 是仓库 `data/demo_cases.json` 的演示副本。共享样例修改后，同步复制到手机端并复测。
