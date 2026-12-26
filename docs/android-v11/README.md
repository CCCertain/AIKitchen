# Wechef 双人 v11

安装单独分发的 Wechef-Team-v11.apk，打开「Wechef 双人」。队友原包签名不同，新包使用 com.example.zhiwei_kitchen.team，可同时安装，数据独立。版本为 1.1.0+11，使用本机调试签名，支持 arm64-v8a 和 x86_64。

1. 首页点「双人做饭 · 选菜与分工」，选菜后保留并配齐，或只做选好的。菜单可锁定、换菜、增删。
2. 点「双人分工」，用「交给我」或「交给搭档」按整道菜调整分工。可选择现在做或预约。
3. 点「开始双人跟做」，打开系统自动旋转并横放手机。左右各自翻步、放大看图、开始或暂停计时。计时结束需自行确认，底栏可查看厨具占用。当前支持同一台设备。

## 验证记录

Android 模拟器安装此 APK 并走通菜单、分工、双人跟做。dual-v11.png 显示两个计时器同时工作，pause-v11.png 显示左侧暂停、右侧继续。共 152 项 Flutter 测试通过。排程和计时是估算，步骤文字的具体烹饪时长与整步计时可能不同。未做实体机验证。

## 模拟器截图

[菜单](menu-v11.png) · [分工](owners-v11.png) · [同时计时](dual-v11.png) · [独立暂停](pause-v11.png)

## Android 构建

在 mobile 目录运行 `flutter build apk --release --build-name=1.1.0 --build-number=11 --target-platform android-arm64,android-x64`。本地测试包的 SHA-256 为 `4658A779CBAF58F461D12D5AB675614ACD04BD246D4250682278DABDEBBE8334`。
