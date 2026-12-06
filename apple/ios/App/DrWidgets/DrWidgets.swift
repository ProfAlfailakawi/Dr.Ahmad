import WidgetKit
import SwiftUI

@main
struct DrWidgetsBundle: WidgetBundle {
    var body: some Widget { DrTodayWidget() }
}

// MARK: - Timeline

struct DrEntry: TimelineEntry {
    let date: Date
    let briefing: DrBriefing?
}

struct DrProvider: TimelineProvider {
    func placeholder(in context: Context) -> DrEntry { DrEntry(date: Date(), briefing: .sample) }
    func getSnapshot(in context: Context, completion: @escaping (DrEntry) -> Void) {
        completion(DrEntry(date: Date(), briefing: DrShared.readBriefing() ?? (context.isPreview ? .sample : nil)))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<DrEntry>) -> Void) {
        let now = Date()
        let stored = DrShared.readBriefing()
        // One entry now and one at each of the next Kuwait midnights, so «مقال اليوم» moves on by itself.
        var dates = [now]
        var t = now
        for _ in 0..<6 { t = DrBriefing.nextMidnight(after: t); dates.append(t.addingTimeInterval(1)) }
        completion(Timeline(entries: dates.map { DrEntry(date: $0, briefing: stored) }, policy: .after(dates.last ?? now.addingTimeInterval(86_400))))
    }
}

// MARK: - Widget

struct DrTodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DrToday", provider: DrProvider()) { entry in
            DrTodayView(entry: entry)
                .widgetURL(entry.briefing?.featured(now: entry.date).map { DrShared.url(article: $0.id) } ?? DrShared.url(screen: "articles"))
        }
        .configurationDisplayName("مقال اليوم")
        .description("مقال من مقالات د. أحمد الفيلكاوي، يتجدد كل يوم.")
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
        let item = entry.briefing?.featured(now: entry.date)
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
                    if !item.category.isEmpty { Text(item.category).font(.caption2.weight(.semibold)).foregroundStyle(DrPalette.sky) }
                    if !item.date.isEmpty && family != .systemSmall { Text(item.date).font(.caption2).foregroundStyle(.white.opacity(0.7)) }
                }
            } else {
                Text("افتح التطبيق لتحميل المقالات").font(.subheadline).foregroundStyle(.white.opacity(0.85))
                Spacer(minLength: 0)
            }
        }
    }
}
