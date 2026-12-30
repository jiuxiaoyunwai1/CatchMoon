import AppKit
import CatchMoonCore
import SwiftUI

@MainActor
final class CloudSyncPanel: NSPanel {
    private weak var controller: DesktopController?
    private var hasBeenPositioned = false

    init(controller: DesktopController) {
        self.controller = controller

        let defaultSize = NSSize(width: 380, height: 314)
        let initialRect = NSRect(origin: .zero, size: defaultSize)

        super.init(
            contentRect: initialRect,
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true

        level = .floating
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        isMovableByWindowBackground = true
        isFloatingPanel = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        hasShadow = true

        let hostingView = NSHostingView(rootView: CloudSyncPanelContentView(controller: controller))
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        contentView = hostingView

        applyTheme(dark: controller.snapshot.dark)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        hidePanel()
    }

    func applyTheme(dark: Bool) {
        appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        backgroundColor = CatchMoonTheme.nsBackground(dark: dark)
    }

    func showPanel() {
        if !hasBeenPositioned {
            positionNearMainWindow()
            hasBeenPositioned = true
        }
        makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func hidePanel() {
        orderOut(nil)
    }

    func togglePanel() {
        if isVisible {
            hidePanel()
        } else {
            showPanel()
        }
    }

    private func positionNearMainWindow() {
        if let mainFrame = controller?.mainWindowController?.window?.frame,
           controller?.mainWindowController?.window?.isVisible == true {
            let x = mainFrame.midX - frame.width / 2
            let y = mainFrame.midY - frame.height / 2
            setFrameOrigin(NSPoint(x: x.rounded(), y: y.rounded()))
        } else {
            center()
        }
    }
}

private struct CloudSyncPanelContentView: View {
    @ObservedObject var controller: DesktopController
    @State private var serverURLDraft: String = ""

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    private var palette: CatchMoonPalette {
        CatchMoonTheme.palette(dark: controller.snapshot.dark)
    }

    private var statusBadgeTitle: String {
        if controller.isAwaitingBrowserAuth {
            return "等待验证"
        }
        return controller.cloudConfig.isConnected ? "已连接" : "未配置"
    }

    private var lastSyncedDescription: String {
        let ts = controller.cloudConfig.lastSyncedAt
        guard ts > 0 else {
            return "尚未同步"
        }
        let date = Date(timeIntervalSince1970: ts)
        return "上次同步：\(Self.dateFormatter.string(from: date))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerRow
            serverCard
            actionSection
            Spacer(minLength: 0)
            footerHint
        }
        .padding(.top, 30)
        .padding(.horizontal, 18)
        .padding(.bottom, 16)
        .frame(width: 380, height: 314)
        .background(palette.bg)
        .preferredColorScheme(controller.snapshot.dark ? .dark : .light)
        .onAppear {
            serverURLDraft = controller.cloudConfig.serverURL
        }
        .onChange(of: controller.cloudConfig.serverURL) { _, newValue in
            if serverURLDraft != newValue {
                serverURLDraft = newValue
            }
        }
    }

    private var headerRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.icloud.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(palette.brand)

            Text("私有云端同步")
                .font(.system(size: 15.5, weight: .bold))
                .foregroundStyle(palette.text)

            Spacer()

            HStack(spacing: 5) {
                Circle()
                    .fill(
                        controller.cloudConfig.isConnected || controller.isAwaitingBrowserAuth
                            ? palette.solid
                            : palette.sub.opacity(0.45)
                    )
                    .frame(width: 6.5, height: 6.5)

                Text(statusBadgeTitle)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(
                        controller.cloudConfig.isConnected || controller.isAwaitingBrowserAuth
                            ? palette.brand
                            : palette.sub
                    )
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(
                (controller.cloudConfig.isConnected || controller.isAwaitingBrowserAuth)
                    ? palette.soft
                    : palette.surface,
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .stroke(palette.line, lineWidth: 1)
            )
        }
    }

    private var serverCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Text("同步服务器地址")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.sub)

                TextField("https://study.example.com", text: $serverURLDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5, design: .monospaced))
                    .foregroundStyle(palette.text)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(palette.bg, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(palette.line, lineWidth: 1)
                    )
                    .disabled(controller.isAwaitingBrowserAuth || controller.cloudConfig.isConnected)
                    .opacity(controller.cloudConfig.isConnected ? 0.78 : 1.0)
                    .onSubmit {
                        if !controller.cloudConfig.isConnected && !controller.isAwaitingBrowserAuth {
                            controller.startBrowserPasskeyLogin(serverURL: serverURLDraft)
                        }
                    }
            }

            Rectangle()
                .fill(palette.line)
                .frame(height: 1)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.sub)

                    Text(lastSyncedDescription)
                        .font(.system(size: 11.5).monospacedDigit())
                        .foregroundStyle(palette.sub)
                        .lineLimit(1)
                }

                if !controller.cloudStatusText.isEmpty {
                    Text(controller.cloudStatusText)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.brand)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(13)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(palette.line, lineWidth: 1)
        )
    }

    @ViewBuilder
    private var actionSection: some View {
        if controller.isAwaitingBrowserAuth {
            Button {
                controller.cancelBrowserAuth()
            } label: {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("等待浏览器验证中…（点此取消）")
                        .font(.system(size: 12.5, weight: .semibold))
                }
                .foregroundStyle(palette.brand)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9.5)
                .background(palette.soft, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(palette.solid.opacity(0.45), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
        } else if controller.cloudConfig.isConnected {
            VStack(spacing: 8) {
                Button {
                    controller.syncNow()
                } label: {
                    HStack(spacing: 6) {
                        if controller.isCloudSyncing {
                            ProgressView()
                                .controlSize(.small)
                                .colorInvert()
                        } else {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        Text(controller.isCloudSyncing ? "同步中…" : "立即同步")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(palette.solid, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(controller.isCloudSyncing)

                HStack(spacing: 8) {
                    secondaryButton(title: "打开云端网页", systemImage: "safari") {
                        controller.openCloudWebPage()
                    }

                    secondaryButton(title: "退出云端登录", systemImage: "rectangle.portrait.and.arrow.right") {
                        controller.disconnectCloudSync()
                    }
                }
            }
        } else {
            Button {
                controller.startBrowserPasskeyLogin(serverURL: serverURLDraft)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "person.badge.key.fill")
                        .font(.system(size: 13, weight: .semibold))
                    Text("通过浏览器 Passkey 验证登录")
                        .font(.system(size: 12.5, weight: .semibold))
                }
                .foregroundStyle(Color.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9.5)
                .background(palette.solid, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private func secondaryButton(
        title: String,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.brand)
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.text)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7.5)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(palette.line, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private var footerHint: some View {
        HStack {
            Spacer()
            Text("快捷键 ⌥⇧⌘S 或连点左上角图标 5 次可随时唤出")
                .font(.system(size: 10.5))
                .foregroundStyle(palette.sub.opacity(0.8))
            Spacer()
        }
    }
}
