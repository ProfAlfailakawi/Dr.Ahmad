import WidgetKit
import SwiftUI
import AppIntents
#if canImport(ActivityKit)
import ActivityKit

// MARK: - Live Activity: what is being heard now (a council recording, an article read aloud, the radio)
//
// What it shows: the item's PUBLIC title, how long is left and how far it is, the chapter or what the radio plays next, the sleep
// timer, and play/pause, 15 seconds back and forward, the next recording and the sleep timer as buttons that run in the app's own
// player. What it never shows: an account, a name, a score, a message, any text of a book. The pictures are in
// `LiveAudio/DrAudioCardViews.swift`, shared with the screenshot gallery; the choice of which source gets the card is the
// calm charter's (`LiveAudio/DrAudioCard.swift`). Contrast: white on the deep ground (>= 9:1), the ember lifted to a light tone
// (>= 4.5:1); the card never follows the light appearance, so the pair is the same in both. Digits are Latin by construction.

private enum DrLiveText {
    static func stale(_ s: DrListenState) -> String { s.english ? "May be out of date" : "قد لا تكون الحالة محدّثة" }
    static func spoken(_ s: DrListenState, stale: Bool) -> String { LiveSentence.join(s.spokenParts(stale: stale), english: s.english) }
}

@available(iOS 16.2, *)
struct DrListenLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DrLiveAttributes.self) { context in
            // Tinted and clear (Phase 10, best effort): the reader passes the system's rendering mode to the card's colours.
            LiveRenderStyleReader {
                LiveFamily {
                    DrLiveSmall(state: context.state, stale: context.isStale)
                } full: {
                    DrLiveCard(state: context.state, stale: context.isStale)
                }
            }
            .widgetURL(DrShared.url(screen: "listen"))
        } dynamicIsland: { context in
            let s = context.state
            let stale = context.isStale
            let listen = DrShared.url(screen: "listen")
            // Ramadan's touch (nil outside Ramadan or when the kill flag is off): the expanded island only, never compact or minimal.
            let season = DrAudioPhase10.season(now: Date())
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Link(destination: listen) { LiveRenderStyleReader { DrAudioGlyph(state: s, stale: stale, season: season).frame(width: 34, height: 34) } }
                        .liveDirection(english: s.english)
                        .accessibilityLabel(Text(verbatim: s.statusWord))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 4) {
                        DrAudioClock(state: s, stale: stale).font(.title3.weight(.bold)).foregroundStyle(.white)
                            .frame(maxWidth: 84, alignment: .trailing)
                        if !s.chip.isEmpty || season != nil {
                            LiveRenderStyleReader {
                                HStack(spacing: 4) {
                                    if let season { DrAudioSeasonMark(season: season) }
                                    if !s.chip.isEmpty { DrAudioChip(text: s.chip) }
                                }
                            }
                        }
                    }
                    .liveDirection(english: s.english)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: DrLiveText.spoken(s, stale: stale)))
                }
                DynamicIslandExpandedRegion(.center) {
                    Link(destination: listen) { DrLiveTitle(state: s, stale: stale) }
                        .liveDirection(english: s.english)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        LiveRenderStyleReader { DrAudioBar(state: s, stale: stale) }
                        if #available(iOS 17.0, *) { LiveRenderStyleReader { DrLiveButtons(state: s, stale: stale) } }
                        else { Text(verbatim: s.kindWord).font(.caption).foregroundStyle(DrAudioStyle.secondary).lineLimit(1) }
                    }
                    .liveTypeCap()
                    .liveDirection(english: s.english)
                }
            } compactLeading: {
                LiveRenderStyleReader { DrAudioCompactLeading(state: s, stale: stale) }
                    .accessibilityLabel(Text(verbatim: s.statusWord))
            } compactTrailing: {
                DrAudioCompactTrailing(state: s, stale: stale)
                    .liveDirection(english: s.english)
                    .accessibilityLabel(Text(verbatim: DrLiveText.spoken(s, stale: stale)))
            } minimal: {
                LiveRenderStyleReader { DrAudioMinimal(state: s, stale: stale) }.frame(width: 22, height: 22)
                    .accessibilityLabel(Text(verbatim: DrLiveText.spoken(s, stale: stale)))
            }
            .keylineTint(DrAudioStyle.ember)
            .widgetURL(listen)
        }
        .liveSmallFamily()
    }
}

/// The item's title, and under it the line that belongs to it (the chapter, what the radio plays next, the sleep timer).
@available(iOS 16.2, *)
private struct DrLiveTitle: View {
    let state: DrListenState
    var stale = false
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        VStack(alignment: .center, spacing: 2) {
            Text(verbatim: state.title).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                .lineLimit(type.isAccessibilitySize ? 3 : 2).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if !type.isAccessibilitySize { DrAudioFootnote(state: state, stale: stale) }
        }
        .liveTypeCap()
        .liveDirection(english: state.english)
    }
}

/// The five buttons. A button runs in the app's own player (the player that is really playing); nothing is spoken.
@available(iOS 17.0, *)
private struct DrLiveButton: View {
    let control: LiveAudioControl
    let state: DrListenState
    var stale = false
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        let glyph = DrAudioControlGlyph(control: control, state: state, stale: stale, dimmed: dimmed)
        Group {
            switch control {
            case .playPause: Button(intent: DrLivePlayPauseIntent()) { glyph }
            case .back15: Button(intent: DrLiveBackIntent()) { glyph }
            case .forward15: Button(intent: DrLiveForwardIntent()) { glyph }
            case .next: Button(intent: DrLiveNextIntent()) { glyph }
            case .sleep: Button(intent: DrLiveSleepIntent()) { glyph }
            }
        }
        .buttonStyle(.plain)
    }
}

@available(iOS 17.0, *)
private struct DrLiveButtons: View {
    let state: DrListenState
    var stale = false
    @Environment(\.isLuminanceReduced) private var dimmed
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        // At the accessibility sizes the island keeps only the main button.
        DrAudioControlRow(state: state, stale: stale, dimmed: dimmed, compact: type.isAccessibilitySize) { control in
            DrLiveButton(control: control, state: state, stale: stale)
        }
    }
}

@available(iOS 16.2, *)
private struct DrLiveCard: View {
    let state: DrListenState
    let stale: Bool
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        Group {
            if #available(iOS 17.0, *) {
                DrAudioCardBody(state: state, stale: stale, surface: .lockScreen, spoken: DrLiveText.spoken(state, stale: stale),
                                season: DrAudioPhase10.season(now: Date())) { control in
                    DrLiveButton(control: control, state: state, stale: stale)
                }
            } else {
                DrAudioCardBody(state: state, stale: stale, surface: .lockScreen, spoken: DrLiveText.spoken(state, stale: stale),
                                season: DrAudioPhase10.season(now: Date())) { _ in EmptyView() }
            }
        }
        .liveTypeCap()
        .liveDirection(english: state.english)
        .activityBackgroundTint(LiveDim.background(DrPalette.deep, dimmed))
        .activitySystemActionForegroundColor(DrAudioStyle.ember)
    }
}

/// Apple Watch Smart Stack and CarPlay: the one thing that matters, designed for the small space (not the card made smaller).
@available(iOS 16.2, *)
private struct DrLiveSmall: View {
    let state: DrListenState
    let stale: Bool

    var body: some View {
        DrAudioSmall(state: state, stale: stale, season: DrAudioPhase10.season(now: Date()))
            .liveTypeCap()
            .liveDirection(english: state.english)
            .liveSpoken(DrLiveText.spoken(state, stale: stale))
    }
}
#endif
