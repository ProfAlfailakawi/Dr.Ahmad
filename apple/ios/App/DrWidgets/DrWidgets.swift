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
        if #available(iOS 17.0, *) {
            DrQuickAccessWidget()
            DrCategoryWidget()
        }
        if #available(iOS 16.2, *) { DrListenLiveActivity() }
        if #available(iOS 18.0, *) { DrReadLaterControl() }
    }
}

// MARK: - The public file

/// Fetches `/widget/feed.json` and keeps the last good copy in the extension's own defaults. A failure keeps what
/// is there. Nothing about the person is sent: a plain GET of a static file.
enum DrShelfSource {
    private static let dataKey = "dr.widget.feed", dateKey = "dr.widget.feed.at"

    /// What is on hand without the network: the same merge the timeline shows.
    static func cached() -> DrShelf {
        let d = UserDefaults.standard
        return DrShelf.merge(app: DrShared.readBriefing(), feed: d.data(forKey: dataKey).flatMap(DrWidgetFeed.decode),
                             fetchedAt: d.object(forKey: dateKey) as? Date)
    }

    static func load() async -> DrShelf {
        let d = UserDefaults.standard
        var at = d.object(forKey: dateKey) as? Date
        var feed = d.data(forKey: dataKey).flatMap(DrWidgetFeed.decode)
        // The widgets share the copy: one request in six hours, however many are on the screen.
        if feed == nil || at.map({ Date().timeIntervalSince($0) > 6 * 3600 }) ?? true, let url = URL(string: DrWidgetFeed.path) {
            var request = URLRequest(url: url, timeoutInterval: 10)
            request.httpShouldHandleCookies = false
            if let (data, response) = try? await URLSession.shared.data(for: request),
               (response as? HTTPURLResponse)?.statusCode == 200, let fresh = DrWidgetFeed.decode(data) {
                feed = fresh; at = Date()
                d.set(data, forKey: dataKey); d.set(at, forKey: dateKey)
            }
        }
        return DrShelf.merge(app: DrShared.readBriefing(), feed: feed, fetchedAt: at)
    }

    static let sample = DrShelf(briefing: .sample, feed: DrWidgetFeed(v: 1,
        articles: DrBriefing.sample.pool.map { .init(s: $0.id, t: $0.title, c: $0.category, dt: $0.date) },
        episodes: [.init(s: "sample-1", t: "النجاح الذي لا يفرح صاحبه", c: "التعليم", dur: 219)]))
}

/// Now and the next Kuwait midnights, so the day's piece moves on by itself even with no network.
private func dayStarts(_ now: Date) -> [Date] {
    var dates = [now]
    var t = now
    for _ in 0..<6 { t = DrBriefing.nextMidnight(after: t); dates.append(t.addingTimeInterval(1)) }
    return dates
}

/// Ask again shortly after Kuwait midnight (spread over twenty minutes); with no file fetched yet, in 30 to 60 minutes.
private func nextAsk(_ shelf: DrShelf, _ now: Date) -> Date {
    if shelf.feed == nil { return now.addingTimeInterval(.random(in: 1800...3600)) }
    return DrBriefing.nextMidnight(after: now).addingTimeInterval(.random(in: 120...1320))
}

// MARK: - «مقال اليوم»

struct DrEntry: TimelineEntry {
    let date: Date
    let shelf: DrShelf
    /// Places past the day's article the person moved with «مقال آخر» (0 on a new day).
    var step: Int = 0

    var item: DrBriefing.Item? { shelf.briefing?.featured(now: date, step: step) }
}

struct DrProvider: TimelineProvider {
    func placeholder(in context: Context) -> DrEntry { DrEntry(date: Date(), shelf: DrShelfSource.sample) }
    func getSnapshot(in context: Context, completion: @escaping (DrEntry) -> Void) {
        let now = Date()
        let stored = DrShelfSource.cached()
        let shelf = stored.briefing == nil && context.isPreview ? DrShelfSource.sample : stored
        completion(DrEntry(date: now, shelf: shelf, step: DrWidgetBrowse.step(DrWidgetBrowse.load(), now: now)))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<DrEntry>) -> Void) {
        Task {
            let shelf = await DrShelfSource.load()
            let now = Date()
            let browse = DrWidgetBrowse.load()
            completion(Timeline(entries: dayStarts(now).map { DrEntry(date: $0, shelf: shelf, step: DrWidgetBrowse.step(browse, now: $0)) },
                                policy: .after(nextAsk(shelf, now))))
        }
    }
}

