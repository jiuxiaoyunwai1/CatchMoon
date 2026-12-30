import AppKit
import CatchMoonCore
import Foundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private var controller: DesktopController!
    private var webContainer: WebContainerView!
    private var mainWindowController: MainWindowController!
    private var menuBarController: MenuBarController!
    private var floatingTimerPanel: FloatingTimerPanel!
    private var cloudSyncPanel: CloudSyncPanel!
    private var keyEventMonitor: Any?
    private var appActiveObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NotificationScheduler.shared.configure()
        NotificationScheduler.shared.requestAuthorizationIfNeeded()

        controller = DesktopController()
        let webRoot = controller.resolveWebRoot()

        webContainer = WebContainerView(webRoot: webRoot, controller: controller)
        mainWindowController = MainWindowController(webContainer: webContainer, controller: controller)
        menuBarController = MenuBarController(controller: controller)
        floatingTimerPanel = FloatingTimerPanel(controller: controller)
        cloudSyncPanel = CloudSyncPanel(controller: controller)

        controller.webContainer = webContainer
        controller.mainWindowController = mainWindowController
        controller.menuBarController = menuBarController
        controller.floatingTimerPanel = floatingTimerPanel
        controller.cloudSyncPanel = cloudSyncPanel

        NSApp.mainMenu = MainMenuBuilder.buildMainMenu(target: self)

        keyEventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if flags == [.option, .shift, .command],
               event.charactersIgnoringModifiers?.lowercased() == "s" {
                Task { @MainActor [weak self] in
                    self?.controller?.toggleCloudSyncPanel()
                }
                return nil
            }
            return event
        }

        appActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.controller?.pullFromCloud(force: false)
            }
        }

        webContainer.loadApp()
        mainWindowController.showAndFocus()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        controller?.showMainWindow()
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if let monitor = keyEventMonitor {
            NSEvent.removeMonitor(monitor)
            keyEventMonitor = nil
        }
        if let observer = appActiveObserver {
            NotificationCenter.default.removeObserver(observer)
            appActiveObserver = nil
        }
        mainWindowController?.isQuitting = true
        controller?.shutdown()
        return .terminateNow
    }

    // MARK: - Menu Validation

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard let controller else { return true }
        switch menuItem.action {
        case #selector(toggleAlwaysOnTop(_:)):
            menuItem.state = controller.isAlwaysOnTop ? .on : .off
        case #selector(toggleFloatingTimer(_:)):
            menuItem.state = controller.isFloatingTimerVisible ? .on : .off
        default:
            menuItem.state = .off
        }
        return true
    }

    // MARK: - App Menu Actions

    @objc func showAboutPanel(_ sender: Any?) {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineSpacing = 4

        let credits = NSMutableAttributedString()
        let badgeAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11.5, weight: .semibold),
            .foregroundColor: NSColor(hex: 0xA04E54),
            .paragraphStyle: paragraph
        ]
        let bodyAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11.5),
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: paragraph
        ]

        credits.append(NSAttributedString(string: "Apple Silicon (arm64) 原生桌面版\n\n", attributes: badgeAttrs))
        credits.append(NSAttributedString(
            string: "为数学二、英语二、政治与计算机 408 备考打造的个人学习手账。\n支持菜单栏实时番茄钟、独立专注浮窗与本地离线存储。",
            attributes: bodyAttrs
        ))

        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "CatchMoon的自习室",
            .applicationVersion: version,
            .version: build,
            .credits: credits
        ])
    }

    @objc func openSettings(_ sender: Any?) {
        controller.openDialog("settings")
    }

    // MARK: - File Menu Actions

    @objc func newPlan(_ sender: Any?) {
        controller.openDialog("plan")
    }

    @objc func logStudyTime(_ sender: Any?) {
        controller.openDialog("log")
    }

    @objc func addMistake(_ sender: Any?) {
        controller.openDialog("mistake")
    }

    @objc func exportBackup(_ sender: Any?) {
        controller.exportBackup()
    }

    @objc func importBackup(_ sender: Any?) {
        controller.importBackup()
    }

    @objc func openDataFolder(_ sender: Any?) {
        controller.openDataFolder()
    }

    // MARK: - Go Menu Actions

    @objc func goOverview(_ sender: Any?) {
        controller.showMainWindow(navigateTo: "overview")
    }

    @objc func goPlans(_ sender: Any?) {
        controller.showMainWindow(navigateTo: "plans")
    }

    @objc func goSubjects(_ sender: Any?) {
        controller.showMainWindow(navigateTo: "subjects")
    }

    @objc func goFocus(_ sender: Any?) {
        controller.showMainWindow(navigateTo: "focus")
    }

    @objc func goStats(_ sender: Any?) {
        controller.showMainWindow(navigateTo: "stats")
    }

    @objc func goCalendar(_ sender: Any?) {
        controller.showMainWindow(navigateTo: "calendar")
    }

    @objc func goMistakes(_ sender: Any?) {
        controller.showMainWindow(navigateTo: "mistakes")
    }

    @objc func openReminders(_ sender: Any?) {
        controller.openDialog("reminders")
    }

    // MARK: - Timer Menu Actions

    @objc func toggleTimer(_ sender: Any?) {
        controller.toggleTimer()
    }

    @objc func resetTimer(_ sender: Any?) {
        controller.resetTimer()
    }

    @objc func toggleFloatingTimer(_ sender: Any?) {
        controller.toggleFloatingTimer()
    }

    // MARK: - View Menu Actions

    @objc func toggleTheme(_ sender: Any?) {
        controller.toggleTheme()
    }

    @objc func toggleAlwaysOnTop(_ sender: Any?) {
        controller.toggleAlwaysOnTop()
    }

    @objc func zoomIn(_ sender: Any?) {
        controller.zoomIn()
    }

    @objc func zoomOut(_ sender: Any?) {
        controller.zoomOut()
    }

    @objc func resetZoom(_ sender: Any?) {
        controller.resetZoom()
    }

    @objc func reloadWebView(_ sender: Any?) {
        controller.reloadWebView()
    }

    // MARK: - Help Menu Actions

    @objc func openGitHubRepository(_ sender: Any?) {
        controller.openGitHubRepository()
    }
}
