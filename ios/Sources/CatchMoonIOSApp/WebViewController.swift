#if canImport(CatchMoonIOSCore)
import CatchMoonIOSCore
#endif
import Foundation
import UIKit
import WebKit

// MARK: - Weak Message Handler Proxy

@MainActor
private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?

    init(target: WKScriptMessageHandler) {
        self.target = target
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

// MARK: - WebViewController

@MainActor
final class WebViewController: UIViewController, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    private weak var controller: StudyController?
    private let userContentController: WKUserContentController
    private let webView: WKWebView
    private var isDark: Bool
    private var hasLoadedApp = false

    init(controller: StudyController) {
        self.controller = controller
        self.isDark = controller.isDark

        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(
            BundleSchemeHandler(webRoot: controller.resolveWebRoot()),
            forURLScheme: BundleSchemeHandler.scheme
        )
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        let ucc = WKUserContentController()
        self.userContentController = ucc
        config.userContentController = ucc

        self.webView = WKWebView(frame: .zero, configuration: config)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func tearDown() {
        userContentController.removeScriptMessageHandler(forName: MobileBridgeScript.messageHandlerName)
    }

    // MARK: - Status Bar & Appearance

    override var preferredStatusBarStyle: UIStatusBarStyle {
        isDark ? .lightContent : .darkContent
    }

    override var canBecomeFirstResponder: Bool {
        true
    }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = CatchMoonTheme.uiBackground(dark: isDark)
        overrideUserInterfaceStyle = isDark ? .dark : .light

        installUserScripts()
        userContentController.add(
            WeakScriptMessageHandler(target: self),
            name: MobileBridgeScript.messageHandlerName
        )

        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.uiDelegate = self
        webView.navigationDelegate = self
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.automaticallyAdjustsScrollIndicatorInsets = false
        webView.allowsBackForwardNavigationGestures = false
        #if DEBUG
        webView.isInspectable = true
        #endif

        view.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.topAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        controller?.webViewController = self
        loadAppIfNeeded()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        becomeFirstResponder()
    }

    private func installUserScripts() {
        userContentController.removeAllUserScripts()

        let initialJSON = controller?.persistence.loadRawStudyData()
        let daily = controller?.persistence.loadDailySettings() ?? DailySettings()

        let startScript = WKUserScript(
            source: MobileBridgeScript.makeDocumentStartScript(
                initialStudyJSON: initialJSON,
                dailyTime: daily.time,
                dailyShownDate: daily.shownDate
            ),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        )
        let endScript = WKUserScript(
            source: MobileBridgeScript.makeDocumentEndScript(),
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        )
        userContentController.addUserScript(startScript)
        userContentController.addUserScript(endScript)
    }

    // MARK: - Public Controls

    func loadAppIfNeeded() {
        guard !hasLoadedApp else { return }
        hasLoadedApp = true
        webView.load(URLRequest(url: BundleSchemeHandler.entryURL))
    }

    func applyTheme(dark: Bool) {
        isDark = dark
        view.backgroundColor = CatchMoonTheme.uiBackground(dark: dark)
        overrideUserInterfaceStyle = dark ? .dark : .light
        setNeedsStatusBarAppearanceUpdate()
    }

    func dispatch(action: String, arg: String? = nil) {
        let js = MobileBridgeScript.jsDispatchCommand(action, arg: arg)
        webView.evaluateJavaScript(js) { _, _ in }
    }

    // MARK: - iPad Magic Keyboard & External Keyboard Shortcuts

    override var keyCommands: [UIKeyCommand]? {
        let navCommands: [UIKeyCommand] = [
            makeCommand("学习概览", input: "1", modifiers: .command, action: #selector(handleGoOverview)),
            makeCommand("每日计划", input: "2", modifiers: .command, action: #selector(handleGoPlans)),
            makeCommand("科目进度", input: "3", modifiers: .command, action: #selector(handleGoSubjects)),
            makeCommand("番茄钟", input: "4", modifiers: .command, action: #selector(handleGoFocus)),
            makeCommand("学习统计", input: "5", modifiers: .command, action: #selector(handleGoStats)),
            makeCommand("打卡日历", input: "6", modifiers: .command, action: #selector(handleGoCalendar)),
            makeCommand("错题本", input: "7", modifiers: .command, action: #selector(handleGoMistakes))
        ]

        let actionCommands: [UIKeyCommand] = [
            makeCommand("新建计划", input: "n", modifiers: .command, action: #selector(handleNewPlan)),
            makeCommand("记录学习时长", input: "l", modifiers: [.shift, .command], action: #selector(handleLogStudy)),
            makeCommand("添加错题", input: "m", modifiers: [.shift, .command], action: #selector(handleAddMistake)),
            makeCommand("开始 / 暂停专注", input: "p", modifiers: [.shift, .command], action: #selector(handleToggleTimer)),
            makeCommand("切换深浅色模式", input: "d", modifiers: [.shift, .command], action: #selector(handleToggleTheme)),
            makeCommand("学习提醒", input: "r", modifiers: .command, action: #selector(handleOpenReminders)),
            makeCommand("个人设置", input: ",", modifiers: .command, action: #selector(handleOpenSettings))
        ]

        // Hidden cloud sync shortcut (⌥⇧⌘S): omit discoverabilityTitle so it stays hidden from iPadOS ⌘ HUD.
        let hiddenCloudSync = UIKeyCommand(
            input: "s",
            modifierFlags: [.alternate, .shift, .command],
            action: #selector(handleToggleCloudSync)
        )
        hiddenCloudSync.discoverabilityTitle = nil

        return navCommands + actionCommands + [hiddenCloudSync]
    }

    private func makeCommand(
        _ title: String,
        input: String,
        modifiers: UIKeyModifierFlags,
        action: Selector
    ) -> UIKeyCommand {
        let command = UIKeyCommand(
            title: title,
            action: action,
            input: input,
            modifierFlags: modifiers
        )
        command.wantsPriorityOverSystemBehavior = true
        return command
    }

    @objc private func handleGoOverview() { controller?.navigate(to: "overview") }
    @objc private func handleGoPlans() { controller?.navigate(to: "plans") }
    @objc private func handleGoSubjects() { controller?.navigate(to: "subjects") }
    @objc private func handleGoFocus() { controller?.navigate(to: "focus") }
    @objc private func handleGoStats() { controller?.navigate(to: "stats") }
    @objc private func handleGoCalendar() { controller?.navigate(to: "calendar") }
    @objc private func handleGoMistakes() { controller?.navigate(to: "mistakes") }

    @objc private func handleNewPlan() { controller?.openDialog("plan") }
    @objc private func handleLogStudy() { controller?.openDialog("log") }
    @objc private func handleAddMistake() { controller?.openDialog("mistake") }
    @objc private func handleToggleTimer() { controller?.toggleTimer() }
    @objc private func handleToggleTheme() { controller?.toggleTheme() }
    @objc private func handleOpenReminders() { controller?.openDialog("reminders") }
    @objc private func handleOpenSettings() { controller?.openDialog("settings") }
    @objc private func handleToggleCloudSync() { controller?.toggleCloudSyncSheet() }

    // MARK: - WKScriptMessageHandler

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard message.name == MobileBridgeScript.messageHandlerName else { return }
        if let event = MobileBridgeScript.parseMessage(message.body) {
            controller?.handleBridgeEvent(event)
        }
    }

    // MARK: - WKNavigationDelegate

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }

        let scheme = url.scheme?.lowercased() ?? ""
        if scheme == BundleSchemeHandler.scheme || scheme == "about" || scheme == "blob" || scheme == "data" {
            decisionHandler(.allow)
            return
        }

        if scheme == "http" || scheme == "https" || scheme == "mailto" {
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
            return
        }

        decisionHandler(.cancel)
    }

    // MARK: - WKUIDelegate

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url {
            let scheme = url.scheme?.lowercased() ?? ""
            if scheme == "http" || scheme == "https" || scheme == "mailto" {
                UIApplication.shared.open(url)
            }
        }
        return nil
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        guard presentedViewController == nil else {
            completionHandler()
            return
        }

        let alert = UIAlertController(
            title: "CatchMoon的自习室",
            message: message,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "好", style: .default) { _ in
            completionHandler()
        })
        present(alert, animated: true)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        guard presentedViewController == nil else {
            completionHandler(false)
            return
        }

        let alert = UIAlertController(
            title: "CatchMoon的自习室",
            message: message,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in
            completionHandler(false)
        })
        alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in
            completionHandler(true)
        })
        present(alert, animated: true)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (String?) -> Void
    ) {
        guard presentedViewController == nil else {
            completionHandler(nil)
            return
        }

        let alert = UIAlertController(
            title: "CatchMoon的自习室",
            message: prompt,
            preferredStyle: .alert
        )
        alert.addTextField { textField in
            textField.text = defaultText
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in
            completionHandler(nil)
        })
        alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in
            completionHandler(alert.textFields?.first?.text)
        })
        present(alert, animated: true)
    }
}
