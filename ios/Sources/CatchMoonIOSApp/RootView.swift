#if canImport(CatchMoonIOSCore)
import CatchMoonIOSCore
#endif
import SwiftUI
import UIKit

// MARK: - RootView

struct RootView: View {
    @ObservedObject var controller: StudyController

    var body: some View {
        WebViewControllerRepresentable(controller: controller)
            .ignoresSafeArea()
            .background(CatchMoonTheme.palette(dark: controller.isDark).bg.ignoresSafeArea())
            .preferredColorScheme(controller.isDark ? .dark : .light)
            .sheet(isPresented: $controller.isCloudSyncPresented) {
                CloudSyncSheetView(controller: controller)
            }
            .sheet(item: $controller.shareItem) { item in
                ShareSheetView(url: item.url)
                    .ignoresSafeArea()
            }
    }
}

// MARK: - WebViewControllerRepresentable

private struct WebViewControllerRepresentable: UIViewControllerRepresentable {
    let controller: StudyController

    func makeUIViewController(context: Context) -> WebViewController {
        WebViewController(controller: controller)
    }

    func updateUIViewController(_ uiViewController: WebViewController, context: Context) {
        uiViewController.applyTheme(dark: controller.isDark)
    }
}

// MARK: - ShareSheetView (iPad Popover-Safe)

private struct ShareSheetView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let activityController = UIActivityViewController(
            activityItems: [url],
            applicationActivities: nil
        )

        if let popover = activityController.popoverPresentationController {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let preferredScene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
            if let anchorView = preferredScene?.windows.first(where: \.isKeyWindow)?.rootViewController?.view
                ?? preferredScene?.windows.first?.rootViewController?.view {
                popover.sourceView = anchorView
                popover.sourceRect = CGRect(
                    x: anchorView.bounds.midX,
                    y: anchorView.bounds.midY,
                    width: 1,
                    height: 1
                )
            }
            popover.permittedArrowDirections = []
        }

        return activityController
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
