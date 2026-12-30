import AppKit
import Foundation

@MainActor
enum MainMenuBuilder {
    static func buildMainMenu(target: AppDelegate) -> NSMenu {
        let mainMenu = NSMenu()

        // 1. App Menu
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "CatchMoon的自习室")
        appMenu.addItem(makeItem("关于 CatchMoon的自习室", action: #selector(AppDelegate.showAboutPanel(_:)), target: target))
        appMenu.addItem(.separator())
        appMenu.addItem(makeItem("个人设置…", action: #selector(AppDelegate.openSettings(_:)), keyEquivalent: ",", target: target))
        appMenu.addItem(.separator())
        appMenu.addItem(makeItem("隐藏 CatchMoon的自习室", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h", target: NSApp))
        appMenu.addItem(makeItem("隐藏其他", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h", modifiers: [.option, .command], target: NSApp))
        appMenu.addItem(makeItem("显示全部", action: #selector(NSApplication.unhideAllApplications(_:)), target: NSApp))
        appMenu.addItem(.separator())
        appMenu.addItem(makeItem("退出 CatchMoon的自习室", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q", target: NSApp))
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // 2. 文件
        let fileMenuItem = NSMenuItem()
        let fileMenu = NSMenu(title: "文件")
        fileMenu.addItem(makeItem("新建计划", action: #selector(AppDelegate.newPlan(_:)), keyEquivalent: "n", target: target))
        fileMenu.addItem(makeItem("记录学习时长", action: #selector(AppDelegate.logStudyTime(_:)), keyEquivalent: "l", modifiers: [.shift, .command], target: target))
        fileMenu.addItem(makeItem("添加错题", action: #selector(AppDelegate.addMistake(_:)), keyEquivalent: "m", modifiers: [.shift, .command], target: target))
        fileMenu.addItem(.separator())
        fileMenu.addItem(makeItem("导出备份", action: #selector(AppDelegate.exportBackup(_:)), keyEquivalent: "e", target: target))
        fileMenu.addItem(makeItem("导入备份", action: #selector(AppDelegate.importBackup(_:)), keyEquivalent: "i", target: target))
        fileMenu.addItem(makeItem("打开数据文件夹", action: #selector(AppDelegate.openDataFolder(_:)), keyEquivalent: "o", modifiers: [.shift, .command], target: target))
        fileMenu.addItem(.separator())
        fileMenu.addItem(makeItem("关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w", target: nil))
        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        // 3. 编辑 (standard responder chain selectors with target = nil)
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(makeItem("撤销", action: Selector(("undo:")), keyEquivalent: "z", target: nil))
        editMenu.addItem(makeItem("重做", action: Selector(("redo:")), keyEquivalent: "z", modifiers: [.shift, .command], target: nil))
        editMenu.addItem(.separator())
        editMenu.addItem(makeItem("剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x", target: nil))
        editMenu.addItem(makeItem("复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c", target: nil))
        editMenu.addItem(makeItem("粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v", target: nil))
        editMenu.addItem(makeItem("全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a", target: nil))
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // 4. 前往
        let goMenuItem = NSMenuItem()
        let goMenu = NSMenu(title: "前往")
        goMenu.addItem(makeItem("学习概览", action: #selector(AppDelegate.goOverview(_:)), keyEquivalent: "1", target: target))
        goMenu.addItem(makeItem("每日计划", action: #selector(AppDelegate.goPlans(_:)), keyEquivalent: "2", target: target))
        goMenu.addItem(makeItem("科目进度", action: #selector(AppDelegate.goSubjects(_:)), keyEquivalent: "3", target: target))
        goMenu.addItem(makeItem("番茄钟", action: #selector(AppDelegate.goFocus(_:)), keyEquivalent: "4", target: target))
        goMenu.addItem(makeItem("学习统计", action: #selector(AppDelegate.goStats(_:)), keyEquivalent: "5", target: target))
        goMenu.addItem(makeItem("打卡日历", action: #selector(AppDelegate.goCalendar(_:)), keyEquivalent: "6", target: target))
        goMenu.addItem(makeItem("错题本", action: #selector(AppDelegate.goMistakes(_:)), keyEquivalent: "7", target: target))
        goMenu.addItem(.separator())
        goMenu.addItem(makeItem("学习提醒", action: #selector(AppDelegate.openReminders(_:)), keyEquivalent: "r", target: target))
        goMenuItem.submenu = goMenu
        mainMenu.addItem(goMenuItem)

        // 5. 番茄钟
        let timerMenuItem = NSMenuItem()
        let timerMenu = NSMenu(title: "番茄钟")
        timerMenu.addItem(makeItem("开始 / 暂停专注", action: #selector(AppDelegate.toggleTimer(_:)), keyEquivalent: "p", modifiers: [.shift, .command], target: target))
        timerMenu.addItem(makeItem("重置计时", action: #selector(AppDelegate.resetTimer(_:)), keyEquivalent: "r", modifiers: [.option, .command], target: target))
        timerMenu.addItem(.separator())
        timerMenu.addItem(makeItem("切换专注浮窗", action: #selector(AppDelegate.toggleFloatingTimer(_:)), keyEquivalent: "f", modifiers: [.shift, .command], target: target))
        timerMenuItem.submenu = timerMenu
        mainMenu.addItem(timerMenuItem)

        // 6. 视图
        let viewMenuItem = NSMenuItem()
        let viewMenu = NSMenu(title: "视图")
        viewMenu.addItem(makeItem("切换深浅色模式", action: #selector(AppDelegate.toggleTheme(_:)), keyEquivalent: "d", modifiers: [.shift, .command], target: target))
        viewMenu.addItem(makeItem("窗口置顶", action: #selector(AppDelegate.toggleAlwaysOnTop(_:)), keyEquivalent: "t", modifiers: [.option, .command], target: target))
        viewMenu.addItem(.separator())
        viewMenu.addItem(makeItem("放大", action: #selector(AppDelegate.zoomIn(_:)), keyEquivalent: "+", modifiers: [.command], target: target))
        viewMenu.addItem(makeItem("缩小", action: #selector(AppDelegate.zoomOut(_:)), keyEquivalent: "-", modifiers: [.command], target: target))
        viewMenu.addItem(makeItem("实际大小", action: #selector(AppDelegate.resetZoom(_:)), keyEquivalent: "0", modifiers: [.command], target: target))
        viewMenu.addItem(.separator())
        viewMenu.addItem(makeItem("重新加载", action: #selector(AppDelegate.reloadWebView(_:)), keyEquivalent: "l", modifiers: [.option, .command], target: target))
        viewMenu.addItem(makeItem("进入全屏", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f", modifiers: [.control, .command], target: nil))
        viewMenuItem.submenu = viewMenu
        mainMenu.addItem(viewMenuItem)

        // 7. 窗口
        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(makeItem("最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m", target: nil))
        windowMenu.addItem(makeItem("缩放", action: #selector(NSWindow.performZoom(_:)), target: nil))
        windowMenu.addItem(.separator())
        windowMenu.addItem(makeItem("前置全部窗口", action: #selector(NSApplication.arrangeInFront(_:)), target: NSApp))
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)
        NSApp.windowsMenu = windowMenu

        // 8. 帮助
        let helpMenuItem = NSMenuItem()
        let helpMenu = NSMenu(title: "帮助")
        helpMenu.addItem(makeItem("打开项目仓库 (GitHub)", action: #selector(AppDelegate.openGitHubRepository(_:)), target: target))
        helpMenuItem.submenu = helpMenu
        mainMenu.addItem(helpMenuItem)
        NSApp.helpMenu = helpMenu

        return mainMenu
    }

    private static func makeItem(
        _ title: String,
        action: Selector,
        keyEquivalent: String = "",
        modifiers: NSEvent.ModifierFlags = [.command],
        target: AnyObject?
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        if !keyEquivalent.isEmpty {
            item.keyEquivalentModifierMask = modifiers
        }
        item.target = target
        return item
    }
}
