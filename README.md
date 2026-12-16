<p align="center">
  <img src="./AirBattery/Assets.xcassets/AppIcon.appiconset/icon_128x128@2x.png" alt="" width="128" height="128"/>
</p>

# AirBattery Plus Glass

English · [简体中文](README_zh.md) · [Français](README.fr.md)

Check battery levels in the Mac menu bar, Dock and desktop widgets. This fork adds optional **glass backgrounds for all four widget types** without changing the system-wide icon and widget style. The battery bars keep their original colors in full-color mode.

Based on [AirBattery Plus](https://github.com/MsieurPafi/AirBattery-Plus) by MsieurPafi and [AirBattery](https://github.com/lihaoyun6/AirBattery) by lihaoyun6, with selected changes from [Callie’s 1.6.5 community build](https://github.com/callieskye/Air-Battery).

## Download the preview

**AirBattery Plus Glass 1.14.3 (build 1168), Apple silicon only.** [Download the DMG](https://github.com/azir12345/AirBattery/releases/download/v1.14.3-glass.1/AirBattery-Plus-Glass-1.14.3-1168-arm64-preview.dmg) · [Release notes](https://github.com/azir12345/AirBattery/releases/tag/v1.14.3-glass.1) · [SHA-256](https://github.com/azir12345/AirBattery/releases/download/v1.14.3-glass.1/AirBattery-Plus-Glass-1.14.3-1168-arm64-preview.dmg.sha256) · [Matching source](https://github.com/azir12345/AirBattery/tree/v1.14.3-glass.1)

Open the DMG and drag the app into Applications. This preview is ad-hoc signed and **not notarized by Apple**. Gatekeeper may block it on first launch. The preview uses a separate app identifier and does not use the upstream update feed.

The DMG includes Liquid Glass widgets (tested on macOS 27.3), device icon improvements, duplicate handling, and Android battery reporting. To pair, run KDE Connect on Android, open **Settings → Android** in Plus, and confirm the same code on both devices on the same local network. No KDE Connect app is needed on the Mac. The Android lightning icon means external power is connected; it does not confirm active charging.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="./img/preview_dark.png">
    <img alt="AirBattery Plus interface, upstream preview" src="./img/preview.png" width="840"/>
  </picture>
  <br><em>Preview from upstream AirBattery Plus. The optional glass background is not shown.</em>
</p>

## What changed

| Where | What you can do |
| --- | --- |
| Settings → Android | Pair a phone or tablet running KDE Connect on the same local network. No KDE Connect app is needed on the Mac. The lightning icon currently means external power, not necessarily active charging. [Setup and limitations](docs/dev/ANDROID-BATTERY.md). |
| Desktop widgets | Build the optional Glass variant to let macOS blur the wallpaper behind the widget. Layout and device ordering stay the same. |
| Settings → General → Low Battery Alerts | Enable a default alert for local accessories. It starts at 20% and is off by default. Individual device rules take priority. |
| Device row → More (⋯) | Copy a name or available ID, or mute low-battery alerts without silencing full-charge alerts. |
| Settings → Nearbility | Keep the left and right earbuds separate even when their levels match. |
| Settings → Menu Bar & Dock | Show a battery bar instead of a percentage for pinned devices. |

Bluetooth scans now handle missing fields without turning a failed reading into 0%. Generic BLE probes release connections after reading, and a timeout no longer marks a device as battery-free. USB takes priority over Wi-Fi when both report the same device. See the [port notes](docs/dev/CALLIE-165-PORT.md) for details and limitations.

## Build this fork

The app targets **macOS 12 or later**. Use a recent Xcode with the macOS SDK and run commands from the repository root. [Upstream releases](https://github.com/MsieurPafi/AirBattery-Plus/releases) are builds of AirBattery Plus, not this fork. The default source configuration on `main` points Sparkle upstream; an upstream update can replace changes in a self-built copy. This does not apply to the DMG above.

```bash
git clone https://github.com/azir12345/AirBattery.git
cd AirBattery
```

### Standard build

Open `AirBattery.xcodeproj`, select your own signing team for the app, helper and widget, then build the **AirBattery** scheme. This uses the **standard widget background**, even on macOS 27. See the [build and bundle ID notes](CONTRIBUTING.md#build-the-app) before running alongside an existing Plus installation.

### Optional glass build

The glass effect was tested on **macOS 27.3**. It requires macOS 27 or later and a compatible SDK. No change to System Settings is needed.

```bash
python3 widget/build-glass.py /tmp/AirBatteryGlassRelease
```

Output: `/tmp/AirBatteryGlassRelease/Build/Products/Release/AirBattery Plus.app`

The [script](widget/build-glass.py) builds an **unsigned Release** for the current architecture. It does not install the app. Running the widget requires a properly signed app and extension. The script sets `AIRBATTERY_WIDGET_GLASS` and uses a temporary copy of the Swift interface; it does not modify Xcode.

> [!WARNING]
> The Glass variant uses **nonpublic WidgetKit APIs** and is not for App Store submission. The script stops if the SDK lacks the required exports. The [runtime checks](widget/widgetBundle.swift) retain the original background on older systems or when the descriptor checks fail. Future macOS updates may break the effect.

### Check the source

```bash
bash scripts/ci-checks.sh
swift test
```

These checks cover fixtures and core logic, not live Bluetooth hardware, notification delivery or desktop rendering.

## Using AirBattery Plus

- Monitor MacBook, AirPods, Beats, Magic and other Bluetooth accessories. Apple Pencil support through an iPad is experimental.
- Read an iPhone or iPad over USB, Wi-Fi or authorized Bluetooth. Apple Watch readings require the paired iPhone over USB or Wi-Fi. See [device setup](docs/guide/en/devices.md).
- Sort devices, pin them to the menu bar, share battery readings between Macs using encrypted **Nearcast**, or export JSON and CSV with **`abtp`**.

The [user guide](docs/guide/en/README.md), [privacy notes](docs/guide/en/permissions-privacy.md), [changelog](CHANGELOG.md) and [contributing guide](CONTRIBUTING.md) describe upstream Plus. For this fork’s build instructions, use the steps above.

## Credits
**[AirBattery](https://github.com/lihaoyun6/AirBattery)** by [@lihaoyun6](https://github.com/lihaoyun6) is the original app this fork is built on ([landing page](https://lihaoyun6.github.io/airbattery/)). Its author accepts donations:

<img src="./img/donate.png" width="250"/>

Contributions ported from the original project and its community:
- [#216](https://github.com/lihaoyun6/AirBattery/pull/216) by [@R0cketBean](https://github.com/R0cketBean): crash fix after waking from sleep.
- [#214](https://github.com/lihaoyun6/AirBattery/pull/214) by [@Moyuin-aka](https://github.com/Moyuin-aka): Bluetooth connections only to the iPhones and iPads you authorize.
- [#161](https://github.com/lihaoyun6/AirBattery/pull/161), [#162](https://github.com/lihaoyun6/AirBattery/pull/162), [#163](https://github.com/lihaoyun6/AirBattery/pull/163) by [@barkleesanders](https://github.com/barkleesanders) and [#177](https://github.com/lihaoyun6/AirBattery/pull/177) by [@leo1425](https://github.com/leo1425), merged upstream after 1.6.3 but never released.
- [@callieskye](https://github.com/callieskye) ([Air-Battery](https://github.com/callieskye/Air-Battery), 1.6.5 community build): many fixes, ported one by one (details in [docs/dev/UPSTREAM.md](./docs/dev/UPSTREAM.md)).

Libraries and tools:
- [libimobiledevice](https://github.com/libimobiledevice/libimobiledevice) @libimobiledevice: the iPhone / iPad / Watch tools are built from libimobiledevice 1.4.0 and its companion libraries by [`scripts/build-libimobiledevice.sh`](./scripts/build-libimobiledevice.sh). Their licenses are in `AirBattery/libimobiledevice/licenses/`.
- [comptest](https://gist.github.com/nikias/ebc6e975dc908f3741af0f789c5b1088) @nikias: the Apple Watch reader is built from this source, with a crash fix ([`scripts/libimobiledevice/comptest.c`](./scripts/libimobiledevice/comptest.c)).
- [MultipeerKit](https://github.com/insidegui/MultipeerKit) @insidegui: symmetric multi-end communication within the LAN (Nearcast).
- [swift-argument-parser](https://github.com/apple/swift-argument-parser) @apple: the `abtp` command line tool.

The original project notes that some of its code was generated or refactored by [ChatGPT](https://chat.openai.com).

## License
[AGPL-3.0](./LICENSE), like the original. If you redistribute AirBattery Plus or a modified version, its source code must be available under the same license.
