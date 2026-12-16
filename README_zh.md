<p align="center">
  <img src="./AirBattery/Assets.xcassets/AppIcon.appiconset/icon_128x128@2x.png" alt="" width="128" height="128"/>
</p>

# AirBattery Plus Glass

[English](README.md) · 简体中文 · [Français](README.fr.md)

在 Mac 菜单栏、程序坞和桌面小组件查看设备电量。本仓库为**四种电量小组件**提供可选的玻璃背景。无需把系统图标和其他小组件一起改为透明；在全彩模式下，电量条仍使用原来的颜色。

项目基于 lihaoyun6 的 [AirBattery](https://github.com/lihaoyun6/AirBattery) 和 MsieurPafi 的 [AirBattery Plus](https://github.com/MsieurPafi/AirBattery-Plus)，并选择性移植了 [Callie 社区版 1.6.5](https://github.com/callieskye/Air-Battery) 的功能与修复。

## 下载预览版

**AirBattery Plus Glass 1.14.3（构建号 1168），仅支持 Apple 芯片 Mac。** [下载 DMG](https://github.com/azir12345/AirBattery/releases/download/v1.14.3-glass.1/AirBattery-Plus-Glass-1.14.3-1168-arm64-preview.dmg) · [发行说明](https://github.com/azir12345/AirBattery/releases/tag/v1.14.3-glass.1) · [SHA-256 校验文件](https://github.com/azir12345/AirBattery/releases/download/v1.14.3-glass.1/AirBattery-Plus-Glass-1.14.3-1168-arm64-preview.dmg.sha256) · [对应源码](https://github.com/azir12345/AirBattery/tree/v1.14.3-glass.1)

打开 DMG，把应用拖入「应用程序」。此预览版使用临时签名，**未经 Apple 公证**，首次打开时可能被 Gatekeeper 拦截。预览版使用独立的应用标识，不接收上游自动更新。

安装包包含 Liquid Glass 小组件（已在 macOS 27.3 验证）、设备图标改进、疑似重复设备处理和安卓电量显示。安卓端运行 KDE Connect，Mac 上在 Plus 的「设置 → Android」里配对，两台设备需在同一局域网并确认相同配对码。Mac 不用安装 KDE Connect。安卓设备旁的闪电表示**已接电**，不一定正在充电。

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="./img/preview_dark.png">
    <img alt="上游 AirBattery Plus 界面预览" src="./img/preview.png" width="840"/>
  </picture>
  <br><em>上图为上游 AirBattery Plus 的界面预览，未展示本仓库可选的玻璃背景。</em>
</p>

## 这个版本改了什么

| 位置 | 用法 |
| --- | --- |
| 设置 → Android | 与同一局域网中运行 KDE Connect 的安卓手机或平板配对。Mac 不需要安装 KDE Connect；闪电目前表示已接电，不一定正在充电。[设置和限制](docs/dev/ANDROID-BATTERY.md)。 |
| 桌面小组件 | 选择玻璃版构建，让 macOS 模糊显示后方壁纸。保留原有布局与设备顺序。 |
| 一般设置 → 低电量提醒 | 为本机配件启用默认提醒。此功能默认关闭，初始阈值为 20%，单个设备的规则优先。 |
| 设备行 → 更多（⋯） | 复制设备名称或可用的 ID，或单独暂停低电量提醒。充满提醒不受影响。 |
| Nearbility | 开启“始终分别显示左右耳机”，即使两边电量相同也不合并。 |
| 菜单栏 &amp; 程序坞 | 可将固定设备的百分比改为电量条。 |

蓝牙日志缺少字段时，不再把读取失败误报成 0%。临时 BLE 连接读完即释放，超时也不会被当成设备不支持电量读取。通过 USB 和 Wi-Fi 同时发现同一台设备时，优先使用 USB。更多细节见[移植范围和限制](docs/dev/CALLIE-165-PORT.md)。

## 如何构建

应用最低支持 **macOS 12**。请使用近期版本的 Xcode，在仓库根目录执行以下命令。[上游发行包](https://github.com/MsieurPafi/AirBattery-Plus/releases)是 AirBattery Plus，并非本仓库的玻璃版。`main` 的默认 Sparkle 配置指向上游，自行构建的版本若接受上游更新可能丢失本仓库的改动；上面的 DMG 不受影响。

```bash
git clone https://github.com/azir12345/AirBattery.git
cd AirBattery
```

### 常规版

在 Xcode 打开 `AirBattery.xcodeproj`，为主程序、登录辅助程序和小组件选择自己的签名团队，再构建 **AirBattery** 方案。即使在 macOS 27 上，这种构建方式也会保留**原版小组件底色**。如果已经安装 Plus，请先看[构建与应用标识说明](CONTRIBUTING.md#build-the-app)，避免两个版本的小组件互相覆盖。

### 可选玻璃版

玻璃效果在 **macOS 27.3** 上验证过，需要 macOS 27 或更高版本以及兼容的 SDK。无需修改系统的图标与小组件样式。

```bash
python3 widget/build-glass.py /tmp/AirBatteryGlassRelease
```

构建产物：`/tmp/AirBatteryGlassRelease/Build/Products/Release/AirBattery Plus.app`

[构建脚本](widget/build-glass.py)只为当前架构生成**未签名的 Release 版本**，不会自动安装。要在桌面使用小组件，主程序和扩展都需要正确签名。脚本设置 `AIRBATTERY_WIDGET_GLASS` 编译标志，使用临时 Swift 接口副本，不修改 Xcode 或系统 SDK。

> [!WARNING]
> 玻璃版使用 WidgetKit 非公开接口，不适合提交到 App Store。若 SDK 缺少必要符号，脚本会停止构建。系统低于 macOS 27，或[运行时兼容性检查](widget/widgetBundle.swift)未通过时，保留原版底色。后续系统更新可能影响玻璃效果。

### 验证源码

```bash
bash scripts/ci-checks.sh
swift test
```

这些检查覆盖示例数据和核心逻辑，不能代替真机蓝牙连接、通知送达和桌面渲染测试。

## 使用与常见问题

- 在菜单栏、程序坞或小组件查看 MacBook、AirPods、Beats、Magic 系列及其他支持电量上报的蓝牙配件。可以排序、固定或隐藏设备。
- **Nearcast** 在局域网内加密共享其他 Mac 及其配件的电量。`abtp` 命令行工具支持 JSON 和 CSV 输出。
- **iPhone 或 iPad 没显示？** 首次用数据线连接并信任此 Mac。在 Finder 中启用通过 Wi-Fi 显示设备，并确保两端在同一网络。若使用蓝牙发现，请在应用内授权自己的设备。
- **Apple Watch 需要单独配对吗？** 不需要。电量由已配对的 iPhone 通过 USB 或 Wi-Fi 提供。仅通过蓝牙发现 iPhone 时无法读取手表电量。
- **设备旁的 ⚠️ 是什么意思？** 超过十分钟未收到新读数，不一定代表设备已关机。
- **为什么需要蓝牙权限？** 应用通过蓝牙读取附近配件上报的电量。Apple Pencil 则通过 iPad 读取，仍属实验功能。

[设备设置](docs/guide/en/devices.md)、[使用指南](docs/guide/en/README.md)、[权限与隐私](docs/guide/en/permissions-privacy.md)和[更新记录](CHANGELOG.md)沿用上游 Plus 的英文文档。构建本仓库请以上文为准。

## 致谢与许可

感谢 [lihaoyun6](https://github.com/lihaoyun6)（[原版主页](https://lihaoyun6.github.io/airbattery/)）、[MsieurPafi](https://github.com/MsieurPafi/AirBattery-Plus)、[Callie](https://github.com/callieskye/Air-Battery) 和社区贡献者。项目使用 [libimobiledevice](https://github.com/libimobiledevice/libimobiledevice)、[comptest](https://gist.github.com/nikias/ebc6e975dc908f3741af0f789c5b1088)、[MultipeerKit](https://github.com/insidegui/MultipeerKit) 和 [swift-argument-parser](https://github.com/apple/swift-argument-parser)。原作者注明部分代码由 [ChatGPT](https://chat.openai.com) 辅助生成或重构。

[原作者赞助入口](img/donate.png) · [项目许可：AGPL-3.0](LICENSE)
