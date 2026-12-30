import AppKit
import CatchMoonCore
import Foundation

@MainActor
private final class TitlebarDragView: NSView {
    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            window?.performZoom(nil)
        } else {
            window?.performDrag(with: event)
        }
    }
}

@MainActor
final class MainWindowController: NSWindowController, NSWindowDelegate {
    private let webContainer: WebContainerView
    private weak var controller: DesktopController?
    var isQuitting: Bool = false

    init(webContainer: WebContainerView, controller: DesktopController) {
        self.webContainer = webContainer
        self.controller = controller

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1280, height: 840),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "CatchMoon的自习室"
        window.minSize = NSSize(width: 920, height: 640)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = false
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed

        let dragStrip = TitlebarDragView()
        dragStrip.translatesAutoresizingMaskIntoConstraints = false
        webContainer.addSubview(dragStrip)
        NSLayoutConstraint.activate([
            dragStrip.topAnchor.constraint(equalTo: webContainer.topAnchor),
            dragStrip.leadingAnchor.constraint(equalTo: webContainer.leadingAnchor, constant: 78),
            dragStrip.trailingAnchor.constraint(equalTo: webContainer.trailingAnchor),
            dragStrip.heightAnchor.constraint(equalToConstant: 26)
        ])

        window.contentView = webContainer
        window.center()
        window.setFrameAutosaveName("CatchMoonMainWindow")

        super.init(window: window)
        window.delegate = self

        applyTheme(dark: controller.snapshot.dark)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func applyTheme(dark: Bool) {
        guard let window else { return }
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.backgroundColor = CatchMoonTheme.nsBackground(dark: dark)
        webContainer.applyTheme(dark: dark)
    }

    func setAlwaysOnTop(_ onTop: Bool) {
        window?.level = onTop ? .floating : .normal
    }

    func beginWindowDrag() {
        guard let window, let event = NSApp.currentEvent else { return }
        guard event.type == .leftMouseDown || event.type == .leftMouseDragged else { return }
        window.performDrag(with: event)
    }

    func performZoom() {
        window?.performZoom(nil)
    }

    func showAndFocus() {
        guard let window else { return }
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        showWindow(nil)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - NSWindowDelegate

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if isQuitting {
            return true
        }
        sender.orderOut(nil)
        return false
    }
}
