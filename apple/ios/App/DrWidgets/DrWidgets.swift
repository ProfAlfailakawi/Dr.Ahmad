import WidgetKit
import SwiftUI
import AppIntents
#if canImport(ActivityKit)
import ActivityKit
#endif

@main
struct DrWidgetsBundle: WidgetBundle {
    var body: some Widget {
        DrTodayWidget()
        if #available(iOS 16.2, *) { DrListenLiveActivity() }
        if #available(iOS 18.0, *) { DrReadLaterControl() }
    }
}

// MARK: - Timeline

struct DrEntry: TimelineEntry {
    let date: Date
    let briefing: DrBriefing?
    /// Places past the day's article the person moved with «مقال آخر» (0 on a new day).
    var step: Int = 0

    var item: DrBriefing.Item? { briefing?.featured(now: date, step: step) }
}

struct DrProvider: TimelineProvider {
    func placeholder(in context: Context) -> DrEntry { DrEntry(date: Date(), briefing: .sample) }
    func getSnapshot(in context: Context, completion: @escaping (DrEntry) -> Void) {
        let now = Date()
        completion(DrEntry(date: now, briefing: DrShared.readBriefing() ?? (context.isPreview ? .sample : nil),
                           step: DrWidgetBrowse.step(DrWidgetBrowse.load(), now: now)))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<DrEntry>) -> Void) {
        let now = Date()
        let stored = DrShared.readBriefing()
        let browse = DrWidgetBrowse.load()
        // One entry now and one at each of the next Kuwait midnights, so «مقال اليوم» moves on by itself.
        var dates = [now]
        var t = now
        for _ in 0..<6 { t = DrBriefing.nextMidnight(after: t); dates.append(t.addingTimeInterval(1)) }
        completion(Timeline(entries: dates.map { DrEntry(date: $0, briefing: stored, step: DrWidgetBrowse.step(browse, now: $0)) }, policy: .after(dates.last ?? now.addingTimeInterval(86_400))))
    }
}

// MARK: - Widget

struct DrTodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DrToday", provider: DrProvider()) { entry in
            DrTodayView(entry: entry)
                .widgetURL(entry.item.map { DrShared.url(article: $0.id) } ?? DrShared.url(screen: "articles"))
        }
        .configurationDisplayName("مقال اليوم")
        .description("مقال من مقالات د. أحمد الفيلكاوي، يتجدد كل يوم. «مقال آخر» يعرض غيره من أحدث المقالات.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

private extension View {
    /// iOS 17+: خلفية الودجت عبر containerBackground (المطلوبة وإلا تظهر «Please adopt containerBackground API»).
    /// أحجام شاشة القفل تأخذ خلفية شفافة (النظام يرسم الخلفية). iOS 16: خلفية عادية للأحجام الرئيسية فقط.
    @ViewBuilder func fieldBackground(_ family: WidgetFamily) -> some View {
        let isAccessory = family == .accessoryRectangular || family == .accessoryInline || family == .accessoryCircular
        if #available(iOS 17.0, *) {
            if isAccessory { self.containerBackground(for: .widget) { Color.clear } }
            else { self.containerBackground(for: .widget) { DrPalette.field } }
        } else {
            if isAccessory { self } else { self.background(DrPalette.field) }
        }
    }
}

