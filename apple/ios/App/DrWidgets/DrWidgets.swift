import WidgetKit
import SwiftUI
import AppIntents
#if canImport(ActivityKit)
import ActivityKit
#endif

@main
struct DrWidgetsBundle: WidgetBundle {
    var body: some Widget {
        if #available(iOS 17.0, *) { DrQuickAccessWidget() }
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


// Home Screen reading of the app's existing, role-scoped briefing.
@available(iOS 17.0, *)
struct DrQuickAccessWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DrQuickAccess", provider: DrProvider()) { entry in
            QuickPanel(title: "د. أحمد", tint: Color(red: 0.2863, green: 0.2353, blue: 0.2039),
                first: ("المقالات", "book", DrShared.url(screen: "articles")),
                second: ("الاستماع", "headphones", DrShared.url(screen: "listen")), reading: reading(entry), symbol: "book")
        }
        .configurationDisplayName("د. أحمد · نظرة موجزة")
        .description("نظرة على المعلومات المتاحة في التطبيق.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }

    private func reading(_ entry: DrEntry) -> QuickReading? {
        guard let b = entry.briefing, let item = entry.item else { return nil }
        return QuickReading(headline: item.title, detail: item.category, metrics: [],
            url: DrShared.url(article: item.id), date: b.updatedAt)
    }
}

@available(iOS 17.0, *)
private struct QuickReading {
    var headline: String
    var detail: String
    var metrics: [(String, Int)]
    var url: URL
    var date: Date?
    var english = false
    var progress: Double? = nil
}

@available(iOS 17.0, *)
private struct QuickPanel: View {
    let title: String
    let tint: Color
    let first: (String, String, URL)
    let second: (String, String, URL)
    let reading: QuickReading?
    let symbol: String
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if family == .systemSmall {
                VStack(alignment: .leading, spacing: 8) {
                    Label(title, systemImage: symbol).font(.caption.weight(.semibold))
                    Spacer(minLength: 0)
                    Text(reading?.headline ?? first.0)
                        .font(.headline.weight(.semibold)).lineLimit(4)
                    if let detail = reading?.detail, !detail.isEmpty {
                        Text(detail).font(.caption).lineLimit(1).foregroundStyle(.white.opacity(0.8))
                    }
                }
            } else {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                Image(systemName: symbol).font(.caption.weight(.semibold))
                    .padding(6).background(.white.opacity(0.17), in: Circle())
                Text(title).font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
                if let date = reading?.date {
                    Text(date, style: .relative).font(.caption2).foregroundStyle(.white.opacity(0.8))
                }
            }
            if let reading {
                Link(destination: reading.url) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(reading.headline).font(.headline.weight(.semibold)).lineLimit(family == .systemLarge ? 4 : 2)
                        if !reading.detail.isEmpty {
                            Text(reading.detail).font(.caption).foregroundStyle(.white.opacity(0.84)).lineLimit(2)
                        }
                        if let progress = reading.progress {
                            ProgressView(value: progress).tint(.white)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.privacySensitive(false)
                if !reading.metrics.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(Array(reading.metrics.prefix(2).enumerated()), id: \.offset) { _, metric in
                            HStack(spacing: 5) {
                                Text("\(metric.1)").font(.subheadline.monospacedDigit().weight(.bold))
                                Text(metric.0).font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(.white.opacity(0.15), in: RoundedRectangle(cornerRadius: 9))
                        }
                    }.privacySensitive(false)
                }
            }
            if family == .systemLarge || reading == nil {
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    shortcut(first)
                    shortcut(second)
                }
            }
        }
            }
        }
        .widgetURL(reading?.url ?? first.2)
        .foregroundStyle(.white)
        .environment(\.layoutDirection, reading?.english == true ? .leftToRight : .rightToLeft)
        .containerBackground(for: .widget) {
            ZStack(alignment: .topTrailing) {
                LinearGradient(colors: [tint, tint.opacity(0.85), Color(white: 0.09)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle().stroke(.white.opacity(0.08), lineWidth: 20).frame(width: 120, height: 120).offset(x: 35, y: -65)
            }.clipped()
        }
    }

    private func shortcut(_ item: (String, String, URL)) -> some View {
        Link(destination: item.2) {
            HStack(spacing: 6) {
                Image(systemName: item.1).font(.caption.weight(.semibold))
                Text(item.0).font(.caption.weight(.semibold)).lineLimit(2)
                Spacer(minLength: 0)
            }.padding(9).frame(maxWidth: .infinity, alignment: .leading)
                .background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 11))
        }
    }
}
