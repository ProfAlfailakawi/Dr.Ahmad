import Foundation
import Security
import SwiftUI

// MARK: - Shared between the app and its widget extension
//
// A *reading* of what the native screens already showed: a pool of article titles for «مقال اليوم» and the
// latest few. The app writes it; the widget only reads it. It holds no token, no password and nothing about
// the person: the site is public and the reading is the same for everyone.

struct DrBriefing: Codable, Equatable {
    struct Item: Codable, Equatable, Identifiable {
        var id: String          // the article's slug
        var title: String
        var category: String
        var date: String        // the site's own Arabic date text
    }
    var updatedAt: Date
    /// The newest articles first. «مقال اليوم» is picked from this pool by the Kuwait day number.
    var pool: [Item]
    var episodeCount: Int

    static let sample = DrBriefing(updatedAt: Date(), pool: [
        .init(id: "sample-1", title: "النجاح الذي لا يفرح صاحبه", category: "التعليم", date: "17 أبريل 2026"),
        .init(id: "sample-2", title: "حين يصبح الامتحان هو الهدف", category: "التعليم", date: "10 أبريل 2026")], episodeCount: 143)
}

extension DrBriefing {
    /// The Kuwait calendar day, as a whole number (days since 1970 at Kuwait midnight).
    static func dayNumber(_ now: Date) -> Int {
        let offset = TimeZone(identifier: "Asia/Kuwait")?.secondsFromGMT(for: now) ?? 10_800
        return Int(floor((now.timeIntervalSince1970 + Double(offset)) / 86_400))
    }

    /// One article for the day: the same one all day, the next one tomorrow. Nil for an empty pool.
    func featured(now: Date = Date()) -> Item? { featured(now: now, step: 0) }

    /// The day's article moved on `step` places by the widget's «التالي» button (wraps round the pool).
    func featured(now: Date, step: Int) -> Item? {
        guard !pool.isEmpty else { return nil }
        let i = (((Self.dayNumber(now) + step) % pool.count) + pool.count) % pool.count
        return pool[i]
    }

    /// The first moment after which the widget has to pick again (the next Kuwait midnight).
    static func nextMidnight(after now: Date) -> Date {
        let offset = TimeZone(identifier: "Asia/Kuwait")?.secondsFromGMT(for: now) ?? 10_800
        let next = (floor((now.timeIntervalSince1970 + Double(offset)) / 86_400) + 1) * 86_400 - Double(offset)
        return Date(timeIntervalSince1970: next)
    }

    /// The three newest (for the medium widget).
    var latest: [Item] { Array(pool.prefix(3)) }
}

/// How far the person moved the widget past today's article with «التالي». Kept by the widget extension alone (its own
/// defaults: no App Group, nothing shared), and only for the day it was set: tomorrow the widget starts at the new day's article.
struct DrWidgetBrowse: Codable, Equatable {
    var day: Int
    var step: Int

    static let key = "dr.widget.browse"

    /// The step to show now (0 on another day or with nothing stored).
    static func step(_ stored: DrWidgetBrowse?, now: Date = Date()) -> Int {
        guard let stored, stored.day == DrBriefing.dayNumber(now) else { return 0 }
        return stored.step
    }

    /// One place on, wrapping round a pool of `count` (so the number never grows without end).
    static func next(_ stored: DrWidgetBrowse?, count: Int, now: Date = Date()) -> DrWidgetBrowse {
        let day = DrBriefing.dayNumber(now)
        let current = step(stored, now: now)
        return DrWidgetBrowse(day: day, step: count > 0 ? (current + 1) % count : 0)
    }

    static func load(_ defaults: UserDefaults = .standard) -> DrWidgetBrowse? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(DrWidgetBrowse.self, from: $0) }
    }

    static func save(_ value: DrWidgetBrowse, _ defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }
}

enum DrShared {
    /// No App Group (it cannot be registered through the App Store Connect API): the app and the widget
    /// extension share one keychain access group instead, covered by the team wildcard of automatic profiles.
    static let account = "briefing"
    static let service = "com.dralfailakawi.library.shared"
    static let scheme = "drahmad"

