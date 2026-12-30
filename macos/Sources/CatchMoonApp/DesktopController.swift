import AppKit
import CatchMoonCore
import Combine
import Foundation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - CatchMoon Signature Palette

struct CatchMoonPalette {
    let dark: Bool
    let bg: Color
    let surface: Color
    let text: Color
    let sub: Color
    let brand: Color
    let solid: Color
    let soft: Color
    let line: Color
    let pencil: Color

    static let light = CatchMoonPalette(
        dark: false,
        bg: Color(hex: 0xFBF7F1),
        surface: Color(hex: 0xFFFDFA),
        text: Color(hex: 0x493332),
        sub: Color(hex: 0x785F5B),
        brand: Color(hex: 0xA04E54),
        solid: Color(hex: 0xA95156),
        soft: Color(hex: 0xF9E5DF),
        line: Color(hex: 0xEEE2D9),
        pencil: Color(hex: 0xEAB59D)
    )

    static let night = CatchMoonPalette(
        dark: true,
        bg: Color(hex: 0x221E29),
        surface: Color(hex: 0x302B37),
        text: Color(hex: 0xFBEDDF),
        sub: Color(hex: 0xD4BAB7),
        brand: Color(hex: 0xF1ACAA),
        solid: Color(hex: 0xA45360),
        soft: Color(hex: 0x513942),
        line: Color(hex: 0x473C4B),
        pencil: Color(hex: 0xB285AC)
    )
}

enum CatchMoonTheme {
    static func palette(dark: Bool) -> CatchMoonPalette {
        dark ? .night : .light
    }

    static func nsBackground(dark: Bool) -> NSColor {
        dark ? NSColor(hex: 0x221E29) : NSColor(hex: 0xFBF7F1)
    }

