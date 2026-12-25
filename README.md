# InchBar · 方寸

[English](#english) · [贡献指南](CONTRIBUTING.md) · [安全反馈](SECURITY.md)

方寸是一款中文界面的 macOS 菜单栏工具。点开菜单栏图标，就能查看哪些应用正在写入磁盘、调节多台显示器的亮度，或直接开始截图。

## 功能

- **SSD 与系统资源**　查看可用容量、温度、寿命估算、应用写入排行与历史趋势，跟踪 CPU、内存、交换空间和网络速率。进程写入可能跨磁盘，短时或受保护的进程可能缺失。
- **多屏亮度**　支持内建屏幕和兼容 DDC/CI 的外接显示器。部分转接器、扩展坞或显示器会限制硬件调节。
- **截图与识字**　按 ⌥A 框选区域，或从工具页选择窗口、全屏和滚动长截图。支持标注、打码、贴图及本地 OCR。
- **AI 额度（可选）**　查看服务余额与重置时间，置顶额度池，设置低额度提醒。
- **快捷工具**　定时或持续保持亮屏，临时隐藏桌面图标，自定义快捷键和概览卡片。

## 环境与编译

建议使用 Apple 芯片 Mac、macOS 15.2 或更高版本、与系统匹配的 Xcode 命令行工具和 Python 3。截图接口需要 macOS 15.2。内置 SSD 的健康读数取决于硬件与系统权限。

~~~
git clone https://github.com/Imxiaoxiong/inchbar.git
cd inchbar
bash check.sh
bash build.sh
codesign --verify --strict --deep build/InchBar.app
open build/InchBar.app
~~~

构建脚本会重新生成应用包，并编译仓库内的 m1ddc。默认标识符为 `io.github.imxiaoxiong.inchbar`，使用本地 ad-hoc 签名。可通过 `INCHBAR_BUNDLE_ID` 覆盖标识符，通过 `INCHBAR_SIGN_IDENTITY` 选择钥匙串中的签名身份。更换签名或标识符后，macOS 可能要求重新授权。构建不包含公证。

## 可选的 CodexBarCLI

不安装组件也能编译，额度页会提示“未安装 CodexBarCLI”。如需额度监控，请从 [CodexBar](https://github.com/steipete/CodexBar/releases) 准备可信的 0.85.0 版 CLI 发行文件。构建会执行该程序读取服务清单。将以下文件放在同一目录，保留可执行权限和资源结构。

~~~
codexbar-cli/
├── CodexBarCLI
├── CodexBar_CodexBarCore.bundle/
├── THIRD_PARTY_NOTICES
└── VERSION
~~~

`VERSION` 内容为 `0.85.0` 或 `v0.85.0`。脚本默认查找 `~/.local/opt/codexbar-cli`，也可指定其他目录重新编译。

~~~bash
CODEXBAR_CLI_DIR="$HOME/Tools/codexbar-cli" bash build.sh
~~~

在「AI 中心 → 管理服务」选择服务。可用额度取决于相应服务的登录状态和接口支持。自动化检查使用模拟数据，无需登录账号。

## 权限与隐私

- 截图时在「系统设置 → 隐私与安全性 → 屏幕与系统音频录制」允许 InchBar，按系统提示重启应用。通知用于阈值提醒。首次运行会尝试注册登录项，可在方寸设置中关闭。
- 监控与 OCR 在本机完成。写入记录可能包含进程名和项目名，保存在 `~/Library/Application Support/InchBar/history.sqlite`，分钟历史最多 30 天，异常记录最多 500 条。查看进程详情时会读取打开的文件路径。长截图会临时写入图像分片。
- 配置和额度历史保存在本机偏好设置中。包含 CLI 的构建可导入 CodexBar 已启用的服务，并使用已有授权向服务商查询额度。分享诊断或截图前请遮盖账号、路径和其他敏感内容。

## 协议

[MIT](LICENSE) · [第三方许可与来源](THIRD_PARTY_NOTICES.md)

---

## English

InchBar is a macOS menu bar utility with a Chinese interface. Open the panel to see which apps are writing to disk, adjust display brightness, or start a screenshot.

### Features

- Track SSD free space, temperature, estimated wear, write rankings and trends alongside CPU, memory, swap and network activity. Process totals can span volumes and miss short-lived or protected processes.
- Adjust built-in and compatible DDC/CI displays. Some adapters, docks and displays limit hardware control.
- Press ⌥A to select an area, or capture a window, display or scrolling region. Annotate, redact, pin and recognize text locally.
- Optionally monitor AI quotas, pin usage pools and receive low-quota alerts.
- Keep the display awake, hide desktop icons and customize shortcuts and overview cards.

### Build from source

Use an Apple silicon Mac with macOS 15.2 or later, current Xcode Command Line Tools and Python 3. Screen capture requires macOS 15.2. Internal SSD health data depends on hardware and system access.

~~~bash
git clone https://github.com/Imxiaoxiong/inchbar.git
cd inchbar
bash check.sh
bash build.sh
codesign --verify --strict --deep build/InchBar.app
open build/InchBar.app
~~~

The build recreates the app bundle, compiles vendored m1ddc and signs locally with an ad-hoc signature. Override the default `io.github.imxiaoxiong.inchbar` identifier with `INCHBAR_BUNDLE_ID`. Set `INCHBAR_SIGN_IDENTITY` to use a signing identity from your keychain. Changes to either may require granting permissions again. The script does not notarize the app.

### Optional CodexBarCLI

Without the helper, the quota panel displays “未安装 CodexBarCLI” (CodexBarCLI is not installed). To enable quota monitoring, obtain a trusted [CodexBar](https://github.com/steipete/CodexBar/releases) 0.85.0 distribution. The build runs the helper to discover providers.

Place the executable `CodexBarCLI`, resource directory `CodexBar_CodexBarCore.bundle`, `THIRD_PARTY_NOTICES` and a `VERSION` file containing `0.85.0` or `v0.85.0` together in `~/.local/opt/codexbar-cli`. To use a different folder, rebuild with the following command.

~~~bash
CODEXBAR_CLI_DIR="$HOME/Tools/codexbar-cli" bash build.sh
~~~

Choose providers under AI 中心 → 管理服务. Availability depends on provider support and existing sign-ins. The automated checks use fixtures and require no accounts.

### Permissions and privacy

- For screenshots, allow InchBar under System Settings → Privacy & Security → Screen & System Audio Recording. Relaunch if prompted. Notifications provide threshold alerts. The app requests login item registration on first launch. You can turn it off in settings.
- Monitoring and OCR run locally. Minute samples may include process and project names. InchBar keeps up to 30 days of samples and 500 recent alerts in `~/Library/Application Support/InchBar/history.sqlite`. Process details can show open file paths. Scrolling capture writes temporary image strips.
- Settings and quota history use local preferences. Builds with the CLI can import enabled CodexBar providers and contact those services with existing credentials. Redact accounts, paths and sensitive content before sharing screenshots or diagnostics.

### License

[MIT](LICENSE) · [Third-party notices](THIRD_PARTY_NOTICES.md)
