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
    func featured(now: Date = Date()) -> Item? {
        guard !pool.isEmpty else { return nil }
        let i = ((Self.dayNumber(now) % pool.count) + pool.count) % pool.count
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

    private static func query() -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: account]
        if let g = accessGroup { q[kSecAttrAccessGroup as String] = g }
        return q
    }

    static func readBriefing() -> DrBriefing? {
        var q = query()
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        let d = JSONDecoder(); d.dateDecodingStrategy = .secondsSince1970
        return try? d.decode(DrBriefing.self, from: data)
    }

    static func writeBriefing(_ b: DrBriefing) {
        let e = JSONEncoder(); e.dateEncodingStrategy = .secondsSince1970
        guard let data = try? e.encode(b) else { return }
        let update: [String: Any] = [kSecValueData as String: data, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        if SecItemUpdate(query() as CFDictionary, update as CFDictionary) == errSecItemNotFound {
            var add = query()
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(add as CFDictionary, nil)
        }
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
    }

    /// `drahmad://open/<screen>` and `drahmad://article/<slug>`. Anything else is not ours.
    static func link(from url: URL) -> Link? {
        guard url.scheme == scheme, let host = url.host else { return nil }
        let first = url.pathComponents.dropFirst().first ?? ""
        switch host {
        case "open": return screens[first].map(Link.screen)
        case "article":
            guard !first.isEmpty, first.count < 200, !first.contains("/") else { return nil }
            return .article(first)
        default: return nil
        }
    }

    static func url(article slug: String) -> URL {
        var c = URLComponents(); c.scheme = scheme; c.host = "article"
        c.percentEncodedPath = "/" + (slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? slug)
        return c.url ?? URL(string: "\(scheme)://open/articles")!
    }
    static func url(screen word: String) -> URL { URL(string: "\(scheme)://open/\(word)")! }
}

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
