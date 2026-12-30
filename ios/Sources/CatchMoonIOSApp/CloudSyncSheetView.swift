#if canImport(CatchMoonIOSCore)
import CatchMoonIOSCore
#endif
import SwiftUI

struct CloudSyncSheetView: View {
    @ObservedObject var controller: StudyController
    @Environment(\.dismiss) private var dismiss
    @State private var serverURLDraft: String = ""

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    private var palette: CatchMoonPalette {
        CatchMoonTheme.palette(dark: controller.isDark)
    }

    private var statusBadgeTitle: String {
        if controller.isAwaitingBrowserAuth {
            return "等待验证"
        }
        return controller.cloudConfig.isConnected ? "已连接" : "未配置"
    }

    private var isActiveStatus: Bool {
        controller.cloudConfig.isConnected || controller.isAwaitingBrowserAuth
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
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                headerRow
                serverCard
                actionSection
                devicePreferencesCard
                footerHint
            }
            .padding(.horizontal, 20)
            .padding(.top, 22)
            .padding(.bottom, 24)
        }
        .background(palette.bg.ignoresSafeArea())
        .preferredColorScheme(controller.isDark ? .dark : .light)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onAppear {
            serverURLDraft = controller.cloudConfig.serverURL
        }
        .onChange(of: controller.cloudConfig.serverURL) { _, newValue in
            if serverURLDraft != newValue {
                serverURLDraft = newValue
            }
        }
    }

    // MARK: - Header

    private var headerRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.icloud.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(palette.brand)

            Text("私有云端同步")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(palette.text)

            HStack(spacing: 5) {
                Circle()
                    .fill(isActiveStatus ? palette.solid : palette.sub.opacity(0.45))
                    .frame(width: 7, height: 7)

                Text(statusBadgeTitle)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(isActiveStatus ? palette.brand : palette.sub)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(isActiveStatus ? palette.soft : palette.surface, in: Capsule())
            .overlay(
                Capsule()
                    .stroke(palette.line, lineWidth: 1)
            )

            Spacer()

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(palette.sub)
                    .frame(width: 30, height: 30)
                    .background(palette.surface, in: Circle())
                    .overlay(
                        Circle()
                            .stroke(palette.line, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭")
        }
    }

    // MARK: - Server Card

    private var serverCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("同步服务器地址")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(palette.sub)

                TextField("https://study.example.com", text: $serverURLDraft)
                    .font(.system(size: 14, design: .monospaced))
                    .foregroundStyle(palette.text)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .submitLabel(.go)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(palette.bg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(palette.line, lineWidth: 1)
                    )
                    .disabled(controller.isAwaitingBrowserAuth || controller.cloudConfig.isConnected)
                    .opacity(controller.cloudConfig.isConnected ? 0.78 : 1.0)
                    .onSubmit {
                        if !controller.cloudConfig.isConnected && !controller.isAwaitingBrowserAuth {
                            controller.startCloudLogin(serverURLInput: serverURLDraft)
                        }
                    }
            }

            Rectangle()
                .fill(palette.line)
                .frame(height: 1)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.sub)

                    Text(lastSyncedDescription)
                        .font(.system(size: 12.5).monospacedDigit())
                        .foregroundStyle(palette.sub)
                        .lineLimit(1)
                }

                if !controller.cloudStatusText.isEmpty {
                    Text(controller.cloudStatusText)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(palette.brand)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(14)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(palette.line, lineWidth: 1)
        )
    }

    // MARK: - Actions

    @ViewBuilder
    private var actionSection: some View {
        if controller.isAwaitingBrowserAuth {
            Button {
                controller.cancelCloudLogin()
            } label: {
                HStack(spacing: 8) {
                    ProgressView()
                        .tint(palette.brand)
                    Text("等待浏览器验证中…（点此取消）")
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundStyle(palette.brand)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(palette.soft, in: Capsule())
                .overlay(
                    Capsule()
                        .stroke(palette.solid.opacity(0.45), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
        } else if controller.cloudConfig.isConnected {
            VStack(spacing: 10) {
                Button {
                    controller.syncCloudNow()
                } label: {
                    HStack(spacing: 7) {
                        if controller.isCloudBusy {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        Text(controller.isCloudBusy ? "同步中…" : "立即同步")
                            .font(.system(size: 14.5, weight: .semibold))
                    }
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(palette.solid, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(controller.isCloudBusy)

                HStack(spacing: 10) {
                    secondaryButton(title: "打开云端网页", systemImage: "safari") {
                        controller.openCloudWeb()
                    }

                    secondaryButton(title: "退出云端登录", systemImage: "rectangle.portrait.and.arrow.right") {
                        controller.disconnectCloudSync()
                    }
                }
            }
        } else {
            Button {
                controller.startCloudLogin(serverURLInput: serverURLDraft)
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "person.badge.key.fill")
                        .font(.system(size: 14.5, weight: .semibold))
                    Text("通过浏览器 Passkey 验证登录")
                        .font(.system(size: 14.5, weight: .semibold))
                }
                .foregroundStyle(Color.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12.5)
                .background(palette.solid, in: Capsule())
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
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(palette.brand)
                Text(title)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(palette.text)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10.5)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(palette.line, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - iPad / iPhone Screen Awake Preference

    private var devicePreferencesCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Rectangle()
                .fill(palette.line)
                .frame(height: 1)
                .padding(.vertical, 2)

            Toggle(isOn: $controller.keepScreenAwakeWhenFocusing) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("专注计时期间保持屏幕常亮（防息屏）")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(palette.text)
                    Text("适合放置在桌面作为番茄钟使用，暂停或结束后自动恢复息屏。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.sub)
                }
            }
            .tint(palette.solid)
            .padding(14)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(palette.line, lineWidth: 1)
            )
        }
    }

    // MARK: - Footer

    private var footerHint: some View {
        HStack {
            Spacer()
            Text("外接键盘 ⌥⇧⌘S 或连点左上角图标 5 次可随时唤出")
                .font(.system(size: 11.5))
                .foregroundStyle(palette.sub.opacity(0.85))
                .multilineTextAlignment(.center)
            Spacer()
        }
        .padding(.top, 2)
    }
}