struct DrTodayView: View {
    let entry: DrEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let item = entry.item
        Group {
            switch family {
            case .accessoryInline:
                Text(item.map { "مقال اليوم: " + $0.title } ?? "د. أحمد الفيلكاوي")
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 2) {
                    Text("مقال اليوم").font(.caption2).widgetAccentable()
                    Text(item?.title ?? "افتح التطبيق لتحميل المقالات").font(.headline).lineLimit(3)
                }.frame(maxWidth: .infinity, alignment: .leading)
            case .systemMedium:
                HStack(alignment: .top, spacing: 14) {
                    today(item).frame(maxWidth: .infinity, alignment: .leading)
                    if let more = entry.briefing?.latest.filter({ $0.id != item?.id }).prefix(2), !more.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("الأحدث").font(.caption2.weight(.semibold)).foregroundStyle(DrPalette.sky)
                            ForEach(Array(more)) { m in
                                Link(destination: DrShared.url(article: m.id)) {
                                    Text(m.title).font(.footnote).foregroundStyle(.white.opacity(0.92)).lineLimit(2).multilineTextAlignment(.leading)
                                }
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            default:
                today(item)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .fieldBackground(family)
    }

    private func today(_ item: DrBriefing.Item?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("مقال اليوم").font(.caption.weight(.semibold)).foregroundStyle(DrPalette.sky)
            if let item {
                Text(item.title).font(.headline).foregroundStyle(.white).lineLimit(family == .systemSmall ? 4 : 3).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    if !item.category.isEmpty { Text(item.category).font(.caption2.weight(.semibold)).foregroundStyle(DrPalette.sky).lineLimit(1) }
                    if !item.date.isEmpty && family != .systemSmall { Text(item.date).font(.caption2).foregroundStyle(.white.opacity(0.7)).lineLimit(1) }
                    Spacer(minLength: 0)
                    if (entry.briefing?.pool.count ?? 0) > 1 { DrNextButton() }
                }
            } else {
                Text("افتح التطبيق لتحميل المقالات").font(.subheadline).foregroundStyle(.white.opacity(0.85))
                Spacer(minLength: 0)
            }
        }
    }
}

/// «مقال آخر»: moves the widget to another of the newest articles, right on the Home Screen (iOS 17+).
/// It only changes which title this widget shows; the app is not opened and nothing is fetched.
private struct DrNextButton: View {
    var body: some View {
        if #available(iOS 17.0, *) {
            Button(intent: DrWidgetNextIntent()) {
                Image(systemName: "chevron.forward")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Color.white.opacity(0.18)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("مقال آخر")
        }
    }
}

@available(iOS 17.0, *)
struct DrWidgetNextIntent: AppIntent {
    static var title: LocalizedStringResource = "مقال آخر في الودجت"
    static var description = IntentDescription("يعرض في ودجت «مقال اليوم» مقالاً آخر من أحدث المقالات.")
    /// A button of the widget, not an action for Shortcuts.
    static var isDiscoverable = false

    func perform() async throws -> some IntentResult {
        let count = DrShared.readBriefing()?.pool.count ?? 0
        DrWidgetBrowse.save(DrWidgetBrowse.next(DrWidgetBrowse.load(), count: count))
        return .result()
    }
}

// MARK: - Live Activity: the recording that is playing now

#if canImport(ActivityKit)
/// Contrast: text is white on the deep blue ground (>= 9:1); the ember accent is lifted to a light tone on that dark ground
/// (>= 4.5:1), and the card never follows the light appearance, so the pair is the same in both. Digits are Latin by construction.
private enum LiveInk {
    static let ember = Color(red: 0.84, green: 0.72, blue: 0.56)   // #D6B78F, the site's ember on dark
    static let track = Color.white.opacity(0.22)
    static let secondary = Color.white.opacity(0.80)
}

@available(iOS 16.2, *)
struct DrListenLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DrLiveAttributes.self) { context in
            DrLiveCard(state: context.state)
                .padding(16)
                .activityBackgroundTint(DrPalette.deep)
                .activitySystemActionForegroundColor(LiveInk.ember)
                .widgetURL(DrShared.url(screen: "listen"))
        } dynamicIsland: { context in
            let s = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    DrLiveGlyph(state: s).frame(width: 34, height: 34)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    DrLiveClock(state: s).font(.title3.weight(.bold).monospacedDigit()).foregroundStyle(.white)
                        .frame(maxWidth: 84, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(s.title).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(2).multilineTextAlignment(.center)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        DrLiveBar(state: s).frame(height: 6)
                        Text(DrLiveText.subtitle(s)).font(.caption).foregroundStyle(LiveInk.secondary)
                    }
                }
            } compactLeading: {
                Image(systemName: s.playing ? "waveform" : "pause.fill").foregroundStyle(LiveInk.ember)
            } compactTrailing: {
                DrLiveClock(state: s).font(.caption.weight(.semibold).monospacedDigit()).frame(maxWidth: 48)
            } minimal: {
                DrLiveRing(state: s).frame(width: 22, height: 22)
            }
            .keylineTint(LiveInk.ember)
            .widgetURL(DrShared.url(screen: "listen"))
        }
    }
}

