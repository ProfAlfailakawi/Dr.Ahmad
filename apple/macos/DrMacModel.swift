import AppKit
import SwiftUI
import WebKit

// MARK: - Sections and routes

/// The same destinations the iPhone app's bar and «المزيد» list show, plus the research shelf on its own.
enum DrMacSection: String, CaseIterable, Identifiable {
    case home, articles, books, research, search, listen, contact, card, site
    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "المكتبة"
        case .articles: "المقالات"
        case .books: "الكتب"
        case .research: "الأبحاث"
        case .search: "بحث"
        case .listen: "استمع"
        case .contact: "تواصل"
        case .card: "البطاقة"
        case .site: "الموقع"
        }
    }

    var symbol: String {
        switch self {
        case .home: "building.columns"
        case .articles: "doc.text"
        case .books: "books.vertical"
        case .research: "doc.text.magnifyingglass"
        case .search: "magnifyingglass"
        case .listen: "headphones"
        case .contact: "envelope"
        case .card: "person.crop.rectangle"
        case .site: "globe"
        }
    }

    /// The page of the site a web section opens; nil for the native ones (`site` keeps whatever page is open).
    var webPath: String? {
        switch self {
        case .listen: "/listen"
        case .contact: "/contact"
        case .card: "/card"
        default: nil
        }
    }

    var isWeb: Bool { webPath != nil || self == .site }
    static let library: [DrMacSection] = [.home, .articles, .books, .research, .search]
    static let web: [DrMacSection] = [.listen, .contact, .card, .site]
}

struct DrMacDocument: Hashable {
    var kind: DrReadingEntry.Kind
    var slug: String
    var title: String
    var url: URL
}

enum DrMacRoute: Hashable {
    case article(DrArticle)
    case pdf(DrMacDocument)
}

/// A book or a paper whose full page is open over its shelf. The page is the site's (table of contents, citations,
/// evidence passport, previous/next), the same one the iPhone shows; the app adds what only it has: its PDF reader
/// and the Handoff entry.
struct DrMacPiece: Equatable {
    var kind: DrReadingEntry.Kind
    var slug: String
    var title: String
    var document: DrMacDocument?

    var path: String {
        let enc = slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? slug
        return (kind == .book ? "/publications/" : "/research/") + enc
    }
}

