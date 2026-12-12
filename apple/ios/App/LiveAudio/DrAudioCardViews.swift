import SwiftUI

// MARK: - The listening card's pictures (SwiftUI only: no ActivityKit, no WidgetKit, so the Mac renders them for the gallery)
//
// The widget extension puts these inside its regions; the screenshot gallery draws the same views on the Mac. They follow the
// kit's rules: one hero (the time left, which the SYSTEM counts: a Live Activity cannot redraw itself, so a number baked into
// text would be old a second later), the compact island is an icon and one value with no words, Latin digits, text grows only
// to the first accessibility size, and nothing here makes a sound or carries a logo. The one thing the kit's `LivePatternView`
// cannot do is a ticking hero (its hero is a plain string); this card keeps the kit's layout, theme, tones, controls and
// priority chip and swaps only that, so a playing card never shows a frozen number.

/// The app's own colours (the site's ember on its deep ground), from `DrPalette` and the ember the card already used.
enum DrAudioStyle {
    static let ember = Color(red: DrAudioIdentity.ember.r, green: DrAudioIdentity.ember.g, blue: DrAudioIdentity.ember.b)
    static let sky = Color(red: DrAudioIdentity.sky.r, green: DrAudioIdentity.sky.g, blue: DrAudioIdentity.sky.b)
    static let track = Color.white.opacity(0.22)
    static let secondary = Color.white.opacity(0.80)

    /// The kit's theme for this app: the ember, a waveform, the audio shape. `warm` and `hot` are the ember too (a recording has no urgency).
    static func theme(kind: String = "listen") -> LiveTheme {
        LiveTheme(accent: ember, symbol: DrAudioKind(rawValue: kind)?.symbol ?? "waveform", progress: .audioWave,
                  warm: ember, hot: ember, done: sky)
    }

    /// Tinted and clear looks (Phase 10, best effort): the system draws everything in one colour, so the ember becomes the plain text
    /// colour and the state is carried by the glyph, the words and the shape, never by colour alone. Full colour is untouched.
    static func styled(_ c: Color, _ style: LiveRenderStyle) -> Color { style.color(c) }

    static func tint(_ s: DrListenState, stale: Bool, dimmed: Bool) -> Color {
        let base = s.isFinished || (!s.ticking && s.duration - s.position < 1) ? sky : ember
        return dimmed || stale ? base.opacity(0.65) : base
    }

    /// The glyph that says what the card is doing: waiting, playing (the kind's symbol), paused, finished.
    static func symbol(_ s: DrListenState) -> String {
        if s.isFinished || (!s.ticking && s.duration - s.position < 1) { return "checkmark" }
        if s.loading { return "hourglass" }
        if !s.playing { return "pause.fill" }
        return DrAudioKind(rawValue: s.kind)?.symbol ?? "waveform"
    }
}

/// The hero: the time left. `driven` is true inside a real Live Activity (the system counts), false in the gallery (a still frame).
struct DrAudioClock: View {
    let state: DrListenState
    var stale = false
    var driven = true
    var now = Date()

    var body: some View {
        Group {
            switch state.clockFace(stale: stale, now: now) {
            case .counting:
                if driven {
                    Text(timerInterval: now...state.endDate, pauseTime: nil, countsDown: true, showsHours: state.duration >= 3600)
                        .multilineTextAlignment(.trailing)
                } else {
                    Text(verbatim: DrListenState.clock(max(0, state.endDate.timeIntervalSince(now))))
                }
            case .over:
                // The recording ran out and no newer news came (the app was force-quit): not a frozen «0:00».
                Image(systemName: "clock.badge.exclamationmark")
            case .resting(let left):
                Text(verbatim: left)
            case .finished:
                Text(verbatim: state.english ? "Finished" : "انتهى")
            }
        }
        .lineLimit(1).minimumScaleFactor(0.5)
        .monospacedDigit().contentTransition(.numericText())
    }
}

/// The progress shape: the system moves it while the sound runs; a resting card shows where it stopped. Never a bar that looks live and is not.
struct DrAudioBar: View {
    let state: DrListenState
    var stale = false
    var driven = true
    var now = Date()
    var dimmed = false
    @Environment(\.liveRenderStyle) private var style

