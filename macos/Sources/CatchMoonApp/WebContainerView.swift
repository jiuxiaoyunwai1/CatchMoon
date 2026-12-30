import AppKit
import CatchMoonCore
import Foundation
import UniformTypeIdentifiers
import WebKit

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

@MainActor
final class WebContainerView: NSView, WKScriptMessageHandler, WKUIDelegate, WKNavigationDelegate {
    let webView: WKWebView
    private weak var controller: DesktopController?
    private let userContentController: WKUserContentController

    init(webRoot: URL, controller: DesktopController) {
        self.controller = controller

        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(
            BundleSchemeHandler(webRoot: webRoot),
            forURLScheme: BundleSchemeHandler.scheme
        )
        config.preferences.isElementFullscreenEnabled = true
        config.defaultWebpagePreferences.allowsContentJavaScript = true

        let ucc = WKUserContentController()
        self.userContentController = ucc
        config.userContentController = ucc

        self.webView = WKWebView(frame: .zero, configuration: config)
        super.init(frame: .zero)

        wantsLayer = true
        layer?.backgroundColor = CatchMoonTheme.nsBackground(dark: controller.snapshot.dark).cgColor

        installUserScripts()
        ucc.add(WeakScriptMessageHandler(target: self), name: DesktopBridgeScript.messageHandlerName)

        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.uiDelegate = self
        webView.navigationDelegate = self
        webView.allowsBackForwardNavigationGestures = false
        webView.setValue(false, forKey: "drawsBackground")
        #if DEBUG
        webView.isInspectable = true
        #endif

        addSubview(webView)
        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: trailingAnchor),
            webView.topAnchor.constraint(equalTo: topAnchor),
            webView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func tearDown() {
        userContentController.removeScriptMessageHandler(forName: DesktopBridgeScript.messageHandlerName)
    }

    private func installUserScripts() {
        userContentController.removeAllUserScripts()

        let initialJSON = controller?.persistence.loadRawStudyData()
        let daily = controller?.persistence.loadDailySettings() ?? DailySettings(time: "", shownDate: "")

        let startScript = WKUserScript(
            source: DesktopBridgeScript.makeDocumentStartScript(
                initialStudyJSON: initialJSON,
                dailyTime: daily.time,
                dailyShownDate: daily.shownDate
            ),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        )
        let endScript = WKUserScript(
            source: DesktopBridgeScript.makeDocumentEndScript(),
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        )
        userContentController.addUserScript(startScript)
        userContentController.addUserScript(endScript)
    }

    // MARK: - Public Controls

    func loadApp() {
        webView.load(URLRequest(url: BundleSchemeHandler.entryURL))
    }

    func reload() {
        installUserScripts()
        webView.load(URLRequest(url: BundleSchemeHandler.entryURL))
    }

    func applyTheme(dark: Bool) {
        layer?.backgroundColor = CatchMoonTheme.nsBackground(dark: dark).cgColor
    }

    func dispatch(action: String, arg: String? = nil) {
        let js = DesktopBridgeScript.jsDispatchCommand(action, arg: arg)
        webView.evaluateJavaScript(js) { _, _ in }
    }

    func zoomIn() {
        let next = ((webView.pageZoom + 0.1) * 100).rounded() / 100
        webView.pageZoom = min(1.5, max(0.75, next))
    }

    func zoomOut() {
        let next = ((webView.pageZoom - 0.1) * 100).rounded() / 100
        webView.pageZoom = min(1.5, max(0.75, next))
    }

    func resetZoom() {
        webView.pageZoom = 1.0
    }

    // MARK: - WKScriptMessageHandler

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard message.name == DesktopBridgeScript.messageHandlerName else { return }
        if let event = DesktopBridgeScript.parseMessage(message.body) {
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
            NSWorkspace.shared.open(url)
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
            if scheme == "http" || scheme == "https" {
                NSWorkspace.shared.open(url)
            }
        }
        return nil
    }

    func webView(
        _ webView: WKWebView,
        runOpenPanelWith parameters: WKOpenPanelParameters,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping ([URL]?) -> Void
    ) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.allowedContentTypes = [.json]
        panel.prompt = "导入"

        let finish: (NSApplication.ModalResponse) -> Void = { response in
            completionHandler(response == .OK ? panel.urls : nil)
        }

        if let window = self.window {
            panel.beginSheetModal(for: window, completionHandler: finish)
        } else {
            panel.begin(completionHandler: finish)
        }
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "CatchMoon的自习室"
        alert.informativeText = message
        alert.addButton(withTitle: "好")

        if let window = self.window {
            alert.beginSheetModal(for: window) { _ in completionHandler() }
        } else {
            alert.runModal()
            completionHandler()
        }
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "CatchMoon的自习室"
        alert.informativeText = message
        alert.addButton(withTitle: "确定")
        alert.addButton(withTitle: "取消")

        if let window = self.window {
            alert.beginSheetModal(for: window) { response in
                completionHandler(response == .alertFirstButtonReturn)
            }
        } else {
            let response = alert.runModal()
            completionHandler(response == .alertFirstButtonReturn)
        }
    }
}
