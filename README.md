# CatchMoon_Study

为数学二、英语二、政治和计算机 408 备考设计的个人学习手账。首页把考研倒计时、今日任务和番茄钟放在一起，方便从一项计划直接开始专注。

> Windows 原生版已更名为 **CatchMoon_Study**（v1.1.1），并修复新版 WebView2 下虚拟主机根路径无法加载的问题；macOS / iPadOS 原生工程沿用原名称。

![暖色手账界面，展示示例学习计划和番茄钟](previews/desktop.png)

[深色模式](previews/night.png) · [手机界面](previews/mobile.png) · [专注空间](previews/focus.png)

## 画室主题

暖白点阵纸搭配玫瑰棕，夜间可切换成灰紫色。七个页面共用一套彩铅图标，专注时钟里还有绘名的速写头像。

<img src="public/icons/home.png" width="42" alt="学习概览"> <img src="public/icons/plans.png" width="42" alt="每日计划"> <img src="public/icons/books.png" width="42" alt="科目进度"> <img src="public/icons/alarm.png" width="42" alt="番茄钟"> <img src="public/icons/stats.png" width="42" alt="统计"> <img src="public/icons/calendar.png" width="42" alt="日历"> <img src="public/icons/notebook.png" width="42" alt="错题本"> <img src="public/icons/palette.png" width="42" alt="调色板">

[16 枚透明 PNG 图标](public/icons) · [画室插画](public/atelier.webp) · [速写头像](public/ena.webp)

## macOS 原生桌面版（Apple Silicon / M 芯片）

针对 Apple Silicon（M1 / M2 / M3 / M4，macOS 14+）提供轻量原生桌面版（Swift + AppKit + SwiftUI + WKWebView，安装包仅约 2.7 MB），保留全部手账界面、彩铅图标与原版 JSON 备份格式，并新增多项桌面端体验优化：

- **无边框融合窗口与昼夜外观同步**：透明标题栏与浅色暖纸/深色灰紫主题无缝衔接，支持窗口置顶（`⌥⌘T`）与缩放（`⌘+`/`⌘-`/`⌘0`）。
- **菜单栏实时番茄钟与快捷面板**：专注或休息时在顶部菜单栏实时显示倒计时，点击图标即可控制开始/暂停/重置、查看今日进度与一键打卡；关闭主窗口后自动收起到菜单栏，后台计时与提醒不中断。
- **独立置顶「专注浮窗」**：支持跨桌面与全屏应用置顶的小巧番茄钟卡片（`⇧⌘F`），边看文献/刷题边计时。
- **原生系统通知与本地自动备份**：番茄钟结束与每日学习提醒接入 macOS 原生通知中心；数据持久化保存于 `~/Library/Application Support/CatchMoon/`，并自动保留近 7 天滚动备份，导出/导入均调用原生文件对话框。
- **完整 macOS 快捷键**：`⌘1`~`⌘7` 切换七个页面，`⌘N` 新建计划，`⇧⌘L` 记录时长，`⇧⌘M` 添加错题，`⇧⌘P` 开始/暂停番茄钟，`⇧⌘D` 切换深浅色，`⌘E`/`⌘I` 导出/导入备份，`⌘,` 打开设置。

### 安装与使用

