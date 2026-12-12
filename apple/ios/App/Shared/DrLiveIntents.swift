import Foundation

// MARK: - The buttons on the listening card
//
// Compiled into the app and into the widget extension. The extension only draws the buttons; the system runs a
// `LiveActivityIntent` in the APP's process, so the app's player does the work and nothing is spoken or sent.
// The two buttons that can start sound (play, next) also adopt `AudioPlaybackIntent` (iOS 17), which tells the system the
// intent plays audio. Back and forward only move a clip that is already loaded.

/// What a button on the card asks the player to do.
enum DrLiveCommand: String, CaseIterable {
    case toggle, back, forward, next
    /// Seconds a back or forward button moves (the same 15 as the player's own buttons).
    static let step: Double = 15
}

#if os(iOS) && canImport(AppIntents)
import AppIntents

/// Where the app hangs the player. In the widget extension nothing is registered, so nothing can run there.
@MainActor
enum DrLiveBridge {
    static var handler: ((DrLiveCommand) -> Void)?
}

@available(iOS 17.0, *)
private func runLive(_ command: DrLiveCommand) async {
    #if !DR_WIDGETS_EXTENSION
    await MainActor.run { DrLiveBridge.handler?(command) }
    #endif
}

@available(iOS 17.0, *)
struct DrLivePlayPauseIntent: AudioPlaybackIntent, LiveActivityIntent {
    static var title: LocalizedStringResource = "تشغيل أو إيقاف مؤقت"
    static var isDiscoverable = false
    init() {}
    func perform() async throws -> some IntentResult { await runLive(.toggle); return .result() }
}

@available(iOS 17.0, *)
struct DrLiveBackIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "رجوع 15 ثانية"
    static var isDiscoverable = false
    init() {}
    func perform() async throws -> some IntentResult { await runLive(.back); return .result() }
}

@available(iOS 17.0, *)
struct DrLiveForwardIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "تقدم 15 ثانية"
    static var isDiscoverable = false
    init() {}
    func perform() async throws -> some IntentResult { await runLive(.forward); return .result() }
}

@available(iOS 17.0, *)
struct DrLiveNextIntent: AudioPlaybackIntent, LiveActivityIntent {
    static var title: LocalizedStringResource = "الحلقة التالية"
    static var isDiscoverable = false
    init() {}
    func perform() async throws -> some IntentResult { await runLive(.next); return .result() }
}
#endif
