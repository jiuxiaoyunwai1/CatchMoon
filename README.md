# CatchMoon的自习室

为数学二、英语二、政治和计算机 408 备考设计的个人学习手账。首页把考研倒计时、今日任务和番茄钟放在一起，方便从一项计划直接开始专注。

![暖色手账界面，展示示例学习计划和番茄钟](previews/desktop.png)

[深色模式](previews/night.png) · [手机界面](previews/mobile.png) · [专注空间](previews/focus.png)

## 画室主题

暖白点阵纸搭配玫瑰棕，夜间可切换成灰紫色。七个页面共用一套彩铅图标，专注时钟里还有绘名的速写头像。

<img src="public/icons/home.png" width="42" alt="学习概览"> <img src="public/icons/plans.png" width="42" alt="每日计划"> <img src="public/icons/books.png" width="42" alt="科目进度"> <img src="public/icons/alarm.png" width="42" alt="番茄钟"> <img src="public/icons/stats.png" width="42" alt="统计"> <img src="public/icons/calendar.png" width="42" alt="日历"> <img src="public/icons/notebook.png" width="42" alt="错题本"> <img src="public/icons/palette.png" width="42" alt="调色板">

[16 枚透明 PNG 图标](public/icons) · [画室插画](public/atelier.webp) · [速写头像](public/ena.webp)

## 桌面端与移动端使用（添加到桌面 / PWA）

现在统一采用 **Web App（PWA）** 方式使用，无需额外安装原生桌面或移动端安装包，跨平台保持同一套最新界面与数据：

- **macOS**：在 Safari 打开网页 → 菜单栏「文件 → 添加到程序坞」，或在 Chrome / Edge 地址栏点击「安装应用」。
- **Windows**：在 Edge / Chrome 打开网页 → 地址栏右侧点击「安装应用」创建桌面快捷方式。
- **iOS / iPadOS**：在 Safari 打开网页 → 点击「分享 → 添加到主屏幕」。

### 当前界面与体验优化

- **类原生独立窗口**：全站固定顶栏、禁用双指缩放与越界下拉回弹，在主屏幕/程序坞打开时隐藏浏览器地址栏与底部工具栏。
- **同源无缝跳转**：自习室（`/`）与英语刷词（`/vocab/`）、数学练习（`/math/`）同源部署，独立 App 模式下直接在当前窗口内平滑切换，不跳出系统浏览器。
- **昼夜主题全站同步**：浅色暖纸与深色灰紫模式在各学习模块间实时同步，首屏预渲染底色并带淡入过渡，避免切换时白屏闪烁。
- **精简专注布局**：各模块顶部栏按键位置统一对齐，移除冗余快捷菜单与多余状态横幅，减少界面干扰。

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
