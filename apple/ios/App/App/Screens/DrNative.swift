import SwiftUI
import WebKit
import Combine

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
    /// Words asked for from Shortcuts: «المقالات» opens with them already in its search field.
    @Published var pendingQuery: String?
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
    }

    private var isStale: Bool { if case .loaded(_, true, _) = feed.state { return true }; return false }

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

    /// Pages of the site this screen owns (a path asked for from outside opens in the screen that owns it).
    func owns(_ path: String) -> Bool {
        switch self {
        case .library: return path.hasPrefix("/publications") || path.hasPrefix("/research")
        default: return path.hasPrefix(webPath)
        }
    }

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
    @State private var showPlayer = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            WebSlot(placement: placement, stopsAtBottomBar: stopsAtBottomBar)
                .ignoresSafeArea(edges: ignoredEdges)
                .accessibilityHidden(!showWeb)
                .allowsHitTesting(showWeb)
            if !showWeb {
                native { toggle(true, path: $0) }
                    .background(KitTheme.background.ignoresSafeArea())
                    .safeAreaInset(edge: .bottom, spacing: 0) { if player.current != nil { MiniPlayer { showPlayer = true } } }
                    .transition(KitMotion.page(reduce: reduceMotion))
            }
        }
        .overlay(alignment: .bottomLeading) {
            if showWeb {
                Button { toggle(false, path: nil) } label: {
                    Label("الشاشة الأصلية", systemImage: "rectangle.on.rectangle.angled")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(.regularMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(KitTheme.separator, lineWidth: 0.5))
                }
                .buttonStyle(KitPress())
                .foregroundStyle(KitTheme.accent)
                .padding(14)
                .padding(.bottom, stopsAtBottomBar ? 0 : 0)
                .transition(.scale.combined(with: .opacity))
            }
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
        .onChange(of: model.pendingPath) { _ in consumePending() }
        .onChange(of: model.pendingRoute) { r in if r != nil, screen == .library, showWeb { toggle(false, path: nil) } }
        .onChange(of: model.pendingQuery) { q in if q != nil, screen == .articles, showWeb { toggle(false, path: nil) } }
        .onChange(of: model.cuedEpisode) { e in if e != nil, screen == .listen, showWeb { toggle(false, path: nil) } }
        .onAppear { consumePending() }
    }

    private func consumePending() {
        guard let p = model.pendingPath, screen.owns(p) else { return }
        model.pendingPath = nil
        toggle(true, path: p)
    }

    private func toggle(_ web: Bool, path: String?) {
        KitHaptics.select()
        if web {
            let target = path ?? screen.webPath
            Task { await DrNative.shared.navigate(target) }
        } else {
            // Back to the list: the page goes back to the section's own page so the tab it shows stays true.
            Task { await DrNative.shared.navigate(screen.webPath) }
        }
        withAnimation(KitMotion.animation(KitMotion.pageAnimation, reduce: reduceMotion)) { showWeb = web }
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
    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Menu {
                if let refresh { Button { refresh() } label: { Label("تحديث", systemImage: "arrow.clockwise") }.keyboardShortcut("r", modifiers: .command) }
                Button { openWeb() } label: { Label("افتح هذه الشاشة في الويب", systemImage: "safari") }
            } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel("المزيد من الخيارات")
        }
        ShellRailSpacer()
        ToolbarItemGroup(placement: .primaryAction) {
            ShellRailButtons()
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
                    .ignoresSafeArea(edges: ignoredEdges)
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