enum DrMacThemeChoice: String, CaseIterable, Identifiable {
    case auto, light, dark
    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: "تلقائي"
        case .light: "نهاري"
        case .dark: "ليلي"
        }
    }
    var appearance: NSAppearance? {
        switch self {
        case .auto: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
    /// The window, the menus and the page inside the web view all follow (the page reads `prefers-color-scheme`).
    @MainActor static func apply(_ raw: String) { NSApp?.appearance = (DrMacThemeChoice(rawValue: raw) ?? .auto).appearance }
}

// MARK: - Files the app keeps (inside its sandbox container, Caches: the system may reclaim them)

enum DrMacFiles {
    static let root: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("DrLibrary", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
    static var snapshot: URL { root.appendingPathComponent("snapshot.json") }
    /// Saved PDF copies, named by a hash of the whole record (see `DrPDFCache`).
    static let pdfCache = DrPDFCache(directory: root.appendingPathComponent("pdf", isDirectory: true))
    static func pdf(_ document: DrMacDocument) -> URL { pdfCache.file(kind: document.kind.rawValue, slug: document.slug) }
    static func body(_ slug: String) -> URL {
        root.appendingPathComponent("bodies", isDirectory: true)
            .appendingPathComponent(DrPDFPolicy.fileName(kind: "article", slug: slug)).deletingPathExtension().appendingPathExtension("txt")
    }
}

/// An article's text, from the site's own public shards (the ones the article page itself reads), kept for offline reading.
actor DrMacBodies {
    static let shared = DrMacBodies()
    private var meta: DrBodyMeta?
    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 20
        c.httpCookieStorage = nil
        return URLSession(configuration: c)
    }()

    enum Failure: Error { case offline, missing }

    func body(slug: String) async throws -> String {
        let file = DrMacFiles.body(slug)
        do {
            let text = try await fetch(slug: slug)
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data(text.utf8).write(to: file, options: .atomic)
            return text
        } catch {
            if let saved = try? String(contentsOf: file, encoding: .utf8), !saved.isEmpty { return saved }
            throw error
        }
    }

    private func fetch(slug: String) async throws -> String {
        if meta == nil { meta = try JSONDecoder().decode(DrBodyMeta.self, from: try await get(DrBodyShards.metaPath())) }
        guard let meta, let path = DrBodyShards.shardPath(slug: slug, meta: meta) else { throw Failure.missing }
        let shard: Data
        do { shard = try await get(path) } catch Failure.missing {
            // The index moved since it was read (a new publication): read it again next time.
            self.meta = nil
            throw Failure.missing
        }
        guard let text = DrBodyShards.body(slug: slug, shard: shard) else { throw Failure.missing }
        return text
    }

    private func get(_ path: String) async throws -> Data {
        guard let url = URL(string: path, relativeTo: DrMacModel.home)?.absoluteURL else { throw Failure.missing }
        let data: Data, response: URLResponse
        do { (data, response) = try await session.data(from: url) } catch { throw Failure.offline }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              (http.mimeType ?? "").lowercased().contains("json") else { throw Failure.missing }
        return data
    }
}

// MARK: - The model

@MainActor
final class DrMacModel: NSObject, ObservableObject {
    nonisolated static let home = URL(string: "https://dr-alfailakawi.com")!
    /// The only hosts the window itself may show. Everything else opens in the person's browser.
    nonisolated static let siteHosts: Set<String> = ["dr-alfailakawi.com", "www.dr-alfailakawi.com", "dr-alfailakawi.web.app"]

    enum Feed { case loading, live, saved, failed }

    @Published private(set) var section: DrMacSection
    @Published var path: [DrMacRoute] = []
    @Published var query = ""
    @Published var searchFocused = false
    @Published private(set) var snapshot = DrSnapshot()
    @Published private(set) var feed: Feed = .loading
    @Published private(set) var reading: [DrReadingEntry]
    @Published var textScale: Double { didSet { defaults.set(textScale, forKey: Keys.textScale) } }
    @Published var notice: String?

    @Published private(set) var webLoading = true
    @Published private(set) var webFailed = false
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    @Published var popup: WKWebView?
    /// The site page a shelf shows now (a book's or a paper's), nil on the shelf itself.
    @Published private(set) var shelfPage: String?
    /// The book or paper that page is about; it follows links followed inside the page.
    @Published private(set) var piece: DrMacPiece?
    /// The site is what the window shows: a web section, or a book's or paper's page over its shelf.
    var showsWeb: Bool { section.isWeb || (shelfPage != nil && path.isEmpty) }
    /// Set by the PDF reader while it is on screen, so ⌘P prints the document rather than the page behind it.
    var printDocument: (() -> Void)?
    /// Set by the PDF reader too: ⌘F then looks inside the open file.
    var findInDocument: (() -> Void)?

    let webView: WKWebView
    private let defaults = UserDefaults.standard
    private var readTask: Task<Void, Never>?
    private var noticeTask: Task<Void, Never>?
    private var downloadTargets: [ObjectIdentifier: URL] = [:]
    private var urlObservation: NSKeyValueObservation?
    private enum Keys { static let section = "dr.mac.section", reading = "dr.mac.reading", textScale = "dr.mac.textScale" }

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        // Nothing plays by itself: sound starts only when the person presses play.
        config.mediaTypesRequiringUserActionForPlayback = .all
        webView = WKWebView(frame: .zero, configuration: config)
        let stored = UserDefaults.standard
        section = DrMacSection(rawValue: stored.string(forKey: Keys.section) ?? "") ?? .home
        reading = DrReading.decode(stored.data(forKey: Keys.reading))
        let scale = stored.double(forKey: Keys.textScale)
        textScale = scale == 0 ? 1 : min(1.6, max(0.8, scale))
        super.init()
        // `window.print()` has no public hook in WKWebView on the Mac: the page's own print buttons are routed here.
        let controller = webView.configuration.userContentController
        controller.addUserScript(WKUserScript(
            source: "window.print = function () { window.webkit.messageHandlers.drPrint.postMessage(null); };",
            injectionTime: .atDocumentStart, forMainFrameOnly: true))
        controller.add(self, name: "drPrint")
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.underPageBackgroundColor = DrInk.canvasNS
        // The page's own router moves without a navigation: the piece follows the address shown.
        urlObservation = webView.observe(\.url, options: [.new]) { [weak self] web, _ in
            let url = web.url
            Task { @MainActor in self?.pageURLChanged(url) }
        }
        if let data = try? Data(contentsOf: DrMacFiles.snapshot), let text = String(data: data, encoding: .utf8),
           let saved = DrSnapshot.decode(text) {
            snapshot = saved
            feed = .saved
        }
        let start = section.webPath.flatMap { URL(string: $0, relativeTo: Self.home)?.absoluteURL } ?? Self.home
        webView.load(URLRequest(url: start))
    }

    // MARK: Moving around

    func go(_ new: DrMacSection) {
        closeShelfPage()
        path = []
        if section != new { section = new; defaults.set(new.rawValue, forKey: Keys.section) }
        if new != .search, new != .articles, new != .books, new != .research { query = "" }
        if let webPath = new.webPath { showWeb(webPath) }
        else if new == .site, webFailed || webView.url == nil { webView.load(URLRequest(url: Self.home)) }
    }

    func open(_ route: DrMacRoute) {
        if section.isWeb { go(.home) }
        // The piece's own file opens over its page (back returns to the page); anything else leaves the page.
        if case .pdf(let document) = route, document.slug == piece?.slug, shelfPage != nil {} else { closeShelfPage() }
        path.append(route)
    }

    func openBook(_ book: DrBook) {
        openPiece(DrMacPiece(kind: .book, slug: book.s, title: book.t, document: document(for: book)))
    }

    func openPaper(_ paper: DrPaper) {
        openPiece(DrMacPiece(kind: .paper, slug: paper.s, title: paper.ar.isEmpty ? paper.t : paper.ar, document: document(for: paper)))
    }

    /// The site's page of a book or a paper, over the shelf it was opened from (a web section goes to its shelf first).
    private func openPiece(_ new: DrMacPiece) {
        if section.isWeb { go(new.kind == .book ? .books : .research) }
        path = []
        shelfPage = URL(string: new.path, relativeTo: Self.home)?.path ?? new.path
        piece = new
        offerPiece(new)
        showWeb(new.path)
    }

    /// Back to the shelf: the page and its Handoff entry go.
    func closeShelfPage() {
        guard shelfPage != nil || piece != nil else { return }
        shelfPage = nil
        if let old = piece { piece = nil; endOffer(slug: old.slug) }
    }

    /// Handoff offers the page itself (the other device opens the same book or paper); the PDF reader offers its file.
    private func offerPiece(_ p: DrMacPiece) {
        offerReading(p.kind, slug: p.slug, title: p.title, position: 0, total: 0, document: false)
    }

    /// A link inside the page went to another book or paper (the piece follows), or away from them (nothing is offered).
    private func pageURLChanged(_ url: URL?) {
        guard shelfPage != nil, let url, isSite(url) else { return }
        guard let found = DrCatalog.piece(atPath: url.path) else {
            if let old = piece { piece = nil; endOffer(slug: old.slug) }
            return
        }
        if found.slug == piece?.slug { return }
        let next: DrMacPiece?
        switch found.kind {
        case .book: next = snapshot.books.first { $0.s == found.slug }.map { DrMacPiece(kind: .book, slug: $0.s, title: $0.t, document: document(for: $0)) }
        case .paper: next = snapshot.papers.first { $0.s == found.slug }.map { DrMacPiece(kind: .paper, slug: $0.s, title: $0.ar.isEmpty ? $0.t : $0.ar, document: document(for: $0)) }
        default: next = nil
        }
        if let old = piece { piece = nil; endOffer(slug: old.slug) }
        if let next { piece = next; if path.isEmpty { offerPiece(next) } }
    }

    /// One of the site's own pages, in the web section of this window.
    func openWeb(_ sitePath: String) {
        guard sitePath.hasPrefix("/"), !sitePath.hasPrefix("//") else { return }
        closeShelfPage()
        path = []
        query = ""
        let target = DrMacSection.web.first { $0.webPath == sitePath } ?? .site
        if section != target { section = target; defaults.set(target.rawValue, forKey: Keys.section) }
        showWeb(sitePath)
    }

    private func showWeb(_ sitePath: String) {
        guard let url = URL(string: sitePath, relativeTo: Self.home)?.absoluteURL, isSite(url) else { return }
        if !webFailed, let current = webView.url, current.path == url.path, isSite(current) { return }
        Task {
            // The page's own router first (no reload); a full load when the page is not there to answer.
            let js = "const nd = window.__nativeData; return nd ? nd.navigate(path) : false;"
            let answer = webFailed ? nil : try? await webView.callAsyncJavaScript(js, arguments: ["path": sitePath], in: nil, contentWorld: .page)
            if (answer as? Bool) != true, (answer as? NSNumber)?.boolValue != true { webView.load(URLRequest(url: url)) }
        }
    }

    func refresh() {
        if showsWeb {
            if webFailed { webView.load(URLRequest(url: webView.url ?? Self.home)) } else { webView.reload() }
            return
        }
        if webFailed || webView.url == nil { webView.load(URLRequest(url: Self.home)) } else { readSnapshot() }
    }

    func goBack() {
        if section.isWeb { if webView.canGoBack { webView.goBack() } }
        else if !path.isEmpty { path.removeLast() }
        else if let start = shelfPage {
            switch DrShelfPage.back(currentPath: webView.url?.path, startPath: start, webCanGoBack: webView.canGoBack) {
            case .web: webView.goBack()
            case .close: closeShelfPage()
            }
        }
    }
    func goForward() { if showsWeb, webView.canGoForward { webView.goForward() } }
    var backAvailable: Bool { section.isWeb ? canGoBack : (!path.isEmpty || shelfPage != nil) }

    func focusSearch() {
        if let findInDocument, !showsWeb, !path.isEmpty { findInDocument(); return }
        if showsWeb || !path.isEmpty { go(.search) }
        searchFocused = true
    }

    /// Typing outside a shelf that filters in place opens the search section.
    func queryChanged() {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        if !path.isEmpty || shelfPage != nil || ![.articles, .books, .research, .search].contains(section) { go(.search) }
    }

    func say(_ text: String) {
        notice = text
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if !Task.isCancelled { self?.notice = nil }
        }
    }

    // MARK: Links from outside (drahmad://, Handoff from the iPhone)

    /// `drahmad://article/<slug>` and `drahmad:///articles/<slug>` both open the piece itself.
    func openDeepLink(_ url: URL) {
        guard let target = DrDeepLink.target(url) else { return }
        open(target)
    }

    func continueActivity(_ activity: NSUserActivity) {
        // A piece read on the iPhone, the iPad or another Mac: open it here at the same place (the file itself when
        // the file was open there). The note is checked against the address it travels with (DrHandoff).
        if let r = DrHandoff.reading(userInfo: activity.userInfo, url: activity.webpageURL, base: Self.home) {
            continueReading(r)
            return
        }
        guard activity.activityType == DrHandoff.activityType, let url = activity.webpageURL,
              isSite(url), url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              let target = DrDeepLink.target(path: url.path) else { return }
        open(target)
    }

    private func open(_ target: DrDeepLink.Target) {
        switch target.shelf {
        case .articles:
            go(.articles)
            if let slug = target.slug { if let a = snapshot.articles.first(where: { $0.s == slug }) { open(.article(a)) } else { openWeb("/articles/" + slug) } }
        case .books:
            go(.books)
            if let slug = target.slug { if let b = snapshot.books.first(where: { $0.s == slug }) { openBook(b) } else { openWeb("/publications/" + slug) } }
        case .research:
            go(.research)
            if let slug = target.slug { if let p = snapshot.papers.first(where: { $0.s == slug }) { openPaper(p) } else { openWeb("/research/" + slug) } }
        }
    }

    private func continueReading(_ r: DrHandoff.Reading) {
        let e = r.entry
        let known: Bool
        switch e.kind {
        case .article: known = snapshot.articles.contains { $0.s == e.slug }
        case .book: known = snapshot.books.contains { $0.s == e.slug }
        case .paper: known = snapshot.papers.contains { $0.s == e.slug }
        }
        guard known else { open(DrDeepLink.Target(shelf: DrHandoff.shelf(for: e.kind), slug: e.slug)); return }
        // A place on the other device wins over this Mac's older one; «nothing read yet» never erases this Mac's place.
        if e.position > 0 {
            let title = e.title.isEmpty ? (DrReading.entry(e.kind, slug: e.slug, in: reading)?.title ?? "") : e.title
            recordReading(e.kind, slug: e.slug, title: title, position: e.position, total: e.total)
        }
        if e.kind == .article || r.document || e.position > 0 {
            resume(DrReading.entry(e.kind, slug: e.slug, in: reading) ?? e)
        } else {
            open(DrDeepLink.Target(shelf: DrHandoff.shelf(for: e.kind), slug: e.slug))
        }
        if let line = DrHandoff.whereLine(e) { say("تابعتَ من جهازك الآخر: " + line) }
    }

    // MARK: Handoff (this Mac's reading, offered to the person's iPhone, iPad or other Mac)

    private var handoff: NSUserActivity?

    /// The piece on screen and where the reader is in it. The iPhone opens the same piece (its file when `document`).
    func offerReading(_ kind: DrReadingEntry.Kind, slug: String, title: String, position: Int, total: Int, document: Bool) {
        guard let path = DrHandoff.sitePath(kind: kind, slug: slug),
              let url = URL(string: path, relativeTo: Self.home)?.absoluteURL else { return }
        let entry = DrReadingEntry(kind: kind, slug: slug, title: title, position: max(0, position), total: total, at: Date())
        let activity = handoff?.webpageURL == url ? handoff! : NSUserActivity(activityType: DrHandoff.activityType)
        activity.title = title
        activity.webpageURL = url
        activity.isEligibleForHandoff = true
        activity.isEligibleForSearch = false
        activity.isEligibleForPublicIndexing = false
        activity.userInfo = DrHandoff.userInfo(entry, document: document)
        activity.needsSave = true
        if activity !== handoff { handoff?.invalidate(); handoff = activity }
        activity.becomeCurrent()
    }

    /// The reader for this piece closed: nothing is offered any more.
    func endOffer(slug: String) {
        guard let h = handoff, (h.userInfo?[DrHandoff.Key.slug] as? String) == slug else { return }
        // The PDF reader closed back onto the piece's page: the page is offered again.
        if let piece, piece.slug == slug, showsWeb { offerPiece(piece); return }
        h.invalidate()
        handoff = nil
    }

    // MARK: Continue reading

    func recordReading(_ kind: DrReadingEntry.Kind, slug: String, title: String, position: Int, total: Int) {
        let entry = DrReadingEntry(kind: kind, slug: slug, title: title, position: max(0, position), total: total, at: Date())
        if let old = DrReading.entry(kind, slug: slug, in: reading), old.position == entry.position, old.total == entry.total { return }
        reading = DrReading.record(entry, in: reading)
        defaults.set(DrReading.encode(reading), forKey: Keys.reading)
    }

    func forgetReading(_ entry: DrReadingEntry) {
        reading = DrReading.remove(id: entry.id, from: reading)
        defaults.set(DrReading.encode(reading), forKey: Keys.reading)
    }

    func resume(_ entry: DrReadingEntry) {
        switch entry.kind {
        case .article:
            if let a = snapshot.articles.first(where: { $0.s == entry.slug }) { go(.articles); open(.article(a)) }
        case .book:
            if let b = snapshot.books.first(where: { $0.s == entry.slug }) {
                go(.books)
                openBook(b)
                if let doc = document(for: b) { open(.pdf(doc)) }
            }
        case .paper:
            if let p = snapshot.papers.first(where: { $0.s == entry.slug }) {
                go(.research)
                openPaper(p)
                if let doc = document(for: p) { open(.pdf(doc)) }
            }
        }
    }

    /// The book's file, only when the page publishes one and it lives on the site or its storage.
    func document(for book: DrBook) -> DrMacDocument? {
        guard let url = DrFormat.absoluteURL(book.pdf, base: Self.home), DrPDFPolicy.isAllowed(url, base: Self.home) else { return nil }
        return DrMacDocument(kind: .book, slug: book.s, title: book.t, url: url)
    }

    func document(for paper: DrPaper) -> DrMacDocument? {
        guard let url = DrFormat.absoluteURL(paper.pdf, base: Self.home), DrPDFPolicy.isAllowed(url, base: Self.home) else { return nil }
        return DrMacDocument(kind: .paper, slug: paper.s, title: paper.ar.isEmpty ? paper.t : paper.ar, url: url)
    }

    // MARK: The page's own reading (`window.__nativeData.snapshot()`, the same call the iPhone screens make)

    private func readSnapshot() {
        readTask?.cancel()
        if snapshot == DrSnapshot() { feed = .loading }
        readTask = Task { [weak self] in
            guard let self else { return }
            let script = "const nd = window.__nativeData; if (!nd) return null; return JSON.stringify(await nd.snapshot());"
            for attempt in 0..<12 {
                if Task.isCancelled { return }
                if let value = try? await self.webView.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: .page),
                   let text = value as? String, let data = DrSnapshot.decode(text) {
                    if Task.isCancelled { return }
                    self.snapshot = data
                    self.feed = .live
                    let file = DrMacFiles.snapshot
                    Task.detached(priority: .utility) { try? Data(text.utf8).write(to: file, options: .atomic) }
                    return
                }
                if attempt < 11 { try? await Task.sleep(nanoseconds: 500_000_000) }
            }
            if !Task.isCancelled { self.snapshotUnavailable() }
        }
    }

    private func snapshotUnavailable() {
        feed = snapshot == DrSnapshot() ? .failed : .saved
    }

    // MARK: Printing

    var canPrint: Bool { printDocument != nil || showsWeb }

    func printCurrent() {
        if let printDocument, !showsWeb { printDocument(); return }
        guard showsWeb, let window = webView.window else { return }
        let info = NSPrintInfo.shared.copy() as? NSPrintInfo ?? NSPrintInfo.shared
        info.horizontalPagination = .fit
        info.isVerticallyCentered = false
        let operation = webView.printOperation(with: info)
        operation.view?.frame = webView.bounds
        operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }

    // MARK: Addresses

    func isSite(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased(), url.port == nil || url.port == 443 else { return false }
        return Self.siteHosts.contains(host)
    }

    private func openExternally(_ url: URL) {
        guard let scheme = url.scheme?.lowercased(), ["https", "http", "mailto", "tel"].contains(scheme) else { return }
        NSWorkspace.shared.open(url)
    }

    func openInBrowser(_ raw: String) {
        guard let url = URL(string: raw), url.scheme?.lowercased() == "https" else { return }
        NSWorkspace.shared.open(url)
    }

    private func sheetWindow(for webView: WKWebView) -> NSWindow? { webView.window ?? NSApp.keyWindow ?? NSApp.mainWindow }
}