private extension View {
    /// The paper is the widget's background (so the tinted and clear looks can take it away); Lock Screen sizes stay bare.
    @ViewBuilder func page(_ family: WidgetFamily) -> some View {
        let isAccessory = family == .accessoryRectangular || family == .accessoryInline || family == .accessoryCircular
        if #available(iOS 17.0, *) {
            self.containerBackground(for: .widget) { if isAccessory { Color.clear } else { DrPaper() } }
        } else {
            if isAccessory { self } else { self.background(DrPaper()) }
        }
    }
}

private struct DrPaper: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View { DrInk.of(scheme).paper }
}

private func pageSize(_ family: WidgetFamily) -> DrPageSize {
    family == .systemSmall ? .small : family == .systemMedium ? .medium : .large
}

struct DrTodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DrToday", provider: DrProvider()) { entry in
            DrTodayView(entry: entry)
                .widgetURL(entry.item.map { DrShared.url(article: $0.id) } ?? DrShared.url(screen: "articles"))
        }
        .configurationDisplayName("مقال اليوم")
        .description("ماذا أقرأ اليوم؟ مقال من مقالات د. أحمد الفيلكاوي، يتجدد كل يوم.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
        .contentMarginsDisabled()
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
            default:
                DrArticlePage(head: "مقال اليوم", item: item,
                              more: Array((entry.shelf.briefing?.pool ?? []).filter { $0.id != item?.id }.prefix(4)),
                              size: pageSize(family)) {
                    if (entry.shelf.briefing?.pool.count ?? 0) > 1 { DrNextButton() }
                }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .page(family)
    }
}

/// «مقال آخر»: moves the widget to another of the newest articles, right on the Home Screen (iOS 17+).
/// It only changes which title this widget shows; the app is not opened and nothing is fetched.
private struct DrNextButton: View {
    @Environment(\.colorScheme) private var scheme
    private var ink: DrInk { DrInk.of(scheme) }
    var body: some View {
        if #available(iOS 17.0, *) {
            Button(intent: DrWidgetNextIntent()) {
                Image(systemName: "chevron.forward")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(ink.accent)
                    .frame(width: 26, height: 26)
                    .overlay(Circle().strokeBorder(ink.hair, lineWidth: 1))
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
        let count = DrShelfSource.cached().briefing?.pool.count ?? 0
        DrWidgetBrowse.save(DrWidgetBrowse.next(DrWidgetBrowse.load(), count: count))
        return .result()
    }
}

// MARK: - «أين وقفت» (the kind id stays «DrQuickAccess», so placed widgets become this page)

struct DrListenEntry: TimelineEntry {
    let date: Date
    let page: DrListenPage
    let others: [DrWidgetFeed.Episode]
    var relevance: TimelineEntryRelevance?

    init(date: Date, mark: DrListenMark?, episodes: [DrWidgetFeed.Episode]) {
        self.date = date
        let page = DrListenPage.choose(mark: mark, episodes: episodes, now: date)
        self.page = page
        let shown: String? = { switch page { case .resume(let m): return m.slug; case .latest(let e): return e.s; case .empty: return nil } }()
        others = episodes.filter { $0.s != shown }
        // Worth surfacing only for a day after the person stopped; otherwise the widget stays quiet.
        if case .resume(let m) = page, date.timeIntervalSince(m.at) < 86_400 { relevance = TimelineEntryRelevance(score: 1) }
        else { relevance = TimelineEntryRelevance(score: 0) }
    }
}

@available(iOS 17.0, *)
struct DrListenProvider: TimelineProvider {
    func placeholder(in context: Context) -> DrListenEntry {
        DrListenEntry(date: Date(), mark: nil, episodes: DrShelfSource.sample.feed?.episodes ?? [])
    }
    func getSnapshot(in context: Context, completion: @escaping (DrListenEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : DrListenEntry(date: Date(), mark: DrShared.readListenMark(), episodes: []))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<DrListenEntry>) -> Void) {
        Task {
            let shelf = await DrShelfSource.load()
            let episodes = shelf.feed?.episodes ?? []
            let mark = DrShared.readListenMark()
            let now = Date()
            var dates = [now]
            // The moment a recording marked as playing would have ended: the page settles without the app.
            if let end = mark?.soundingUntil, end > now { dates.append(end.addingTimeInterval(1)) }
            completion(Timeline(entries: dates.map { DrListenEntry(date: $0, mark: mark, episodes: episodes) },
                                policy: .after(nextAsk(shelf, now))))
        }
    }
}

@available(iOS 17.0, *)
struct DrQuickAccessWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DrQuickAccess", provider: DrListenProvider()) { DrListenWidgetView(entry: $0) }
            .configurationDisplayName("أين وقفت")
            .description("الحلقة التي كنت تسمعها وموضعك فيها، أو أحدث حلقة.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryCircular])
            .contentMarginsDisabled()
    }
}