    static func nsSurface(dark: Bool) -> NSColor {
        dark ? NSColor(hex: 0x302B37) : NSColor(hex: 0xFFFDFA)
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1.0) {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        self.init(srgbRed: r, green: g, blue: b, alpha: alpha)
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

// MARK: - DesktopController

@MainActor
final class DesktopController: ObservableObject {
    let persistence: PersistenceStore

    @Published var snapshot: DesktopSnapshot
    @Published var isFloatingTimerVisible: Bool = false
    @Published var isAlwaysOnTop: Bool = false
    @Published var currentPage: String = "overview"

    weak var webContainer: WebContainerView?
    weak var mainWindowController: MainWindowController?
    weak var menuBarController: MenuBarController?
    weak var floatingTimerPanel: FloatingTimerPanel?

    private var tickTimer: Timer?
    private var deliveredNotificationIDs: Set<String> = []
    private var sleepActivity: NSObjectProtocol?
    private var isWebReady: Bool = false
    private var pendingCommands: [(action: String, arg: String?)] = []

    init(persistence: PersistenceStore = PersistenceStore()) {
        self.persistence = persistence

        let daily = persistence.loadDailySettings()
        if let studyData = persistence.loadStudyData() {
            self.snapshot = DesktopSnapshot.from(data: studyData, daily: daily, now: Date())
        } else {
            self.snapshot = DesktopSnapshot.placeholder
        }

        if !daily.time.isEmpty {
            NotificationScheduler.shared.syncDailySchedule(time: daily.time)
        }

        NotificationScheduler.shared.onNotificationClicked = { [weak self] page in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.showMainWindow(navigateTo: page)
            }
        }

        startTickTimer()
        updateSleepActivity()
    }

    // MARK: - Web Root Resolution

    func resolveWebRoot() -> URL {
        let fm = FileManager.default

        if let resourceWeb = Bundle.main.resourceURL?.appendingPathComponent("web", isDirectory: true),
           fm.fileExists(atPath: resourceWeb.appendingPathComponent("index.html").path) {
            return resourceWeb
        }

        let searchBases: [URL] = [
            URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true),
            Bundle.main.bundleURL.deletingLastPathComponent(),
            URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        ]

        for base in searchBases {
            var current = base
            for _ in 0..<6 {
                let candidate = current.appendingPathComponent("dist", isDirectory: true)
                if fm.fileExists(atPath: candidate.appendingPathComponent("index.html").path) {
                    return candidate
                }
                let parent = current.deletingLastPathComponent()
                if parent.path == current.path { break }
                current = parent
            }
        }

        return Bundle.main.resourceURL?.appendingPathComponent("web", isDirectory: true)
            ?? URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true).appendingPathComponent("dist", isDirectory: true)
    }

    // MARK: - Lifecycle

    func shutdown() {
        tickTimer?.invalidate()
        tickTimer = nil
        if let activity = sleepActivity {
            ProcessInfo.processInfo.endActivity(activity)
            sleepActivity = nil
        }
        webContainer?.tearDown()
    }

    // MARK: - Bridge Event Handling

    func handleBridgeEvent(_ event: BridgeEvent) {
        switch event {
        case .ready:
            isWebReady = true
            let queued = pendingCommands
            pendingCommands.removeAll()
            for cmd in queued {
                webContainer?.dispatch(action: cmd.action, arg: cmd.arg)
            }
            webContainer?.dispatch(
                action: "setFloatingState",
                arg: isFloatingTimerVisible ? "true" : "false"
            )
            applyThemeAcrossWindows(dark: snapshot.dark)
            menuBarController?.updateStatus(snapshot: snapshot)

        case .storageSet(let key, let value):
            if key == DesktopBridgeScript.studyStorageKey {
                try? persistence.saveRawStudyData(value)
                refreshSnapshotFromDisk()
            } else if key == DesktopBridgeScript.dailyTimeKey {
                try? persistence.saveDailyTime(value)
                NotificationScheduler.shared.syncDailySchedule(time: value)
                refreshSnapshotFromDisk()
            } else if key == DesktopBridgeScript.dailyShownKey {
                try? persistence.saveDailyShownDate(value)
                refreshSnapshotFromDisk()
            }

        case .storageRemove(let key):
            if key == DesktopBridgeScript.studyStorageKey {
                try? persistence.removeStudyData()
                refreshSnapshotFromDisk()
            } else if key == DesktopBridgeScript.dailyTimeKey {
                try? persistence.saveDailyTime("")
                NotificationScheduler.shared.syncDailySchedule(time: "")
                refreshSnapshotFromDisk()
            } else if key == DesktopBridgeScript.dailyShownKey {
                try? persistence.saveDailyShownDate("")
                refreshSnapshotFromDisk()
            }

        case .themeChanged(let dark):
            snapshot.dark = dark
            applyThemeAcrossWindows(dark: dark)

        case .timerReminder(let id, let title, let message, _):
            if deliveredNotificationIDs.insert(id).inserted {
                NotificationScheduler.shared.postTimerNotification(
                    id: id,
                    title: title,
                    body: message,
                    playSound: true
                )
            }

        case .dailyReminder(let id, let title, let message, _):
            if deliveredNotificationIDs.insert(id).inserted {
                NotificationScheduler.shared.postDailyNotification(
                    id: id,
                    title: title,
                    body: message
                )
            }

        case .saveFile(let filename, let content, let mimeType):
            presentSavePanel(filename: filename, content: content, mimeType: mimeType)

        case .toggleFloatingTimer:
            toggleFloatingTimer()

        case .startWindowDrag:
            mainWindowController?.beginWindowDrag()

        case .titlebarDoubleClick:
            mainWindowController?.performZoom()

        case .pageChanged(let page):
            currentPage = page
        }
    }

    // MARK: - Snapshot & Timer Tick

    private func refreshSnapshotFromDisk() {
        let daily = persistence.loadDailySettings()
        if let studyData = persistence.loadStudyData() {
            snapshot = DesktopSnapshot.from(data: studyData, daily: daily, now: Date())
        } else {
            snapshot = DesktopSnapshot.placeholder
        }
        applyThemeAcrossWindows(dark: snapshot.dark)
        menuBarController?.updateStatus(snapshot: snapshot)
        updateSleepActivity()
    }

    private func startTickTimer() {
        tickTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleTick()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        tickTimer = timer
    }

    private func handleTick() {
        let now = Date()
        if snapshot.timerRunning {
            snapshot = snapshot.ticking(at: now)
            updateSleepActivity()

            if snapshot.timerRemainingMs <= 0 {
                dispatchToWeb("completeTimerIfDue")

                let fallbackID = "timer-\(snapshot.timerEndMs)"
                if snapshot.timerEndMs > 0 && deliveredNotificationIDs.insert(fallbackID).inserted {
                    let title = "\(snapshot.timerModeTitle)已完成"
                    let detail: String
                    if !snapshot.timerLabel.isEmpty {
                        detail = "已完成「\(snapshot.timerLabel)」，休息一下继续加油吧。"
                    } else if !snapshot.timerSubjectName.isEmpty {
                        detail = "「\(snapshot.timerSubjectName)」番茄钟已结束，记得保存节奏。"
                    } else {
                        detail = "本轮\(snapshot.timerModeTitle)已结束，休息一下吧。"
                    }
                    NotificationScheduler.shared.postTimerNotification(
                        id: fallbackID,
                        title: title,
                        body: detail,
                        playSound: true
                    )
                }
            }
        } else {
            updateSleepActivity()
        }

        menuBarController?.updateStatus(snapshot: snapshot)
    }

    private func updateSleepActivity() {
        if snapshot.timerRunning {
            if sleepActivity == nil {
                sleepActivity = ProcessInfo.processInfo.beginActivity(
                    options: [.userInitiatedAllowingIdleSystemSleep],
                    reason: "CatchMoon Pomodoro Timer"
                )
            }
        } else if let activity = sleepActivity {
            ProcessInfo.processInfo.endActivity(activity)
            sleepActivity = nil
        }
    }

    private func applyThemeAcrossWindows(dark: Bool) {
        mainWindowController?.applyTheme(dark: dark)
        floatingTimerPanel?.applyTheme(dark: dark)
        menuBarController?.applyTheme(dark: dark)
    }

    // MARK: - Native Save Panel

    private func presentSavePanel(filename: String, content: String, mimeType: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = filename
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false

        let ext = URL(fileURLWithPath: filename).pathExtension.lowercased()
        if ext == "json" || mimeType.contains("json") {
            panel.allowedContentTypes = [.json]
        } else if ext == "ics" || mimeType.contains("calendar") {
            if let icsType = UTType(filenameExtension: "ics") {
                panel.allowedContentTypes = [icsType]
            }
        } else if !ext.isEmpty, let type = UTType(filenameExtension: ext) {
            panel.allowedContentTypes = [type]
        }

        let handleResponse: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let destinationURL = panel.url else { return }
            do {
                try content.write(to: destinationURL, atomically: true, encoding: .utf8)
            } catch {
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = "无法保存文件"
                alert.informativeText = error.localizedDescription
                alert.addButton(withTitle: "好")
                alert.runModal()
            }
        }

        if let window = mainWindowController?.window, window.isVisible {
            panel.beginSheetModal(for: window, completionHandler: handleResponse)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            panel.begin(completionHandler: handleResponse)
        }
    }

    // MARK: - Web Command Dispatch

    private func dispatchToWeb(_ action: String, arg: String? = nil) {
        if isWebReady {
            webContainer?.dispatch(action: action, arg: arg)
        } else {
            pendingCommands.append((action: action, arg: arg))
        }
    }

    // MARK: - Public Actions

    func showMainWindow(navigateTo page: String? = nil) {
        mainWindowController?.showAndFocus()
        if let page {
            navigate(to: page)
        }
    }

    func navigate(to page: String) {
        currentPage = page
        dispatchToWeb("navigate", arg: page)
    }

    func openDialog(_ kind: String) {
        showMainWindow()
        dispatchToWeb("openDialog", arg: kind)
    }

    func toggleTimer() {
        dispatchToWeb("toggleTimer")
    }

    func resetTimer() {
        dispatchToWeb("resetTimer")
    }

    func toggleTheme() {
        dispatchToWeb("toggleTheme")
    }

    func checkInToday() {
        dispatchToWeb("checkInToday")
    }

    func exportBackup() {
        openDialog("export")
    }

    func importBackup() {
        openDialog("import")
    }

    func toggleFloatingTimer() {
        setFloatingTimerVisible(!isFloatingTimerVisible)
    }

    func setFloatingTimerVisible(_ visible: Bool) {
        isFloatingTimerVisible = visible
        if visible {
            floatingTimerPanel?.showPanel()
        } else {
            floatingTimerPanel?.hidePanel()
        }
        dispatchToWeb("setFloatingState", arg: visible ? "true" : "false")
    }

    func toggleAlwaysOnTop() {
        isAlwaysOnTop.toggle()
        mainWindowController?.setAlwaysOnTop(isAlwaysOnTop)
    }

    func zoomIn() {
        webContainer?.zoomIn()
    }

    func zoomOut() {
        webContainer?.zoomOut()
    }

    func resetZoom() {
        webContainer?.resetZoom()
    }

    func reloadWebView() {
        isWebReady = false
        webContainer?.reload()
    }

    func openDataFolder() {
        NSWorkspace.shared.open(persistence.baseDirectory)
    }

    func openGitHubRepository() {
        if let url = URL(string: "https://github.com/jiuxiaoyunwai1/CatchMoon") {
            NSWorkspace.shared.open(url)
        }
    }

    func quitApp() {
        NSApp.terminate(nil)
    }
}