// MARK: - Navigation: only the site in this window, downloads to a place the person picks

extension DrMacModel: WKNavigationDelegate, WKDownloadDelegate {
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        guard webView === self.webView else { return }
        webLoading = true; webFailed = false; syncHistory()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === self.webView else { return }
        webLoading = false; webFailed = false; syncHistory()
        readSnapshot()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failed(webView, error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failed(webView, error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === self.webView else { return }
        webView.reload()
    }

    private func failed(_ webView: WKWebView, _ error: Error) {
        guard webView === self.webView else { return }
        let code = (error as NSError).code
        // A navigation replaced by another, or one handed to a download, is not a failure.
        if code == NSURLErrorCancelled || code == 102 { webLoading = false; return }
        webLoading = false; webFailed = true; syncHistory()
        snapshotUnavailable()
    }

    private func syncHistory() {
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if action.shouldPerformDownload { decisionHandler(.download); return }
        guard let url = action.request.url else { decisionHandler(.cancel); return }
        // The allowlist governs what the WINDOW shows. Frames inside a page (a video, a map) are the page's business.
        guard action.targetFrame?.isMainFrame ?? true else { decisionHandler(.allow); return }
        let scheme = url.scheme?.lowercased() ?? ""
        if scheme == "about" || isSite(url) { decisionHandler(.allow); return }
        if scheme == "blob", url.absoluteString.hasPrefix("blob:https://\(Self.home.host ?? "")/") { decisionHandler(.allow); return }
        openExternally(url)
        decisionHandler(.cancel)
        closeIfEmptyPopup(webView)
    }

    /// A script-opened window whose only navigation went to the browser (or became a download) has nothing to
    /// show: its sheet closes by itself instead of staying up blank.
    private func closeIfEmptyPopup(_ webView: WKWebView) {
        guard webView === popup else { return }
        let committed = webView.url.map { $0.scheme?.lowercased() != "about" && !$0.absoluteString.isEmpty } ?? false
        if !committed { popup = nil }
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        let disposition = (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")?.lowercased() ?? ""
        if response.isForMainFrame, !response.canShowMIMEType || disposition.hasPrefix("attachment") { decisionHandler(.download) }
        else { decisionHandler(.allow) }
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
        closeIfEmptyPopup(webView)
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
        closeIfEmptyPopup(webView)
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String,
                  completionHandler: @escaping (URL?) -> Void) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedFilename
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        panel.canCreateDirectories = true
        panel.prompt = "حفظ"
        let finish: (NSApplication.ModalResponse) -> Void = { [weak self] result in
            guard result == .OK, let url = panel.url else { completionHandler(nil); return }
            // The panel already asked about replacing; WebKit refuses to write over an existing file.
            try? FileManager.default.removeItem(at: url)
            self?.downloadTargets[ObjectIdentifier(download)] = url
            completionHandler(url)
        }
        // The main window, not a popup's sheet: that sheet may be closing (its only job was this download).
        if let window = sheetWindow(for: webView), window.attachedSheet == nil { panel.beginSheetModal(for: window, completionHandler: finish) }
        else { finish(panel.runModal()) }
    }

    func downloadDidFinish(_ download: WKDownload) {
        if let url = downloadTargets.removeValue(forKey: ObjectIdentifier(download)) {
            say("حُفظ الملف: \(url.lastPathComponent)")
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        downloadTargets.removeValue(forKey: ObjectIdentifier(download))
        if (error as NSError).code != NSURLErrorCancelled { say("تعذّر تنزيل الملف. حاول مرة أخرى.") }
    }
}

// MARK: - What the page may ask the window for

extension DrMacModel: WKUIDelegate, WKScriptMessageHandler {
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "حسناً")
        present(alert, for: webView) { _ in completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (Bool) -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "موافق")
        alert.addButton(withTitle: "إلغاء")
        present(alert, for: webView) { completionHandler($0 == .alertFirstButtonReturn) }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        let alert = NSAlert()
        alert.messageText = prompt
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        field.stringValue = defaultText ?? ""
        field.alignment = .right
        field.baseWritingDirection = .rightToLeft
        alert.accessoryView = field
        alert.addButton(withTitle: "موافق")
        alert.addButton(withTitle: "إلغاء")
        alert.window.initialFirstResponder = field
        present(alert, for: webView) { completionHandler($0 == .alertFirstButtonReturn ? field.stringValue : nil) }
    }

