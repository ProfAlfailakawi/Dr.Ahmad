import SwiftUI
import WebKit
import Combine
import QuickLook

// MARK: - The app's identity for the shared kit (the site's own tokens, DESIGN.md, not new ones)

enum DrConfig {
    /// The address the web view loads (capacitor.config.json `server.url`).
    static let baseURL: URL = {
        if let url = Bundle.main.url(forResource: "capacitor.config", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let s = (o["server"] as? [String: Any])?["url"] as? String, let u = URL(string: s) { return u }
        return URL(string: "https://dr-alfailakawi.com")!
    }()

    /// Call once at launch, before anything reads `KitConfig.current` or `KitTheme`.
    /// The blue is the shell's own (`ShellBrand.primary` #2B4C7E); surfaces, ink and the evening blue are the site's.
    static func install() {
        // The admin pages never travel by Handoff (nor are they opened from it).
        KitContinuity.extraDeny = ["/admin", "/mihwar"]
        KitConfig.current = KitConfig(
            appName: "د. أحمد الفيلكاوي", baseURL: baseURL,
            accentLight: "#2B4C7E", accentDark: "#84A9CA",
            backgroundLight: "#FCFCFA", backgroundDark: "#0F1115",
            cacheNamespace: "dr-alfailakawi", sessionCookieName: "none")
        KitTheme.palette = KitPalette(
            surface: ("#F4F5F3", "#171A1F"), surfaceRaised: ("#FFFFFF", "#1F2329"),
            separator: ("#E6E7E5", "#2A2E35"),
            textPrimary: ("#15161A", "#ECEAE4"), textSecondary: ("#4E545E", "#C4C7CC"),
            success: ("#2E7D5B", "#58B88C"), warning: ("#8F5A28", "#D6B78F"),
            danger: ("#B3261E", "#F0867F"), info: ("#3E5C78", "#84A9CA"))
    }

    /// The ember the site keeps for what is heard (the player and the majlis).
    static var ember: Color { .kitDynamic(light: "#8F5A28", dark: "#D6B78F") }
}

// MARK: - The page's own reading

/// The content (articles, books, papers, episodes) is read from the page itself (`window.__nativeData`,
/// src/native/nativeData.ts): the page has already merged the bundled content with Firestore, so there is one
/// merge, not two. Nothing here signs anyone in: the site has no visitor accounts.
@MainActor
final class DrNative: ObservableObject {
    static let shared = DrNative()

    let session: KitSession
    let feed = KitResource<DrSnapshot>()
    @Published private(set) var revision = 0
    /// A page of the site asked for from outside (Spotlight, the widget): the native screen that owns it opens it in the web layer.
    @Published var pendingPath: String?
    /// A book or a paper asked for from outside (Shortcuts, Spotlight, Handoff): «الكتب والأبحاث» opens its native page.
    @Published var pendingRoute: DrLibraryRoute?
    /// The book or paper whose full page the web layer shows now (Handoff and the file follow it).
    @Published var webPiece: DrWebPiece?
    /// Words asked for from Shortcuts: «المقالات» opens with them already in its search field.
    @Published var pendingQuery: String?
    /// «للقراءة لاحقاً» asked for from outside (the share sheet): «المقالات» shows the list.
    @Published var showReadLater = false
    /// The Duo open book was on screen: folding carries its article over (DrHost.carryOver).
    var bookWasOpen = false
    /// An episode asked for from Shortcuts or Spotlight: «استمع» shows it ready, paused, until the person presses play.
    @Published var cuedEpisode: String?
    /// One short line after a reading arrived from the person's other device («الصفحة 48 من 210»), shown for a moment.
    @Published var handoffNote: String?
    private var noteTask: Task<Void, Never>?

    func showHandoffNote(_ text: String) {
        handoffNote = text
        noteTask?.cancel()
        noteTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            if !Task.isCancelled { self?.handoffNote = nil }
        }
    }

    /// The last reading on this device (the cache the screens open from), for Shortcuts and Spotlight when the page
    /// has not been read in this launch yet. Empty when nothing was ever read.
    var cachedSnapshot: DrSnapshot {
        if let v = feed.value { return v }
        return store.load(DrSnapshot.self, key: "snapshot")?.value ?? DrSnapshot()
    }
    private var refreshTask: Task<Void, Never>?
    private var lastRefresh = Date.distantPast

