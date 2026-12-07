import UIKit
@preconcurrency import CoreSpotlight
import WidgetKit
import AppIntents

/// Everything that lives outside the app's own screens: the widget's reading (shared through one keychain group,
/// not an App Group), Spotlight entries for the articles, books and research, and the `drahmad://` links the widget uses.
/// Home Screen quick actions and the screen entries in Spotlight belong to the shell (`ShellModel.publishSystemEntries`).
/// No audio, no speech: only what the person sees on screen. The reading is the same public content for everybody.
@MainActor
final class DrCompanion {
    static let shared = DrCompanion()

    private static let spotlightDomain = "dr.content"
    private static let articlePrefix = "dr.article:"
    private static let bookPrefix = "dr.book:"
    private static let paperPrefix = "dr.paper:"
    private var lastSignature = ""

    /// The quick actions: the screens the native shell has, first, then the rest in the page's order.
    nonisolated static func prioritized(_ list: [ShellNavItem]) -> [ShellNavItem] {
        let first = ["/articles", "/listen", "/publications", "/contact"]
        let head = first.compactMap { id in list.first { $0.id == id } }
        let rest = (list.filter(\.tab) + list.filter { !$0.tab }).filter { i in !head.contains { $0.id == i.id } }
        return head + rest
    }

    // MARK: A new reading

    func update(from s: DrSnapshot) {
        // A Live Activity left by a run that was killed while a recording played: nothing is playing now, so it goes.
        if DrPlayer.shared.current == nil { DrLive.shared.end() }
        let pool = s.articles.sorted { $0.d > $1.d }.prefix(60).map {
            DrBriefing.Item(id: $0.s, title: $0.t, category: $0.c, date: $0.dt)
        }
        let b = DrBriefing(updatedAt: Date(), pool: Array(pool), episodeCount: s.listen.count)
        let signature = "\(b.pool.map(\.id).joined(separator: ","))|\(b.episodeCount)"
        if signature != lastSignature {
            lastSignature = signature
            DrShared.writeBriefing(b)
            WidgetCenter.shared.reloadAllTimelines()
            indexSpotlight(s)
        }
    }

    // MARK: Links

    func handle(url: URL) -> Bool {
        guard url.scheme == DrShared.scheme else { return false }
        if let link = DrShared.link(from: url) { open(link) }
        return true
    }

    func open(_ link: DrShared.Link) {
        switch link {
        case .screen(let id): ShellModel.shared.open(id)
        case .article(let slug):
            ShellModel.shared.whenSignedIn {
                ShellModel.shared.open("/articles")
                DrNative.shared.pendingPath = DrFormat.articlePath(slug)
            }
        }
    }

    /// A Spotlight result for one article, book or paper: its page opens in the web layer of the right screen.
    func handle(activity: NSUserActivity) -> Bool {
        guard activity.activityType == CSSearchableItemActionType,
              let raw = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String else { return false }
        let enc = { (s: String) in s.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? s }
        if raw.hasPrefix(Self.articlePrefix) { open(.article(String(raw.dropFirst(Self.articlePrefix.count)))); return true }
        if raw.hasPrefix(Self.bookPrefix) {
            let slug = enc(String(raw.dropFirst(Self.bookPrefix.count)))
            ShellModel.shared.whenSignedIn { ShellModel.shared.open("/publications"); DrNative.shared.pendingPath = "/publications/" + slug }
            return true
        }
        if raw.hasPrefix(Self.paperPrefix) {
            let slug = enc(String(raw.dropFirst(Self.paperPrefix.count)))
            ShellModel.shared.whenSignedIn { ShellModel.shared.open("/publications"); DrNative.shared.pendingPath = "/research/" + slug }
            return true
        }
        return false
    }

    // MARK: Spotlight

