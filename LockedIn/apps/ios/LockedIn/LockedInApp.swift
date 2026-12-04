import LockedInKit
import SwiftUI

@main
struct LockedInApp: App {
    @State private var store = LockedInStore {
        try LockedInAPI(origin: LockedInSite.origin)
    }

    var body: some Scene {
        WindowGroup {
            WorkspaceRoot(store: store)
                .tint(LockedInTheme.accent)
        }
    }
}

enum LockedInSite {
    static let origin = URL(string: "https://lockedin-web-76oy.onrender.com")!

    static func page(_ path: String) -> URL {
        URL(string: path, relativeTo: origin)!.absoluteURL
    }
}