    var body: some View {
        Group {
            if driven, state.ticking, !stale, !dimmed, state.endDate > now, state.originDate < state.endDate {
                ProgressView(timerInterval: state.originDate...state.endDate, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                    .progressViewStyle(.linear)
                    .tint(DrAudioStyle.styled(DrAudioStyle.tint(state, stale: stale, dimmed: dimmed), style))
            } else {
                // The kit's gauge draws a still capsule: the part heard is coloured.
                LiveDrainGauge(fraction: state.isFinished ? 1 : state.fraction(at: now),
                               color: DrAudioStyle.styled(DrAudioStyle.tint(state, stale: stale, dimmed: dimmed), style), track: DrAudioStyle.track, rtl: false)
            }
        }
        .frame(height: 6)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}

/// The round mark at the card's leading edge: the state's glyph on a soft disc.
struct DrAudioGlyph: View {
    let state: DrListenState
    var stale = false
    var dimmed = false
    var size: CGFloat = 15
    /// A season's touch (Ramadan): tints the disc only. The compact and minimal islands never pass one.
    var season: LiveSeasonVisual? = nil
    @Environment(\.liveRenderStyle) private var style

    var body: some View {
        ZStack {
            Circle().fill(disc)
            Image(systemName: DrAudioStyle.symbol(state)).font(.system(size: size, weight: .bold))
                .foregroundStyle(DrAudioStyle.styled(DrAudioStyle.tint(state, stale: stale, dimmed: dimmed), style))
        }
    }

    /// The card is always on its deep ground, so the season's dark-surface colour is the one that fits.
    private var disc: Color {
        if let season, style.isFullColor { return season.dark.color.opacity(dimmed ? 0.12 : 0.28) }
        return Color.white.opacity(dimmed ? 0.06 : 0.12)
    }
}

/// The season's one small symbol (the moon in Ramadan). A mark, not a word: hidden from the screen reader, never in the compact or
/// minimal island, and it adds no second hero. In the tinted and clear looks it takes the secondary colour (no saturated fill).
struct DrAudioSeasonMark: View {
    let season: LiveSeasonVisual
    var dimmed = false
    var size: CGFloat = 12
    @Environment(\.liveRenderStyle) private var style

    var body: some View {
        Image(systemName: season.symbol).font(.system(size: size, weight: .semibold))
            .foregroundStyle(style.isFullColor ? season.dark.color.opacity(dimmed ? 0.65 : 1) : DrAudioStyle.secondary)
            .accessibilityHidden(true)
    }
}

/// «و1 غيرها»: the chip of the priority engine (one card per person; the others are only this number).
struct DrAudioChip: View {
    let text: String
    var color: Color = DrAudioStyle.ember
    @Environment(\.liveRenderStyle) private var style
    var body: some View {
        let c = DrAudioStyle.styled(color, style)
        Text(verbatim: text).font(.caption2.weight(.semibold)).foregroundStyle(c).lineLimit(1)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(c.opacity(0.16)))
    }
}

/// The small line under the title: the sleep timer (counted by the system), or what the radio plays next and when.
struct DrAudioFootnote: View {
    let state: DrListenState
    var stale = false
    var driven = true
    var now = Date()

    private var sleepAt: Date? { state.sleepAt.flatMap { $0.timeIntervalSince(now) >= 1 ? $0 : nil } }

    var body: some View {
        if state.sleepAtEnd, !state.isFinished {
            line("moon.zzz.fill", Text(verbatim: state.english ? "Sleep at the end" : "نوم عند نهاية المقطع"))
        } else if let at = sleepAt, !state.isFinished {
            line("moon.zzz.fill", HStack(spacing: 4) {
                Text(verbatim: state.english ? "Sleep in" : "نوم بعد")
                if driven { Text(timerInterval: now...at, pauseTime: nil, countsDown: true, showsHours: false).monospacedDigit() }
                else { Text(verbatim: DrListenState.clock(at.timeIntervalSince(now))).monospacedDigit() }
            })
        } else if state.kind == "radio", !state.nextTitle.isEmpty, let at = state.nextAt, at.timeIntervalSince(now) > -60, !stale {
            line("forward.end", HStack(spacing: 4) {
                Text(verbatim: (state.english ? "Next: " : "بعدها: ") + state.nextTitle).lineLimit(1)
                if driven { Text(at, style: .time).monospacedDigit() }
                else { Text(verbatim: DrAudioFootnote.still(at, english: state.english)).monospacedDigit() }
            })
        } else if !state.chapter.isEmpty, !state.isFinished, state.kind != "radio" {
            line("list.bullet", Text(verbatim: state.chapter))
        }
    }