@available(iOS 17.0, *)
private struct DrListenWidgetView: View {
    let entry: DrListenEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                if case .resume(let m) = entry.page {
                    Gauge(value: m.fraction) { Image(systemName: "bookmark.fill") } currentValueLabel: { Image(systemName: "bookmark.fill") }
                        .gaugeStyle(.accessoryCircularCapacity)
                        .accessibilityLabel("بقي \(m.minutesLeft) دقيقة من الحلقة")
                } else {
                    ZStack { AccessoryWidgetBackground(); Image(systemName: "headphones") }
                }
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 2) {
                    switch entry.page {
                    case .resume(let m):
                        Text("وقفت عند \(DrListenMark.clock(m.position))").font(.caption2).widgetAccentable()
                        Text(m.title).font(.headline).lineLimit(2).privacySensitive()
                    case .latest(let e):
                        Text("أحدث حلقة").font(.caption2).widgetAccentable()
                        Text(e.t).font(.headline).lineLimit(2)
                    case .empty:
                        Text("مجلس الفكرة").font(.headline)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            default:
                DrListenPageView(page: entry.page, others: entry.others, size: pageSize(family))
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .widgetURL(entry.page.bodyURL)
        .page(family)
    }
}

// MARK: - «تصنيف محدد»

@available(iOS 17.0, *)
struct DrCategoryEntity: AppEntity {
    var id: String
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "تصنيف"
    static var defaultQuery = DrCategoryQuery()
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: id == Self.automatic ? "تلقائي (تصنيف كل يوم)" : "\(id)") }
    static let automatic = "*"
}

@available(iOS 17.0, *)
struct DrCategoryQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [DrCategoryEntity] { identifiers.map { DrCategoryEntity(id: $0) } }
    func suggestedEntities() async throws -> [DrCategoryEntity] {
        let names = await DrShelfSource.load().feed?.categories ?? []
        return ([DrCategoryEntity.automatic] + names).map { DrCategoryEntity(id: $0) }
    }
    func defaultResult() async -> DrCategoryEntity? { DrCategoryEntity(id: DrCategoryEntity.automatic) }
}

@available(iOS 17.0, *)
struct DrCategoryIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "تصنيف المقالات"
    static var description = IntentDescription("اختر التصنيف الذي تقرأ منه.")
    @Parameter(title: "التصنيف") var category: DrCategoryEntity?
}

@available(iOS 17.0, *)
struct DrCategoryEntry: TimelineEntry {
    let date: Date
    let shelf: DrShelf
    let chosen: String?
}

@available(iOS 17.0, *)
struct DrCategoryProvider: AppIntentTimelineProvider {
    private func chosen(_ i: DrCategoryIntent) -> String? {
        i.category.flatMap { $0.id == DrCategoryEntity.automatic ? nil : $0.id }
    }
    func placeholder(in context: Context) -> DrCategoryEntry { DrCategoryEntry(date: Date(), shelf: DrShelfSource.sample, chosen: nil) }
    func snapshot(for configuration: DrCategoryIntent, in context: Context) async -> DrCategoryEntry {
        DrCategoryEntry(date: Date(), shelf: context.isPreview ? DrShelfSource.sample : await DrShelfSource.load(), chosen: chosen(configuration))
    }
    func timeline(for configuration: DrCategoryIntent, in context: Context) async -> Timeline<DrCategoryEntry> {
        let shelf = await DrShelfSource.load()
        let now = Date()
        return Timeline(entries: dayStarts(now).map { DrCategoryEntry(date: $0, shelf: shelf, chosen: chosen(configuration)) },
                        policy: .after(nextAsk(shelf, now)))
    }
}

@available(iOS 17.0, *)
struct DrCategoryWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "DrCategory", intent: DrCategoryIntent.self, provider: DrCategoryProvider()) { DrCategoryView(entry: $0) }
            .configurationDisplayName("من تصنيف تختاره")
            .description("مقالات تصنيف واحد، مقال مختلف كل يوم.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
            .contentMarginsDisabled()
    }
}

@available(iOS 17.0, *)
private struct DrCategoryView: View {
    let entry: DrCategoryEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let found = entry.shelf.shelf(category: entry.chosen, now: entry.date)
        DrArticlePage(head: found.map { "من \($0.name)" } ?? "من التصنيفات", item: found?.items.first,
                      more: Array(found?.items.dropFirst().prefix(4) ?? []),
                      note: found?.gone == true ? "التصنيف المختار لم يعد موجوداً" : "",
                      size: pageSize(family)) { EmptyView() }
            .widgetURL(found?.items.first.map { DrShared.url(article: $0.id) } ?? DrShared.url(screen: "articles"))
            .page(family)
    }
}
