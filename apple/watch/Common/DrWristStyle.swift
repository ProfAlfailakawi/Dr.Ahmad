import SwiftUI

// MARK: - Dr. Ahmad's identity on the watch
//
// The site's own night tokens (DESIGN.md, `--c-*` in the dark theme), the same values the iPhone's listening card uses
// (`DrAudioIdentity`): the ember for what is heard, the evening blue for a touch of accent, the dark wash for the card fill,
// the night canvas for the ground. No new colours.

enum DrWristStyle {
    /// `--c-ember` (night) #D6B78F: what is heard.
    static let ember = Color(red: 214 / 255, green: 183 / 255, blue: 143 / 255)
    /// `--c-accent` (night) #84A9CA.
    static let accent = Color(red: 132 / 255, green: 169 / 255, blue: 202 / 255)
    /// `--c-wash` (night) #171A1F.
    static let wash = Color(red: 23 / 255, green: 26 / 255, blue: 31 / 255)
    /// `--c-canvas` (night) #0F1115.
    static let canvas = Color(red: 15 / 255, green: 17 / 255, blue: 21 / 255)

    static var field: LinearGradient {
        LinearGradient(colors: [wash, canvas], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static func symbol(for kind: DrWristKind) -> String {
        switch kind {
        case .listen: return "waveform"
        case .article: return "text.book.closed.fill"
        case .radio: return "dot.radiowaves.left.and.right"
        }
    }

    static let appSymbol = "headphones"
    static let newSymbol = "sparkles"
    static let resumeSymbol = "play.circle"
    static let finishedSymbol = "checkmark.circle"

    static func symbol(for day: WatchDay) -> String {
        switch day {
        case .waiting: return "iphone"
        case .signedOut: return "iphone"
        case .stale, .partial: return "clock.arrow.circlepath"
        case .weekend, .empty, .focus: return appSymbol
        case .finished: return finishedSymbol
        }
    }

    static let theme = WatchKitTheme(accent: accent, highlight: ember, card: wash)
}

/// The widget kinds, shared by the app (which reloads them) and the widget extension (which draws them).
enum DrWristKinds {
    static let face = "DrWatchNowListening"
    static let stack = "DrWatchListenStack"
}

/// «افتح على الآيفون»: the handoff's activity type and the screens it may name (screen names, never a record).
enum DrWristHandoff {
    static let activityType = WatchHandoff.activityType(bundleID: "com.dralfailakawi.library")
    static let listen = "listen"
    static let todayArticle = "today-article"
    static let radio = "radio"
}
