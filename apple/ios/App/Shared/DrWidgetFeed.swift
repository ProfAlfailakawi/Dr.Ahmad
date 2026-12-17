import Foundation

// MARK: - The public widget file and the listening bookmark
//
// Compiled into the app, the widget extension and the unit tests. Foundation only.
// The feed is `/widget/feed.json`, a static file of the site build (scripts/lib/widget-feed.mjs): titles only,
// the same for everybody. The widget asks for it without an account, a token or a parameter.

struct DrWidgetFeed: Codable, Equatable {
    struct Article: Codable, Equatable { var s: String; var t: String; var c: String; var dt: String }
    struct Episode: Codable, Equatable { var s: String; var t: String; var c: String; var dur: Int }
    var v: Int
    /// Newest first.
    var articles: [Article]
    var episodes: [Episode]

    static let path = "https://dr-alfailakawi.com/widget/feed.json"
    /// The same pool the app writes for «مقال اليوم» (and the watch reads), so they agree on the day's article.
    static let poolSize = 60

    static func decode(_ data: Data) -> DrWidgetFeed? {
        guard data.count < 2_000_000, let f = try? JSONDecoder().decode(DrWidgetFeed.self, from: data),
              f.v == 1, !f.articles.isEmpty else { return nil }
        return f
    }

    static func item(_ a: Article) -> DrBriefing.Item { .init(id: a.s, title: a.t, category: a.c, date: a.dt) }

    func briefing(fetchedAt: Date) -> DrBriefing {
        DrBriefing(updatedAt: fetchedAt, pool: articles.prefix(Self.poolSize).map(Self.item), episodeCount: episodes.count)
    }

    /// The categories that hold articles, the fullest first.
    var categories: [String] {
        var n: [String: Int] = [:]
        for a in articles where !a.c.isEmpty { n[a.c, default: 0] += 1 }
        return n.keys.sorted { n[$0]! != n[$1]! ? n[$0]! > n[$1]! : $0 < $1 }
    }
}

/// What the article widgets read: the file as last fetched, or the app's own reading when that one is newer.
struct DrShelf: Equatable {
    var briefing: DrBriefing?
    var feed: DrWidgetFeed?

    static func merge(app: DrBriefing?, feed: DrWidgetFeed?, fetchedAt: Date?) -> DrShelf {
        guard let feed, let fetchedAt else { return DrShelf(briefing: app, feed: feed) }
        if let app, app.updatedAt > fetchedAt, !app.pool.isEmpty { return DrShelf(briefing: app, feed: feed) }
        return DrShelf(briefing: feed.briefing(fetchedAt: fetchedAt), feed: feed)
    }

    /// «تصنيف محدد»: the chosen category, or with none chosen a different category each day.
    /// `gone` is true when the chosen category no longer holds any article (the widget says so and goes back to automatic).
    func shelf(category chosen: String?, now: Date) -> (name: String, items: [DrBriefing.Item], gone: Bool)? {
        let pool = feed.map { $0.articles.map(DrWidgetFeed.item) } ?? briefing?.pool ?? []
        var counts: [String: Int] = [:]
        for i in pool where !i.category.isEmpty { counts[i.category, default: 0] += 1 }
        let names = counts.keys.sorted { counts[$0]! != counts[$1]! ? counts[$0]! > counts[$1]! : $0 < $1 }
        guard !names.isEmpty else { return nil }
        let day = DrBriefing.dayNumber(now)
        let kept = chosen.flatMap { counts[$0] != nil ? $0 : nil }
        let name = kept ?? names[((day % names.count) + names.count) % names.count]
        let items = pool.filter { $0.category == name }
        let start = ((day % items.count) + items.count) % items.count
        return (name, Array(items[start...] + items[..<start]), chosen != nil && kept == nil)
    }
}

/// Where the person stopped listening, as the app last saw it. It stays on the phone.
struct DrListenMark: Codable, Equatable {
    var slug: String
    var title: String
    var position: Double
    var duration: Double
    var playing: Bool
    var finished: Bool
    var at: Date
    var kuwaiti: Bool?

    static let account = "listening"

    /// The web player's rule (`DrListening.resumePoint`): past 20 seconds and not within the last 10.
    var resumable: Bool { !finished && position > 20 && (duration <= 0 || position <= duration - 10) }

    /// The sound is taken to be running until the recording's own end; after that the flag is not believed.
    var soundingUntil: Date? { playing && !finished ? at.addingTimeInterval(max(0, duration - position)) : nil }

    var fraction: Double { duration > 0 ? min(1, max(0, position / duration)) : 0 }
    /// Whole minutes left, rounded up.
    var minutesLeft: Int { max(1, Int(((duration - position) / 60).rounded(.up))) }

    static func clock(_ seconds: Double) -> String {
        let s = max(0, Int(seconds))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    /// Whether the Home Screen has something different to say (the position alone, while playing, is not shown).
    static func changed(_ old: DrListenMark?, _ new: DrListenMark) -> Bool {
        guard let old else { return true }
        if old.slug != new.slug || old.playing != new.playing || old.finished != new.finished || old.title != new.title { return true }
        return !new.playing && abs(old.position - new.position) >= 5
    }
}

/// The listening widget: the place where the person stopped, else the newest episode. While an episode is playing its
/// card is already on the Lock Screen, so the widget shows the newest other one instead.
enum DrListenPage: Equatable {
    case resume(DrListenMark)
    case latest(DrWidgetFeed.Episode)
    case empty

    static func choose(mark: DrListenMark?, episodes: [DrWidgetFeed.Episode], now: Date) -> DrListenPage {
        let sounding = mark?.soundingUntil.map { now < $0 } ?? false
        if let mark, !sounding, mark.resumable { return .resume(mark) }
        if let e = episodes.first(where: { !sounding || $0.s != mark?.slug }) { return .latest(e) }
        return .empty
    }
}