    private func line<Content: View>(_ symbol: String, _ content: Content) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.caption2)
            content.font(.caption2).lineLimit(1)
        }
        .foregroundStyle(stale ? DrAudioStyle.secondary.opacity(0.6) : DrAudioStyle.secondary)
    }

    /// A still time of day for the gallery (Latin digits), as the system's `.time` style would show.
    static func still(_ date: Date, english: Bool) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: english ? "en_US_POSIX" : "ar_KW@numbers=latn")
        f.timeStyle = .short; f.dateStyle = .none
        return f.string(from: date)
    }
}

/// The transport row: the controls the state offers, in tape-deck order in both languages. The app makes each button (its own
/// intent); the kit draws the glyph. A control that cannot work now is not drawn.
struct DrAudioControlRow<Control: View>: View {
    let state: DrListenState
    var stale = false
    var dimmed = false
    var compact = false
    let control: (LiveAudioControl) -> Control

    var body: some View {
        let all = DrAudioCard.controls(state)
        // At the accessibility sizes only the main button stays (the card is 160 points tall at most).
        let shown = compact ? all.filter { $0 == .playPause } : all
        HStack(spacing: 0) {
            ForEach(shown, id: \.self) { c in control(c) }
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// One control's picture (the kit's glyph), a full-width tap target, with its words for the screen reader.
struct DrAudioControlGlyph: View {
    let control: LiveAudioControl
    let state: DrListenState
    var stale = false
    var dimmed = false
    @Environment(\.liveRenderStyle) private var style

    private var words: String {
        let en = state.english
        switch control {
        case .back15: return en ? "Back 15 seconds" : "رجوع 15 ثانية"
        case .forward15: return en ? "Forward 15 seconds" : "تقدم 15 ثانية"
        case .next: return en ? "Next recording" : "الحلقة التالية"
        case .sleep: return en ? "Sleep timer" : "مؤقت النوم"
        case .playPause:
            return state.playing ? (state.kind == "radio" ? (en ? "Stop" : "إيقاف") : (en ? "Pause" : "إيقاف مؤقت")) : (en ? "Play" : "تشغيل")
        }
    }

    var body: some View {
        let on = control != .sleep || state.sleepAt != nil || state.sleepAtEnd
        LiveAudioGlyph(control: control, isPlaying: state.playing,
                       color: DrAudioStyle.styled(DrAudioStyle.tint(state, stale: stale, dimmed: dimmed), style), enabled: on)
            .frame(maxWidth: .infinity, minHeight: 36)
            .contentShape(Rectangle())
            .accessibilityLabel(Text(verbatim: words))
    }
}

/// On a stand the text is one size up (an environment size, never a fixed point size); everywhere else it follows the person's size.
private struct DrStandSize: ViewModifier {
    let stand: Bool
    func body(content: Content) -> some View {
        if stand { content.environment(\.dynamicTypeSize, .accessibility1) } else { content }
    }
}

// MARK: - The card on the Lock Screen, in the expanded island, on the Always-On display and (scaled) on a stand

struct DrAudioCardBody<Control: View>: View {
    let state: DrListenState
    var stale = false
    var surface: LiveSurface = .lockScreen
    var driven = true
    var now = Date()
    /// The sentence a screen reader says for the information part of the card (the buttons stay separate, each with its own words).
    var spoken: String? = nil
    /// Ramadan's touch (`DrAudioPhase10.season`), or nil. Passed in so the card stays a pure function of its inputs (and the gallery can pin it).
    var season: LiveSeasonVisual? = nil
    let control: (LiveAudioControl) -> Control

    @Environment(\.liveRenderStyle) private var style
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.isLuminanceReduced) private var luminanceReduced
    @ScaledMetric(relativeTo: .title) private var hero: CGFloat = 28

    private var dimmed: Bool { surface == .alwaysOn || luminanceReduced }
    private var scale: CGFloat { surface == .stand ? 1.5 : 1 }
    /// A phone-sized region at a large text size shows only the essentials; a stand has room for everything even at its larger text.
    private var essentialsOnly: Bool { type.isAccessibilitySize && surface != .stand }
    private var tint: Color { DrAudioStyle.styled(DrAudioStyle.tint(state, stale: stale, dimmed: dimmed), style) }

    var body: some View {
        ViewThatFits(in: .vertical) {
            card(titleLines: 2, footnote: true)
            card(titleLines: 1, footnote: true)
            card(titleLines: 1, footnote: false)
        }
        .frame(maxHeight: surface == .stand ? nil : 160)
        // On a stand the card is read from a distance: the same text, one size up (never a fixed point size).
        .modifier(DrStandSize(stand: surface == .stand))
        .opacity(stale ? 0.7 : 1)
    }

    private func card(titleLines: Int, footnote: Bool) -> some View {
        let big = essentialsOnly
        let info = VStack(alignment: .leading, spacing: 8 * scale) {
            HStack(alignment: .center, spacing: 12 * scale) {
                DrAudioGlyph(state: state, stale: stale, dimmed: dimmed, size: 15 * scale, season: season)
                    .frame(width: 36 * scale, height: 36 * scale)
                VStack(alignment: .leading, spacing: 2 * scale) {
                    // One hero only: a finished card says «انتهى» once (the number's place), so the line above it names the kind.
                    Text(verbatim: stale ? (state.english ? "May be out of date" : "قد لا تكون الحالة محدّثة")
                         : state.isFinished ? state.kindWord : state.statusWord + (big ? "" : " · " + state.kindWord))
                        .font(.caption.weight(.semibold)).foregroundStyle(tint).lineLimit(1)
                    Text(verbatim: state.title).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                        .lineLimit(big ? 3 : titleLines).multilineTextAlignment(.leading)
                    if footnote, !big {
                        DrAudioFootnote(state: state, stale: stale, driven: driven, now: now)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .trailing, spacing: 4 * scale) {
                    DrAudioClock(state: state, stale: stale, driven: driven, now: now)
                        .font(.system(size: hero, weight: .bold, design: .rounded)).foregroundStyle(heroColor)
                        .frame(minWidth: 52 * scale, alignment: .trailing)
                    if !state.chip.isEmpty || season != nil {
                        HStack(spacing: 4 * scale) {
                            if let season { DrAudioSeasonMark(season: season, dimmed: dimmed, size: 12 * scale) }
                            if !state.chip.isEmpty { DrAudioChip(text: state.chip, color: tint) }
                        }
                    }
                }
            }
            DrAudioBar(state: state, stale: stale, driven: driven, now: now, dimmed: dimmed)
        }
        return VStack(alignment: .leading, spacing: 8 * scale) {
            if let spoken {
                info.accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: spoken))
            } else {
                info
            }
            DrAudioControlRow(state: state, stale: stale, dimmed: dimmed, compact: essentialsOnly, control: control)
        }
        .padding(16 * scale)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var heroColor: Color {
        dimmed || stale ? Color.white.opacity(0.65) : (state.isFinished ? DrAudioStyle.sky : Color.white)
    }
}

// MARK: - The small family (Apple Watch Smart Stack, CarPlay): the one thing that matters, designed for the space

struct DrAudioSmall: View {
    let state: DrListenState
    var stale = false
    var driven = true
    var now = Date()
    var season: LiveSeasonVisual? = nil
    @Environment(\.isLuminanceReduced) private var luminanceReduced

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                DrAudioGlyph(state: state, stale: stale, dimmed: luminanceReduced, size: 12, season: season).frame(width: 24, height: 24)
                DrAudioClock(state: state, stale: stale, driven: driven, now: now).font(.headline.weight(.bold)).foregroundStyle(.white)
            }
            Text(verbatim: stale ? (state.english ? "May be out of date" : "قد لا تكون الحالة محدّثة") : state.title)
                .font(.caption2).foregroundStyle(.white).lineLimit(2)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - The island: compact (an icon and one value, no words) and minimal

struct DrAudioCompactLeading: View {
    let state: DrListenState
    var stale = false
    var body: some View { DrAudioGlyph(state: state, stale: stale, size: 12) }
}

struct DrAudioCompactTrailing: View {
    let state: DrListenState
    var stale = false
    var driven = true
    var now = Date()
    var body: some View {
        // The compact island is an icon and one value, never a word: a finished card is the leading checkmark and an empty side.
        if state.isFinished || state.clockFace(stale: stale, now: now) == .finished {
            EmptyView()
        } else {
            DrAudioClock(state: state, stale: stale, driven: driven, now: now)
                .font(.caption.weight(.semibold)).foregroundStyle(.white).frame(maxWidth: 48)
        }
    }
}

/// The minimal island (two activities share it): a ring that rests at where the recording is, with the state's glyph in it.
struct DrAudioMinimal: View {
    let state: DrListenState
    var stale = false
    var now = Date()
    @Environment(\.liveRenderStyle) private var style
    var body: some View {
        ZStack {
            Circle().stroke(DrAudioStyle.track, lineWidth: 3)
            Circle().trim(from: 0, to: max(0.04, state.isFinished ? 1 : state.fraction(at: now)))
                .stroke(DrAudioStyle.styled(DrAudioStyle.tint(state, stale: stale, dimmed: false), style), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
            DrAudioGlyph(state: state, stale: stale, size: 9)
        }
    }
}
