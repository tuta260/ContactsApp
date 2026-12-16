import SwiftData
import SwiftUI

@main
struct ContactsAppApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #else
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #endif

    /// One database shared by the main window and the menu bar.
    private let container: ModelContainer = {
        do {
            return try ModelContainer(for: Bucket.self, TrackedContact.self)
        } catch {
            fatalError("Couldn't open the Check In database: \(error)")
        }
    }()

    var body: some Scene {
        #if os(macOS)
        // A single window, so the menu bar's "Open" brings it back instead of
        // opening a second copy. Closing it leaves the app in the menu bar.
        Window("Check In", id: "main") {
            RootView()
        }
        .modelContainer(container)
        .defaultSize(width: 900, height: 680)

        MenuBarExtra {
            MenuBarPanel()
                .modelContainer(container)
        } label: {
            MenuBarLabel()
                .modelContainer(container)
        }
        .menuBarExtraStyle(.window)
        #else
        WindowGroup {
            RootView()
        }
        .modelContainer(container)
        #endif
    }
}
