# InchBar · 方寸

**一个轻量原生的 macOS 菜单栏工具，把最常用的系统监测与桌面效率工具收进方寸之间。**

[English](#english) · [下载 v1.0.0](https://github.com/Imxiaoxiong/inchbar/releases) · [贡献指南](CONTRIBUTING.md) · [安全反馈](SECURITY.md)

![macOS 15.2+](https://img.shields.io/badge/macOS-15.2%2B-black?logo=apple)
![Apple Silicon](https://img.shields.io/badge/Apple_Silicon-arm64-0a7a70)
![MIT License](https://img.shields.io/badge/License-MIT-blue)
[![Build](https://github.com/Imxiaoxiong/inchbar/actions/workflows/build.yml/badge.svg)](https://github.com/Imxiaoxiong/inchbar/actions/workflows/build.yml)

---

## 为什么选择 InchBar？

1. **一个菜单栏，顶替 4–5 个常驻工具**
   把 SSD 写入监控、系统资源、外接屏亮度、截图/标注/打码/贴图/OCR、保持亮屏和隐藏桌面整合进一个纯原生 Swift/AppKit 菜单栏应用，告别臃肿的多进程全家桶。
2. **抓得到“谁在悄悄写烂你的 SSD”**
   不止看剩余空间和 SMART 总量，而是按分钟归因到具体 App 与进程，搭配温度、寿命估算、24 小时写入趋势和异常提醒。
3. **外接屏调光到真全黑（0%）且平滑不闪**
   在 Apple Silicon 上通过 DDC/CI 直接控制外接显示器硬件亮度，20% 以下无缝衔接软件调暗遮罩；可随时按 `⌃⌥⌘B` 一键恢复。
4. **纯本地、零账号、隐私可控**
   系统监控、SQLite 历史记录和 Vision 本地 OCR 全部在本机完成，无需登录、不上传遥测；截图打码后导出的图像与 OCR 结果均不可还原原内容。

---

## 界面预览

| 概览（快捷开关 / 亮度 / 系统三环） | SSD 健康与写入排行 | 工具（截图 / 亮屏 / 显示器） |
| :---: | :---: | :---: |
| <img src="docs/screenshots/overview.png" width="260" alt="概览" /> | <img src="docs/screenshots/ssd.png" width="260" alt="SSD" /> | <img src="docs/screenshots/tools.png" width="260" alt="工具" /> |

---

## 快速安装

### 方式一：下载 Release（推荐）
前往 [Releases](https://github.com/Imxiaoxiong/inchbar/releases) 下载 `InchBar-1.0.0-arm64.dmg`，拖入「应用程序」即可使用。

> 本项目目前采用本地 ad-hoc 签名（未经过 Apple 公证）。首次打开时若系统提示“无法验证开发者”，请右键点击 `InchBar.app` →「打开」，或在终端执行一次：
> ```bash
> xattr -cr /Applications/InchBar.app
> ```

### 方式二：从源码编译
环境要求：Apple Silicon Mac、macOS 15.2+、Xcode Command Line Tools、Python 3。

```bash
git clone https://github.com/Imxiaoxiong/inchbar.git
cd inchbar
bash Scripts/check.sh
bash Scripts/build.sh
open build/InchBar.app
```

- 默认 Bundle ID：`io.github.imxiaoxiong.inchbar`（可通过 `INCHBAR_BUNDLE_ID` 覆盖）。
- 默认使用 ad-hoc 签名（可通过 `INCHBAR_SIGN_IDENTITY` 指定钥匙串证书）。更换签名或标识符后，macOS 可能要求重新授予屏幕录制权限。

---

## 核心功能

- **SSD 与系统资源**：查看寿命估算、温度、可用空间、累计写入、小时趋势与进程写入排行；同步监控 CPU、内存估算、交换空间和网络速率。
- **多屏亮度调节**：内建屏幕原生调节，外接屏幕支持 DDC/CI（内建 `m1ddc`），低亮区平滑衔接软件调暗。部分扩展坞/转接器可能限制 DDC 控制。
- **截图、打码与 OCR**：支持区域（默认 `⌥A`）、窗口、全屏与滚动长截图；内置标注、打码、贴图与本地文字识别。
- **快捷效率工具**：持续或定时保持亮屏、临时隐藏桌面图标、自定义快捷键与概览卡片布局。

---

## 权限与隐私

- **屏幕录制**：仅在使用截图/长截图时需要，在「系统设置 → 隐私与安全性 → 屏幕与系统音频录制」授权。
- **通知与登录项**：用于磁盘/写入异常提醒及开机自启，均可在应用设置中随时关闭。
- **数据位置**：监控分钟历史与最近 500 条异常保存在 `~/Library/Application Support/InchBar/history.sqlite`（最多保留 30 天），不向外发送。

<details>
<summary><b>进阶配置：AI 额度监控（可选 CodexBarCLI）</b></summary>

不安装任何外部组件即可正常编译和使用上述全部核心功能。如果你希望在「AI 中心」查看 AI 服务额度，可从 [CodexBar](https://github.com/steipete/CodexBar/releases) 下载 0.85.0 版 CLI，将以下文件放入 `~/.local/opt/codexbar-cli/` 后重新运行 `bash Scripts/build.sh`：

```text
codexbar-cli/
├── CodexBarCLI
├── CodexBar_CodexBarCore.bundle/
├── THIRD_PARTY_NOTICES
└── VERSION          # 内容为 0.85.0 或 v0.85.0
```

也可以通过环境变量指定自定义路径：
```bash
CODEXBAR_CLI_DIR="$HOME/Tools/codexbar-cli" bash Scripts/build.sh
```
</details>

---

## 协议

[MIT](LICENSE) · [第三方许可与来源](THIRD_PARTY_NOTICES.md)

---

## English

**A lightweight native macOS menu bar utility that combines SSD write attribution, system metrics, multi-display brightness, screenshots, OCR, and quick desktop tools in one app.**

### Why InchBar?

1. **One menu bar app instead of 4–5 background utilities** — Pure Swift/AppKit, combining SSD monitoring, system stats, DDC display dimming, screenshot/redaction/pinning/OCR, keep-awake, and hide-desktop-icons.
2. **Pinpoint what is wearing out your SSD** — Goes beyond free space and SMART totals by attributing disk writes per minute to individual apps and processes, with temperature, estimated wear, trends, and alerts.
3. **Smooth external display dimming down to 0%** — Hardware DDC/CI control on Apple Silicon (via vendored `m1ddc`) seamlessly transitioning into software dimming below 20%, with instant `⌃⌥⌘B` recovery.
4. **Local-first and privacy-respecting** — Monitoring, SQLite history, and Vision OCR run entirely on-device with no account or telemetry. Redacted exports cannot be recovered by OCR or image viewers.

### Install & Build

Download `InchBar-1.0.0-arm64.dmg` from [Releases](https://github.com/Imxiaoxiong/inchbar/releases) (ad-hoc signed; right-click → Open or run `xattr -cr /Applications/InchBar.app` on first launch), or build from source on Apple Silicon (macOS 15.2+, Xcode Command Line Tools, Python 3):

```bash
git clone https://github.com/Imxiaoxiong/inchbar.git
cd inchbar
bash Scripts/check.sh
bash Scripts/build.sh
open build/InchBar.app
```

Override the default identifier `io.github.imxiaoxiong.inchbar` with `INCHBAR_BUNDLE_ID`, or supply a keychain certificate with `INCHBAR_SIGN_IDENTITY`.

<details>
<summary><b>Optional add-on: AI quota monitoring (CodexBarCLI)</b></summary>

Core features build and run with zero external dependencies. To enable AI quota tracking, place a trusted [CodexBar](https://github.com/steipete/CodexBar/releases) 0.85.0 helper (`CodexBarCLI`, `CodexBar_CodexBarCore.bundle/`, `THIRD_PARTY_NOTICES`, and `VERSION`) in `~/.local/opt/codexbar-cli/` (or set `CODEXBAR_CLI_DIR`) and rebuild with `bash Scripts/build.sh`.
</details>

### Privacy & License

All monitoring data stays in `~/Library/Application Support/InchBar/history.sqlite` (up to 30 days / 500 alerts). Licensed under [MIT](LICENSE). See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for `m1ddc` and optional `CodexBar` attributions.
