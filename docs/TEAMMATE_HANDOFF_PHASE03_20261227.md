# Wechef Android v12.1 协作交接 · 2026-12-27

**当前代码在 `feat/phase03-cooking-and-community`，只拉 `main` 会遗漏本次改动。** 分支从 `19393d7` 开出。第 08 项修复提交为 [0cfd3d9](https://github.com/CCCertain/AIKitchen/commit/0cfd3d956d0c69e064a8a1931b18b67802aa3804)。本次交接停在第 08 项修复与回归，尚未合入 main。历史依据与保护项见[队友原交接](TEAMMATE_HANDOFF_20261227.md)。

## 从 GitHub 接手

在新的工作目录执行以下命令。已有本地分支时先确认工作区没有未保存的修改，再切到对应分支并用 `git pull --ff-only` 同步。

```sh
git clone --branch feat/phase03-cooking-and-community https://github.com/CCCertain/AIKitchen.git AIKitchen-review
cd AIKitchen-review
git log -3 --oneline
python -m unittest discover -s tests
cd mobile
flutter pub get
flutter test --no-pub -r expanded
dart analyze
flutter build apk --release --no-pub --build-name=1.2.1 --build-number=13 --target-platform android-arm64,android-x64
```

产物为 `mobile/build/app/outputs/flutter-apk/app-release.apk`。构建命令中的版本参数需要保留。APK 在本机单独存档，Git 仅保存源码、测试、文档和验收截图。

## 08 本次修复及验收

在「搭配 → 晚餐 → 两人小聚 → 用这套」中保留四道菜，设置两名备餐人，选择本机规划。旧版未指定时间时，把推荐阶段的两小时临时目标用作菜单预估，导致同一桌菜单显示 22:43、73 分钟，点「确认开饭时间」却显示 21:56、72 分钟。另一条路径中，输入“明天晚上七点开饭”后删菜会丢失预约。

- `mobile/lib/main.dart`、`meal_team.dart`、`meal_timing_page.dart` 现在共用 `planMealPreview`。未预约按当前时刻起排，文字识别和日历预约均按目标反推。菜单明确显示「现在开始」或「预约开饭」。
- 改菜、调整人员和分工保留原预约。菜单停留跨分钟会刷新，进入开饭安排前再次校时。已经过期的日历预约保留原值并提示调整，不会替用户选择新时间。
- 比较时应保持菜单、人员、厨具和当前分钟相同。跨分钟、改份量或标记已备菜后，预计时间可正常变化。推荐约束、排程求解器和压力测试阈值均未修改。
- 在 `mobile` 中运行 `flutter test --no-pub test/phase03_presets_test.dart`。新增四个回归用例覆盖无预约双人套餐、次日预约删菜、停留七分钟和过期日历预约。

Android 16 模拟器上用 v12.1 覆盖安装 v12，冷启动后选用相同的四道菜、两名备餐人和一口炒锅。[查看选菜与人员](android-v12/08-crew.png)。两轮测试的实际发起时刻不同，请横向比较同一行的两个页面。

| 构建与发起时刻 | 这桌菜单 | 开饭安排 | 两页预计上桌时间差 |
| --- | --- | --- | --- |
| v12，20:43 | [22:43，73 分钟](android-v12/08-before-menu.png) | [21:56，72 分钟](android-v12/08-before-timing.png) | 47 分钟 |
| v12.1，20:57 | [22:10，72 分钟](android-v12/08-after-menu.png) | [22:10，72 分钟](android-v12/08-after-timing.png) | **0 分钟** |

## 01–18 状态

| 编号 | 进度 | 验收内容和边界 |
| --- | --- | --- |
| 01 | 已实现 | 步骤标题统一去掉重复编号，保留用量和时间。 |
| 02 | 已实现 | 移除价格和预算界面。移动请求使用 `budget_mode: "soft"`，不传结构化价格字段。 |
| 03 | 已实现 | 首页取消、撤销、热灶提示、迟到回调和跨餐写入保护。 |
| 04 | 已实现 | 需求输入前置，用餐、厨具和人员设置单独进入。 |
| 05 | 已实现 | 备餐人增删改、稳定 ID 与餐次姓名快照。 |
| 06 | 已实现 | 单人至三人排程、开工时间和恢复对齐。实际耗时仍需要厨房验证。 |
| 07 | 已实现 | 首页「定制一桌菜」统一入口，支持智能和自主分工。 |
| 08 | 本次修复 | 菜单与开饭安排的时间基准统一，见上方复测。 |
| 09 | 已实现 | `8011106`。多人直接进入同一跟做视图，横屏并排、竖屏滚动，可独立翻图和确认。时间线和 3D 作为辅助工具。 |
| 10 | 已实现 | 工位栏常驻，显示空闲、使用人、菜名、倒计时和暂停。到点待检查仍占用厨具。 |
| 11 | 已实现 | 末步确认后自动写历史、清理本餐和相应提醒。可直接回餐桌，评价可选。全桌取消不生成历史。 |
| 12 | 已实现 | 跟做、厨具和完工界面使用日夜微光样式。 |
| 13 | 离线通过 | 1–3 人压测与发布库回归未报资源错误。仍存在预计晚于目标的案例。 |
| 14 | 已实现 | 自定义签名、清空、迁移及多账号隔离。 |
| 15 | 已实现 | `db8eb34`。「我的 → 厨房动态」改为大卡片入口。 |
| 16 | 本地版完成 | 同机账号可发最多 6 图、放大翻图、系统分享、持久化评论和删除。兼容旧单图，删除帖子时清理评论。没有云端社区或跨设备同步。 |
| 17 | 已实现 | `4fccedd`。早午晚各 4 套，可独立编辑、恢复并载入定制。用餐人数与备餐人数分开。 |
| 18 | 部分验收 | 全量自动化通过，模拟器已验证部分路径。实体机、真实模型与实际烹饪仍待验收。 |

## 测试和安装包

- 切分支前基线为 Flutter 193 项、Python 58 项。第 08 项修复后针对性测试 **40/40**，全量 Flutter **214/214**、Python **58/58**。没有跳过旧用例。此前的失败已修复，本轮没有遗留失败测试。
- 四个改动文件 `dart analyze` 无问题。全项目 0 错误、0 警告，保留 `meal_assistant.dart`、`recipe_timing.dart`、`table_cooking.dart` 的 5 条原有 info。
- 本分支前序离线压测 `dart tool/crew_stress.dart 250` 共 750 桌，`dart tool/published_schedule_stress.dart 100 --holdout=170613` 共 600 例，后者覆盖 501 道菜和 13,664 步。两组均为 `errors=0`，其中分别有 400 和 495 例预计晚于目标。第 08 项未改动求解器，本次未重复压测。
- Android 16 x86_64 独立模拟器曾在 v12 实测两名备餐人分别翻图、计时和暂停。切到后台再回来，一侧暂停，另一侧到点待检查，没有自动跳步。[双人计时](android-v12/team-running.png) · [到点待检查](android-v12/team-due.png) · [早期套餐](android-v12/pairing-rc.png) · [个人页](android-v12/profile-rc.png) · [动态](android-v12/topics-rc.png)
- 本次修复包 `Wechef-Team-v12.1.apk`，应用名 Wechef，包名 `com.example.zhiwei_kitchen.team`，版本 1.2.1+13，支持 arm64-v8a 和 x86_64。检查了包内 501 道发布菜谱、ZIP 完整性和签名。使用与 v12 相同的本机调试签名，其他电脑签名可能不同。不要为了覆盖安装而卸载含用户数据的旧包。旧 `Wechef-Team-v12.apk` 和 `v12-rc1` 均不含本次修复。
- 本机修复包共 461,739,863 字节，SHA-256 为 `79DFCED66D043E1C515D4C3236178FEE92028FA65C75B66D11EF930A7DECFD6A`。此值用于核对本次分发文件，重新构建后可能变化。

## 下一位接手

1. 优先在 Android 实体机完成 18。复测冷启动、返回键、键盘、相册多选和分享，按 1、2、3 人分别完成一餐并确认历史只增加一次。测试通知和精确闹钟权限允许、拒绝、取消与重开。
2. 用获授权的开发服务验证需求解析、推荐和做饭助手。未用线上模型验收。保留[接口约定](API_CONTRACT.md)和[数据结构](DATA_SCHEMA.md)。跨设备社区需另行确定账号、存储、可见范围和删除权限。
3. 沿用餐次 ID 校验、`completeActiveMealIfMatches`、取消保护与 `cook_names` / `cook_members` 快照。保留微光主题和首页唯一日夜切换入口。不放宽资源互斥或压测阈值，不提交密钥、个人数据及安装包。
4. [比较分支与 main](https://github.com/CCCertain/AIKitchen/compare/main...feat/phase03-cooking-and-community)，评审通过后按团队流程合并。若主线已变更，先对合并结果重跑上述测试。
