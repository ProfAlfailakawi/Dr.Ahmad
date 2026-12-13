import SwiftUI
import WatchKit

// MARK: - Dr. Ahmad on Apple Watch
//
// A remote for the iPhone's sound and a short list of what to hear next. No sign-in, no network, no sound of its own: the
// iPhone hands over a ready reading (`DrWatchLink` there, `DrWristInbox` here) and takes the buttons back. See apple/watch/README.md.

@main
struct DrWatchApp: App {
    init() {
        WatchKitConfig.relevanceKinds = [DrWristKinds.face, DrWristKinds.stack]
        DrWristInbox.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            DrWristRoot()
        }
        // The system wakes the app for data from the iPhone (a complication transfer): take it in, then let the faces move.
        .backgroundTask(.watchConnectivity) {
            await DrWristInbox.shared.drain()
        }
    }
}
