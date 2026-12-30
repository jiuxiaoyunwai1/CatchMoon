import AppKit
import CatchMoonCore
import SwiftUI

@MainActor
final class MenuBarController: NSObject, NSPopoverDelegate {
    private weak var controller: DesktopController?
    private let statusItem: NSStatusItem
    private let popover: NSPopover

    init(controller: DesktopController) {
        self.controller = controller
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = NSPopover()

        super.init()

        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self

        let rootView = MenuBarPopoverView(controller: controller) { [weak self] in
            self?.closePopover()
        }
        let hostingController = NSHostingController(rootView: rootView)
        hostingController.sizingOptions = .preferredContentSize
        popover.contentViewController = hostingController

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageLeading
        }

        applyTheme(dark: controller.snapshot.dark)
        updateStatus(snapshot: controller.snapshot)
    }

    func applyTheme(dark: Bool) {
        popover.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    }

    func updateStatus(snapshot: DesktopSnapshot) {
        guard let button = statusItem.button else { return }

        let symbolName = snapshot.timerRunning ? "timer" : "moon.stars.fill"
        if let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "CatchMoon的自习室") {
            let config = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .medium)
            let configured = image.withSymbolConfiguration(config) ?? image
            configured.isTemplate = true
            button.image = configured
        }

        let titleText: String
        if snapshot.timerRunning {
            titleText = " \(snapshot.formattedClock)"
        } else if snapshot.timerActive {
            titleText = " 暂停 \(snapshot.formattedClock)"
        } else {
            titleText = ""
        }

        if titleText.isEmpty {
            button.title = ""
            button.attributedTitle = NSAttributedString(string: "")
        } else {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .medium)
            ]
            button.attributedTitle = NSAttributedString(string: titleText, attributes: attributes)
        }

        if snapshot.timerRunning {
            button.toolTip = "CatchMoon的自习室 · \(snapshot.timerModeTitle)中 \(snapshot.formattedClock)"
        } else if snapshot.timerActive {
            button.toolTip = "CatchMoon的自习室 · 已暂停 \(snapshot.formattedClock)"
        } else {
            button.toolTip = "CatchMoon的自习室 · 今日已学 \(snapshot.formattedStudyDuration)"
        }
    }

    @objc func togglePopover(_ sender: Any?) {
        if popover.isShown {
            closePopover()
        } else {
            showPopover()
        }
    }

    func showPopover() {
        guard let button = statusItem.button else { return }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func closePopover() {
        popover.performClose(nil)
    }
}
