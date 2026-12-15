import AppKit
import SwiftUI
import WebKit

final class DrMacAppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        DrType.register()
        DrPDFPolicy.purgeTemporary()
        DrMacFiles.pdfCache.removeLeftovers()
        DrMacThemeChoice.apply(UserDefaults.standard.string(forKey: "dr.mac.theme") ?? DrMacThemeChoice.auto.rawValue)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct DrMacApp: App {
    @NSApplicationDelegateAdaptor(DrMacAppDelegate.self) private var delegate
    @StateObject private var model = DrMacModel()
    @AppStorage("dr.mac.theme") private var theme = DrMacThemeChoice.auto.rawValue
    @State private var showsMenuBar = UserDefaults.standard.object(forKey: DrMacApp.menuBarKey) as? Bool ?? true
    static let menuBarKey = "dr.mac.menuBarReading"

    var body: some Scene {
        // One window: the library is a single place, and a second window would have to take the web view
        // (and the reader's position) away from the first. So there is no «New Window» to blank it.
        Window("د. أحمد الفيلكاوي", id: "library") {
            DrMacWindow(model: model)
                .frame(minWidth: 980, minHeight: 640)
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "ar-u-nu-latn"))
                .onOpenURL { model.openDeepLink($0) }
                .onContinueUserActivity("com.dralfailakawi.library.browsing") { model.continueActivity($0) }
                .onChange(of: theme) { _, new in DrMacThemeChoice.apply(new) }
        }
        .defaultSize(width: 1320, height: 860)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands { DrMacCommands(model: model, theme: $theme) }

        Settings {
            DrMacSettings(model: model, theme: $theme, showsMenuBar: $showsMenuBar)
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "ar-u-nu-latn"))
        }

        // «تابع القراءة»: where this Mac stopped in each piece, while the app is open.
        MenuBarExtra(isInserted: $showsMenuBar) {
            DrMacMenuBarStatus(model: model)
        } label: {
            Image(systemName: "book").accessibilityLabel("تابع القراءة")
        }
        .menuBarExtraStyle(.window)
    }
}

struct DrMacCommands: Commands {
    @ObservedObject var model: DrMacModel
    @Binding var theme: String

    var body: some Commands {
        CommandGroup(replacing: .newItem) {}
        CommandGroup(replacing: .printItem) {
            Button("طباعة…") { model.printCurrent() }.keyboardShortcut("p", modifiers: .command)
        }
        CommandGroup(after: .textEditing) {
            Button("بحث في المكتبة") { model.focusSearch() }.keyboardShortcut("f", modifiers: .command)
        }
        CommandGroup(after: .toolbar) {
            Button("تكبير النص") { model.textScale = min(1.6, model.textScale + 0.1) }.keyboardShortcut("+", modifiers: .command)
            Button("تصغير النص") { model.textScale = max(0.8, model.textScale - 0.1) }.keyboardShortcut("-", modifiers: .command)
            Button("الحجم الأصلي") { model.textScale = 1 }.keyboardShortcut("0", modifiers: .command)
            Divider()
            Picker("المظهر", selection: $theme) {
                ForEach(DrMacThemeChoice.allCases) { Text($0.title).tag($0.rawValue) }
            }
            Divider()
        }
        CommandMenu("التنقّل") {
            ForEach(Array(DrMacSection.allCases.enumerated()), id: \.element) { index, section in
                Button(section.title) { model.go(section) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                if section == .search { Divider() }
            }
            Divider()
            Button("رجوع") { model.goBack() }.keyboardShortcut("[", modifiers: .command)
            Button("تقدّم") { model.goForward() }.keyboardShortcut("]", modifiers: .command)
            Divider()
            Button("تحديث") { model.refresh() }.keyboardShortcut("r", modifiers: .command)
        }
    }
}

struct DrMacSettings: View {
    @ObservedObject var model: DrMacModel
    @Binding var theme: String
    @Binding var showsMenuBar: Bool