    var store: KitStore { session.store }
    var snapshot: DrSnapshot { feed.value ?? DrSnapshot() }

    init() {
        DrConfig.install()
        let cfg = URLSessionConfiguration.default
        cfg.requestCachePolicy = .reloadRevalidatingCacheData
        session = KitSession(config: KitConfig.current, configuration: cfg)
        // One public reading for everybody: a fixed key keeps the offline cache between launches.
        session.setIdentity("public")
    }

    /// The page said its content moved: re-read, at most every 1.5 seconds.
    func pageMoved() {
        revision += 1
        guard refreshTask == nil else { return }
        let wait = max(0, 1.5 - Date().timeIntervalSince(lastRefresh))
        refreshTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            await self?.refresh()
            self?.refreshTask = nil
        }
    }

    func refresh(force: Bool = true) async {
        lastRefresh = Date()
        await feed.load(key: "snapshot", store: store, force: force) { [weak self] in
            guard let self else { throw KitError.cancelled }
            return try await self.readSnapshot()
        }
        if let s = feed.value, !isStale { DrCompanion.shared.update(from: s) }
        if hasFreshReading { await DrLaterStore.shared.drain() }
    }

    private var isStale: Bool { if case .loaded(_, true, _) = feed.state { return true }; return false }

    /// A reading of the page itself arrived in this launch (not only the cache from an earlier one).
    var hasFreshReading: Bool { if case .loaded(_, false, _) = feed.state { return true }; return false }

    /// The web view's address moved (a link inside the page, its own back button): the piece follows the page shown,
    /// so Handoff and the file button never speak of a book the person has left.
    func pageURLChanged(_ url: URL?) {
        guard let url else { return }
        // Before web-first, only a piece the native list had opened could follow the page (webPiece != nil).
        // «الكتب والأبحاث» is web-first now, so the person reaches books and papers by links inside the page:
        // any book or paper page shown becomes the piece too, and gets the file capsule and Handoff.
        guard webPiece != nil || DrScreen.library.webFirst else { return }
        guard let found = DrCatalog.piece(atPath: url.path), found.kind == .book || found.kind == .paper else { webPiece = nil; return }
        let kind: DrLibraryRoute.Kind = found.kind == .book ? .book : .paper
        if let current = webPiece, kind == current.kind, found.slug == current.slug { return }
        webPiece = DrWebPiece.find(DrLibraryRoute(kind: kind, slug: found.slug), in: cachedSnapshot)
    }

    private static let readScript = #"""
    const nd = window.__nativeData;
    if (!nd) return null;
    return JSON.stringify(await nd.snapshot());
    """#

    private func readSnapshot() async throws -> DrSnapshot {
        guard let webView = ShellModel.shared.bridge.webView else { throw KitError.offline }
        // The page publishes a moment after it loads: wait for it a few seconds before calling it offline.
        for attempt in 0..<12 {
            if Task.isCancelled { throw KitError.cancelled }
            let any: Any?
            do { any = try await webView.callAsyncJavaScript(Self.readScript, arguments: [:], in: nil, contentWorld: .page) }
            catch { any = nil }
            if let text = any as? String {
                guard let s = DrSnapshot.decode(text) else { throw KitError.decoding("snapshot") }
                return s
            }
            if attempt < 11 { try? await Task.sleep(nanoseconds: 500_000_000) }
        }
        throw KitError.offline
    }

    // MARK: Native → page

    /// Open one of the site's pages in the web view (the page's own router). False when the page refuses the path.
    @discardableResult
    func navigate(_ path: String) async -> Bool {
        guard let webView = ShellModel.shared.bridge.webView else { return false }
        let js = "const nd = window.__nativeData; return nd ? nd.navigate(path) : false;"
        let r = try? await webView.callAsyncJavaScript(js, arguments: ["path": path], in: nil, contentWorld: .page)
        return (r as? Bool) ?? ((r as? NSNumber)?.boolValue ?? false)
    }

    /// The same submission the web form makes (`/api/contact`, then the direct write as the fallback).
    /// One send at a time, app-wide: leaving the screen and coming back, or a second tap, never sends the message twice.
    @Published private(set) var contactSending = false

    func sendContact(name: String, email: String, topic: String, message: String, reference: String) async throws {
        guard !contactSending else { throw KitError.server(0, "رسالتك قيد الإرسال الآن، انتظر قليلاً.") }
        guard let webView = ShellModel.shared.bridge.webView else { throw KitError.offline }
        contactSending = true
        defer { contactSending = false }
        let js = """
        const nd = window.__nativeData;
        if (!nd) return 'offline';
        try { return (await nd.sendContact({ name: name, email: email, topic: topic, message: message, reference: reference })) ? 'ok' : 'fail'; }
        catch (e) { return 'fail'; }
        """
        let r = try? await webView.callAsyncJavaScript(js, arguments: ["name": name, "email": email, "topic": topic, "message": message, "reference": reference], in: nil, contentWorld: .page)
        switch r as? String {
        case "ok": return
        case "offline": throw KitError.offline
        default: throw KitError.server(0, "تعذّر إرسال الرسالة. حاول مرة أخرى بعد قليل.")
        }
    }

    func audioPosition(of src: String) async -> Double {
        guard let webView = ShellModel.shared.bridge.webView else { return 0 }
        let r = try? await webView.callAsyncJavaScript("const nd = window.__nativeData; return nd ? nd.audioPosition(src) : 0;", arguments: ["src": src], in: nil, contentWorld: .page)
        return (r as? NSNumber)?.doubleValue ?? 0
    }

    func saveAudioPosition(_ src: String, seconds: Double) {
        guard let webView = ShellModel.shared.bridge.webView else { return }
        Task { _ = try? await webView.callAsyncJavaScript("const nd = window.__nativeData; if (nd) nd.saveAudioPosition(src, s);", arguments: ["src": src, "s": seconds], in: nil, contentWorld: .page) }
    }
}

/// A book or paper page of «الكتب والأبحاث», asked for from outside the screen.
struct DrLibraryRoute: Equatable {
    enum Kind: Equatable { case book, paper }
    var kind: Kind
    var slug: String
    /// Open the paper's file (Quick Look) at once: it was open on the other device.
    var openDocument = false
}

/// A book or a paper whose full page is open in the web layer. The page is the web's (its table of contents, evidence
/// passport, citations…); the app keeps what only it can add: the Handoff entry for the Mac reader and the Quick Look file.
struct DrWebPiece: Equatable {
    var kind: DrLibraryRoute.Kind
    var slug: String
    var title: String
    var pdf: URL?

    var path: String {
        let enc = slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? slug
        return (kind == .book ? "/publications/" : "/research/") + enc
    }
    var readingKind: DrReadingEntry.Kind { kind == .book ? .book : .paper }

    init(book: DrBook) {
        kind = .book; slug = book.s; title = book.t
        pdf = DrFormat.absoluteURL(book.pdf, base: DrConfig.baseURL).flatMap { DrPDFPolicy.isAllowed($0, base: DrConfig.baseURL) ? $0 : nil }
    }
    init(paper: DrPaper) {
        kind = .paper; slug = paper.s; title = paper.ar.isEmpty ? paper.t : paper.ar
        pdf = DrFormat.absoluteURL(paper.pdf, base: DrConfig.baseURL).flatMap { DrPDFPolicy.isAllowed($0, base: DrConfig.baseURL) ? $0 : nil }
    }

    /// The piece a route names, once the reading holds it.
    static func find(_ route: DrLibraryRoute, in snap: DrSnapshot) -> DrWebPiece? {
        switch route.kind {
        case .book: return snap.books.first { $0.s == route.slug }.map(DrWebPiece.init(book:))
        case .paper: return snap.papers.first { $0.s == route.slug }.map(DrWebPiece.init(paper:))
        }
    }
}

/// The file of a book or paper, previewed with Quick Look. The download runs in `URLSession` off the main actor and
/// writes straight to disk; the address, the answer's type and size, and the file's first bytes are all checked by
/// `DrPDFPolicy` before Quick Look is given anything.
@MainActor
final class DrPDFPreview: ObservableObject {
    @Published var url: URL?
    @Published private(set) var downloading = false
    /// 0...1 while the size is known, nil until then.
    @Published private(set) var progress: Double?
    @Published var failed = false
    private var file: URL?
    private var task: Task<Void, Never>?

    func open(_ remote: URL) {
        guard !downloading, url == nil else { return }
        task?.cancel()
        task = Task { await fetch(remote) }
    }

    func cancel() {
        task?.cancel()
        task = nil
    }

    func close() {
        cancel()
        url = nil
        discard()
    }

    /// Quick Look may still be closing the file: remove it a moment later (the folder is also emptied at launch).
    func discard() {
        guard let old = file, url == nil else { return }
        file = nil
        Task.detached(priority: .utility) {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            try? FileManager.default.removeItem(at: old)
        }
    }

    private func fetch(_ remote: URL) async {
        downloading = true
        progress = nil
        defer { downloading = false; progress = nil }
        let local = DrPDFPolicy.newTemporaryFile()
        do {
            let got = try await DrPDFDownload.fetch(remote, base: DrConfig.baseURL, to: local) { value in
                Task { @MainActor [weak self] in if self?.downloading == true { self?.progress = value } }
            }
            if Task.isCancelled { try? FileManager.default.removeItem(at: got); return }
            file = got
            url = got
        } catch {
            try? FileManager.default.removeItem(at: local)
            if !(error is CancellationError), !Task.isCancelled { failed = true }
        }
    }
}

// MARK: - Which destinations have a native screen

enum DrScreen: Equatable {
    case articles, library, listen, contact, card

    static func screen(for id: String) -> DrScreen? {
        switch id {
        case "/articles": return .articles
        case "/publications": return .library
        case "/listen": return .listen
        case "/contact": return .contact
        case "/card": return .card
        default: return nil
        }
    }

    /// The native screen that owns a page of the site, if any (a universal link opens there).
    static func owner(of path: String) -> DrScreen? {
        [DrScreen.articles, .library, .listen, .contact, .card].first { screen in
            let roots = screen == .library ? ["/publications", "/research"] : [screen.webPath]
            return roots.contains { path == $0 || path.hasPrefix($0 + "/") }
        }
    }

    /// Pages of the site this screen owns (a path asked for from outside opens in the screen that owns it).
    func owns(_ path: String) -> Bool {
        switch self {
        case .library: return path.hasPrefix("/publications") || path.hasPrefix("/research")
        default: return path.hasPrefix(webPath)
        }
    }

    /// Web-first (design/wow, Dec 2026): «الكتب والأبحاث» shows the site's own pages (covers at their true ratio,
    /// the book contents, citations, the research passport), with the native file capsule and Handoff kept on top.
    /// The other screens stay native for what only they have: Lock Screen playback (استمع), the read-later list
    /// (المقالات), the share-sheet draft (تواصل) and Wallet (البطاقة).
    var webFirst: Bool { self == .library }

    /// A tab that shows the web page (no native screen, or a web-first one): its rail needs the top capsule.
    static func showsWeb(id: String) -> Bool { screen(for: id).map(\.webFirst) ?? true }

    /// The page that is the full version of this screen.
    var webPath: String {
        switch self {
        case .articles: return "/articles"
        case .library: return "/publications"
        case .listen: return "/listen"
        case .contact: return "/contact"
        case .card: return "/card"
        }
    }
}

// MARK: - The native layer over the web view

/// The page keeps running under the native screen (the single web view of the shell), so «افتح في الويب»
/// is one fade away and nothing is lost: heavy screens (the article reader, the PDF, print) stay web.
struct DrHost<Content: View>: View {
    let screen: DrScreen
    let placement: ShellPlacement
    var stopsAtBottomBar = false
    var ignoredEdges: Edge.Set = [.top, .bottom]
    @ViewBuilder var native: (_ openWeb: @escaping (String) -> Void) -> Content
    @ObservedObject private var model = DrNative.shared
    @ObservedObject private var player = DrPlayer.shared
    @State private var showWeb = false
    /// Web-first screens always show their page; the native layer only adds its chrome (file capsule, Handoff).
    private var webShown: Bool { showWeb || screen.webFirst || bookShown }
    /// «كتاب مفتوح»: iPhone Duo open flat shows the web's articles page (list and reading on either side of the fold).
    @State private var wide = false
    @State private var preferNative = false
    private var bookCapable: Bool { screen == .articles && placement == .split && wide }
    private var bookShown: Bool { bookCapable && !preferNative && !showWeb }
    @ObservedObject private var shell = ShellModel.shared
    @State private var showPlayer = false
    @StateObject private var preview = DrPDFPreview()
    /// The piece Handoff offers now (so it can be withdrawn when the page closes).
    @State private var advertised: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            WebSlot(placement: placement, stopsAtBottomBar: stopsAtBottomBar)
                .duoTabLoading()
                .ignoresSafeArea(edges: ignoredEdges)
                .accessibilityHidden(!webShown)
                .allowsHitTesting(webShown)
            if !webShown {
                native { toggle(true, path: $0) }
                    .background(KitTheme.background.ignoresSafeArea())
                    .safeAreaInset(edge: .bottom, spacing: 0) { if player.current != nil { MiniPlayer { showPlayer = true } } }
                    .transition(KitMotion.page(reduce: reduceMotion))
            }
        }
        .overlay(alignment: .bottomLeading) {
            // In the split view these live in the title bar (never floating over the page).
            if webShown && placement != .split {
                HStack(spacing: 10) {
                    if !screen.webFirst {
                        Button { toggle(false, path: nil) } label: {
                            capsule("الشاشة الأصلية", "rectangle.on.rectangle.angled")
                        }
                        .buttonStyle(KitPress())
                        .foregroundStyle(KitTheme.accent)
                    }
                    if let piece = model.webPiece, let pdf = piece.pdf { fileButton(piece, pdf) }
                }
                .padding(14)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .duoMenuBar(shown: placement == .split && webShown && (shell.sidebarAway || !screen.webFirst || model.webPiece?.pdf != nil),
                    title: shell.label(for: shell.active ?? screen.webPath), open: { shell.showSidebar() }) {
            if !screen.webFirst {
                Button { toggle(false, path: nil) } label: { Image(systemName: "rectangle.on.rectangle.angled") }
                    .accessibilityLabel("الشاشة الأصلية")
            }
            if let piece = model.webPiece, let pdf = piece.pdf { fileButton(piece, pdf) }
            ShellRailButtons()
        }
        .background(GeometryReader { g in
            Color.clear
                .onAppear { measure(g.size) }
                .onChange(of: g.size) { measure($0) }
        })
        .onReceive(shell.$webLayerRequest) { request in
            guard let request, placement == .split, Date().timeIntervalSince(request) < 1 else { return }
            if !webShown { toggle(true, path: nil) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { shell.openSiteMenu() }
        }
        .onChange(of: bookShown) { shown in
            if shown { model.bookWasOpen = true; advertise() } else if !bookCapable { carryOver() }
        }
        .onChange(of: model.showReadLater) { v in if v { preferNative = true } }
        .onAppear {
            if screen == .articles && (model.pendingQuery != nil || model.showReadLater) { preferNative = true }
            if placement == .tabs { carryOver() }
        }
        .overlay(alignment: .top) {
            if let note = model.handoffNote {
                Label(note, systemImage: "macbook.and.iphone")
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(KitTheme.separator, lineWidth: 0.5))
                    .foregroundStyle(KitTheme.accent)
                    .padding(.top, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .onTapGesture { model.handoffNote = nil }
            }
        }
        .animation(KitMotion.animation(KitMotion.pageAnimation, reduce: reduceMotion), value: model.handoffNote)
        .sheet(isPresented: $showPlayer) { NowPlayingSheet() }
        .quickLookPreview($preview.url)
        .alert("تعذّرت معاينة الملف", isPresented: $preview.failed) {
            Button("حسناً", role: .cancel) {}
        } message: {
            Text("تحقق من الاتصال ثم أعد المحاولة.")
        }
        .onChange(of: preview.url) { u in
            if u == nil { preview.discard() }
            advertise()
        }
        .onChange(of: model.webPiece) { p in
            // The page moved to another piece (or away from one): its file is no longer the one on screen.
            if p?.slug != advertised, preview.url != nil || preview.downloading { preview.close() }
            advertise()
        }
        .onChange(of: model.pendingPath) { _ in consumePending() }
        .onChange(of: model.pendingRoute) { _ in takeRoute() }
        .onChange(of: model.revision) { _ in takeRoute() }
        // Only the books host owns the piece: another tab's host leaving must not clear a piece the books host just opened.
        .onDisappear { if screen == .library { closePiece() } }
        .onChange(of: model.pendingQuery) { q in if q != nil, screen == .articles, webShown { toggle(false, path: nil) } }
        .onChange(of: model.cuedEpisode) { e in if e != nil, screen == .listen, webShown { toggle(false, path: nil) } }
        .onAppear { consumePending(); takeRoute() }
    }

    private func measure(_ size: CGSize) {
        let now = shell.isDuo && size.width >= 820 && size.width > size.height && size.height >= 500
        if now != wide { wide = now }
    }

    /// Folding keeps the place: the article picked in the open book opens in the reader of the narrow screen.
    private func carryOver() {
        guard screen == .articles, model.bookWasOpen, let webView = shell.bridge.webView else { return }
        model.bookWasOpen = false
        let js = "location.pathname.indexOf('/articles/')===0?location.pathname:(sessionStorage.getItem('duo-book:selected')?'/articles/'+sessionStorage.getItem('duo-book:selected'):'')"
        webView.evaluateJavaScript(js) { value, _ in
            guard let path = value as? String, !path.isEmpty else { return }
            toggle(true, path: path.removingPercentEncoding ?? path)
        }
    }

    private func capsule(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(KitTheme.separator, lineWidth: 0.5))
    }

    /// The book's sample or the paper's file, in Quick Look (the web page's own link opens it in the web view instead).
    @ViewBuilder
    private func fileButton(_ piece: DrWebPiece, _ pdf: URL) -> some View {
        if preview.downloading {
            Button { preview.cancel() } label: {
                HStack(spacing: 8) {
                    if let p = preview.progress { ProgressView(value: p).frame(width: 54) } else { ProgressView().controlSize(.small) }
                    Text("إلغاء").font(.subheadline.weight(.semibold))
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(KitTheme.separator, lineWidth: 0.5))
            }
            .buttonStyle(KitPress())
            .foregroundStyle(KitTheme.accent)
            .accessibilityLabel("إلغاء تنزيل الملف")
            .accessibilityValue(preview.progress.map(DrReading.percent) ?? "")
        } else {
            Button { KitHaptics.tap(); preview.open(pdf) } label: {
                capsule(piece.kind == .book ? "عيّنة الكتاب PDF" : "ملف البحث PDF", "doc.richtext")
            }
            .buttonStyle(KitPress())
            .foregroundStyle(KitTheme.accent)
            .accessibilityHint("يعرض الملف في معاينة الجهاز")
        }
    }

    /// A book or paper asked for from outside (Shortcuts, Spotlight, Handoff): its full page opens in the web layer,
    /// and its file too when it was open on the other device. Waits until the reading holds it (a cold launch).
    private func takeRoute() {
        guard screen == .library, let r = model.pendingRoute else { return }
        let piece = DrWebPiece.find(r, in: model.cachedSnapshot)
        switch DrPendingRoute.decide(found: piece != nil, freshReading: model.hasFreshReading) {
        case .wait: return
        case .drop: model.pendingRoute = nil; return
        case .open: break
        }
        guard let piece else { return }
        model.pendingRoute = nil
        model.webPiece = piece
        toggle(true, path: piece.path)
        if r.openDocument, let pdf = piece.pdf { preview.open(pdf) }
    }

    /// Handoff follows what is on screen: the piece (its file while Quick Look shows it), or nothing of ours.
    private func advertise() {
        if let piece = model.webPiece, webShown {
            advertised = piece.slug
            ShellContinuity.shared.showReading(piece.readingKind, slug: piece.slug, title: piece.title, document: preview.url != nil)
        } else if let old = advertised {
            advertised = nil
            ShellContinuity.shared.endReading(slug: old)
        }
    }

    private func closePiece() {
        guard screen == .library, model.webPiece != nil || advertised != nil else { return }
        preview.close()
        model.webPiece = nil
        advertise()
    }

    private func consumePending() {
        guard let p = model.pendingPath, screen.owns(p) else { return }
        model.pendingPath = nil
        toggle(true, path: p)
    }

    private func toggle(_ web: Bool, path: String?) {
        KitHaptics.select()
        if bookCapable { preferNative = !web }
        if web {
            let target = path ?? screen.webPath
            Task { await DrNative.shared.navigate(target) }
        } else {
            // Back to the list: the page goes back to the section's own page so the tab it shows stays true.
            Task { await DrNative.shared.navigate(screen.webPath) }
        }
        withAnimation(KitMotion.animation(KitMotion.pageAnimation, reduce: reduceMotion)) { showWeb = web }
        if !web { closePiece() } else { advertise() }
    }
}

/// A navigation stack of its own on a tab or in the split view's detail; none when pushed inside «المزيد».
struct DrNav<Content: View>: View {
    var embedded: Bool
    @ViewBuilder var content: Content
    var body: some View {
        if embedded { content } else { NavigationStack { content } }
    }
}

/// «افتح في الويب» and refresh in every native screen's navigation bar.
struct DrToolbar: ToolbarContent {
    var openWeb: () -> Void
    var refresh: (() -> Void)?
    /// A screen's own tools. On iPhone Duo closed they sit inside «المزيد», so the side capsule keeps one shape.
    var extra: AnyView? = nil
    @ObservedObject private var shell = ShellModel.shared

    private var menu: some View {
        Menu {
            if let refresh { Button { refresh() } label: { Label("تحديث", systemImage: "arrow.clockwise") }.keyboardShortcut("r", modifiers: .command) }
            Button { openWeb() } label: { Label("افتح هذه الشاشة في الويب", systemImage: "safari") }
            if shell.duoSideRail, let extra { extra }
            if shell.offersSiteMenu {
                Button {
                    openWeb()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { shell.openSiteMenu() }
                } label: { Label("صفحات الموقع", systemImage: "line.3.horizontal") }
            }
        } label: { Image(systemName: "ellipsis.circle") }
            .accessibilityLabel("المزيد من الخيارات")
    }

    var body: some ToolbarContent {
        ToolbarItem(placement: .navigationBarLeading) {
            if shell.sidebarAway {
                Button { shell.showSidebar() } label: { Image(systemName: "sidebar.leading") }
                    .accessibilityLabel("القائمة")
            }
        }
        // One group, as in الجدول: on iPhone Duo closed it is the single capsule at the top of the side bar,
        // search first there, as over a web tab.
        ToolbarItemGroup(placement: .primaryAction) {
            if shell.duoSideRail {
                ShellRailButtons(siteMenu: false)
                menu
            } else {
                menu
                ShellRailButtons(siteMenu: false)
            }
        }
    }
}

/// What the shell shows for one destination: the native screen where there is one, the web page otherwise.
struct DrContent: View {
    @ObservedObject var model: ShellModel
    let id: String
    let placement: ShellPlacement
    var stopsAtBottomBar = false
    var ignoredEdges: Edge.Set = [.top, .bottom]
    var embedded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // A calm change between native and web (and between screens): a soft fade, none when Reduce Motion is on.
        Group {
            if let screen = DrScreen.screen(for: id) {
                DrHost(screen: screen, placement: placement, stopsAtBottomBar: stopsAtBottomBar, ignoredEdges: ignoredEdges) { openWeb in
                    DrScreens.view(screen, openWeb: openWeb, embedded: embedded)
                }
                .id(screen.webPath)
                .transition(KitMotion.page(reduce: reduceMotion))
            } else {
                WebSlot(placement: placement, stopsAtBottomBar: stopsAtBottomBar)
                    .duoTabLoading()
                    .ignoresSafeArea(edges: ignoredEdges)
                    .duoMenuBar(shown: placement == .split && model.sidebarAway, title: model.label(for: id),
                                open: { model.showSidebar() }) { ShellRailButtons() }
                    .onReceive(model.$webLayerRequest) { request in
                        guard let request, placement == .split, Date().timeIntervalSince(request) < 1 else { return }
                        model.openSiteMenu()
                    }
                    .transition(KitMotion.page(reduce: reduceMotion))
            }
        }
        .animation(KitMotion.animation(KitMotion.pageAnimation, reduce: reduceMotion), value: id)
    }
}

@MainActor
enum DrScreens {
    @ViewBuilder
    static func view(_ screen: DrScreen, openWeb: @escaping (String) -> Void, embedded: Bool) -> some View {
        switch screen {
        case .articles: ArticlesScreen(openWeb: openWeb, embedded: embedded)
        case .library: LibraryScreen(openWeb: openWeb, embedded: embedded)
        case .listen: ListenScreen(openWeb: openWeb, embedded: embedded)
        case .contact: ContactScreen(openWeb: openWeb, embedded: embedded)
        case .card: CardScreen(openWeb: openWeb, embedded: embedded)
        }
    }
}
