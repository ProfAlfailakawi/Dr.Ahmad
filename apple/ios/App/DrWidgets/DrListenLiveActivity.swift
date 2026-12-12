import WidgetKit
import SwiftUI
import AppIntents
#if canImport(ActivityKit)
import ActivityKit

// MARK: - Live Activity: the recording that is playing now
//
// What it shows: the recording's public title, the chapter being heard, how long is left and how far it is, with play/pause,
// 15 seconds back and forward, and the next recording. What it never shows: an account, a name, a score, a message.
// The title is the public title the player screen shows, so it is not marked private (it is the whole point of the card).

/// Contrast: text is white on the deep blue ground (>= 9:1); the ember accent is lifted to a light tone on that dark ground
/// (>= 4.5:1), and the card never follows the light appearance, so the pair is the same in both. Digits are Latin by construction.
private enum LiveInk {
    static let ember = Color(red: 0.84, green: 0.72, blue: 0.56)   // #D6B78F, the site's ember on dark
    static let track = Color.white.opacity(0.22)
    static let secondary = Color.white.opacity(0.80)
}

private enum DrLiveText {
    static func who(_ s: DrListenState) -> String { s.english ? "Dr. Ahmad Al-Failakawi" : "د. أحمد الفيلكاوي" }
    static func kind(_ s: DrListenState) -> String { s.kuwaiti ? (s.english ? "Kuwaiti dialect" : "كويتي") : (s.english ? "Standard Arabic" : "العربية الفصحى") }
    static func status(_ s: DrListenState) -> String {
        s.loading ? (s.english ? "Loading" : "جارٍ التحميل")
            : s.playing ? (s.english ? "Now playing" : "يُشغَّل الآن") : (s.english ? "Paused" : "متوقف مؤقتًا")
    }
    static func stale(_ s: DrListenState) -> String { s.english ? "May be out of date" : "قد لا تكون الحالة محدّثة" }
    static func spoken(_ s: DrListenState, stale: Bool) -> String { LiveSentence.join(s.spokenParts(stale: stale), english: s.english) }
}

@available(iOS 16.2, *)
struct DrListenLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DrLiveAttributes.self) { context in
            LiveFamily {
                DrLiveSmall(state: context.state, stale: context.isStale)
            } full: {
                DrLiveCard(state: context.state, stale: context.isStale)
            }
            .widgetURL(DrShared.url(screen: "listen"))
        } dynamicIsland: { context in
            let s = context.state
            let stale = context.isStale
            let listen = DrShared.url(screen: "listen")
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Link(destination: listen) { DrLiveGlyph(state: s, stale: stale).frame(width: 34, height: 34) }
                        .liveDirection(english: s.english)
                        .accessibilityLabel(Text(verbatim: DrLiveText.status(s)))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Link(destination: listen) {
                        DrLiveClock(state: s, stale: stale).font(.title3.weight(.bold)).foregroundStyle(.white)
                            .frame(maxWidth: 84, alignment: .trailing)
                    }
                    .liveDirection(english: s.english)
                    .accessibilityLabel(Text(verbatim: DrLiveText.spoken(s, stale: stale)))
                }
                DynamicIslandExpandedRegion(.center) {
                    Link(destination: listen) { DrLiveTitle(state: s, stale: stale, centered: true) }
                        .liveDirection(english: s.english)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        DrLiveBar(state: s, stale: stale).frame(height: 6)
                        if #available(iOS 17.0, *) { DrLiveButtons(state: s, stale: stale) }
                        else { Text(verbatim: DrLiveText.who(s) + " · " + DrLiveText.kind(s)).font(.caption).foregroundStyle(LiveInk.secondary).lineLimit(1) }
                    }
                    .liveTypeCap()
                    .liveDirection(english: s.english)
                }
            } compactLeading: {
                DrLiveGlyph(state: s, stale: stale, size: 12)
                    .accessibilityLabel(Text(verbatim: DrLiveText.status(s)))
            } compactTrailing: {
                DrLiveClock(state: s, stale: stale).font(.caption.weight(.semibold)).frame(maxWidth: 48)
                    .liveDirection(english: s.english)
                    .accessibilityLabel(Text(verbatim: DrLiveText.spoken(s, stale: stale)))
            } minimal: {
                DrLiveRing(state: s, stale: stale).frame(width: 22, height: 22)
                    .accessibilityLabel(Text(verbatim: DrLiveText.spoken(s, stale: stale)))
            }
            .keylineTint(LiveInk.ember)
            .widgetURL(listen)
        }
        .liveSmallFamily()
    }
}

