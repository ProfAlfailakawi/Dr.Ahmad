import AppIntents
import SwiftUI

// MARK: - The Action button (Apple Watch Ultra): play and pause
//
// The one clear action for this app is «تشغيل وإيقاف» of what the iPhone is playing. The intent sends the same button as the
// screen's play key; nothing plays on the watch. Assign it in the Watch app: Action button, Shortcut, «تشغيل أو إيقاف».

struct DrToggleListeningIntent: AppIntent {
    static let title: LocalizedStringResource = "تشغيل أو إيقاف"
    static let description = IntentDescription("Plays or pauses what Dr. Ahmad's app is playing on the iPhone.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        _ = await DrWristInbox.shared.sendWhenReady(.toggle)
        return .result()
    }
}

struct DrWatchShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: DrToggleListeningIntent(), phrases: ["تشغيل أو إيقاف في \(.applicationName)", "Play or pause in \(.applicationName)"],
                    shortTitle: "تشغيل أو إيقاف", systemImageName: "playpause.fill")
    }
}
