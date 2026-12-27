# Wechef Android v12 协作交接 · 2026-12-27

从 `main` 的 `19393d7` 开发，当前协作分支为 `feat/phase03-cooking-and-community`。前序 01–08、13、14 的验收与保护项见 [原交接](TEAMMATE_HANDOFF_20261227.md)。在 GitHub 对此分支提 PR，目标为 main。APK 单独分发，不在 Git 中。

## 如何接手

```sh
git fetch origin
git switch -c review/wechef-v12 origin/feat/phase03-cooking-and-community
python -m unittest discover -s tests
cd mobile
flutter pub get
flutter test --no-pub -r expanded
flutter analyze --no-pub
dart tool/crew_stress.dart 250
dart tool/published_schedule_stress.dart 100 --holdout=170613
flutter build apk --release --no-pub --build-name=1.2.0 --build-number=12 --target-platform android-arm64,android-x64
```

在全新工作目录执行。构建产物在 `mobile/build/app/outputs/flutter-apk/app-release.apk`。应用显示 Wechef，包名 `com.example.zhiwei_kitchen.team`，版本 1.2.0+12。沿用本机调试签名，换电脑构建可能不能直接覆盖安装。不要卸载含有用户数据的旧包来解决签名问题。

## 本轮进度

| 需求 | 代码与操作路径 |
| --- | --- |
| 09、12 | `8011106`。从开饭安排直接进入跟做。两人及以上智能和自主分工共用日夜跟做卡，横屏并排、竖屏上下滚动。按人独立翻图、放大、暂停和确认。点菜名换工序，点做法看详情。时间线和 3D 灶台作为辅助工具。 |
| 10 | 底栏按实际工位显示空闲、使用人、菜名、计时和暂停。到点待检查仍占用厨具。点工位进入当前步骤，空闲时可看下一步。 |
| 11 | 末步确认后原子写入历史并清除本餐和相应闹钟。可一键回餐桌或自选反馈。全桌取消不生成历史。保留取消标记和队列内的餐次 ID 校验。 |
| 15、16 | `db8eb34`。我的 → 厨房动态大卡片。每帖最多 6 图，支持放大、左右翻图、系统分享和持久化评论。仅同机账号可见，无跨设备社区。作者可删评论，删帖清除关联评论，旧单图仍可读。见 [数据结构](DATA_SCHEMA.md) 和 [接口说明](API_CONTRACT.md)。 |
| 17 | `4fccedd`。搭配 → 早午晚各 4 套 → 用这套 → 确认用餐人数与人员 → 生成整桌方案。每套独立编辑和恢复，切换栏固定在顶部。建议用餐人数独立于下厨人数。 |
| 18 | 自动化已通过，Android 模拟器仅部分验收，真机与服务联调仍待完成。 |

## 复测结果

- 拉取后、切分支前通过 Flutter 193 项和 Python 58 项。最终 Flutter **210/210**，Python **58/58**。本轮出现的旧餐测试状态污染、评论重试按钮被提示挡住、编辑后餐次选择栏滚出屏幕均已修复并复测。没有跳过原用例。
- 新增 `phase03_cooking_test.dart`、`phase03_topics_test.dart`、`phase03_presets_test.dart`。覆盖迟到写入、双击完餐、存储失败重试、重启恢复、评论权限和删除、12 套 × 1–3 人排程、六人四菜一汤实操流程。跟做组件覆盖两套主题、360×800、390×844、412×915、800×360 和 1.45 倍文字。
- 最终 Dart 分析为 0 错误、0 警告，保留基线 5 条 info，位于 meal_assistant.dart、recipe_timing.dart 和 table_cooking.dart。严格模式分析可能返回非零退出码。
- 离线压测 750 组与 600 组均为 `errors=0`，第二组覆盖 501 道菜、13,664 步。两组分别有 400 和 495 组预计晚于目标，校验通过不代表能按时开饭。未改排程算法与阈值。
- Android 16 x86_64 独立模拟器安装首版 v12，冷启动、访客进入、套餐和个人页已检查。下方为首版截图，之后代码固定了餐次切换栏。

[套餐截图](android-v12/pairing-rc.png) · [个人页截图](android-v12/profile-rc.png) · [动态截图](android-v12/topics-rc.png)

## 下一位优先做

1. 使用最终分支构建，在 Android 实体机复测横竖屏、后台恢复、系统返回、键盘避让、照片选择与系统分享。单人、双人、三人各确认一次末步落盘，核对历史只有一条。
2. 允许和拒绝通知及精确闹钟权限各测一次。复核暂停、到点、手动确认、取消与重开后没有旧餐提醒。
3. 用开发服务配置联调需求解析、推荐和做饭助手。继续传 `budget_mode: "soft"`，不得发送价格字段。不提交密钥、个人数据或安装包。此次未验证真实模型服务，未做真实烹饪计时。跨手机协作和云端社区均未实现。