private extension View {
    /// The system's clock follows the device's numerals; the site uses Latin digits everywhere, so the card does too.
    func latinDigits() -> some View { environment(\.locale, Locale(identifier: "en_US_POSIX")) }
}

private enum DrLiveText {
    static func subtitle(_ s: DrListenState) -> String {
        let who = s.english ? "Dr. Ahmad Al-Failakawi" : "د. أحمد الفيلكاوي"
        let kind = s.kuwaiti ? (s.english ? "Kuwaiti dialect" : "كويتي") : (s.english ? "Standard Arabic" : "العربية الفصحى")
        return who + " · " + kind
    }
}

/// «يُشغَّل الآن»: the clock counts down by itself while playing and rests on the remaining time when paused.
@available(iOS 16.2, *)
private struct DrLiveClock: View {
    let state: DrListenState
    var body: some View {
        let now = Date()   // one reading of the clock: a range whose start has passed its end would trap
        if state.playing, state.endDate > now {
            Text(timerInterval: now...state.endDate, pauseTime: nil, countsDown: true, showsHours: state.duration >= 3600)
                .monospacedDigit().multilineTextAlignment(.trailing).latinDigits()
        } else {
            Text(DrListenState.clock(max(0, state.duration - state.position))).monospacedDigit()
        }
    }
}

@available(iOS 16.2, *)
private struct DrLiveBar: View {
    let state: DrListenState
    var body: some View {
        Group {
            if state.playing, state.endDate > Date() {
                ProgressView(timerInterval: state.originDate...state.endDate, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
            } else {
                ProgressView(value: state.fraction())
            }
        }
        .progressViewStyle(.linear)
        .tint(LiveInk.ember)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}

/// A round progress mark for the minimal Dynamic Island (static ring; the playing state changes it when the app updates).
@available(iOS 16.2, *)
private struct DrLiveRing: View {
    let state: DrListenState
    var body: some View {
        ZStack {
            Circle().stroke(LiveInk.track, lineWidth: 3)
            Circle().trim(from: 0, to: max(0.04, state.fraction())).stroke(LiveInk.ember, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
            Image(systemName: state.playing ? "waveform" : "pause.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(LiveInk.ember)
        }
    }
}

@available(iOS 16.2, *)
private struct DrLiveGlyph: View {
    let state: DrListenState
    var body: some View {
        ZStack {
            Circle().fill(Color.white.opacity(0.12))
            Image(systemName: state.playing ? "waveform" : "pause.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(LiveInk.ember)
        }
    }
}

@available(iOS 16.2, *)
private struct DrLiveCard: View {
    let state: DrListenState
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                DrLiveGlyph(state: state).frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text(state.english ? (state.playing ? "Now playing" : "Paused") : (state.playing ? "يُشغَّل الآن" : "متوقف مؤقتًا"))
                        .font(.caption.weight(.semibold)).foregroundStyle(LiveInk.ember)
                    Text(state.title).font(.headline).foregroundStyle(.white).lineLimit(type.isAccessibilitySize ? 4 : 2)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                DrLiveClock(state: state).font(.title3.weight(.bold).monospacedDigit()).foregroundStyle(.white)
                    .frame(minWidth: 52, alignment: .trailing)
            }
            DrLiveBar(state: state).frame(height: 6)
            Text(DrLiveText.subtitle(state)).font(.caption).foregroundStyle(LiveInk.secondary).lineLimit(1)
        }
        .environment(\.layoutDirection, state.english ? .leftToRight : .rightToLeft)
    }
}
#endif