前往本仓库的 [Releases 页面](https://github.com/jiuxiaoyunwai1/CatchMoon/releases) 下载 `CatchMoon-macOS-arm64.dmg`（或便携版 `CatchMoon-macOS-arm64.zip`），将「CatchMoon的自习室.app」拖入「应用程序」即可运行。

> 首次打开未公证的开源应用时，如 macOS 提示无法验证开发者，请在「应用程序」中**右键 → 打开**，或在「系统设置 → 隐私与安全性」中点击「仍要打开」。

### 从源码自行构建（仅 M 芯片）

准备 Xcode 15.3+ / Swift 5.10+（及已构建好的 `dist/` 静态资源）：

```sh
bash macos/scripts/build-macos-arm64.sh
```

脚本会强制仅编译 `arm64` 架构、生成 macOS 圆角矩形图标、完成本地签名并输出至 `build/macos-arm64/`（含 `.app`、`.dmg` 与 `.zip`）。运行 Swift 核心单元测试：

```sh
swift test --package-path macos
```

## Windows 原生桌面版（Windows 10 / 11 x64）

针对 Windows 10 / 11（x64）提供基于 `.NET 8 WPF + Microsoft Edge WebView2` 的原生桌面版（自包含打包，无需预先安装 .NET 运行时），与 macOS 版保持功能对齐：

- **DWM 昼夜标题栏同步**：窗口标题栏与圆角外观自动跟随浅色暖纸 / 深色灰紫主题，支持窗口置顶（`Alt+T`）、全屏（`F11`）与页面缩放（`Ctrl+` / `Ctrl-` / `Ctrl+0`）。
- **系统托盘实时番茄钟与快捷卡片**：托盘图标实时悬停显示倒计时，左键弹出暖色/深色快捷控制面板（启停/重置番茄钟、今日数据、一键打卡与考研倒计时）；关闭主窗口后自动最小化到托盘，后台计时与每日提醒不中断。
- **独立置顶「专注浮窗」**：跨窗口置顶的小巧圆角番茄钟卡片（`Ctrl+Shift+F`）。
- **原生通知、单实例防多开与本地自动备份**：番茄钟与每日学习提醒接入 Windows 托盘通知；数据原子化持久化至 `%APPDATA%\CatchMoon\` 并自动保留近 7 天滚动备份；导入/导出调用系统文件对话框。
- **完整 Windows 快捷键**：`Ctrl+1`~`Ctrl+7` 切换七个页面，`Ctrl+N` 新建计划，`Ctrl+Shift+L` 记录时长，`Ctrl+Shift+M` 添加错题，`Ctrl+Shift+P` 启停番茄钟，`Ctrl+Shift+D` 切换深浅色，`Ctrl+E`/`Ctrl+I` 导出/导入备份，`Ctrl+,` 打开设置，`Ctrl+R` 打开提醒。

### 安装与构建

前往 [Releases 页面](https://github.com/jiuxiaoyunwai1/CatchMoon/releases) 下载：
- `CatchMoon_Study-Windows-x64-Setup.exe`（安装向导，默认安装到 `D:\Program Files\CatchMoon`，自动创建开始菜单与桌面快捷方式）
- `CatchMoon_Study-Windows-x64-portable.zip`（免安装便携版，解压后直接运行 `CatchMoon_Study.exe`）

在 Windows 上从源码构建（需 .NET 8 SDK、Node.js 22 及可选 Inno Setup 6）：

```powershell
npm ci
npm run build
pwsh -File windows/scripts/build-windows-x64.ps1
```

## iPadOS / iOS 原生版（Xcode 工程 · 通用包）

针对 iPadOS 17+ / 18+（优先适配 11 寸 iPad Pro 横竖屏、Split View 分屏与台前调度，同时兼容 iPhone）提供基于 `Swift + UIKit / SwiftUI + WKWebView` 的原生 Xcode 工程（`ios/CatchMoonIOS.xcodeproj`）：

- **分屏与台前调度原生支持**：启用 `UIRequiresFullScreen = false` 与全方向旋转，可与 Goodnotes / PDF / 网课并排使用；自动适配顶部安全区与底部 Home Indicator，状态栏颜色随昼夜主题实时切换。
- **后台与锁屏准点番茄钟通知**：开始专注时向系统通知中心预注册精确定时本地通知，即使锁屏或切换其他应用依然准点提醒；同时支持每日学习定时通知。
- **专注防息屏模式**：顶部工具栏内置「防息屏常亮」开关，开启后番茄钟运行期间自动保持屏幕常亮，可将 iPad 放在书桌充当专注时钟。
- **外接键盘快捷键与原生分享**：支持妙控键盘 `⌘1`~`⌘7` 切页、`⌘N` 新建计划、`⇧⌘P` 启停番茄钟、`⇧⌘D` 切换主题、`⌘R` 提醒、`⌘,` 设置；导出 JSON 备份与 `.ics` 日历调用 iPadOS 原生分享面板（可直接添加到系统日历）。
- **隐藏式私有云端同步**：连点左上角 Logo 5 次（或外接键盘 `⌥⇧⌘S`）呼出自建云同步配置，通过苹果原生 `ASWebAuthenticationSession` 完成浏览器 Passkey 验证，并与 macOS / Windows 版保持切回自动拉取与 60 秒时间戳防覆盖同步。

### 使用 Xcode 部署到真机（如 iPad Pro M2）

1. 先在项目根目录确认已构建前端静态资源（存在 `dist/index.html`，否则运行 `npm ci && npm run build`）。
2. 使用 Xcode 16+ 打开 `ios/CatchMoonIOS.xcodeproj`。
3. 选中 `CatchMoonIOS` Target → **Signing & Capabilities** → 在 **Team** 中选择你的 Apple ID（若 Bundle Identifier 冲突，将其改为唯一标识即可）。
4. 用数据线连接 iPad（首次需在 iPad「设置 → 隐私与安全性 → 开发者模式」开启开发者模式并信任电脑），顶部设备列表选择你的 iPad，按 `⌘R` 运行安装。
5. 运行核心单元测试与 11 寸 iPad Pro 模拟器构建：

```sh
bash ios/scripts/build-ios-simulator.sh
```

## 本地运行（网页版）

准备 Node.js 22、npm 和 Python 3，在项目根目录执行以下命令。

```sh
npm ci
npm run build
python3 serve.py --open
```

默认地址为 `http://127.0.0.1:5180/`。构建后，macOS 用户也可以双击「启动CatchMoon.command」。如需让同一可信局域网内的设备打开页面，运行 `python3 serve.py --lan`。各设备的学习数据独立保存。

## 每日学习提醒

点击右上角铃铛，打开「每日学习提醒」即可设定时间，默认关闭。关掉网页后仍想收到提醒，可以导出 .ics 文件并导入手机日历。

服务器可只托管静态文件。项目预留了浏览器事件和按需运行的 Python 脚本，便于以后接入邮件或其他通知渠道。[查看提醒接口和部署说明](docs/reminders.md)

## 学习记录

首次打开时会显示示例数据，可以在设置中清除。默认初试日期是估算值，请按实际考试安排修改。完成计划只更新任务状态，实际时长可由番茄钟记录，也可在学习统计中补录。

数据保存在浏览器的 localStorage 中，沿用原版的数据格式。使用同一浏览器和同一站点地址时，两版会共用记录。切换版本或清理浏览器数据前，请先在设置中导出 JSON 备份。避免在多个标签页同时编辑同一条记录。当前导入上限为 10 MiB。

## 开发与测试

- `npm run dev` 启动 Vite 开发服务。
- `npm run build` 检查 TypeScript 并构建静态资源。
- `npm test` 使用本机 Chrome 和 Playwright 测试构建后的页面。修改源码后请先重新构建，测试会临时使用本机 4190 端口。

## 关于主题

本项目是以《世界计划》东云绘名为灵感的非官方同人学习工具，与游戏官方无关联。主题插画、头像和手绘风图标使用 AI 辅助创作，通用操作图标来自 Lucide。角色及相关商标归各自权利人所有。