    /// Resolved from Info.plist (`$(AppIdentifierPrefix)` is expanded at build time). Nil in unsigned builds.
    static var accessGroup: String? {
        guard let g = Bundle.main.object(forInfoDictionaryKey: "DrSharedKeychainGroup") as? String,
              !g.isEmpty, !g.contains("$(") else { return nil }
        return g
    }

    /// The share extension's two items in the same group: the public reading it searches (written by the app) and
    /// the pieces saved for later (written by the extension, read and emptied by the app).
    static let indexAccount = "share-index"
    static let laterAccount = "read-later"
    /// What the extension leaves for the app, one keychain item per action (never a read-modify-write, so the app and
    /// the extension can never overwrite each other): `later.<uuid>` = one saved piece, `contact` = the message draft.
    /// Only the app reads and deletes these.
    static let dropService = "com.dralfailakawi.library.shared.drop"
    static let contactDropAccount = "contact"
    static let laterDropPrefix = "later."

    private static func query(_ account: String = account, service: String = service) -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: account]
        if let g = accessGroup { q[kSecAttrAccessGroup as String] = g }
        return q
    }

    /// Leaves one item for the app (replacing an item of the same account, which only `contact` reuses).
    @discardableResult
    static func drop(_ data: Data, account: String) -> Bool {
        SecItemDelete(query(account, service: dropService) as CFDictionary)
        var add = query(account, service: dropService)
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    /// Every item the extension left, by account (the app reads them, then deletes each one it took).
    static func drops() -> [(account: String, data: Data)] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: dropService,
                                kSecMatchLimit as String: kSecMatchLimitAll, kSecReturnAttributes as String: true,
                                kSecReturnData as String: true]
        if let g = accessGroup { q[kSecAttrAccessGroup as String] = g }
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let list = out as? [[String: Any]] else { return [] }
        return list.compactMap { item in
            guard let account = item[kSecAttrAccount as String] as? String, let data = item[kSecValueData as String] as? Data else { return nil }
            return (account, data)
        }
    }

    static func removeDrop(account: String) { SecItemDelete(query(account, service: dropService) as CFDictionary) }

    static func readData(account: String) -> Data? {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    @discardableResult
    static func writeData(_ data: Data, account: String) -> Bool {
        let update: [String: Any] = [kSecValueData as String: data, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let status = SecItemUpdate(query(account) as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var add = query(account)
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
        }
        return status == errSecSuccess
    }

    static func readBriefing() -> DrBriefing? {
        guard let data = readData(account: account) else { return nil }
        let d = JSONDecoder(); d.dateDecodingStrategy = .secondsSince1970
        return try? d.decode(DrBriefing.self, from: data)
    }

    static func writeBriefing(_ b: DrBriefing) {
        let e = JSONEncoder(); e.dateEncodingStrategy = .secondsSince1970
        guard let data = try? e.encode(b) else { return }
        writeData(data, account: account)
    }

    static func readListenMark() -> DrListenMark? {
        readData(account: DrListenMark.account).flatMap { try? JSONDecoder().decode(DrListenMark.self, from: $0) }
    }

    static func writeListenMark(_ mark: DrListenMark) {
        if let data = try? JSONEncoder().encode(mark) { writeData(data, account: DrListenMark.account) }
    }

    static func clear() { SecItemDelete(query() as CFDictionary) }

    // MARK: Links

    /// Screens a link may open (the shell's own destination ids), by the word used after `drahmad://open/`.
    static let screens: [String: String] = [
        "articles": "/articles", "books": "/publications", "research": "/publications",
        "listen": "/listen", "contact": "/contact", "card": "/card", "search": "/search", "home": "/"]

    enum Link: Equatable {
        case screen(String)      // a shell destination id
        case article(String)     // an article slug
        case book(String)        // a book slug
        case paper(String)       // a paper slug
        case contact(String)     // words for the contact form's message (the person sends it himself)
        case search(String)      // words for the articles' search field
        case later               // the «للقراءة لاحقاً» list
        case resume              // carry on the recording where the person stopped (the widget's «أكمل»)
        case episode(String)     // one episode, waiting for the person to press play
    }

    /// The longest text a link may carry into the contact form or the search field (the form's own limit).
    static let textLimit = 3000

    /// `drahmad://open/<screen>`, `drahmad://article|book|paper/<slug>`, `drahmad://contact?m=…`, `drahmad://search?q=…`
    /// and `drahmad://later`. Anything else is not ours.
    static func link(from url: URL) -> Link? {
        guard url.scheme == scheme, let host = url.host else { return nil }
        let first = url.pathComponents.dropFirst().first ?? ""
        func slug() -> String? {
            guard !first.isEmpty, first.count < 200, !first.contains("/") else { return nil }
            return first
        }
        func words(_ name: String) -> String? {
            let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value ?? ""
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : String(trimmed.prefix(textLimit))
        }
        switch host {
        case "open": return screens[first].map(Link.screen)
        case "article": return slug().map(Link.article)
        case "book": return slug().map(Link.book)
        case "paper": return slug().map(Link.paper)
        case "contact": return words("m").map(Link.contact)
        case "search": return words("q").map(Link.search)
        case "later": return .later
        case "resume": return .resume
        case "episode": return slug().map(Link.episode)
        default: return nil
        }
    }

    /// A book or a paper by its kind's word («book», «paper»); an article otherwise.
    static func url(piece kind: String, slug: String) -> URL {
        guard kind == "book" || kind == "paper" else { return url(article: slug) }
        var c = URLComponents(); c.scheme = scheme; c.host = kind
        c.percentEncodedPath = "/" + (slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? slug)
        return c.url ?? URL(string: "\(scheme)://open/books")!
    }

    static func url(contact message: String) -> URL { url(host: "contact", name: "m", value: message) }
    static func url(search query: String) -> URL { url(host: "search", name: "q", value: query) }
    static var resumeURL: URL { URL(string: "\(scheme)://resume")! }
    static func url(episode slug: String) -> URL {
        var c = URLComponents(); c.scheme = scheme; c.host = "episode"
        c.percentEncodedPath = "/" + (slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? slug)
        return c.url ?? url(screen: "listen")
    }
    static var laterURL: URL { URL(string: "\(scheme)://later")! }

    private static func url(host: String, name: String, value: String) -> URL {
        var c = URLComponents(); c.scheme = scheme; c.host = host
        c.queryItems = [URLQueryItem(name: name, value: String(value.prefix(textLimit)))]
        return c.url ?? URL(string: "\(scheme)://open/home")!
    }

    static func url(article slug: String) -> URL {
        var c = URLComponents(); c.scheme = scheme; c.host = "article"
        c.percentEncodedPath = "/" + (slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? slug)
        return c.url ?? URL(string: "\(scheme)://open/articles")!
    }
    static func url(screen word: String) -> URL { URL(string: "\(scheme)://open/\(word)")! }
}

// MARK: - Live Activity (the recording the person is listening to now)

/// What the Lock Screen and the Dynamic Island show while a recording plays: only what the player already shows on screen
/// (the episode's public title, the chapter being heard, the dialect, how far it is). No account, no token, nothing of the
/// person. Foundation only, so tests run it. The app starts, updates and ends it on the device; nothing is pushed from a
/// server (a server cannot know where a recording is on the person's phone).
struct DrListenState: Codable, Hashable {
    var title: String
    var kuwaiti: Bool
    /// Seconds. A recording of unknown length never starts a Live Activity.
    var duration: Double
    /// Where the recording was (seconds) at `anchor`.
    var position: Double
    var playing: Bool
    var anchor: Date
    var english: Bool = false
    /// The chapter being heard, when the recording has chapters (empty otherwise).
    var chapter: String = ""
    /// Play was pressed but the sound is not running yet (loading or buffering): the clock rests and the card says so.
    var loading: Bool = false
    /// Another recording follows this one in the list the person sees: the card offers «التالي».
    var hasNext: Bool = false
    /// What is being heard: a recording of the council (`listen`), an article being read aloud (`article`) or the radio (`radio`).
    /// A static label (never an id or a name), also the kind the person's switches and the counters use.
    var kind: String = "listen"
    /// «و1 غيرها»: the number of other listening moments behind this card (one card per person, charter rule 1). Empty when none.
    var chip: String = ""
    /// The radio only: the title of what is on air next and when it starts. Both public (the broadcast schedule).
    var nextTitle: String = ""
    var nextAt: Date?
    /// The sleep timer: pause at this moment, or at the end of what is playing. Both off when the person set none.
    var sleepAt: Date?
    var sleepAtEnd: Bool = false
    /// Set when playback ran to its end: the card says «انتهى» until `LiveLifetime` takes it away. Never the full length again.
    var finishedAt: Date?

    init(title: String, kuwaiti: Bool, duration: Double, position: Double, playing: Bool, anchor: Date = Date(), english: Bool = false,
         chapter: String = "", loading: Bool = false, hasNext: Bool = false, kind: String = "listen", chip: String = "",
         nextTitle: String = "", nextAt: Date? = nil, sleepAt: Date? = nil, sleepAtEnd: Bool = false, finishedAt: Date? = nil) {
        self.title = title; self.kuwaiti = kuwaiti; self.duration = duration; self.position = position
        self.playing = playing; self.anchor = anchor; self.english = english
        self.chapter = chapter; self.loading = loading; self.hasNext = hasNext
        self.kind = kind; self.chip = chip; self.nextTitle = nextTitle; self.nextAt = nextAt
        self.sleepAt = sleepAt; self.sleepAtEnd = sleepAtEnd; self.finishedAt = finishedAt
    }

    private enum Keys: String, CodingKey {
        case title, kuwaiti, duration, position, playing, anchor, english, chapter, loading, hasNext
        case kind, chip, nextTitle, nextAt, sleepAt, sleepAtEnd, finishedAt
    }

    /// A card started by an older build still decodes: the newer fields default.
    init(from decoder: Decoder) throws {
        let k = try decoder.container(keyedBy: Keys.self)
        title = try k.decode(String.self, forKey: .title)
        kuwaiti = try k.decode(Bool.self, forKey: .kuwaiti)
        duration = try k.decode(Double.self, forKey: .duration)
        position = try k.decode(Double.self, forKey: .position)
        playing = try k.decode(Bool.self, forKey: .playing)
        anchor = try k.decode(Date.self, forKey: .anchor)
        english = try k.decodeIfPresent(Bool.self, forKey: .english) ?? false
        chapter = try k.decodeIfPresent(String.self, forKey: .chapter) ?? ""
        loading = try k.decodeIfPresent(Bool.self, forKey: .loading) ?? false
        hasNext = try k.decodeIfPresent(Bool.self, forKey: .hasNext) ?? false
        kind = try k.decodeIfPresent(String.self, forKey: .kind) ?? "listen"
        chip = try k.decodeIfPresent(String.self, forKey: .chip) ?? ""
        nextTitle = try k.decodeIfPresent(String.self, forKey: .nextTitle) ?? ""
        nextAt = try k.decodeIfPresent(Date.self, forKey: .nextAt)
        sleepAt = try k.decodeIfPresent(Date.self, forKey: .sleepAt)
        sleepAtEnd = try k.decodeIfPresent(Bool.self, forKey: .sleepAtEnd) ?? false
        finishedAt = try k.decodeIfPresent(Date.self, forKey: .finishedAt)
    }

    func encode(to encoder: Encoder) throws {
        var k = encoder.container(keyedBy: Keys.self)
        try k.encode(title, forKey: .title); try k.encode(kuwaiti, forKey: .kuwaiti)
        try k.encode(duration, forKey: .duration); try k.encode(position, forKey: .position)
        try k.encode(playing, forKey: .playing); try k.encode(anchor, forKey: .anchor)
        try k.encode(english, forKey: .english); try k.encode(chapter, forKey: .chapter)
        try k.encode(loading, forKey: .loading); try k.encode(hasNext, forKey: .hasNext)
        try k.encode(kind, forKey: .kind); try k.encode(chip, forKey: .chip); try k.encode(nextTitle, forKey: .nextTitle)
        try k.encode(sleepAtEnd, forKey: .sleepAtEnd)
        try k.encodeIfPresent(nextAt, forKey: .nextAt); try k.encodeIfPresent(sleepAt, forKey: .sleepAt)
        try k.encodeIfPresent(finishedAt, forKey: .finishedAt)
    }

    /// Longest title the Lock Screen gets (a very long question is cut at a word, never mid-letter).
    static let titleLimit = 90

    static func shortTitle(_ s: String) -> String {
        // No control or direction-forcing characters (a title cannot flip the card or hide text): NUL, U+200E/F, U+202A-E, U+2066-9.
        let clean = String(String.UnicodeScalarView(s.unicodeScalars.filter { u in
            u == "\n" || u == "\r" || u == "\t" || !(u.properties.generalCategory == .control || (0x200E...0x200F).contains(u.value)
                                      || (0x202A...0x202E).contains(u.value) || (0x2066...0x2069).contains(u.value) || u.value == 0x061C) }))
        let t = clean.replacingOccurrences(of: "\t", with: " ").split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        guard t.count > titleLimit else { return t }
        let cut = String(t.prefix(titleLimit))
        if let i = cut.lastIndex(of: " "), cut.distance(from: cut.startIndex, to: i) > titleLimit / 2 { return String(cut[..<i]) + "…" }
        return cut + "…"
    }

    /// The sound is running and the clock counts: playing, and not waiting for the audio.
    var ticking: Bool { playing && !loading }

    /// A recording with a known length that has not already run out.
    func isLive(at now: Date = Date()) -> Bool {
        guard duration > 0, position >= 0 else { return false }
        return !ticking || now < endDate
    }

    /// The moment the recording reaches its end if it keeps playing from `position` at `anchor`.
    var endDate: Date { anchor.addingTimeInterval(max(0, duration - position)) }
    /// The moment a playing recording would have started if it had never been paused (the progress bar's origin).
    var originDate: Date { anchor.addingTimeInterval(-position) }

    func fraction(at now: Date = Date()) -> Double {
        guard duration > 0 else { return 0 }
        let elapsed = ticking ? min(duration, position + max(0, now.timeIntervalSince(anchor))) : position
        return min(1, max(0, elapsed / duration))
    }

    /// The system dims the activity after this: a playing recording at its end, a paused or waiting one after half an hour.
    var staleDate: Date { ticking ? endDate.addingTimeInterval(20) : anchor.addingTimeInterval(min(1800, abandonedAfterSeconds)) }

    /// A card that has rested (paused, or still waiting for sound) this long is taken down: nobody is coming back to it.
    /// The radio is a live broadcast: what it said was on air stops being true within minutes, so it goes much sooner.
    static let abandonedAfter: TimeInterval = 3600
    static let radioAbandonedAfter: TimeInterval = 120
    var abandonedAfterSeconds: TimeInterval { kind == "radio" ? Self.radioAbandonedAfter : Self.abandonedAfter }
    var abandonDate: Date { anchor.addingTimeInterval(abandonedAfterSeconds) }
    func isAbandoned(at now: Date = Date()) -> Bool { finishedAt == nil && !ticking && now >= abandonDate }
    /// Playback ran to its end (the card shows «انتهى»; see `finishedAt`).
    var isFinished: Bool { finishedAt != nil }

    /// What the card's number shows. A playing card whose recording has run out with no newer news (the app was force-quit, so
    /// nothing could end it) is over: it never reads as a frozen «0:00», which looks like a live timer that stopped.
    enum ClockFace: Equatable {
        case counting          // the system counts down by itself
        case over              // the clock ran out and nobody ended the card: a stale-clock mark, no digits
        case resting(String)   // paused or waiting: the time left, still
        case finished          // played to its end: «انتهى» with a check, never `0:00` and never the full length again
    }

    func clockFace(stale: Bool, now: Date = Date()) -> ClockFace {
        if finishedAt != nil { return .finished }
        if ticking { return !stale && endDate > now ? .counting : .over }
        let left = duration - position
        return left >= 1 ? .resting(Self.clock(left)) : .finished
    }

    /// `7:05` / `1:02:09`, always with Latin digits.
    static func clock(_ seconds: Double) -> String {
        let t = Int(max(0, seconds.isFinite ? seconds : 0).rounded(.down))
        let h = t / 3600, m = (t % 3600) / 60, s = t % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// The one word that says what the card is doing, in its language: «يُشغَّل الآن», «على الهواء الآن», «انتهى»...
    var statusWord: String {
        if isFinished || (!ticking && duration - position < 1) { return english ? "Finished" : "انتهى" }
        if loading { return english ? "Loading" : "جارٍ التحميل" }
        if !playing { return english ? "Paused" : "متوقف مؤقتاً" }
        switch kind {
        case "radio": return english ? "On air now" : "على الهواء الآن"
        case "article": return english ? "Reading aloud" : "يُقرأ الآن"
        default: return english ? "Now playing" : "يُشغَّل الآن"
        }
    }

    /// What is being heard, as a small label: the dialect of a council recording, «مقال» or «الإذاعة».
    var kindWord: String {
        switch kind {
        case "radio": return english ? "Radio" : "الإذاعة"
        case "article": return english ? "Article" : "مقال"
        default: return kuwaiti ? (english ? "Kuwaiti dialect" : "كويتي") : (english ? "Standard Arabic" : "العربية الفصحى")
        }
    }

    /// The words VoiceOver reads for the whole card, in the language the card was written in. A running clock is not in it
    /// (it would be old by the time it is spoken); a resting one is.
    func spokenParts(stale: Bool = false, now: Date = Date()) -> [String] {
        var parts: [String] = []
        parts.append(statusWord)
        parts.append(title)
        if !chapter.isEmpty { parts.append((english ? "Chapter: " : "المحور: ") + chapter) }
        if !ticking, !isFinished, duration - position >= 1 { parts.append((english ? "Remaining " : "المتبقي ") + Self.clock(max(0, duration - position))) }
        if let title = upcomingRadioTitle(now: now, stale: stale) { parts.append((english ? "Next: " : "بعدها: ") + title) }
        if sleepAtEnd { parts.append(english ? "Sleep at the end" : "نوم عند النهاية") }
        else if sleepAt != nil { parts.append(english ? "Sleep timer on" : "مؤقت النوم يعمل") }
        if !chip.isEmpty { parts.append(chip) }
        if stale { parts.append(english ? "May be out of date" : "قد لا تكون الحالة محدّثة") }
        return parts
    }

    /// A scheduled next programme is only a preview until its start. Wait for the player
    /// to confirm the new programme instead of continuing to announce it as upcoming.
    func upcomingRadioTitle(now: Date, stale: Bool) -> String? {
        guard kind == "radio", !stale, !nextTitle.isEmpty, let nextAt, nextAt > now else { return nil }
        return nextTitle
    }
}

#if canImport(ActivityKit) && os(iOS)
import ActivityKit

/// Shared by the app (which starts it) and the widget extension (which draws it).
@available(iOS 16.1, *)
struct DrLiveAttributes: ActivityAttributes {
    typealias ContentState = DrListenState
    /// The episode's slug: only for telling one recording from the next.
    var episode: String
}
#endif

/// The site's own blue (`ShellBrand.primary`, #2B4C7E) and the shell's deep ground.
enum DrPalette {
    static let blue = Color(red: 0.169, green: 0.298, blue: 0.494)
    static let deep = Color(red: 0.082, green: 0.086, blue: 0.102)
    static let sky = Color(red: 0.55, green: 0.70, blue: 0.90)
    static var field: LinearGradient {
        LinearGradient(colors: [Color(red: 0.169, green: 0.298, blue: 0.494), Color(red: 0.07, green: 0.12, blue: 0.22)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}
