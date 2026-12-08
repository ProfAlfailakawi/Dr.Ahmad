import AppKit
import SwiftUI
import WebKit

enum DrMacSection: String, CaseIterable, Identifiable {
    case articles = "المقالات", books = "الكتب", research = "الأبحاث", website = "الموقع"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .articles: "text.book.closed"
        case .books: "books.vertical"
        case .research: "doc.richtext"
        case .website: "globe"
        }
    }
}

@MainActor
final class DrMacModel: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    static let home = URL(string: "https://dr-alfailakawi.com")!
    @Published var section: DrMacSection = .articles
    @Published var snapshot = DrSnapshot()
    @Published var isLoading = true
    @Published var hasConnectionError = false
    @Published var canGoBack = false
    @Published var canGoForward = false
    let webView: WKWebView

    override init() {
        let config = WKWebViewConfiguration()
        #if DEBUG
        config.websiteDataStore = .nonPersistent()
        #else
        config.websiteDataStore = .default()
        #endif
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.load(URLRequest(url: Self.home))
    }

    func refresh() {
        if section == .website { webView.reload() }
        else { Task { await readSnapshot() } }
    }

    func open(_ path: String) {
        guard path.range(of: #"^/(articles|publications|research)/[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil,
              let url = URL(string: path, relativeTo: Self.home)?.absoluteURL else { return }
        section = .website
        webView.load(URLRequest(url: url))
    }

    func openDeepLink(_ url: URL) {
        guard url.scheme == "drahmad" else { return }
        let path = url.path
        if path == "/articles" { section = .articles }
        else if path == "/publications" { section = .books }
        else if path == "/research" { section = .research }
    }

    func continueActivity(_ activity: NSUserActivity) {
        guard activity.activityType == "com.dralfailakawi.library.browsing",
              let url = activity.webpageURL,
              url.scheme == "https", url.host == Self.home.host,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              url.path.range(of: #"^/(articles|publications|research)(/[A-Za-z0-9_-]+)?$"#, options: .regularExpression) != nil else { return }
        section = .website
        webView.load(URLRequest(url: url))
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        isLoading = true; hasConnectionError = false; updateHistory()
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoading = false; hasConnectionError = false; updateHistory()
        Task { await readSnapshot() }
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        isLoading = false; hasConnectionError = true; updateHistory()
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        isLoading = false; hasConnectionError = true; updateHistory()
    }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.cancel); return }
        let internalHost = url.host == Self.home.host || url.host == "dr-alfailakawi.web.app"
        if url.scheme == "https" && internalHost {
            if action.targetFrame == nil { webView.load(action.request); decisionHandler(.cancel) }
            else { decisionHandler(.allow) }
        } else {
            if url.scheme == "https" || url.scheme == "mailto" { NSWorkspace.shared.open(url) }
            decisionHandler(.cancel)
        }
    }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? { nil }

    private func updateHistory() {
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
    }

    private func readSnapshot() async {
        let script = "const nd = window.__nativeData; if (!nd) return null; return JSON.stringify(await nd.snapshot());"
        for attempt in 0..<12 {
            if Task.isCancelled { return }
            if let value = try? await webView.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: .page),
               let text = value as? String, let data = DrSnapshot.decode(text) {
                snapshot = data
                return
            }
            if attempt < 11 { try? await Task.sleep(nanoseconds: 500_000_000) }
        }
    }
}

@main
struct DrMacApp: App {
    @StateObject private var model = DrMacModel()
    var body: some Scene {
        WindowGroup {
            DrMacWindow(model: model)
                .frame(minWidth: 940, minHeight: 620)
                .onOpenURL { model.openDeepLink($0) }
                .onContinueUserActivity("com.dralfailakawi.library.browsing") { model.continueActivity($0) }
        }
        .defaultSize(width: 1280, height: 840)
        .commands {
            CommandMenu("التنقّل") {
                Button("المقالات") { model.section = .articles }.keyboardShortcut("1", modifiers: .command)
                Button("الكتب") { model.section = .books }.keyboardShortcut("2", modifiers: .command)
                Button("الأبحاث") { model.section = .research }.keyboardShortcut("3", modifiers: .command)
                Button("الموقع") { model.section = .website }.keyboardShortcut("4", modifiers: .command)
                Divider()
                Button("تحديث") { model.refresh() }.keyboardShortcut("r", modifiers: .command)
            }
        }
    }
}

private struct DrMacWindow: View {
    @ObservedObject var model: DrMacModel
    private let blue = Color(red: 0.17, green: 0.30, blue: 0.49)
    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: "books.vertical.fill")
                        .font(.title2).foregroundStyle(blue)
                        .frame(width: 42, height: 42)
                        .background(blue.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("د. أحمد الفيلكاوي").font(.headline)
                        Text("مكتبة المعرفة").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 14).padding(.top, 24)
                List(selection: $model.section) {
                    Section("تصفّح") {
                        ForEach(DrMacSection.allCases) { section in
                            Label(section.rawValue, systemImage: section.symbol)
                                .tag(section)
                        }
                    }
                }
                .listStyle(.sidebar)
            }
            .navigationSplitViewColumnWidth(min: 210, ideal: 250)
        } detail: {
            Group {
                if model.section == .website {
                    ZStack {
                        DrMacWebView(webView: model.webView)
                        if model.hasConnectionError {
                            ContentUnavailableView("تعذّر الاتصال", systemImage: "wifi.exclamationmark", description: Text("تحقق من اتصال الإنترنت ثم أعد المحاولة."))
                        }
                    }
                } else {
                    DrMacLibrary(model: model)
                }
            }
            .toolbar {
                ToolbarItemGroup {
                    if model.isLoading { ProgressView().controlSize(.small) }
                    if model.section == .website {
                        Button { if model.canGoBack { model.webView.goBack() } } label: { Image(systemName: "chevron.right") }
                            .disabled(!model.canGoBack).help("السابق")
                        Button { if model.canGoForward { model.webView.goForward() } } label: { Image(systemName: "chevron.left") }
                            .disabled(!model.canGoForward).help("التالي")
                    }
                    Button(action: model.refresh) { Image(systemName: "arrow.clockwise") }.help("تحديث")
                }
            }
        }
        .tint(blue)
        .environment(\.layoutDirection, .rightToLeft)
    }
}

private struct DrMacWebView: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
