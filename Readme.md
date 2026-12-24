<p align="center">
  <img src="Resources/Icons/AppIcon-1024.png" width="112" height="112" alt="KeyCream Icon" />
</p>

<h1 align="center">KeyCream</h1>

<p align="center">macOS 菜单栏机械键盘音效工具 · 由 <a href="https://github.com/lei1024">lei1024</a> 独立维护</p>

基于开源项目 [halitsever/keycream](https://github.com/halitsever/keycream)（MIT）的分支，并吸收了 [Kliq](https://github.com/crafter-station/kliq)（MIT）和 [Tics](https://github.com/yestoall/tics)（MIT）中的优秀设计与音效库。

## 核心功能

- **纯净菜单栏常驻**：无 Dock 图标、无窗口打扰，仅监听按键事件播放声音，绝不记录或上传任何输入。
- **14 套内置音效**：
  - 7 套经典轴体录音（NovelKeys Cream、Cherry MX 黑/红/茶/青、Everglide Crystal Purple、**Everglide Oreo**）
  - 7 套键帽录音（Cherry、KAT、MT3、XDA、OEM、SA、DSA），**带真实松手（回弹）双音**
- **手感细节**：
  - 每次按键轻微随机音高变化（可关），告别“复读机”感
  - 立体声位置声像（左边键偏左、右边键偏右，可关）
  - 音高微调（±3 半音）、鼠标左右键点击声、回车打字机叮声
  - 闲置 60 秒自动挂起音频引擎，不占用声卡、待机 CPU 接近 0%
- **智能降音量（吸收并超越 Kliq）**：不是看 App 开没开，而是看硬件真的用没用——
  - 麦克风真的被占用（通话中）才触发
  - 摄像头真的在运行才触发
  - Music/Spotify 播放中，或其他进程持续出声 ≥ 2 秒才触发（排除自身；微信/系统提示音不会误触）
  - 支持自定义触发项、降音量比例（最低 0% 完全静音），菜单栏一键「本次保持原音量」
- **全格式自定义音效包导入**：兼容 Mechvibes V1 / V2（支持多文件、切片、双段回弹切片）及 Kliq `<code>-down/-up` 文件夹；一键导入 `.zip` 或文件夹到 `~/Library/Application Support/KeyCream/SoundPacks`。
- **与其他键盘音软件共存友好**：检测到 Klack 运行时，菜单栏和设置页提供一键「暂停 Klack」（正常退出进程，无需额外权限），杜绝按键响两声。
- **12 种界面语言**（含简体中文），支持外观跟随系统/浅色/深色、输出设备切换、全局快捷键开关（默认 `⌃⌥K`，可自定义）。

## 本地编译与安装（无需完整 Xcode）

只需要 Command Line Tools（`xcode-select --install`）。无需苹果开发者证书或付费账号。

```sh
# 运行单元测试
swift test

# 编译并用本地自签名证书打包到 build/KeyCream.app
./build.sh

# 编译、安装到 /Applications 并启动
./build.sh --install

# 无声音自检：验证全部音效包可加载且所有常用键（按下/松开）可发声
./build/KeyCream.app/Contents/MacOS/KeyCream --self-test
```

### 签名与权限说明

- `build.sh` 自动在专用钥匙串 `~/.keycream-dev/signing.keychain-db` 中创建并复用自签名证书 `KeyCream Local Signing`。
- 不会调用 `security add-trusted-cert`，因此编译过程**不会弹管理员密码框**，也不改动你的系统信任设置。
- 由于证书指纹固定，每次重新编译覆盖 `/Applications/KeyCream.app` 后，已授权的「输入监控」权限依然有效（不需要每次重编都重授权）。

### 首次运行提示

1. 打开 `KeyCream.app` 后，点菜单栏键盘图标 →「授予输入监控权限…」，在 系统设置 → 隐私与安全性 → 输入监控 中勾选 **KeyCream**。
2. 如果 Klack 也在运行，点菜单栏里的「暂停 Klack（避免按键响两次）」即可切换过来（之后想换回 Klack，从「应用程序」里重新打开它即可）。
3. 首次启动默认**不开机自启**；确认要长期替代 Klack 后，可在「设置 → 通用」里自行开启「登录时打开」。

## 致谢与许可证

- 本体基于 [halitsever/keycream](https://github.com/halitsever/keycream)（MIT）。
- 键帽音效包（`Resources/KeycapSets`、`Resources/Effects`）与部分监听/静音设计来自 [crafter-station/kliq](https://github.com/crafter-station/kliq)（MIT，音效制作：Cris / Crafter Station），详见 `THIRD_PARTY_NOTICES.md`。
- Mechvibes 格式音效包保留各自原始许可证，详情见 `THIRD_PARTY_NOTICES.md`。
- 本仓库采用 [MIT License](LICENSE) 开源。

[![Powered by Alma](https://alma.now/badge.svg)](https://alma.now)