/// «يُشغَّل الآن»: the clock counts down by itself while the sound runs and rests on the remaining time otherwise.
@available(iOS 16.2, *)
private struct DrLiveClock: View {
    let state: DrListenState
    var stale = false
    var body: some View {
        let now = Date()   // one reading of the clock: a range whose start has passed its end would trap
        Group {
            switch state.clockFace(stale: stale, now: now) {
            case .counting:
                Text(timerInterval: now...state.endDate, pauseTime: nil, countsDown: true, showsHours: state.duration >= 3600)
                    .multilineTextAlignment(.trailing)
            case .over:
                // The recording ran out and no newer news came (the app was force-quit): not a frozen «0:00».
                Image(systemName: "clock.badge.exclamationmark")
            case .resting(let left):
                Text(left)
            }
        }
        .liveNumeric()
    }
}

@available(iOS 16.2, *)
private struct DrLiveBar: View {
    let state: DrListenState
    var stale = false
    @Environment(\.isLuminanceReduced) private var dimmed
    var body: some View {
        Group {
            // Always-On: no moving bar (the system refreshes the screen about once a minute anyway).
            if state.ticking, !stale, !dimmed, state.endDate > Date() {
                ProgressView(timerInterval: state.originDate...state.endDate, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
            } else {
                ProgressView(value: state.fraction())
            }
        }
        .progressViewStyle(.linear)
        .tint(LiveDim.color(LiveInk.ember, dimmed || stale))
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}

/// A round progress mark for the minimal Dynamic Island (static ring; the playing state changes it when the app updates).
@available(iOS 16.2, *)
private struct DrLiveRing: View {
    let state: DrListenState
    var stale = false
    var body: some View {
        ZStack {
            Circle().stroke(LiveInk.track, lineWidth: 3)
            Circle().trim(from: 0, to: max(0.04, state.fraction())).stroke(LiveInk.ember, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
            DrLiveGlyph(state: state, stale: stale, size: 9)
        }
    }
}

@available(iOS 16.2, *)
private struct DrLiveGlyph: View {
    let state: DrListenState
    var stale = false
    var size: CGFloat = 15
    @Environment(\.isLuminanceReduced) private var dimmed
    var symbol: String { state.loading ? "hourglass" : state.playing ? "waveform" : "pause.fill" }
    var body: some View {
        ZStack {
            Circle().fill(Color.white.opacity(dimmed ? 0.06 : 0.12))
            Image(systemName: symbol).font(.system(size: size, weight: .bold)).foregroundStyle(LiveDim.color(LiveInk.ember, dimmed || stale))
        }
    }
}

/// The recording's title, and under it the chapter being heard when there is one.
@available(iOS 16.2, *)
private struct DrLiveTitle: View {
    let state: DrListenState
    var stale = false
    var centered = false
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        VStack(alignment: centered ? .center : .leading, spacing: 2) {
            Text(verbatim: state.title).font(centered ? .subheadline.weight(.semibold) : .headline).foregroundStyle(.white)
                .lineLimit(type.isAccessibilitySize ? 3 : 2).multilineTextAlignment(centered ? .center : .leading)
                .fixedSize(horizontal: false, vertical: true)
            if !state.chapter.isEmpty, !type.isAccessibilitySize {
                Text(verbatim: state.chapter).font(.caption).foregroundStyle(LiveInk.secondary).lineLimit(1)
            }
        }
        .liveTypeCap()
        .liveDirection(english: state.english)
    }
}

/// Play/pause, 15 seconds back and forward, and the next recording. A button runs in the app's own player; nothing is spoken.
@available(iOS 17.0, *)
private struct DrLiveButtons: View {
    let state: DrListenState
    var stale = false
    @Environment(\.isLuminanceReduced) private var dimmed
    @Environment(\.dynamicTypeSize) private var type

    private func label(_ symbol: String, _ words: String) -> some View {
        Image(systemName: symbol).font(.title3.weight(.semibold))
            .foregroundStyle(LiveDim.color(LiveInk.ember, dimmed || stale))
            .frame(maxWidth: .infinity, minHeight: 36)
            .contentShape(Rectangle())
            .accessibilityLabel(Text(verbatim: words))
    }

    var body: some View {
        let en = state.english
        HStack(spacing: 0) {
            if !type.isAccessibilitySize {
                Button(intent: DrLiveBackIntent()) { label("gobackward.15", en ? "Back 15 seconds" : "رجوع 15 ثانية") }
            }
            Button(intent: DrLivePlayPauseIntent()) {
                label(state.playing ? "pause.fill" : "play.fill", state.playing ? (en ? "Pause" : "إيقاف مؤقت") : (en ? "Play" : "تشغيل"))
            }
            if !type.isAccessibilitySize {
                Button(intent: DrLiveForwardIntent()) { label("goforward.15", en ? "Forward 15 seconds" : "تقدم 15 ثانية") }
                if state.hasNext {
                    Button(intent: DrLiveNextIntent()) { label("forward.end.fill", en ? "Next recording" : "الحلقة التالية") }
                }
            }
        }
        .buttonStyle(.plain)
        // Media buttons keep their order in both languages, like the player's own.
        .environment(\.layoutDirection, .leftToRight)
    }
}

@available(iOS 16.2, *)
private struct DrLiveCard: View {
    let state: DrListenState
    let stale: Bool
    @Environment(\.isLuminanceReduced) private var dimmed
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 12) {
                    DrLiveGlyph(state: state, stale: stale).frame(width: 36, height: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: stale ? DrLiveText.stale(state) : DrLiveText.status(state) + (type.isAccessibilitySize ? "" : " · " + DrLiveText.kind(state)))
                            .font(.caption.weight(.semibold)).foregroundStyle(LiveDim.color(LiveInk.ember, dimmed || stale)).lineLimit(1)
                        DrLiveTitle(state: state, stale: stale)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    DrLiveClock(state: state, stale: stale).font(.title3.weight(.bold)).foregroundStyle(.white)
                        .frame(minWidth: 52, alignment: .trailing)
                }
                DrLiveBar(state: state, stale: stale).frame(height: 6)
            }
            .liveSpoken(DrLiveText.spoken(state, stale: stale))
            if #available(iOS 17.0, *) { DrLiveButtons(state: state, stale: stale) }
        }
        .opacity(stale ? 0.7 : 1)
        .padding(16)
        .liveTypeCap()
        .liveDirection(english: state.english)
        .activityBackgroundTint(LiveDim.background(DrPalette.deep, dimmed))
        .activitySystemActionForegroundColor(LiveInk.ember)
    }
}

/// Apple Watch Smart Stack and CarPlay: the one thing that matters, designed for the small space (not the card made smaller).
@available(iOS 16.2, *)
private struct DrLiveSmall: View {
    let state: DrListenState
    let stale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                DrLiveGlyph(state: state, stale: stale, size: 12).frame(width: 24, height: 24)
                DrLiveClock(state: state, stale: stale).font(.headline.weight(.bold))
            }
            Text(verbatim: stale ? DrLiveText.stale(state) : state.title).font(.caption2).lineLimit(2)
        }
        .padding(8)
        .liveTypeCap()
        .liveDirection(english: state.english)
        .liveSpoken(DrLiveText.spoken(state, stale: stale))
    }
}
#endif
