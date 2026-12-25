<p align="center">
  <img src="Resources/Icons/AppIcon-1024.png" width="112" height="112" alt="KeyCream Icon" />
</p>

<h1 align="center">KeyThock</h1>

<p align="center">macOS 菜单栏机械键盘音效工具 · 由 <a href="https://github.com/lei1024">lei1024</a> 独立维护</p>

基于开源项目 [halitsever/keycream](https://github.com/halitsever/keycream)（MIT）的分支，并吸收了 [Kliq](https://github.com/crafter-station/kliq)（MIT）和 [Tics](https://github.com/yestoall/tics)（MIT）中的优秀设计与音效库。

## 玩法工坊 & 彩蛋（v0.4.0 新增）

在「设置 → 玩法」里可以一键切换 8 种玩法模式（同一时间只生效一个，切回「常规机械键盘」即恢复日常打字）：

- **电子木鱼 · 攒功德**：敲击变敲木鱼，右上角浮窗飘「功德 +1」并累计功德；**连续狂按退格 7 次以上自动敲响寺院大铜钟**并飘出「莫生气，莫生气，删了重写伤身体 · 功德 +10」。鼠标左键点击也会敲木鱼。
- **麻将碰撞音 / 珠算算盘声 / 佛珠手串声**：三种高还原度物理建模合成的解压音色（客制化圈最火的「麻将音」）。
- **打字成曲 Lo-Fi（TypeBeat）**：敲击自动对齐到 92 BPM 十六分音符节拍网格——字母键是 Rhodes 电钢琴音符与鼓组、空格是军鼓 + 和弦、回车是完整和弦进行、退格是底鼓；停手后会自动为你续一小段渐弱伴奏再优雅停下。
- **摩斯电报发报**：直接敲字母会自动按摩斯电码「滴滴答答」发电音并显示文字；**按住 Option（⌥）不放**，键盘变手动电键（短按发点、稍长按发划，停顿 0.5 秒自动破译字母，按 Esc 清空）。
- **红白机街机音 & Konami 秘籍**：8-bit 方波合成，空格是金币声、回车跳跃、退格下坠音。**任何界面下直接敲 `↑ ↑ ↓ ↓ ← → ← → B A`** 无需打开设置即可解锁 5 分钟红白机音效并响起 1UP 音乐！
- **复古机械打字机**：字锤敲击声 + 满行前 8 字提前响起铜铃预警 + 回车时滚筒棘轮退回左端的「咔啦啦」声。

另外三个独立开关（都在「玩法」页底部）：
- **润轴模拟器（客制化调音台）**：润滑度（干磨砂感 ↔ 厚润丝滑）、钢丝音 Spring Ping、腔体共鸣（铝坨坨 ↔ 塑料壳）、键帽材质（ABS ↔ POM），实时作用于当前机械键盘音效包，可保存为自己的「轴体预设」随时切换。
- **Bongo Cat 菜单栏敲鼓小猫**：菜单栏图标变成会动的小猫鼓手，你每敲一下它两只爪子左右交替敲鼓，鼠标点它也拍一下鼓。
- **光标声像跟随 & 防社死外放检测**：开启光标声像后声音跟着打字位置左右移动（退格回退、回车回卷到左端）；开启防社死后，检测到使用内置扬声器 / 显示器音箱 / AirPlay 外放自动静音键盘声，连接耳机或蓝牙耳机时自动恢复。

## 核心功能（v0.3.0）

- **长按连发声与渐弱（Key Repeat）**：长按退格删字或方向键移动光标时连续出声，声音按机械键盘手感逐下柔和衰减，可开关。
- **大键专属调校（Wide-key Tuning）**：空格、回车、退格、Tab 支持独立调低 8% 音高、提升厚度（thock），声音更沉闷饱满，可调参数。
- **夜间自动安静模式（Night Quiet）**：自定义起止时间（支持跨午夜，如 23:00–08:00），夜间自动压低音量、早上自动恢复。
- **App 专属音色（Per-App Sound Packs）**：为指定 App 绑定音效包（如写代码用 Cherry MX Blue、微信用 NovelKeys Cream），切换 App 自动换音色；手动选包临时覆盖当前 App 绑定。
- **打字统计与键盘热力图（Stats）**：新增「统计」设置页——今日按键数、当前/峰值手速（KPM）、最忙一天、最长连续敲击、物理键盘排布热力图和最常用键排行。严格本地记录（只记每个键按了多少次，绝不记录顺序或文字）。
- **程序化环境音（Ambient Sound）**：内置雨声、篝火、海浪、咖啡馆、粉噪音 5 种环境音，实时合成无缝循环、带淡入淡出边界处理，无需下载任何音频文件；开启环境音时自动保持音频引擎运行。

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

# 编译并用本地自签名证书打包到 build/KeyThock.app
./build.sh

# 编译、安装到 /Applications 并启动
./build.sh --install

# 无声音自检：验证全部音效包可加载且所有常用键（按下/松开）可发声
./build/KeyThock.app/Contents/MacOS/KeyCream --self-test
```

### 签名与权限说明

- `build.sh` 自动在专用钥匙串 `~/.keycream-dev/signing.keychain-db` 中创建并复用自签名证书 `KeyCream Local Signing`。
- 不会调用 `security add-trusted-cert`，因此编译过程**不会弹管理员密码框**，也不改动你的系统信任设置。
- 由于证书指纹固定，每次重新编译覆盖 `/Applications/KeyThock.app` 后，已授权的「输入监控」权限依然有效（不需要每次重编都重授权）。

### 首次运行提示

1. 打开 `KeyCream.app` 后，点菜单栏键盘图标 →「授予输入监控权限…」，在 系统设置 → 隐私与安全性 → 输入监控 中勾选 **KeyThock**。
2. 如果 Klack 也在运行，点菜单栏里的「暂停 Klack（避免按键响两次）」即可切换过来（之后想换回 Klack，从「应用程序」里重新打开它即可）。
3. 首次启动默认**不开机自启**；确认要长期替代 Klack 后，可在「设置 → 通用」里自行开启「登录时打开」。

## 致谢与许可证

- 本体基于 [halitsever/keycream](https://github.com/halitsever/keycream)（MIT）。
- 键帽音效包（`Resources/KeycapSets`、`Resources/Effects`）与部分监听/静音设计来自 [crafter-station/kliq](https://github.com/crafter-station/kliq)（MIT，音效制作：Cris / Crafter Station），详见 `THIRD_PARTY_NOTICES.md`。
- Mechvibes 格式音效包保留各自原始许可证，详情见 `THIRD_PARTY_NOTICES.md`。
- 本仓库采用 [MIT License](LICENSE) 开源。

[![Powered by Alma](https://alma.now/badge.svg)](https://alma.now)
