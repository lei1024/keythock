<div align="center">

<img src="assets/readme/banner.png" alt="KeyThock — 敲下去的每一键，都得有脾气" width="100%" />

<br/>
<br/>

[![Platform](https://img.shields.io/badge/macOS-14%2B-black?style=flat-square&logo=apple&logoColor=white)](https://github.com/lei1024/keythock)
[![Swift](https://img.shields.io/badge/Swift-6-orange?style=flat-square&logo=swift&logoColor=white)](https://github.com/lei1024/keythock)
[![License](https://img.shields.io/badge/License-MIT-ff9d42?style=flat-square)](LICENSE)
[![Version](https://img.shields.io/badge/version-0.4.0-f07818?style=flat-square)](https://github.com/lei1024/keythock)

**一款住在 macOS 菜单栏里的机械键盘音效 & 解压玩具盒。**

没有 Dock 图标，不弹窗烦你，不记录你敲了什么字。<br/>
它只负责一件事：**让你的每一次敲击，听起来都值回键盘票价。**

[功能一览](#-正经起来的样子也很好听) · [脑洞玩法](#-玩法工坊今天键盘不敲代码敲什么) · [界面实拍](#-实机界面长这样) · [编译安装](#-自己编译两分钟搞定)

</div>

---

## 为什么会有 KeyThock？

事情很简单：我想要一个 macOS 上的键盘音效工具，但市面上的软件总差点意思——

有的只能播一种干巴巴的「啪」，有的开着音乐软件就把声音压到听不见，有的要收订阅费，还有的……居然想在后台偷看我的快捷键。

于是我基于 [halitsever/keycream](https://github.com/halitsever/keycream)（MIT）独立维护了这个分支，吸收了 [Kliq](https://github.com/crafter-station/kliq) 和 [Tics](https://github.com/yestoall/tics) 的优秀设计，然后越加越上头，给它塞进了一整个「玩法工坊」。

现在的它有两副面孔：
- **上班时**：是一把调校得当、声音醇厚、会察言观色（开会自动闭嘴）的机械键盘。
- **下班后（或者改 Bug 改到崩溃时）**：是木鱼、麻将桌、电钢琴、电报机、红白机和一只在菜单栏里陪你拍鼓的小猫。

---

## 🎮 玩法工坊：今天键盘不敲代码，敲什么？

<p align="center">
  <img src="assets/readme/playground-grid.png" alt="玩法工坊八大模式" width="100%" />
</p>

全部玩法都住在 **「设置 → 玩法」** 里。**同一时间只激活一种**，切回「常规机械键盘」立刻恢复正经轴体声，绝不串味。

### 1. 电子木鱼 · 攒赛博功德 🪵
- 每敲一下键盘（或者点一下鼠标左键）：木鱼「笃」一声，屏幕右上角飘起「功德 +1」。
- **崩溃急救彩蛋**：当你改 Bug 改到破防，**连续狂按退格键（Backspace）7 次以上**，系统会自动把木鱼换成**寺院大铜钟**，「咚——————」一声，屏幕上缓缓飘出：
  > *「莫生气，莫生气，删了重写伤身体 · 功德 +10」*

### 2. 国粹三件套：麻将 / 算盘 / 佛珠 🀄
客制化圈子里人人都在求的「麻将音」，不用花两千块买铝坨坨了。
- **麻将碰撞音**：密胺麻将牌清脆撞击的颗粒感，打字像在对家眼皮底下摸牌。
- **珠算算盘声**：老会计拨木珠的干爽脆响，写代码突然有了一种算账的严谨感。
- **佛珠手串声**：温润柔和的木珠摩擦声，盘电子手串，修赛博静心。

### 3. 打字成曲 Lo-Fi（TypeBeat）🎹
你负责敲键盘，它负责当制作人。
- 自动对齐 **92 BPM 十六分音符节拍网格**——你敲得再碎，听起来都卡在拍子上。
- 字母键触发 **Rhodes 电钢琴**音符与轻鼓组，空格是**军鼓 + 和弦**，回车是**完整和弦进行**，退格是**底鼓**（删字都有律动感）。
- 最妙的是：**你停手去摸鱼，它不会戛然而止**，而是自动替你续一小段温柔的钢琴尾奏，再优雅淡出。

### 4. 摩斯电报发报 📡
致敬老式电台，支持两种玩法：
- **自动发报**：直接敲英文字母，它自动翻译成摩斯码「滴—答、滴滴—答」，悬浮窗实时显示你拼出的字符。
- **手动电键（硬核模式）**：**按住 `⌥ Option` 不放**，你的键盘瞬间变成电报员的电键——**短按是点（·），稍长按是划（-）**，停顿 0.5 秒自动破译成字母，按 `Esc` 清空重来。
- 试着用 Option 敲一遍 `.... . -.--`（HEY），今天的电报员就是你。

### 5. 红白机街机音 & 隐藏 Konami 秘籍 👾
- 8-bit 芯片方波音：空格吃金币「叮铃！」、回车跳跃、退格是经典下坠音效。
- **全宇宙通用秘籍**：不需要打开设置、不需要切换模式，**在任意界面直接用键盘敲出**：
  ```
  ↑  ↑  ↓  ↓  ←  →  ←  →  B  A
  ```
  立刻响起 1UP 奖励音乐，解锁 **5 分钟红白机音效体验卡**。在同事面前敲出这串代码，你就是最靓的仔。

### 6. 复古机械打字机 ⌨️
- 字锤敲击的铿锵金属声，没有半点现代轴体的软萌。
- **铜铃预警**：模拟老式打字机的真实行宽（58 字符），打到第 50 个字符时提前「叮——」地敲响铜铃，提醒你再不写回车就要撞边了。
- **滚筒回卷**：按下回车，「咔——啦啦啦——咔！」滚筒回到最左端，下一行开始。

### 🎛️ 三位「不互斥」的气氛组选手（随时单开）

**① 润轴模拟器（客制化调音台）**
玩客制化的朋友都懂：同一颗轴，润没润、壳子厚不厚，声音天差地别。现在不用拆键盘抹润滑脂了：
- **润滑度**：从「干磨沙沙响」一路调到「厚润 3204 油脂般的丝滑」。
- **钢丝音（Spring Ping）**：还原弹簧大键那一丝丝金属余音，喜欢就拉满，不喜欢就归零。
- **腔体共鸣**：从扎实的 **CNC 铝坨坨** 无缝过渡到 **空腔塑料船壳**。
- **键帽材质**：从清脆的 **ABS** 调到闷厚浓重的 **POM**。
- 实时作用于你当前选中的录音包，调好听了点「保存」，给它起个名字存成你的专属轴体预设，下次一键切换。

**② Bongo Cat 菜单栏敲鼓小猫 🐱**
<p align="center">
  <img src="assets/readme/bongo-cat-frames.png" alt="Bongo Cat 左右爪交替敲鼓" width="100%" />
</p>
菜单栏里的小猫鼓手。你每敲一下键，它的左右两只小爪子就交替在鼓桌上「啪、啪」拍下去，拍到鼓面还会冒出小星花；你停手摸鱼，它就揣着手手在那看你。
> 安静卖萌，不抢戏——Bongo Cat **只做动画，绝不乱发声音**。

**③ 光标声像跟随 & 防社死外放保护**
- **光标声像跟随**：不用任何辅助功能权限，靠内置虚拟光标模型——敲左边的键声音偏左耳，敲右边的键偏右耳，退格声像往回走，回车直接「唰」地回到最左端。
- **防社死外放保护（强烈建议打工人开启）**：上班最怕什么？蓝牙耳机关盖断连，下一秒切到 MacBook 内置扬声器，你的「钢琴曲」响彻整个开放办公区……开启这个开关后，一旦检测到输出设备是**内置扬声器 / 显示器音箱 / AirPlay 外放**，键盘声自动静音；接回耳机或蓝牙耳机瞬间恢复。**社死防线，替你兜底。**

---

## 🎧 正经起来的样子也很好听

抛开脑洞，KeyThock 首先是一个**非常能打**的日常键盘音效引擎：

### 🎹 14 套精调内置音效
- **7 套经典轴体录音**：NovelKeys Cream、Cherry MX 黑 / 红 / 茶 / 青（PBT 键帽版）、Everglide Crystal Purple、**Everglide Oreo**（Klack 同款手感的开源平替）。
- **7 套键帽材质录音（带真实松手回弹声）**：Cherry、KAT、MT3、XDA、OEM、SA、DSA——按下去是「咚」，松开是清脆的「嗒」，这才是机械键盘完整的灵魂。
- **全格式音效包导入**：支持 **Mechvibes V1 / V2**（多文件、切片、双段回弹切片 `.zip` 或文件夹）和 **Kliq `<code>-down/-up`** 文件夹，拖进来就能用。
- **Klack 和平共处协议**：检测到 Klack 正在运行时，App 会提示你一键「暂停 Klack」，绝不会出现一把键盘响两声的混乱场面。

### ✨ 手感细节（别让耳朵听出「复读机」感）
- **随机微音高**：每次敲击有极轻微的音高浮动，就像真实键帽每次落点力度微差。
- **大键专属调校（Thock 担当）**：空格、回车、退格、Tab 默认单独降低 8% 音高、提升 15% 厚度——毕竟真实键盘上没人给空格和字母用一模一样的卫星轴。
- **长按连发渐弱**：长按退格删一整行代码时，声音会随着连发次数温柔衰减，不会「突突突突」像机关枪。
- **立体声声像**：左边的 `Q` 偏左声道，右边的 `P` 偏右声道。
- **闲置 60 秒自动挂起引擎**：不占声卡，不阻止睡眠，待机 CPU 占用接近 **0%**。

### 🌙 夜间安静 & App 专属音色 & 环境音
- **夜间定时安静**：支持跨午夜时间段（如 `23:00 – 08:00`），晚上码字自动降低音量，早上 8 点准时满血复活。
- **App 专属音色**：写代码绑 Cherry MX 青轴提神，聊微信换 SA 键帽软糯，进 Safari 换另一套——切换前台 App 自动换音色；手动切包会临时覆盖当前 App 的绑定，不跟你抢控制权。
- **5 种程序化环境音**：雨声、篝火、海浪、咖啡馆白噪、粉噪音，实时合成、无缝循环，不用下载任何音频文件就能边听雨声边敲键盘。

---

## 🤫 智能降音量：能听场合的键盘

<p align="center">
  <img src="assets/readme/smart-quiet.png" alt="智能降音量与防社死场景" width="100%" />
</p>

很多键盘音效工具的问题是「一刀切」：一开音乐软件就静音，不开又吵死人。KeyThock 的原则是：**只关心硬件有没有在真干活。**

| 触发场景 | 判定逻辑 | 为什么这样设计 |
| :--- | :--- | :--- |
| **通话中** | 微信 / 企微 / QQ / 飞书 / 钉钉 / FaceTime / Zoom 等，**麦克风被占用**立即触发；或通话 App **持续出声 ≥ 1.5 秒**也触发 | 覆盖了你**自己闭麦、但对方正在说话**的场景；忽略 < 1.5s 的短消息提示音 |
| **远程控制中** | UU 远程读取**官方状态接口**；其他远控软件检测真实外网会话流量与屏幕共享端口 | **UURemote / ToDesk 挂后台空闲绝不误触发**，只有真被人远控时才降 |
| **麦克风占用** | 监听系统麦克风输入流，**忽略系统后台守护进程**（如 `MediaRemoteUIService` 等） | 彻底修复「Mac 明明没打电话却提示麦克风使用中」的经典误报 |
| **摄像头运行** | 摄像头硬件指示灯同源状态 | 开视频会议时安安静静 |
| **媒体播放中** | 其他 App 持续输出音频 ≥ 2 秒（排除 KeyThock 自身） | 听歌、看视频不打架，微信「叮咚」一声不会打断你 |

- **平滑恢复**：通话、远控、麦克风结束后，等 **5 秒**确认你没再开口，再悄悄把音量推回来；摄像头和媒体 3 秒恢复。不会声音忽大忽小吓你一跳。
- 所有 5 种触发项**均可独立开关**，降音量比例可调（甚至降到 0% 直接静音），菜单栏一键「本次保持原音量」。

---

## 📊 实机界面长这样

所有界面均取自 KeyThock v0.4.0 真机运行截图（简体中文浅色模式）。

<table>
  <tr>
    <td width="50%" align="center"><b>🎛️ 通用设置：快捷键 · App 专属音色</b></td>
    <td width="50%" align="center"><b>🎹 声音设置：14 套音效卡片随心点试听</b></td>
  </tr>
  <tr>
    <td width="50%"><img src="assets/readme/01-general.png" alt="通用设置截图" /></td>
    <td width="50%"><img src="assets/readme/02-sound.png" alt="声音设置截图" /></td>
  </tr>
  <tr>
    <td width="50%" align="center"><b>🎮 玩法工坊：8 大模式 + 润轴模拟器</b></td>
    <td width="50%" align="center"><b>📊 打字统计：本地热力图与手速趋势</b></td>
  </tr>
  <tr>
    <td width="50%"><img src="assets/readme/03-playground.png" alt="玩法工坊截图" /></td>
    <td width="50%"><img src="assets/readme/04-stats.png" alt="打字统计截图" /></td>
  </tr>
</table>

关于「统计」页，多嘴说一句**隐私底线**：
> KeyThock **只记录「某个物理键被按了多少次」这一个数字**。绝不记录按键顺序、绝不记录时间序列、绝不拼出任何文字。`⌘C`、`⌘Tab` 这类快捷键组合和长按连发也不会被算进手速和热力图里。所有统计文件只躺在你本地的 `~/Library/Application Support/KeyCream/typing-stats.json`，随时可以在页面底部一键清空。

---

## 🛠️ 自己编译，两分钟搞定

不需要完整 Xcode，**只装苹果免费的 Command Line Tools 就行**，也不需要 99 美元开发者账号。

### 1. 准备环境

```sh
# 如果还没装过命令行工具，跑这句（会弹系统安装框）：
xcode-select --install

# 克隆仓库
git clone https://github.com/lei1024/keythock.git
cd keythock
```

### 2. 编译、测试、安装一条龙

```sh
# 跑单元测试（涵盖按键映射、音效包、智能静音、润轴与玩法逻辑）
swift test

# 编译 + 本地自签名，打包生成 build/KeyThock.app
./build.sh

# 编译 + 安装到 /Applications/KeyThock.app 并启动
./build.sh --install

# 无声自检：验证全部 14 个音效包的所有按键按下/松开都能正确发声
./build/KeyThock.app/Contents/MacOS/KeyCream --self-test
```

### 3. 首次运行

1. 启动后 App 住在**右上角菜单栏**（一枚橙色小 `K` 键帽图标），不会出现在 Dock 栏。
2. 点菜单栏图标 → **「授予输入监控权限…」**，在系统弹出的 **系统设置 → 隐私与安全性 → 输入监控** 里把 **KeyThock** 勾选上。
   > *为什么需要这个权限？因为系统只有允许它「听见」键盘按下事件，它才能替你「发声」。这个权限全程本地离线使用，KeyThock 没有任何网络上传行为。*
3. 如果你之前在用 **Klack**，在菜单里点一下「暂停 Klack」就可以无缝切换过来了。
4. 默认**不开机自启**。用顺手之后，去「设置 → 通用 → 登录时打开」自己打开就行。

<details>
<summary><b>🔐 为什么重新编译后不需要重新授权输入监控？（点我看原理）</b></summary>

macOS 判断「这个 App 是不是之前授权过的那个」，靠的是代码签名里的**指定要求（Designated Requirement）**。

`build.sh` 会自动在本机专用钥匙串 `~/.keycream-dev/signing.keychain-db` 里创建并复用一张固定证书 **`KeyCream Local Signing`**：
- 整个过程**不会调用 `security add-trusted-cert`**，所以编译时**绝不会弹管理员密码框**，也绝不修改你的系统证书信任列表。
- 因为每次重编译用的都是同一张证书，签名指纹不变，直接覆盖 `/Applications/KeyThock.app` 后，之前给的输入监控权限依然有效。

</details>

<details>
<summary><b>🧭 常用自定义数据放在哪里？</b></summary>

- **自定义音效包**：`~/Library/Application Support/KeyCream/SoundPacks`
- **打字统计（纯数字）**：`~/Library/Application Support/KeyCream/typing-stats.json`
- **偏好与轴体预设**：系统 `UserDefaults`（域 `com.lei1024.keycream`）
- **图标矢量源**：`Resources/Icons/AppIcon.svg` 与 `MenuBarIconTemplate.svg`（`build.sh` 会自动编译为 `icns`）

</details>

---

## 🌍 其他小细节

- **12 种界面语言**：简体中文、English、日本語、한국어、Français、Deutsch、Español、Português、Русский、Türkçe、العربية、हिन्दी，跟随系统或手动指定。
- **全局开关快捷键**：默认 `⌃⌥K`（Control + Option + K），在任何 App 里按一下立刻开关声音（开会前摸不准有没有静音？按它最保险），支持自定义修改。
- **外观与输出设备**：支持跟随系统浅色 / 深色主题；可以自由指定音频输出设备（比如内置音箱拔掉时自动回退到默认设备）。
- **开源与鸣谢**：本项目基于 [halitsever/keycream](https://github.com/halitsever/keycream)（MIT）发展并独立维护；键帽录音与部分设计参考自 [crafter-station/kliq](https://github.com/crafter-station/kliq)（MIT，音效作者 Cris）和 [yestoall/tics](https://github.com/yestoall/tics)（MIT）。详见 [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md)。

### ❤️ 特别致谢

- 感谢 **[LINUX DO](https://linux.do/)** 社区（「新的理想型社区」）。本项目在从想法落地到功能打磨的过程中，受益于社区里真诚、开放的技术交流氛围与各位佬友的建议与鼓励。愿意把这款小工具分享给社区，也欢迎来 linux.do 一起交流玩法与反馈 Issue。
- 本项目基于 [halitsever/keycream](https://github.com/halitsever/keycream)（MIT）独立维护，键帽录音来自 [crafter-station/kliq](https://github.com/crafter-station/kliq)（音效制作：Cris），部分设计参考 [yestoall/tics](https://github.com/yestoall/tics)，详见 [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md)。

---

<div align="center">
  觉得好玩就点个 ⭐ Star 吧——敲木鱼攒的是功德，点 Star 攒的是快乐。
  <br/><br/>
  MIT License · 由 <a href="https://github.com/lei1024">@lei1024</a> 独立维护
  <br/>
  [![Powered by Alma](https://alma.now/badge.svg)](https://alma.now)
</div>
