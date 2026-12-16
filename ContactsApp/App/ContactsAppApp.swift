import SwiftData
import SwiftUI

@main
struct ContactsAppApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    private var container: ModelContainer { CheckInEngine.shared.container }

    var body: some Scene {
        // A single window, so "Open" brings it back instead of opening a
        // second copy. Closing it leaves the app running in the menu bar.
        Window("Check In", id: "main") {
            RootView()
        }
        .modelContainer(container)
        .defaultSize(width: 900, height: 680)
        // Show the window on every launch, even if it was closed at last quit.
        .defaultLaunchBehavior(.presented)

        MenuBarExtra {
            MenuBarPanel()
                .modelContainer(container)
        } label: {
            MenuBarLabel()
        }
        .menuBarExtraStyle(.window)
    }
}
