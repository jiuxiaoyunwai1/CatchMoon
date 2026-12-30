import AuthenticationServices
#if canImport(CatchMoonIOSCore)
import CatchMoonIOSCore
#endif
import Combine
import Foundation
import SwiftUI
import UIKit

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

    static func uiBackground(dark: Bool) -> UIColor {
        dark ? UIColor(hex: 0x221E29) : UIColor(hex: 0xFBF7F1)
    }

    static func uiSurface(dark: Bool) -> UIColor {
        dark ? UIColor(hex: 0x302B37) : UIColor(hex: 0xFFFDFA)
    }

    static func uiBrand(dark: Bool) -> UIColor {
        dark ? UIColor(hex: 0xF1ACAA) : UIColor(hex: 0xA04E54)
    }
}

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1.0) {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, alpha: alpha)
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

// MARK: - Exported File Item

struct ExportedFileItem: Identifiable {
    let id = UUID()
    let url: URL
}

// MARK: - StudyController

@MainActor
final class StudyController: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    private static let keepAwakeDefaultsKey = "catchmoon.ios.keepScreenAwakeWhenFocusing"

    let persistence: PersistenceStore

    @Published var snapshot: StudySnapshot
    @Published var isDark: Bool
    @Published var keepScreenAwakeWhenFocusing: Bool {
        didSet {
            guard oldValue != keepScreenAwakeWhenFocusing else { return }
            UserDefaults.standard.set(keepScreenAwakeWhenFocusing, forKey: Self.keepAwakeDefaultsKey)
            updateIdleTimer()
            dispatchToWeb("setKeepAwakeState", arg: keepScreenAwakeWhenFocusing ? "true" : "false")
        }
    }
    @Published var isCloudSyncPresented: Bool = false
    @Published var cloudConfig: CloudSyncConfig
    @Published var cloudStatusText: String = ""
    @Published var isCloudBusy: Bool = false
    @Published var isAwaitingBrowserAuth: Bool = false
    @Published var shareItem: ExportedFileItem?
    @Published var currentPage: String = "overview"

    weak var webViewController: WebViewController?

    private var tickTimer: Timer?
    private var deliveredNotificationIDs: Set<String> = []
    private var isWebReady: Bool = false
    private var pendingCommands: [(action: String, arg: String?)] = []

    private var authSession: ASWebAuthenticationSession?
    private var cloudPushTask: Task<Void, Never>?
    private var pendingPushJSON: String?
    private var lastSyncedStudyJSON: String?
    private var lastPulledCanonicalJSON: Data?
    private var suppressPushUntil: Date?
    private var isPushInFlight: Bool = false
    private var isPullInFlight: Bool = false
    private var lastPullCheckAt: Date = .distantPast
    private var backgroundSyncTickCounter: Int = 0

    init(persistence: PersistenceStore = PersistenceStore()) {
        self.persistence = persistence
        self.cloudConfig = CloudSyncStore.load()

        let storedKeepAwake = UserDefaults.standard.object(forKey: Self.keepAwakeDefaultsKey) as? Bool
        self.keepScreenAwakeWhenFocusing = storedKeepAwake ?? true

        let daily = persistence.loadDailySettings()
        let initialSnapshot: StudySnapshot
        if let studyData = persistence.loadStudyData() {
            initialSnapshot = StudySnapshot.from(data: studyData, daily: daily, now: Date())
        } else {
            initialSnapshot = StudySnapshot.placeholder
        }
        self.snapshot = initialSnapshot
        self.isDark = initialSnapshot.dark

        super.init()

        if !daily.time.isEmpty {
            NotificationScheduler.shared.syncDailySchedule(time: daily.time)
        }
        syncActiveTimerNotification()

        NotificationScheduler.shared.onNotificationClicked = { [weak self] page in
            Task { @MainActor [weak self] in
                self?.navigate(to: page)
            }
        }

        startTickTimer()
        updateIdleTimer()
    }

    func shutdown() {
        tickTimer?.invalidate()
        tickTimer = nil
        cloudPushTask?.cancel()
        cloudPushTask = nil
        authSession?.cancel()
        authSession = nil
    }

    // MARK: - Web Root Resolution

    func resolveWebRoot() -> URL {
        if let resourceWeb = Bundle.main.resourceURL?.appendingPathComponent("web", isDirectory: true) {
            return resourceWeb
        }
        return Bundle.main.bundleURL.appendingPathComponent("web", isDirectory: true)
    }

    // MARK: - Scene Lifecycle

    func onSceneActive() {
        refreshSnapshotFromDisk()
        updateIdleTimer()
        if cloudConfig.isConnected {
            Task { [weak self] in
                await self?.pullFromCloud(force: false, silent: true)
            }
        }
    }

    func onSceneBackground() {
        syncActiveTimerNotification()
        UIApplication.shared.isIdleTimerDisabled = false

        if cloudConfig.isConnected, let queuedJSON = pendingPushJSON {
            cloudPushTask?.cancel()
            cloudPushTask = nil
            pendingPushJSON = nil
            Task { [weak self] in
                await self?.pushToCloud(rawJSON: queuedJSON, silent: true)
            }
        }
    }

    // MARK: - Bridge Event Handling

    func handleBridgeEvent(_ event: MobileBridgeEvent) {
        switch event {
        case .ready:
            isWebReady = true
            let queued = pendingCommands
            pendingCommands.removeAll()
            for cmd in queued {
                webViewController?.dispatch(action: cmd.action, arg: cmd.arg)
            }
            webViewController?.dispatch(
                action: "setKeepAwakeState",
                arg: keepScreenAwakeWhenFocusing ? "true" : "false"
            )
            webViewController?.applyTheme(dark: isDark)
            updateIdleTimer()
            if cloudConfig.isConnected {
                Task { [weak self] in
                    await self?.pullFromCloud(force: true, silent: true)
                }
            }

        case .storageSet(let key, let value):
            if key == MobileBridgeScript.studyStorageKey {
                try? persistence.saveRawStudyData(value)
                refreshSnapshotFromDisk()
                syncActiveTimerNotification()
                updateIdleTimer()
                scheduleDebouncedCloudPushIfNeeded(rawJSON: value)
            } else if key == MobileBridgeScript.dailyTimeKey {
                try? persistence.saveDailyTime(value)
                NotificationScheduler.shared.syncDailySchedule(time: value)
                refreshSnapshotFromDisk()
            } else if key == MobileBridgeScript.dailyShownKey {
                try? persistence.saveDailyShownDate(value)
                refreshSnapshotFromDisk()
            }

        case .storageRemove(let key):
            if key == MobileBridgeScript.studyStorageKey {
                try? persistence.removeStudyData()
                refreshSnapshotFromDisk()
                syncActiveTimerNotification()
                updateIdleTimer()
            } else if key == MobileBridgeScript.dailyTimeKey {
                try? persistence.saveDailyTime("")
                NotificationScheduler.shared.syncDailySchedule(time: "")
                refreshSnapshotFromDisk()
            } else if key == MobileBridgeScript.dailyShownKey {
                try? persistence.saveDailyShownDate("")
                refreshSnapshotFromDisk()
            }

        case .themeChanged(let dark):
            isDark = dark
            snapshot.dark = dark
            webViewController?.applyTheme(dark: dark)

        case .timerReminder(let id, let title, let message, _):
            if deliveredNotificationIDs.insert(id).inserted {
                NotificationScheduler.shared.postTimerNotification(
                    id: id,
                    title: title,
                    body: message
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
            presentShareSheet(filename: filename, content: content, mimeType: mimeType)

        case .openCloudSync:
            isCloudSyncPresented = true

        case .toggleKeepAwake:
            keepScreenAwakeWhenFocusing.toggle()

        case .pageChanged(let page):
            currentPage = page
        }
    }

    // MARK: - Snapshot, Idle Timer & Active Timer Notification

    private func refreshSnapshotFromDisk() {
        let daily = persistence.loadDailySettings()
        if let studyData = persistence.loadStudyData() {
            snapshot = StudySnapshot.from(data: studyData, daily: daily, now: Date())
        } else {
            snapshot = StudySnapshot.placeholder
        }
        if isDark != snapshot.dark {
            isDark = snapshot.dark
            webViewController?.applyTheme(dark: isDark)
        }
    }

    func syncActiveTimerNotification() {
        let endMs: Int64 = snapshot.timerRunning ? snapshot.timerEndMs : 0
        NotificationScheduler.shared.syncActiveTimerNotification(
            timerEndMs: endMs,
            mode: snapshot.timerMode,
            label: snapshot.timerLabel,
            minutes: resolveActiveTimerMinutes(),
            now: Date()
        )
    }

    private func updateIdleTimer() {
        let shouldKeepAwake = keepScreenAwakeWhenFocusing && snapshot.timerRunning
        if UIApplication.shared.isIdleTimerDisabled != shouldKeepAwake {
            UIApplication.shared.isIdleTimerDisabled = shouldKeepAwake
        }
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
            updateIdleTimer()

            if snapshot.timerRemainingMs <= 0 {
                dispatchToWeb("completeTimerIfDue")

                let fallbackID = "timer-\(snapshot.timerEndMs)"
                if snapshot.timerEndMs > 0 && deliveredNotificationIDs.insert(fallbackID).inserted {
                    let modeTitle = formatTimerModeTitle(snapshot.timerMode)
                    let title = "\(modeTitle)已完成"
                    let body: String
                    if !snapshot.timerLabel.isEmpty {
                        body = "已完成「\(snapshot.timerLabel)」，休息一下继续加油吧。"
                    } else {
                        body = "本轮\(modeTitle)已结束，休息一下吧。"
                    }
                    NotificationScheduler.shared.postTimerNotification(
                        id: fallbackID,
                        title: title,
                        body: body
                    )
                }
            }
        } else {
            updateIdleTimer()
        }

        backgroundSyncTickCounter += 1
        if backgroundSyncTickCounter >= 60 {
            backgroundSyncTickCounter = 0
            if cloudConfig.isConnected {
                Task { [weak self] in
                    await self?.pullFromCloud(force: false, silent: true)
                }
            }
        }
    }

    private func resolveActiveTimerMinutes() -> Int {
        if let raw = persistence.loadRawStudyData(),
           let data = raw.data(using: .utf8),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let lengths = root["lengths"] as? [Int] {
            let modeIndex: Int
            if let timer = root["timer"] as? [String: Any], let idx = timer["mode"] as? Int {
                modeIndex = idx
            } else {
                modeIndex = 0
            }
            if lengths.indices.contains(modeIndex) {
                return max(1, lengths[modeIndex])
            }
        }
        return max(1, (snapshot.timerRemainingMs + 30_000) / 60_000)
    }

    private func formatTimerModeTitle(_ mode: Any) -> String {
        if let idx = mode as? Int {
            switch idx {
            case 1: return "短休息"
            case 2: return "长休息"
            default: return "专注"
            }
        }
        if let text = mode as? String, !text.isEmpty {
            return text
        }
        return "专注"
    }

    // MARK: - Native Share Sheet Export

    private func presentShareSheet(filename: String, content: String, mimeType: String) {
        let sanitized = sanitizeFilename(filename, mimeType: mimeType)
        let targetURL = FileManager.default.temporaryDirectory.appendingPathComponent(sanitized, isDirectory: false)
        do {
            try content.write(to: targetURL, atomically: true, encoding: .utf8)
            shareItem = ExportedFileItem(url: targetURL)
        } catch {
            cloudStatusText = "导出文件失败：\(error.localizedDescription)"
        }
    }

    private func sanitizeFilename(_ rawFilename: String, mimeType: String) -> String {
        let base = URL(fileURLWithPath: rawFilename).lastPathComponent
        let forbidden = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let cleaned = base.components(separatedBy: forbidden).joined(separator: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if !cleaned.isEmpty && cleaned != "." && cleaned != ".." {
            return cleaned
        }

        let lowerMime = mimeType.lowercased()
        if lowerMime.contains("calendar") {
            return "catchmoon-schedule.ics"
        }
        if lowerMime.contains("json") {
            return "catchmoon-backup.json"
        }
        return "catchmoon-export.txt"
    }

    // MARK: - Web Command Dispatch & Actions

    private func dispatchToWeb(_ action: String, arg: String? = nil) {
        if isWebReady {
            webViewController?.dispatch(action: action, arg: arg)
        } else {
            pendingCommands.append((action: action, arg: arg))
        }
    }

    func navigate(to page: String) {
        currentPage = page
        dispatchToWeb("navigate", arg: page)
    }

    func openDialog(_ kind: String) {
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

    func toggleCloudSyncSheet() {
        isCloudSyncPresented.toggle()
    }

    // MARK: - Cloud Sync & ASWebAuthenticationSession Passkey Login

    func startCloudLogin(serverURLInput: String) {
        let normalized = CloudSyncConfig(serverURL: serverURLInput).normalizedServerURL
        guard !normalized.isEmpty else {
            cloudStatusText = "请输入有效的 http:// 或 https:// 服务器地址"
            return
        }

        cloudConfig.serverURL = normalized
        try? CloudSyncStore.save(cloudConfig)

        let state = MobileAuthProtocol.generateState()
        guard let loginURL = MobileAuthProtocol.buildMobileLoginURL(serverURL: normalized, state: state) else {
            cloudStatusText = "无法构建登录地址，请检查服务器配置"
            return
        }

        authSession?.cancel()
        authSession = nil

        let session = ASWebAuthenticationSession(
            url: loginURL,
            callbackURLScheme: MobileAuthProtocol.callbackScheme
        ) { [weak self] callbackURL, error in
            Task { @MainActor [weak self] in
                self?.handleAuthCallback(
                    callbackURL: callbackURL,
                    error: error,
                    expectedState: state,
                    serverURL: normalized
                )
            }
        }
        session.presentationContextProvider = self
        session.prefersEphemeralWebBrowserSession = false

        authSession = session
        isAwaitingBrowserAuth = true
        cloudStatusText = "请在浏览器中完成 Passkey 验证…"

        if !session.start() {
            authSession = nil
            isAwaitingBrowserAuth = false
            cloudStatusText = "无法启动浏览器验证会话，请重试"
        }
    }

    func cancelCloudLogin() {
        authSession?.cancel()
        authSession = nil
        isAwaitingBrowserAuth = false
        cloudStatusText = "已取消浏览器验证"
    }

    private func handleAuthCallback(
        callbackURL: URL?,
        error: Error?,
        expectedState: String,
        serverURL: String
    ) {
        authSession = nil
        isAwaitingBrowserAuth = false

        if let authError = error as? ASWebAuthenticationSessionError,
           authError.code == .canceledLogin {
            cloudStatusText = "已取消浏览器验证"
            return
        }

        if let error {
            cloudStatusText = "验证失败：\(error.localizedDescription)"
            return
        }

        guard let callbackURL,
              let token = MobileAuthProtocol.parseCallbackURL(callbackURL, expectedState: expectedState),
              !token.isEmpty else {
            cloudStatusText = "验证回调无效或状态不匹配，请重试"
            return
        }

        cloudConfig.serverURL = serverURL
        cloudConfig.token = token
        cloudConfig.lastServerUpdatedMs = 0
        try? CloudSyncStore.save(cloudConfig)
        cloudStatusText = "Passkey 验证成功，正在同步云端数据…"

        Task { [weak self] in
            await self?.pullFromCloud(force: true, silent: false)
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let preferredScene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        if let keyWindow = preferredScene?.windows.first(where: \.isKeyWindow) {
            return keyWindow
        }
        if let firstWindow = preferredScene?.windows.first {
            return firstWindow
        }
        if let scene = preferredScene {
            return UIWindow(windowScene: scene)
        }
        return ASPresentationAnchor()
    }

    func syncCloudNow() {
        guard cloudConfig.isConnected, !isCloudBusy else { return }
        Task { [weak self] in
            guard let self else { return }
            if let queuedJSON = self.pendingPushJSON {
                self.cloudPushTask?.cancel()
                self.cloudPushTask = nil
                self.pendingPushJSON = nil
                self.isCloudBusy = true
                self.cloudStatusText = "正在上传本地更改…"
                await self.pushToCloud(rawJSON: queuedJSON, silent: false)
                self.isCloudBusy = false
            } else {
                await self.pullFromCloud(force: true, silent: false)
            }
        }
    }

    func openCloudWeb() {
        let normalized = cloudConfig.normalizedServerURL
        guard !normalized.isEmpty, let url = URL(string: normalized) else { return }
        UIApplication.shared.open(url)
    }

    func disconnectCloudSync() {
        cloudPushTask?.cancel()
        cloudPushTask = nil
        pendingPushJSON = nil
        authSession?.cancel()
        authSession = nil
        isAwaitingBrowserAuth = false
        isCloudBusy = false
        lastSyncedStudyJSON = nil
        lastPulledCanonicalJSON = nil
        suppressPushUntil = nil
        lastPullCheckAt = .distantPast
        backgroundSyncTickCounter = 0

        cloudConfig.token = ""
        cloudConfig.lastSyncedAt = 0
        cloudConfig.lastServerUpdatedMs = 0
        try? CloudSyncStore.save(cloudConfig)
        cloudStatusText = "已退出云端登录"
    }

    // MARK: - Smart Sync Implementation

    private func scheduleDebouncedCloudPushIfNeeded(rawJSON: String) {
        guard cloudConfig.isConnected else { return }

        if rawJSON == lastSyncedStudyJSON {
            return
        }

        if let suppressUntil = suppressPushUntil,
           Date() < suppressUntil,
           let pulledCanonical = lastPulledCanonicalJSON,
           let incomingCanonical = canonicalJSONData(rawJSON),
           incomingCanonical == pulledCanonical {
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
            isCloudBusy = true
            cloudStatusText = "正在从云端拉取数据…"
        }
        defer {
            if !silent {
                isCloudBusy = false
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
                    try? CloudSyncStore.save(cloudConfig)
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
            try? CloudSyncStore.save(cloudConfig)

            let localJSON = persistence.loadRawStudyData()
            if remoteJSON != localJSON {
                try? persistence.saveRawStudyData(remoteJSON)
                lastSyncedStudyJSON = remoteJSON
                lastPulledCanonicalJSON = canonicalJSONData(remoteJSON)
                suppressPushUntil = Date().addingTimeInterval(2.0)
                refreshSnapshotFromDisk()
                syncActiveTimerNotification()
                updateIdleTimer()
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
                try? CloudSyncStore.save(cloudConfig)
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
            try? CloudSyncStore.save(cloudConfig)
            if !silent {
                cloudStatusText = "云端同步已完成"
            } else if cloudStatusText.hasPrefix("同步失败") {
                cloudStatusText = ""
            }

        case .failure(let error):
            let desc = String(describing: error).lowercased()
            if desc.contains("unauthorized") || error.localizedDescription.contains("失效") || desc.contains("401") {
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
        try? CloudSyncStore.save(cloudConfig)
        cloudStatusText = "登录凭证已失效，请重新验证（离线学习不受影响）"
    }

    private func canonicalJSONData(_ rawJSON: String) -> Data? {
        guard let data = rawJSON.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) else {
            return nil
        }
        return try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }
}
