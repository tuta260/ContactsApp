import SwiftData
import SwiftUI

@main
struct ContactsAppApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(for: [Bucket.self, TrackedContact.self])
        #if os(macOS)
        .defaultSize(width: 900, height: 680)
        #endif
    }
}
