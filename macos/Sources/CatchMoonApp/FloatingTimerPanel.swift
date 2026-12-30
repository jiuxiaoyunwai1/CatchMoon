import AppKit
import CatchMoonCore
import SwiftUI

@MainActor
final class FloatingTimerPanel: NSPanel {
    private weak var controller: DesktopController?

    init(controller: DesktopController) {
        self.controller = controller

        let defaultSize = NSSize(width: 266, height: 138)
        let initialRect = NSRect(origin: .zero, size: defaultSize)

        super.init(
            contentRect: initialRect,
            styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        standardWindowButton(.closeButton)?.isHidden = true
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true

        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isMovableByWindowBackground = true
        isFloatingPanel = true
        hidesOnDeactivate = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        isReleasedWhenClosed = false

        let hostingView = NSHostingView(rootView: FloatingTimerContentView(controller: controller))
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        contentView = hostingView

        let autosaveName = NSWindow.FrameAutosaveName("CatchMoonFloatingTimer")
        if !setFrameUsingName(autosaveName) {
            positionAtDefaultCorner(size: defaultSize)
        }
        setFrameAutosaveName(autosaveName)
        applyTheme(dark: controller.snapshot.dark)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    private func positionAtDefaultCorner(size: NSSize) {
        if let visible = NSScreen.main?.visibleFrame {
            let x = visible.maxX - size.width - 24
            let y = visible.maxY - size.height - 24
            setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: false)
        } else {
            center()
        }
    }

    func applyTheme(dark: Bool) {
        appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    }

    func showPanel() {
        orderFrontRegardless()
    }

    func hidePanel() {
        orderOut(nil)
    }
}

private struct FloatingTimerContentView: View {
    @ObservedObject var controller: DesktopController
    @State private var isHovered: Bool = false

    private var snap: DesktopSnapshot { controller.snapshot }
    private var palette: CatchMoonPalette { CatchMoonTheme.palette(dark: snap.dark) }

    private var modeSymbol: String {
        switch snap.timerMode {
        case 1: return "cup.and.saucer.fill"
        case 2: return "moon.zzz.fill"
        default: return "flame.fill"
        }
    }

    private var subtitleText: String {
        let detail = snap.timerLabel.isEmpty ? snap.timerSubjectName : snap.timerLabel
        if detail.isEmpty {
            return snap.timerModeTitle
        }
        return "\(snap.timerModeTitle) · \(detail)"
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .stroke(palette.line, lineWidth: 4.5)

                    Circle()
                        .trim(from: 0, to: min(max(snap.timerProgress, 0), 1))
                        .stroke(
                            palette.solid,
                            style: StrokeStyle(lineWidth: 4.5, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(.easeInOut(duration: 0.35), value: snap.timerProgress)

                    Image(systemName: modeSymbol)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(snap.timerRunning ? palette.solid : palette.pencil)
                }
                .frame(width: 54, height: 54)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(snap.formattedClock)
                            .font(.system(size: 26, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(palette.text)

                        if snap.timerRunning {
                            Circle()
                                .fill(palette.solid)
                                .frame(width: 6, height: 6)
                        }
                    }

                    Text(subtitleText)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.sub)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: 0)
            }

            HStack(spacing: 6) {
                Button {
                    controller.toggleTimer()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: snap.timerRunning ? "pause.fill" : "play.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(snap.timerRunning ? "暂停" : (snap.timerActive ? "继续" : "开始"))
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5.5)
                    .background(palette.solid, in: Capsule())
                }
                .buttonStyle(.plain)

                floatingIconButton(systemImage: "arrow.counterclockwise", help: "重置计时") {
                    controller.resetTimer()
                }

                Spacer(minLength: 4)

                floatingIconButton(systemImage: "macwindow", help: "打开主窗口") {
                    controller.showMainWindow(navigateTo: "focus")
                }

                floatingIconButton(systemImage: "xmark", help: "关闭专注浮窗") {
                    controller.setFloatingTimerVisible(false)
                }
            }
            .opacity(isHovered || !snap.timerRunning ? 1.0 : 0.86)
            .animation(.easeInOut(duration: 0.16), value: isHovered)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(width: 266, height: 138)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(palette.bg.opacity(0.96))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(palette.line, lineWidth: 1)
        )
        .onHover { hovering in
            isHovered = hovering
        }
        .preferredColorScheme(snap.dark ? .dark : .light)
    }

    private func floatingIconButton(
        systemImage: String,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(palette.brand)
                .frame(width: 26, height: 26)
                .background(palette.surface, in: Circle())
                .overlay(
                    Circle().stroke(palette.line, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
