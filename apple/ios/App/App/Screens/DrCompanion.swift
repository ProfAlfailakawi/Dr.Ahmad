import UIKit
@preconcurrency import CoreSpotlight
import WidgetKit

/// Everything that lives outside the app's own screens: the widget's reading (shared through one keychain group,
/// not an App Group), Spotlight entries for the articles, books and research, and the `drahmad://` links the widget uses.
/// Home Screen quick actions and the screen entries in Spotlight belong to the shell (`ShellModel.publishSystemEntries`).
/// No audio, no speech: only what the person sees on screen. The reading is the same public content for everybody.
@MainActor
final class DrCompanion {
    static let shared = DrCompanion()

    private static let spotlightDomain = "dr.content"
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
        // A Live Activity left by a run that was killed while a recording played goes at every launch and return to the front
        // (DrLive.reconcile, no network needed); this is only one more chance when a fresh reading arrives.
        DrLive.shared.reconcile()
        let pool = s.articles.sorted { $0.d > $1.d }.prefix(60).map {
            DrBriefing.Item(id: $0.s, title: $0.t, category: $0.c, date: $0.dt)
        }
        let b = DrBriefing(updatedAt: Date(), pool: Array(pool), episodeCount: s.listen.count)
        let signature = "\(b.pool.map(\.id).joined(separator: ","))|\(s.articles.count)|\(s.books.count)|\(s.papers.count)|\(s.listen.map(\.s).joined(separator: ","))"
        if signature != lastSignature {
            lastSignature = signature
            DrShared.writeBriefing(b)
            // The share extension's search («ابحث في أرشيف د. أحمد») reads this public reading, cut down (off the main actor).
            Task.detached(priority: .utility) {
                if let index = DrShareLogic.encodeIndex(s) { DrShared.writeData(index, account: DrShared.indexAccount) }
            }
            WidgetCenter.shared.reloadAllTimelines()
            indexSpotlight(s)
            // The «افتح/اقرأ …» phrases name the library's pieces: Siri learns the new set.
            DrShortcuts.updateAppShortcutParameters()
            // The watch's newest episode and today's article follow the same reading.
            DrWatchLink.shared.readingChanged()
        }
    }

    // MARK: What the share sheet left

    /// The app came to the front: pieces saved from the share sheet join «للقراءة لاحقاً», and a message drafted there
    /// waits in the contact form, which opens once so the person can read it and press send himself.
    func takeShareDrops() {
        DrLaterStore.shared.collectDrops()
        guard let data = DrShared.drops().first(where: { $0.account == DrShared.contactDropAccount })?.data else { return }
        DrShared.removeDrop(account: DrShared.contactDropAccount)
        guard let words = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines), !words.isEmpty else { return }
        open(.contact(String(words.prefix(DrShared.textLimit))))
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
        case .book(let slug):
            if DrHandoff.isSlug(slug) { open(kind: .book, slug: slug) }
        case .paper(let slug):
            if DrHandoff.isSlug(slug) { open(kind: .paper, slug: slug) }
        case .contact(let words):
            // From the share sheet: the words wait in the message field; nothing is sent until the person presses send.
            let key = "dr.contact.message"
            let draft = UserDefaults.standard.string(forKey: key) ?? ""
            UserDefaults.standard.set(DrShareLogic.prefill(draft: draft, with: words), forKey: key)
            ShellModel.shared.whenSignedIn { ShellModel.shared.open("/contact") }
        case .search(let words):
            search(String(words.prefix(200)))
        case .resume:
            ShellModel.shared.whenSignedIn {
                ShellModel.shared.open("/listen")
                DrWatchLink.shared.perform(.resume)
            }
        case .episode(let slug):
            if DrHandoff.isSlug(slug) { open(kind: .episode, slug: slug) }
        case .later:
            ShellModel.shared.whenSignedIn {
                ShellModel.shared.open("/articles")
                DrNative.shared.showReadLater = true
            }
        }
    }

    /// One piece of the library (Shortcuts, Spotlight): an article opens in the web layer of «المقالات», a book or a
    /// paper on its native page, an episode waits on «استمع», paused, for the person to press play.
    func open(kind: DrLibraryItem.Kind, slug: String, openDocument: Bool = false) {
        switch kind {
        case .article: open(.article(slug))
        case .book, .paper:
            ShellModel.shared.whenSignedIn {
                ShellModel.shared.open("/publications")
                DrNative.shared.pendingRoute = DrLibraryRoute(kind: kind == .book ? .book : .paper, slug: slug, openDocument: openDocument)
            }
        case .episode:
            ShellModel.shared.whenSignedIn {
                ShellModel.shared.open("/listen")
                DrNative.shared.cuedEpisode = slug
            }
        }
    }

    /// Words to look for among the articles: «المقالات» opens with them in its search field.
    func search(_ words: String) {
        ShellModel.shared.whenSignedIn {
            ShellModel.shared.open("/articles")
            DrNative.shared.pendingQuery = words
        }
    }

    /// A Spotlight result for one article, book, paper or episode, or a piece continued from the person's other device.
    func handle(activity: NSUserActivity) -> Bool {
        // «افتح على الهاتف» from the Apple Watch: one of three fixed places, never an address the watch sends.
        if DrWatchLink.shared.open(activity: activity) { return true }
        if activity.activityType == DrHandoff.activityType {
            _ = DrNative.shared   // the site's address is set before the reading is checked
            guard let r = DrHandoff.reading(userInfo: activity.userInfo, url: activity.webpageURL, base: DrConfig.baseURL) else { return false }
            let kind: DrLibraryItem.Kind = r.entry.kind == .article ? .article : r.entry.kind == .book ? .book : .paper
            open(kind: kind, slug: r.entry.slug, openDocument: r.document && kind == .paper)
            if let line = DrHandoff.whereLine(r.entry) {
                // Quick Look cannot be sent to a page: the person is told where they were instead.
                DrNative.shared.showHandoffNote(KitConfig.say("كنت هنا على جهازك الآخر: ", "You were here on your other device: ") + line)
            }
            return true
        }
        if activity.activityType == NSUserActivityTypeBrowsingWeb {
            _ = DrNative.shared   // the site's address is set before the link is checked
            return openUniversalLink(activity)
        }
        guard activity.activityType == CSSearchableItemActionType,
              let raw = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
              let (kind, slug) = DrCatalog.parseSpotlightID(raw) else { return false }
        open(kind: kind, slug: slug)
        return true
    }

    /// A link to the site tapped elsewhere (Messages, Mail, Notes): a book or a paper opens as a piece of «الكتب»
    /// (its file capsule and Handoff), a page a native screen owns opens in that screen's web layer. Any other page
    /// returns false and the shell opens it in the web view (ShellContinuity).
    private func openUniversalLink(_ activity: NSUserActivity) -> Bool {
        guard let url = KitContinuity.universalLink(activity, base: DrConfig.baseURL) else { return false }
        if let (kind, slug) = DrCatalog.piece(atPath: url.path) { open(kind: kind, slug: slug); return true }
        let path = url.path.count > 1 && url.path.hasSuffix("/") ? String(url.path.dropLast()) : url.path
        guard let screen = DrScreen.owner(of: path) else { return false }
        let page = path + (url.query.map { "?" + $0 } ?? "")
        ShellModel.shared.whenSignedIn {
            ShellModel.shared.open(screen.webPath)
            if page != screen.webPath { DrNative.shared.pendingPath = page }
        }
        return true
    }

    // MARK: Spotlight

    private func indexSpotlight(_ s: DrSnapshot) {
        var items: [CSSearchableItem] = []
        let articles = Array(DrCatalog.items(s, kinds: [.article]).prefix(200))
        let rest = DrCatalog.items(s, kinds: [.book, .paper]) + Array(DrCatalog.items(s, kinds: [.episode]).prefix(300))
        let excerpts = Dictionary(s.articles.map { ($0.s, $0.e) }, uniquingKeysWith: { a, _ in a })
        for item in articles + rest {
            let attrs = CSSearchableItemAttributeSet(contentType: .content)
            attrs.title = item.title
            let excerpt = item.kind == .article ? (excerpts[item.slug] ?? "") : ""
            attrs.contentDescription = item.subtitle + (excerpt.isEmpty ? "" : "\n" + excerpt)
            attrs.keywords = DrCatalog.keywords(item)
            items.append(CSSearchableItem(uniqueIdentifier: DrCatalog.spotlightID(item), domainIdentifier: Self.spotlightDomain, attributeSet: attrs))
        }
        // Public content only (no account, no name, nothing private). Every item expires, so a stale list fades out by itself.
        for item in items { item.expirationDate = Date().addingTimeInterval(30 * 24 * 3600) }
        // The list is replaced as a whole: what the site removed leaves Spotlight too.
        CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [Self.spotlightDomain]) { _ in
            if !items.isEmpty { CSSearchableIndex.default().indexSearchableItems(items) { _ in } }
        }
    }
}