    private func present(_ alert: NSAlert, for webView: WKWebView, _ done: @escaping (NSApplication.ModalResponse) -> Void) {
        if let window = sheetWindow(for: webView) { alert.beginSheetModal(for: window, completionHandler: done) }
        else { done(alert.runModal()) }
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.prompt = "اختيار"
        if let window = sheetWindow(for: webView) {
            panel.beginSheetModal(for: window) { completionHandler($0 == .OK ? panel.urls : nil) }
        } else {
            completionHandler(panel.runModal() == .OK ? panel.urls : nil)
        }
    }

    /// A link that asks for a new window: another site goes to the browser, a plain link on this site opens
    /// here, and a real script-opened window gets a real child web view in a sheet of this window.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        let url = action.request.url
        let blank = url == nil || url?.absoluteString.isEmpty == true || url?.scheme?.lowercased() == "about"
        if let url, !blank, !isSite(url) { openExternally(url); return nil }
        if !blank, action.navigationType == .linkActivated, webView === self.webView { webView.load(action.request); return nil }
        // A second `window.open` while a sheet is up: the sheet shows the newest window (it is keyed by the web
        // view, so SwiftUI swaps the view inside rather than keeping the old one).
        let child = WKWebView(frame: .zero, configuration: configuration)
        child.navigationDelegate = self
        child.uiDelegate = self
        popup = child
        return child
    }

    func webViewDidClose(_ webView: WKWebView) { if webView === popup { popup = nil } }

    /// The site uses neither the camera nor the microphone (its own Permissions-Policy turns both off).
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(.deny)
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "drPrint", message.frameInfo.isMainFrame, message.webView === webView, showsWeb else { return }
        printCurrent()
    }
}
