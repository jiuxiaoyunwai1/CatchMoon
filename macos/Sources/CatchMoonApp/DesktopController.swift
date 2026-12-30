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
    @Published var cloudConfig: CloudSyncConfig
    @Published var cloudStatusText: String = ""
    @Published var isAwaitingBrowserAuth: Bool = false
    @Published var isCloudSyncing: Bool = false

    weak var webContainer: WebContainerView?
    weak var mainWindowController: MainWindowController?
    weak var menuBarController: MenuBarController?
    weak var floatingTimerPanel: FloatingTimerPanel?
    weak var cloudSyncPanel: CloudSyncPanel?

    private var tickTimer: Timer?
    private var deliveredNotificationIDs: Set<String> = []
    private var sleepActivity: NSObjectProtocol?
    private var isWebReady: Bool = false
    private var pendingCommands: [(action: String, arg: String?)] = []
    private var loopbackAuthServer: LoopbackAuthServer?
    private var cloudPushTask: Task<Void, Never>?
    private var pendingPushJSON: String?
    private var lastSyncedStudyJSON: String?
    private var lastPulledStudyData: StudyData?
    private var suppressPushUntil: Date?
    private var isPushInFlight: Bool = false
    private var isPullInFlight: Bool = false
    private var lastPullCheckAt: Date = .distantPast
    private var backgroundSyncTickCounter: Int = 0

    init(persistence: PersistenceStore = PersistenceStore()) {
        self.persistence = persistence
        self.cloudConfig = CloudSyncStore.load(from: persistence.baseDirectory)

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
            Bundle.main.bundleURL.deletingLastPathComponent()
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
        cloudPushTask?.cancel()
        cloudPushTask = nil
        loopbackAuthServer?.stop(notifyCancelled: false)
        loopbackAuthServer = nil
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
            if cloudConfig.isConnected {
                Task { [weak self] in
                    await self?.pullFromCloud(force: true)
                }
            }

        case .storageSet(let key, let value):
            if key == DesktopBridgeScript.studyStorageKey {
                try? persistence.saveRawStudyData(value)
                refreshSnapshotFromDisk()
                scheduleDebouncedCloudPushIfNeeded(rawJSON: value)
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

        case .openCloudSync:
            showCloudSyncPanel()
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

        backgroundSyncTickCounter += 1
        if backgroundSyncTickCounter >= 60 {
            backgroundSyncTickCounter = 0
            if cloudConfig.isConnected {
                Task { [weak self] in
                    await self?.pullFromCloud(force: false)
                }
            }
        }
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
        cloudSyncPanel?.applyTheme(dark: dark)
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
        if cloudConfig.isConnected {
            Task { [weak self] in
                await self?.pullFromCloud(force: false)
            }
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

    // MARK: - Cloud Sync & Passkey Auth

    func showCloudSyncPanel() {
        cloudSyncPanel?.showPanel()
    }

    func toggleCloudSyncPanel() {
        cloudSyncPanel?.togglePanel()
    }

    func startBrowserPasskeyLogin(serverURL rawServerURL: String) {
        let normalized = CloudSyncConfig(serverURL: rawServerURL).normalizedServerURL
        guard !normalized.isEmpty else {
            cloudStatusText = "请输入有效的 http:// 或 https:// 服务器地址"
            return
        }

        cloudConfig.serverURL = normalized
        try? CloudSyncStore.save(cloudConfig, to: persistence.baseDirectory)

        loopbackAuthServer?.stop(notifyCancelled: false)
        let server = LoopbackAuthServer()
        loopbackAuthServer = server

        do {
            let port = try server.start(timeoutSeconds: 120) { [weak self] result in
                Task { @MainActor [weak self] in
                    self?.handleLoopbackAuthResult(result, serverURL: normalized)
                }
            }

            guard let loginURL = LoopbackAuthServer.buildDesktopLoginURL(
                serverURL: normalized,
                port: port,
                state: server.expectedState
            ) else {
                server.stop(notifyCancelled: false)
                loopbackAuthServer = nil
                cloudStatusText = "无法构建登录地址，请检查服务器配置"
                return
            }

            isAwaitingBrowserAuth = true
            cloudStatusText = "请在系统浏览器中完成 Passkey 验证…"
            NSWorkspace.shared.open(loginURL)
        } catch {
            loopbackAuthServer = nil
            isAwaitingBrowserAuth = false
            cloudStatusText = error.localizedDescription
        }
    }

    func cancelBrowserAuth() {
        loopbackAuthServer?.stop(notifyCancelled: false)
        loopbackAuthServer = nil
        isAwaitingBrowserAuth = false
        cloudStatusText = "已取消浏览器验证"
    }

    private func handleLoopbackAuthResult(_ result: Result<String, Error>, serverURL: String) {
        loopbackAuthServer = nil
        isAwaitingBrowserAuth = false

        switch result {
        case .success(let token):
            cloudConfig.serverURL = serverURL
            cloudConfig.token = token
            try? CloudSyncStore.save(cloudConfig, to: persistence.baseDirectory)
            cloudStatusText = "Passkey 验证成功，正在同步云端数据…"
            NSApp.activate(ignoringOtherApps: true)
            cloudSyncPanel?.showPanel()
            Task { [weak self] in
                await self?.pullFromCloud(force: true, silent: false)
            }
        case .failure(let error):
            cloudStatusText = error.localizedDescription
        }
    }

    func syncNow() {
        guard cloudConfig.isConnected, !isCloudSyncing else { return }
        Task { [weak self] in
            guard let self else { return }
            if let queuedJSON = self.pendingPushJSON {
                self.cloudPushTask?.cancel()
                self.cloudPushTask = nil
                self.pendingPushJSON = nil
                self.isCloudSyncing = true
                self.cloudStatusText = "正在上传本地更改…"
                await self.pushToCloud(rawJSON: queuedJSON, silent: false)
                self.isCloudSyncing = false
            } else {
                await self.pullFromCloud(force: true, silent: false)
            }
        }
    }

    func openCloudWebPage() {
        let normalized = cloudConfig.normalizedServerURL
        guard !normalized.isEmpty, let url = URL(string: normalized) else { return }
        NSWorkspace.shared.open(url)
    }

    func disconnectCloudSync() {
        cloudPushTask?.cancel()
        cloudPushTask = nil
        pendingPushJSON = nil
        loopbackAuthServer?.stop(notifyCancelled: false)
        loopbackAuthServer = nil
        isAwaitingBrowserAuth = false
        isCloudSyncing = false
        lastSyncedStudyJSON = nil
        lastPulledStudyData = nil
        suppressPushUntil = nil
        lastPullCheckAt = .distantPast
        backgroundSyncTickCounter = 0

        cloudConfig.token = ""
        cloudConfig.lastSyncedAt = 0
        cloudConfig.lastServerUpdatedMs = 0
        try? CloudSyncStore.save(cloudConfig, to: persistence.baseDirectory)
        cloudStatusText = "已退出云端登录"
    }

    private func scheduleDebouncedCloudPushIfNeeded(rawJSON: String) {
        guard cloudConfig.isConnected else { return }

        if rawJSON == lastSyncedStudyJSON {
            return
        }

        if let suppressUntil = suppressPushUntil, Date() < suppressUntil,
           let pulled = lastPulledStudyData,
           let incomingData = rawJSON.data(using: .utf8),
           let incoming = try? JSONDecoder().decode(StudyData.self, from: incomingData),
           incoming == pulled {
            lastSyncedStudyJSON = rawJSON
            return
        }

        pendingPushJSON = rawJSON
        cloudPushTask?.cancel()
        cloudPushTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard let self, !Task.isCancelled else { return }
            self.pendingPushJSON = nil
            self.cloudPushTask = nil
            await self.pushToCloud(rawJSON: rawJSON, silent: true)
        }
    }

    func pullFromCloud(force: Bool = false, silent: Bool = true) async {
        guard cloudConfig.isConnected else { return }
        guard !isPullInFlight, !isPushInFlight, cloudPushTask == nil else { return }

        let now = Date()
        if !force && now.timeIntervalSince(lastPullCheckAt) < 10 {
            return
        }
        lastPullCheckAt = now
        isPullInFlight = true
        defer { isPullInFlight = false }

        let configSnapshot = cloudConfig

        if !silent {
            isCloudSyncing = true
            cloudStatusText = "正在从云端拉取数据…"
        }
        defer {
            if !silent {
                isCloudSyncing = false
            }
        }

        let result = await CloudSyncClient.pull(config: configSnapshot)

        guard cloudConfig.isConnected, !isPushInFlight, cloudPushTask == nil else {
            return
        }

        switch result {
        case .updated(let remoteJSON, let serverUpdatedMs):
            if !CloudSyncClient.shouldApplyRemote(
                serverUpdatedMs: serverUpdatedMs,
                lastServerUpdatedMs: cloudConfig.lastServerUpdatedMs,
                force: force
            ) {
                if force {
                    cloudConfig.lastSyncedAt = Date().timeIntervalSince1970
                    try? CloudSyncStore.save(cloudConfig, to: persistence.baseDirectory)
                }
                if !silent {
                    cloudStatusText = "已与云端保持最新同步"
                }
                return
            }

            if serverUpdatedMs > cloudConfig.lastServerUpdatedMs {
                cloudConfig.lastServerUpdatedMs = serverUpdatedMs
            }
            cloudConfig.lastSyncedAt = Date().timeIntervalSince1970
            try? CloudSyncStore.save(cloudConfig, to: persistence.baseDirectory)

            let localJSON = persistence.loadRawStudyData()
            if remoteJSON != localJSON {
                try? persistence.saveRawStudyData(remoteJSON)
                lastSyncedStudyJSON = remoteJSON
                lastPulledStudyData = persistence.loadStudyData()
                suppressPushUntil = Date().addingTimeInterval(2.0)
                refreshSnapshotFromDisk()
                dispatchToWeb("applyRemoteStudy", arg: remoteJSON)
            } else {
                lastSyncedStudyJSON = remoteJSON
            }
            cloudStatusText = silent ? "" : "已与云端保持最新同步"

        case .noRemoteData:
            if let localJSON = persistence.loadRawStudyData(), !localJSON.isEmpty {
                await pushToCloud(rawJSON: localJSON, silent: silent)
            } else {
                cloudConfig.lastSyncedAt = Date().timeIntervalSince1970
                try? CloudSyncStore.save(cloudConfig, to: persistence.baseDirectory)
                cloudStatusText = silent ? "" : "云端暂无数据，已准备就绪"
            }

        case .unauthorized:
            handleCloudUnauthorized()

        case .failed(let message):
            if !silent {
                cloudStatusText = "同步失败：\(message)"
            }
        }
    }

    func pushToCloud(rawJSON: String, silent: Bool = true) async {
        guard cloudConfig.isConnected else { return }
        let configSnapshot = cloudConfig
        isPushInFlight = true
        defer { isPushInFlight = false }

        let result = await CloudSyncClient.push(config: configSnapshot, rawJSON: rawJSON)
        guard cloudConfig.isConnected else { return }

        switch result {
        case .success(let updatedMs):
            lastSyncedStudyJSON = rawJSON
            if updatedMs > cloudConfig.lastServerUpdatedMs {
                cloudConfig.lastServerUpdatedMs = updatedMs
            }
            cloudConfig.lastSyncedAt = Date().timeIntervalSince1970
            try? CloudSyncStore.save(cloudConfig, to: persistence.baseDirectory)
            if !silent {
                cloudStatusText = "云端同步已完成"
            } else if cloudStatusText.hasPrefix("同步失败") {
                cloudStatusText = ""
            }
        case .failure(let error):
            if let syncError = error as? CloudSyncError, syncError == .unauthorized {
                handleCloudUnauthorized()
            } else if !silent {
                cloudStatusText = "同步失败：\(error.localizedDescription)"
            }
        }
    }

    private func handleCloudUnauthorized() {
        cloudPushTask?.cancel()
        cloudPushTask = nil
        pendingPushJSON = nil
        cloudConfig.token = ""
        try? CloudSyncStore.save(cloudConfig, to: persistence.baseDirectory)
        cloudStatusText = "登录凭证已失效，请重新验证（离线学习不受影响）"
    }
}
