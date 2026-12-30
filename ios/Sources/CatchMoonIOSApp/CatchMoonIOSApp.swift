#if canImport(CatchMoonIOSCore)
import CatchMoonIOSCore
#endif
import SwiftUI

@main
struct CatchMoonIOSApp: App {
    @StateObject private var controller = StudyController()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        NotificationScheduler.shared.configure()
        NotificationScheduler.shared.requestAuthorizationIfNeeded()
    }

    var body: some Scene {
        WindowGroup {
            RootView(controller: controller)
                .onChange(of: scenePhase) { _, newPhase in
                    switch newPhase {
                    case .active:
                        controller.onSceneActive()
                    case .background:
                        controller.onSceneBackground()
                    case .inactive:
                        break
                    @unknown default:
                        break
                    }
                }
        }
    }
}