    var body: some View {
        Form {
            Section("المظهر") {
                Picker("السمة", selection: $theme) {
                    ForEach(DrMacThemeChoice.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                Text("«تلقائي» يتبع مظهر النظام نهاراً وليلاً.").font(.caption).foregroundStyle(.secondary)
            }
            Section("القراءة") {
                HStack {
                    Text("حجم نص المقال")
                    Slider(value: $model.textScale, in: 0.8...1.6, step: 0.1)
                    Text("\(Int((model.textScale * 100).rounded()))%").monospacedDigit().frame(width: 48)
                }
                HStack {
                    Text("متابعة القراءة")
                    Spacer()
                    Text("\(DrReading.shelf(model.reading).count)").monospacedDigit().foregroundStyle(.secondary)
                    Button("مسح القائمة") { model.reading.forEach(model.forgetReading) }
                        .disabled(model.reading.isEmpty)
                }
                Toggle("إظهار «تابع القراءة» في شريط القوائم", isOn: $showsMenuBar)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: showsMenuBar) { value in
            UserDefaults.standard.set(value, forKey: DrMacApp.menuBarKey)
        }
    }
}

// MARK: - The window

struct DrMacWindow: View {
    @ObservedObject var model: DrMacModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var selection: Binding<DrMacSection?> {
        Binding(get: { model.section }, set: { if let new = $0 { model.go(new) } })
    }

    var body: some View {
        NavigationSplitView {
            sidebar.navigationSplitViewColumnWidth(min: 216, ideal: 240, max: 300)
        } detail: {
            detail
        }
        .searchable(text: $model.query, isPresented: $model.searchFocused, placement: .toolbar, prompt: Text(searchPrompt))
        .onChange(of: model.query) { _, _ in model.queryChanged() }
        .onSubmit(of: .search) { model.queryChanged() }
        .tint(DrInk.accent)
        .overlay(alignment: .bottom) { noticeBar }
        .sheet(isPresented: Binding(get: { model.popup != nil }, set: { if !$0 { model.popup = nil } })) { popupSheet }
    }

    private var searchPrompt: String {
        switch model.section {
        case .articles where model.path.isEmpty: "ابحث في المقالات"
        case .books where model.path.isEmpty: "ابحث في الكتب"
        case .research where model.path.isEmpty: "ابحث في الأبحاث"
        default: "ابحث في المكتبة كلها"
        }
    }

    private var sidebar: some View {
        List(selection: selection) {
            Section {
                ForEach(DrMacSection.library) { row($0) }
            } header: {
                identity.padding(.bottom, 10)
            }
            Section("من الموقع") {
                ForEach(DrMacSection.web) { row($0) }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) { feedLine }
    }

    private func row(_ section: DrMacSection) -> some View {
        Label {
            HStack {
                Text(section.title)
                Spacer()
                if let count = count(for: section), count > 0 {
                    Text("\(count)").font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
                }
            }
        } icon: {
            Image(systemName: section.symbol).foregroundStyle(section == .listen ? DrInk.ember : DrInk.accent)
        }
        .tag(section)
    }

    private func count(for section: DrMacSection) -> Int? {
        switch section {
        case .articles: model.snapshot.articles.count
        case .books: model.snapshot.books.count
        case .research: model.snapshot.papers.count
        case .listen: model.snapshot.listen.count
        default: nil
        }
    }

    private var identity: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("د. أحمد الفيلكاوي").font(DrType.display(19)).foregroundStyle(DrInk.ink)
            Text("مكتبة المعرفة").font(.system(size: 11.5)).foregroundStyle(DrInk.ember)
        }
        .textCase(nil)
        .padding(.top, 6)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var feedLine: some View {
        if model.feed == .saved {
            Label("نسخة محفوظة من آخر اتصال", systemImage: "arrow.triangle.2.circlepath")
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help("اضغط ⌘R لتحديث المحتوى من الموقع")
        }
    }

    /// The web view stays in the window the whole time (unseen behind the native shelves): it is also where
    /// the content comes from, and a page that left the window would be throttled by WebKit.
    private var detail: some View {
        ZStack {
            DrMacWebPane(model: model)
                .opacity(model.showsWeb ? 1 : 0)
                .allowsHitTesting(model.showsWeb)
                .accessibilityHidden(!model.showsWeb)
            if !model.section.isWeb {
                // A book's or a paper's page is the site's own, drawn by the web view underneath: the shelf stays
                // (hidden, with its scroll place) and comes back with «رجوع».
                NavigationStack(path: $model.path) {
                    DrMacLibrary(model: model)
                        .navigationDestination(for: DrMacRoute.self) { route in
                            switch route {
                            case .article(let article): DrMacArticleReader(model: model, article: article)
                            case .pdf(let document): DrMacPDFReader(model: model, document: document)
                            }
                        }
                }
                .background(DrInk.canvas)
                .opacity(model.showsWeb ? 0 : 1)
                .allowsHitTesting(!model.showsWeb)
                .accessibilityHidden(model.showsWeb)
            }
        }
        .toolbar {
            if model.showsWeb {
                ToolbarItemGroup(placement: .navigation) {
                    Button { model.goBack() } label: { Label("رجوع", systemImage: "chevron.backward") }
                        .disabled(!model.backAvailable).help("رجوع (⌘[)")
                    Button { model.goForward() } label: { Label("تقدّم", systemImage: "chevron.forward") }
                        .disabled(!model.canGoForward).help("تقدّم (⌘])")
                }
                if model.shelfPage != nil, let piece = model.piece, let document = piece.document {
                    ToolbarItem(placement: .primaryAction) { readButton(piece, document) }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { model.printCurrent() } label: { Label("طباعة", systemImage: "printer") }.help("طباعة الصفحة (⌘P)")
                }
            }
            if !model.showsWeb || !model.webFailed {
                ToolbarItem(placement: .primaryAction) {
                    Button { model.refresh() } label: { Label("تحديث", systemImage: "arrow.clockwise") }
                        .help(model.showsWeb ? "تحديث الصفحة (⌘R)" : "تحديث المحتوى (⌘R)")
                }
            }
        }
    }

    /// The book or the paper in the app's own PDF reader (its place kept, Handoff of the file), over the site's page.
    private func readButton(_ piece: DrMacPiece, _ document: DrMacDocument) -> some View {
        let saved = DrReading.entry(piece.kind, slug: piece.slug, in: model.reading)
        let title = saved.map { $0.position > 0 ? "تابع من الصفحة \($0.position + 1)" : nil } ?? nil
        return Button { model.open(.pdf(document)) } label: {
            Label(title ?? (piece.kind == .book ? "اقرأ الكتاب" : "اقرأ البحث"), systemImage: piece.kind == .book ? "book" : "doc.richtext")
        }
        .labelStyle(.titleAndIcon)
        .help("افتح الملف في قارئ التطبيق")
    }

    @ViewBuilder private var noticeBar: some View {
        if let notice = model.notice {
            Text(notice)
                .font(.system(size: 12.5, weight: .medium))
                .padding(.horizontal, 16).padding(.vertical, 9)
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(DrInk.hair))
                .padding(.bottom, 18)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                .accessibilityAddTraits(.isStaticText)
        }
    }

    @ViewBuilder private var popupSheet: some View {
        if let popup = model.popup {
            VStack(spacing: 0) {
                HStack {
                    Text("نافذة من الموقع").font(.headline)
                    Spacer()
                    Button("إغلاق") { model.popup = nil }.keyboardShortcut(.cancelAction)
                }
                .padding(12)
                Divider()
                DrMacWebView(webView: popup).id(ObjectIdentifier(popup))
            }
            .frame(minWidth: 720, minHeight: 560)
            .environment(\.layoutDirection, .rightToLeft)
        }
    }
}

// MARK: - The site, inside the same window

struct DrMacWebPane: View {
    @ObservedObject var model: DrMacModel

    var body: some View {
        ZStack {
            DrInk.canvas.ignoresSafeArea()
            DrMacWebView(webView: model.webView).opacity(model.webFailed ? 0 : 1)
            if model.webFailed {
                DrState(kind: .failed, title: "تعذّر الاتصال", message: "تحقق من اتصال الإنترنت ثم أعد المحاولة. ما قرأتَه من قبل يبقى متاحاً في المكتبة.",
                        actionTitle: "إعادة المحاولة", action: model.refresh)
            }
        }
        .overlay(alignment: .top) {
            if model.webLoading && !model.webFailed { ProgressView().progressViewStyle(.linear).tint(DrInk.accent).frame(height: 2) }
        }
    }
}

struct DrMacWebView: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
