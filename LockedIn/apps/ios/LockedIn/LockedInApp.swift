import LockedInKit
import SwiftUI
import UserNotifications
import UIKit

@MainActor @Observable
final class LittlePalPushDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    var token: String?
    var tapped: UUID?
    var tappedDate = false

    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        token = deviceToken.map { String(format: "%02x", $0) }.joined()
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse) async {
        let review = response.notification.request.content.userInfo["littlePalReview"] as? String
        guard review == "date" || review == "adoption" else { return }
        await MainActor.run {
            tappedDate = review == "date"
            tapped = UUID()
        }
    }
}

@main
struct LockedInApp: App {
    @UIApplicationDelegateAdaptor(LittlePalPushDelegate.self) private var push
    @State private var store = LockedInStore {
        try LockedInAPI(origin: LockedInSite.origin)
    }

    var body: some Scene {
        WindowGroup {
            #if LOCKEDIN_IN_APP_ONLY
            WorkspaceRoot(store: store)
                .tint(LockedInTheme.accent)
            #else
            WorkspaceRoot(store: store, push: push)
                .tint(LockedInTheme.accent)
            #endif
        }
    }
}

enum LockedInSite {
    static let origin = URL(string: "https://lockedin-web-76oy.onrender.com")!

    static func page(_ path: String) -> URL {
        URL(string: path, relativeTo: origin)!.absoluteURL
    }
}