    private func indexSpotlight(_ s: DrSnapshot) {
        var items: [CSSearchableItem] = []
        for a in s.articles.sorted(by: { $0.d > $1.d }).prefix(200) {
            let attrs = CSSearchableItemAttributeSet(contentType: .content)
            attrs.title = a.t
            attrs.contentDescription = [a.c, a.dt].filter { !$0.isEmpty }.joined(separator: " · ") + (a.e.isEmpty ? "" : "\n" + a.e)
            attrs.keywords = [a.c, "مقال", "الفيلكاوي"].filter { !$0.isEmpty }
            items.append(CSSearchableItem(uniqueIdentifier: Self.articlePrefix + a.s, domainIdentifier: Self.spotlightDomain, attributeSet: attrs))
        }
        for b in s.books {
            let attrs = CSSearchableItemAttributeSet(contentType: .content)
            attrs.title = b.t
            attrs.contentDescription = ["كتاب", b.y].filter { !$0.isEmpty }.joined(separator: " · ")
            attrs.keywords = ["كتاب", "الفيلكاوي"]
            items.append(CSSearchableItem(uniqueIdentifier: Self.bookPrefix + b.s, domainIdentifier: Self.spotlightDomain, attributeSet: attrs))
        }
        for p in s.papers {
            let attrs = CSSearchableItemAttributeSet(contentType: .content)
            attrs.title = p.ar.isEmpty ? p.t : p.ar
            attrs.contentDescription = ["بحث", p.y, p.j].filter { !$0.isEmpty }.joined(separator: " · ")
            attrs.keywords = ["بحث", "الفيلكاوي"]
            items.append(CSSearchableItem(uniqueIdentifier: Self.paperPrefix + p.s, domainIdentifier: Self.spotlightDomain, attributeSet: attrs))
        }
        // Public content only (no account, no name, nothing private). Every item expires, so a stale list fades out by itself.
        for item in items { item.expirationDate = Date().addingTimeInterval(30 * 24 * 3600) }
        // The list is replaced as a whole: what the site removed leaves Spotlight too.
        CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [Self.spotlightDomain]) { _ in
            if !items.isEmpty { CSSearchableIndex.default().indexSearchableItems(items) { _ in } }
        }
    }
}

// MARK: - Shortcuts (App Intents): open a screen, or today's article. Nothing is spoken.

enum DrSectionEntity: String, AppEnum {
    case articles, books, listen, contact, card
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "قسم"
    static var caseDisplayRepresentations: [DrSectionEntity: DisplayRepresentation] = [
        .articles: "المقالات", .books: "الكتب والأبحاث", .listen: "استمع", .contact: "تواصل", .card: "البطاقة الرقمية"]
}

struct DrOpenSectionIntent: AppIntent {
    static var title: LocalizedStringResource = "افتح قسماً"
    static var description = IntentDescription("يفتح قسماً من موقع د. أحمد الفيلكاوي داخل التطبيق.")
    static var openAppWhenRun = true
    @Parameter(title: "القسم") var section: DrSectionEntity
    init() {}
    init(section: DrSectionEntity) { self.section = section }

    @MainActor func perform() async throws -> some IntentResult {
        DrCompanion.shared.open(.screen(DrShared.screens[section.rawValue] ?? "/articles"))
        return .result()
    }
}

struct DrTodayArticleIntent: AppIntent {
    static var title: LocalizedStringResource = "مقال اليوم"
    static var description = IntentDescription("يفتح مقال اليوم من مقالات الدكتور.")
    static var openAppWhenRun = true

    @MainActor func perform() async throws -> some IntentResult {
        if let item = DrShared.readBriefing()?.featured() { DrCompanion.shared.open(.article(item.id)) }
        else { DrCompanion.shared.open(.screen("/articles")) }
        return .result()
    }
}

struct DrShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: DrTodayArticleIntent(), phrases: ["مقال اليوم في \(.applicationName)", "افتح مقال اليوم في \(.applicationName)"],
                    shortTitle: "مقال اليوم", systemImageName: "doc.text")
        AppShortcut(intent: DrOpenSectionIntent(section: .listen), phrases: ["افتح استمع في \(.applicationName)"],
                    shortTitle: "استمع", systemImageName: "headphones")
        AppShortcut(intent: DrOpenSectionIntent(section: .articles), phrases: ["افتح المقالات في \(.applicationName)"],
                    shortTitle: "المقالات", systemImageName: "doc.text.magnifyingglass")
        AppShortcut(intent: DrOpenSectionIntent(section: .contact), phrases: ["تواصل مع الدكتور في \(.applicationName)"],
                    shortTitle: "تواصل", systemImageName: "envelope")
    }
}
