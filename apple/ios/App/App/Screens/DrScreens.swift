import SwiftUI
import PassKit
import QuickLook

// MARK: - Shared pieces

/// A row that stacks under the accessibility text sizes: side by side while the type is ordinary,
/// one under the other when it is large, so nothing is cut off or squeezed.
struct DrAdaptiveStack<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var size
    var spacing: CGFloat = 8
    @ViewBuilder var content: () -> Content
    var body: some View {
        let layout = size.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: spacing))
            : AnyLayout(HStackLayout(spacing: spacing))
        layout { content() }
    }
}

private struct DrCategoryChips: View {
    let all: [String]
    @Binding var selection: String?
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(DrFilter.all, selected: selection == nil) { selection = nil }
                ForEach(all, id: \.self) { c in chip(c, selected: selection == c) { selection = (selection == c) ? nil : c } }
            }
            .padding(.horizontal, KitTheme.Space.l).padding(.vertical, 6)
        }
    }
    private func chip(_ title: String, selected: Bool, _ action: @escaping () -> Void) -> some View {
        Button { KitHaptics.select(); action() } label: { KitChip(text: title, tint: KitTheme.accent, filled: selected) }
            .buttonStyle(KitPress())
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct DrCountLine: View {
    let text: String
    var body: some View {
        Text(text).font(.footnote).foregroundStyle(KitTheme.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, KitTheme.Space.l)
    }
}

// MARK: - المقالات

struct ArticlesScreen: View {
    let openWeb: (String) -> Void
    var embedded: Bool
    @ObservedObject private var native = DrNative.shared
    @State private var query = ""
    @State private var category: String?
    @State private var year: String?

    var body: some View {
        DrNav(embedded: embedded) {
            KitResourceView(resource: native.feed, retry: { Task { await native.refresh() } }) { snap in
                list(snap)
            }
            .navigationTitle("المقالات")
            .navigationBarTitleDisplayMode(.large)
            .searchable(text: $query, prompt: "ابحث في عناوين المقالات ونصوصها")
            .toolbar {
                DrToolbar(openWeb: { openWeb("/articles") }, refresh: { Task { await native.refresh() } })
                ToolbarItem(placement: .primaryAction) { yearMenu }
            }
        }
        .task { await native.refresh(force: false) }
        .onAppear(perform: takeQuery)
        .onChange(of: native.pendingQuery) { _ in takeQuery() }
    }

    /// Words asked for from Shortcuts: they go in the search field, the filters are cleared so nothing hides a match.
    private func takeQuery() {
        guard let q = native.pendingQuery else { return }
        native.pendingQuery = nil
        category = nil; year = nil
        query = q
    }

    private var yearMenu: some View {
        let years = DrFilter.years(native.snapshot.articles) { $0.year }
        return Menu {
            Button { year = nil } label: { Label("كل السنوات", systemImage: year == nil ? "checkmark" : "calendar") }
            ForEach(years, id: \.self) { y in
                Button { year = y } label: { Label(y, systemImage: year == y ? "checkmark" : "calendar") }
            }
        } label: { Image(systemName: year == nil ? "calendar" : "calendar.badge.checkmark") }
            .accessibilityLabel(year.map { "السنة: \($0)" } ?? "تصفية بالسنة")
    }

    @ViewBuilder
    private func list(_ snap: DrSnapshot) -> some View {
        let shown = DrFilter.articles(snap.articles, query: query, category: category, year: year)
        VStack(spacing: 0) {
            DrCategoryChips(all: DrFilter.categories(snap.articles), selection: $category)
            DrCountLine(text: "\(shown.count) من \(snap.articles.count) مقالاً").padding(.bottom, 4)
        List {
            if shown.isEmpty {
                KitEmptyView(symbol: "magnifyingglass", title: "لا نتائج مطابقة.", message: "جرّب كلمة أخرى أو أزل التصفية.",
                             actionTitle: "مسح البحث والتصفية") { query = ""; category = nil; year = nil }
                    .listRowSeparator(.hidden).listRowBackground(Color.clear)
            } else {
                ForEach(DrFilter.groupedByYear(shown), id: \.year) { group in
                    Section {
                        ForEach(group.items) { a in
                            Button { KitHaptics.tap(); openWeb(DrFormat.articlePath(a.s)) } label: { ArticleRow(article: a) }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    if let url = URL(string: DrConfig.baseURL.absoluteString + DrFormat.articlePath(a.s)) {
                                        ShareLink(item: url) { Label("مشاركة الرابط", systemImage: "square.and.arrow.up") }
                                    }
                                    Button { UIPasteboard.general.string = a.t } label: { Label("نسخ العنوان", systemImage: "doc.on.doc") }
                                }
                        }
                    } header: { Text(group.year.isEmpty ? "بلا تاريخ" : group.year).font(.subheadline.weight(.semibold)) }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .refreshable { await native.refresh() }
        }
    }
}

private struct ArticleRow: View {
    let article: DrArticle
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(article.t).font(.system(.headline, design: .serif)).foregroundStyle(KitTheme.textPrimary).multilineTextAlignment(.leading)
                if !article.e.isEmpty {
                    Text(article.e).font(.subheadline).foregroundStyle(KitTheme.textSecondary).lineLimit(2).multilineTextAlignment(.leading)
                }
                DrAdaptiveStack(spacing: 8) {
                    if !article.c.isEmpty { Text(article.c).font(.caption.weight(.semibold)).foregroundStyle(KitTheme.accent) }
                    if !article.dt.isEmpty { Text(article.dt).font(.caption).foregroundStyle(KitTheme.textSecondary) }
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(KitTheme.textSecondary.opacity(0.6)).padding(.top, 4)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("يفتح المقال في القارئ")
    }
}

// MARK: - الكتب والأبحاث

struct LibraryScreen: View {
    let openWeb: (String) -> Void
    var embedded: Bool
    @ObservedObject private var native = DrNative.shared
    @State private var part = 0
    @State private var query = ""
    @State private var year: String?
    /// A book or paper asked for from outside (Shortcuts, Spotlight, Handoff), pushed like a tap would.
    @State private var routedBook: DrBook?
    @State private var routedPaper: DrPaper?
    @State private var routedOpensDocument = false

    var body: some View {
        DrNav(embedded: embedded) {
            KitResourceView(resource: native.feed, retry: { Task { await native.refresh() } }) { snap in
                VStack(spacing: 0) {
                    Picker("القسم", selection: $part) {
                        Text("الكتب").tag(0)
                        Text("الأبحاث").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, KitTheme.Space.l).padding(.vertical, 8)
                    if part == 0 { books(snap) } else { papers(snap) }
                }
            }
            .navigationTitle(part == 0 ? "الكتب" : "الأبحاث")
            .navigationBarTitleDisplayMode(.large)
            .searchable(text: $query, prompt: part == 0 ? "ابحث في الكتب" : "ابحث في الأبحاث: العنوان أو الباحث أو الكلمة")
            .toolbar {
                DrToolbar(openWeb: { openWeb(part == 0 ? "/publications" : "/research") }, refresh: { Task { await native.refresh() } })
            }
            .navigationDestination(for: DrBook.self) { BookDetail(book: $0, openWeb: openWeb) }
            .navigationDestination(for: DrPaper.self) { PaperDetail(paper: $0, openWeb: openWeb) }
            .navigationDestination(isPresented: Binding(get: { routedBook != nil }, set: { if !$0 { routedBook = nil } })) {
                if let b = routedBook { BookDetail(book: b, openWeb: openWeb) }
            }
            .navigationDestination(isPresented: Binding(get: { routedPaper != nil }, set: { if !$0 { routedPaper = nil } })) {
                if let p = routedPaper { PaperDetail(paper: p, openWeb: openWeb, opensDocument: routedOpensDocument) }
            }
        }
        .task { await native.refresh(force: false); takeRoute() }
        .onAppear(perform: takeRoute)
        .onChange(of: native.pendingRoute) { _ in takeRoute() }
        .onChange(of: native.revision) { _ in takeRoute() }
        .onChange(of: part) { _ in query = ""; year = nil }
    }

    /// The page asked for opens once the reading holds it (a cold launch may still be reading the page).
    private func takeRoute() {
        guard let r = native.pendingRoute else { return }
        let snap = native.cachedSnapshot
        switch r.kind {
        case .book:
            guard let b = snap.books.first(where: { $0.s == r.slug }) else { return }
            native.pendingRoute = nil
            part = 0; routedPaper = nil; routedBook = b
        case .paper:
            guard let p = snap.papers.first(where: { $0.s == r.slug }) else { return }
            native.pendingRoute = nil
            part = 1; routedBook = nil; routedOpensDocument = r.openDocument; routedPaper = p
        }
    }

    @ViewBuilder
    private func books(_ snap: DrSnapshot) -> some View {
        let shown = DrFilter.books(snap.books, query: query)
        if shown.isEmpty {
            KitEmptyView(symbol: "books.vertical", title: "لا كتب مطابقة.", message: "جرّب كلمة أخرى.", actionTitle: "مسح البحث") { query = "" }
        } else {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 16, alignment: .top)], spacing: 20) {
                    ForEach(shown) { b in
                        NavigationLink(value: b) { BookCard(book: b) }.buttonStyle(KitPress())
                    }
                }
                .padding(KitTheme.Space.l)
            }
            .refreshable { await native.refresh() }
        }
    }

    @ViewBuilder
    private func papers(_ snap: DrSnapshot) -> some View {
        let years = DrFilter.years(snap.papers) { $0.y }
        let shown = DrFilter.papers(snap.papers, query: query, year: year)
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    yearChip("كل السنوات", selected: year == nil) { year = nil }
                    ForEach(years, id: \.self) { y in yearChip(y, selected: year == y) { year = (year == y) ? nil : y } }
                }.padding(.horizontal, KitTheme.Space.l).padding(.vertical, 6)
            }
            DrCountLine(text: "\(shown.count) من \(snap.papers.count) بحثاً").padding(.bottom, 4)
        List {
            if shown.isEmpty {
                KitEmptyView(symbol: "magnifyingglass", title: "لا أبحاث مطابقة.", message: "جرّب كلمة أخرى أو أزل التصفية.",
                             actionTitle: "مسح البحث والتصفية") { query = ""; year = nil }
                    .listRowSeparator(.hidden).listRowBackground(Color.clear)
            } else {
                ForEach(shown) { p in
                    NavigationLink(value: p) { PaperRow(paper: p) }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .refreshable { await native.refresh() }
        }
    }

    private func yearChip(_ title: String, selected: Bool, _ action: @escaping () -> Void) -> some View {
        Button { KitHaptics.select(); action() } label: { KitChip(text: title, tint: KitTheme.accent, filled: selected) }
            .buttonStyle(KitPress()).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct BookCard: View {
    let book: DrBook
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Color.clear.aspectRatio(2.0 / 3.0, contentMode: .fit)
                .overlay { Cover(path: book.cover) }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
            Text(book.t).font(.subheadline.weight(.semibold)).foregroundStyle(KitTheme.textPrimary)
                .lineLimit(3).multilineTextAlignment(.leading)
            if !book.y.isEmpty { Text(book.y).font(.caption).foregroundStyle(KitTheme.textSecondary) }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct Cover: View {
    let path: String
    var body: some View {
        if let url = DrFormat.absoluteURL(path, base: DrConfig.baseURL) {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image): image.resizable().scaledToFit()
                case .failure: placeholder
                default: placeholder.overlay(ProgressView())
                }
            }
        } else { placeholder }
    }
    private var placeholder: some View {
        ZStack { KitTheme.surface; Image(systemName: "book.closed").font(.largeTitle).foregroundStyle(KitTheme.textSecondary.opacity(0.5)) }
    }
}

private struct BookDetail: View {
    let book: DrBook
    let openWeb: (String) -> Void
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: KitTheme.Space.l) {
                Color.clear.aspectRatio(2.0 / 3.0, contentMode: .fit)
                    .overlay { Cover(path: book.cover) }
                    .frame(maxWidth: 230)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .shadow(color: .black.opacity(0.22), radius: 14, y: 6)
                    .frame(maxWidth: .infinity)
                Text(book.t).font(.title2.weight(.bold)).foregroundStyle(KitTheme.textPrimary)
                if !book.co.isEmpty { Text("بالاشتراك مع \(book.co)").font(.subheadline).foregroundStyle(KitTheme.textSecondary) }
                facts
                if !book.desc.isEmpty { Text(book.desc).font(.body).foregroundStyle(KitTheme.textPrimary).lineSpacing(5) }
                VStack(spacing: 10) {
                    action("ابحث داخل الكتاب", "text.magnifyingglass", prominent: true) {
                        openWeb("/search?tab=askbook&book=" + (book.s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? book.s))
                    }
                    action("صفحة الكتاب كاملة: الفهرس وعالم الكتاب", "book", prominent: false) {
                        openWeb("/publications/" + (book.s.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? book.s))
                    }
                }
            }
            .padding(KitTheme.Space.l)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(KitTheme.background.ignoresSafeArea())
        .navigationTitle("الكتاب")
        .navigationBarTitleDisplayMode(.inline)
        // Handoff: the Mac (or an iPad) can continue with this book.
        .onAppear { ShellContinuity.shared.showReading(.book, slug: book.s, title: book.t, document: false) }
        .onDisappear { ShellContinuity.shared.endReading(slug: book.s) }
        .toolbar {
            if let url = URL(string: DrConfig.baseURL.absoluteString + "/publications/" + book.s) {
                ToolbarItem(placement: .primaryAction) { ShareLink(item: url) }
            }
        }
    }

    private var facts: some View {
        VStack(spacing: 0) {
            fact("السنة", book.y); fact("الطبعة", book.ed); fact("الناشر", book.pub)
            fact("عدد الصفحات", book.pg); fact("ISBN", book.isbn, ltr: true)
        }
        .kitCard(padding: 0)
    }

    @ViewBuilder
    private func fact(_ title: String, _ value: String, ltr: Bool = false) -> some View {
        if !value.isEmpty {
            DrAdaptiveStack(spacing: 4) {
                Text(title).foregroundStyle(KitTheme.textSecondary)
                Spacer()
                Text(value).foregroundStyle(KitTheme.textPrimary).environment(\.layoutDirection, ltr ? .leftToRight : .rightToLeft)
            }
            .font(.subheadline).padding(.horizontal, KitTheme.Space.l).padding(.vertical, 12)
            .accessibilityElement(children: .combine)
            Divider().padding(.leading, KitTheme.Space.l)
        }
    }

    private func action(_ title: String, _ symbol: String, prominent: Bool, _ run: @escaping () -> Void) -> some View {
        Button { KitHaptics.tap(); run() } label: {
            Label(title, systemImage: symbol).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12)
        }
        .buttonStyle(KitPress())
        .foregroundStyle(prominent ? Color.white : KitTheme.accent)
        .background(prominent ? KitTheme.brand : KitTheme.accentSoft, in: RoundedRectangle(cornerRadius: KitTheme.Radius.m, style: .continuous))
    }
}

private struct PaperRow: View {
    let paper: DrPaper
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(paper.t).font(.headline).foregroundStyle(KitTheme.textPrimary).lineLimit(4).multilineTextAlignment(.leading)
            if !paper.j.isEmpty { Text(paper.j).font(.footnote).foregroundStyle(KitTheme.textSecondary).lineLimit(2) }
            DrAdaptiveStack(spacing: 8) {
                if !paper.y.isEmpty { KitChip(text: paper.y) }
                if !paper.meta.isEmpty { Text(paper.meta).font(.caption).foregroundStyle(KitTheme.textSecondary).lineLimit(1) }
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

private struct PaperDetail: View {
    let paper: DrPaper
    let openWeb: (String) -> Void
    /// Arrived from another device with its file open: the file opens here too, once.
    var opensDocument = false
    @State private var openedOnArrival = false
    @State private var previewURL: URL?
    @State private var previewFile: URL?
    @State private var downloadTask: Task<Void, Never>?
    @State private var downloadingPDF = false
    /// 0...1 while the size is known, nil until then.
    @State private var downloadProgress: Double?
    @State private var pdfError = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: KitTheme.Space.l) {
                Text(paper.t).font(.title3.weight(.bold)).foregroundStyle(KitTheme.textPrimary).environment(\.layoutDirection, .leftToRight).frame(maxWidth: .infinity, alignment: .leading)
                if !paper.ar.isEmpty { Text(paper.ar).font(.headline).foregroundStyle(KitTheme.textSecondary) }
                DrAdaptiveStack(spacing: 8) {
                    if !paper.y.isEmpty { KitChip(text: paper.y, filled: true) }
                    if !paper.meta.isEmpty { Text(paper.meta).font(.footnote).foregroundStyle(KitTheme.textSecondary) }
                }
                if !paper.j.isEmpty { Label(paper.j, systemImage: "text.book.closed").font(.subheadline).foregroundStyle(KitTheme.textSecondary) }
                if !paper.co.isEmpty { Label(paper.co, systemImage: "person.2").font(.subheadline).foregroundStyle(KitTheme.textSecondary) }
                if !paper.abs.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("الملخص").font(.headline).foregroundStyle(KitTheme.textPrimary)
                        Text(paper.abs).font(.body).lineSpacing(5).foregroundStyle(KitTheme.textPrimary)
                    }.kitCard()
                }
                Button { KitHaptics.tap(); openWeb("/research/" + (paper.s.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? paper.s)) } label: {
                    Label("صفحة البحث كاملة في الويب", systemImage: "doc.text.magnifyingglass").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12)
                }
                .buttonStyle(KitPress()).foregroundStyle(Color.white)
                .background(KitTheme.brand, in: RoundedRectangle(cornerRadius: KitTheme.Radius.m, style: .continuous))
                if let pdf = pdfURL {
                    if downloadingPDF {
                        VStack(spacing: 8) {
                            if let downloadProgress {
                                ProgressView(value: downloadProgress)
                                    .accessibilityLabel("تنزيل ملف البحث")
                                    .accessibilityValue(DrReading.percent(downloadProgress))
                            } else {
                                ProgressView().controlSize(.small).accessibilityLabel("تنزيل ملف البحث")
                            }
                            Button("إلغاء التنزيل", role: .cancel) { cancelDownload() }
                                .font(.subheadline).foregroundStyle(KitTheme.accent)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 10)
                    } else {
                        Button {
                            downloadTask?.cancel()
                            downloadTask = Task { await openPDF(pdf) }
                        } label: {
                            Label("معاينة ملف البحث PDF", systemImage: "doc.richtext")
                                .frame(maxWidth: .infinity).padding(.vertical, 10)
                        }
                        .foregroundStyle(KitTheme.accent)
                    }
                }
            }
            .padding(KitTheme.Space.l)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(KitTheme.background.ignoresSafeArea())
        .navigationTitle("البحث")
        .navigationBarTitleDisplayMode(.inline)
        .quickLookPreview($previewURL)
        .alert("تعذّرت معاينة الملف", isPresented: $pdfError) {
            Button("حسناً", role: .cancel) {}
        } message: {
            Text("تحقق من الاتصال أو افتح صفحة البحث كاملة.")
        }
        .onChange(of: previewURL) { newURL in
            if newURL == nil { discardPreviewFile() }
            advertise(document: newURL != nil)
        }
        .onAppear {
            advertise(document: previewURL != nil)
            if opensDocument, !openedOnArrival, let pdf = pdfURL {
                openedOnArrival = true
                downloadTask?.cancel()
                downloadTask = Task { await openPDF(pdf) }
            }
        }
        .onDisappear {
            ShellContinuity.shared.endReading(slug: paper.s)
            cancelDownload()
            previewURL = nil
            discardPreviewFile()
        }
    }

    private var pdfURL: URL? {
        guard let pdf = DrFormat.absoluteURL(paper.pdf, base: DrConfig.baseURL), DrPDFPolicy.isAllowed(pdf, base: DrConfig.baseURL) else { return nil }
        return pdf
    }

    /// Handoff: the paper's page, or its file while Quick Look shows it (the Mac then opens the file itself).
    private func advertise(document: Bool) {
        ShellContinuity.shared.showReading(.paper, slug: paper.s, title: paper.ar.isEmpty ? paper.t : paper.ar, document: document)
    }

    private func cancelDownload() {
        downloadTask?.cancel()
        downloadTask = nil
    }

    /// Quick Look may still be closing the file: remove it a moment later (the folder is also emptied at launch).
    private func discardPreviewFile() {
        guard let old = previewFile else { return }
        previewFile = nil
        Task.detached(priority: .utility) {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            try? FileManager.default.removeItem(at: old)
        }
    }

    /// The download itself runs in `URLSession` off the main actor and writes straight to disk; only the
    /// progress and the result come back here. The address, the answer's type and size, and the file's first
    /// bytes are all checked by `DrPDFPolicy` before Quick Look is given anything.
    @MainActor
    private func openPDF(_ url: URL) async {
        guard !downloadingPDF, previewURL == nil else { return }
        downloadingPDF = true
        downloadProgress = nil
        defer { downloadingPDF = false; downloadProgress = nil }
        let local = DrPDFPolicy.newTemporaryFile()
        do {
            let file = try await DrPDFDownload.fetch(url, base: DrConfig.baseURL, to: local) { value in
                Task { @MainActor in if downloadingPDF { downloadProgress = value } }
            }
            if Task.isCancelled {
                try? FileManager.default.removeItem(at: file)
                return
            }
            previewFile = file
            previewURL = file
        } catch {
            try? FileManager.default.removeItem(at: local)
            if !(error is CancellationError), !Task.isCancelled { pdfError = true }
        }
    }
}

// MARK: - تواصل

struct ContactScreen: View {
    let openWeb: (String) -> Void
    var embedded: Bool
    @ObservedObject private var native = DrNative.shared
    @AppStorage("dr.contact.name") private var name = ""
    @AppStorage("dr.contact.email") private var email = ""
    @AppStorage("dr.contact.message") private var message = ""
    @State private var topic: String?
    @State private var state: SendState = .idle
    @State private var showProblems = false
    /// The same reference is kept until a send succeeds: a retry after an unclear failure is recognisable as the same message.
    @State private var pendingReference: String?
    @FocusState private var focus: Field?
    enum Field { case name, email, message }
    enum SendState: Equatable { case idle, sending, done(String), failed(String) }

    private static let details: [String: (String, String, String)] = [
        "استشارة": ("رأي خبير في مشروع أو تحدٍّ تعليمي/تكنولوجي", "person.badge.key", "صف التحدي أو المشروع باختصار: المجال، والجهة إن وُجدت، وما تطمح إليه."),
        "محاضرة أو ورشة": ("حضورياً أو عن بُعد، للجهات والمؤتمرات", "person.wave.2", "الجهة، الموضوع المقترح، التاريخ التقريبي، والمكان (أو عن بُعد)."),
        "لقاء إعلامي": ("تلفزيون، إذاعة، بودكاست، صحافة", "mic", "اسم البرنامج أو الوسيلة، محور الحلقة، وموعد التسجيل أو البث."),
        "أخرى": ("تعاون بحثي، فكرة، أو أي شيء آخر", "sparkles", "اكتب ما يدور في بالك بحرية…")]

    var body: some View {
        DrNav(embedded: embedded) {
            Group {
                if case .done(let ref) = state { success(ref) } else { form }
            }
            .navigationTitle("تواصل")
            .navigationBarTitleDisplayMode(.large)
            .toolbar { DrToolbar(openWeb: { openWeb("/contact") }, refresh: nil) }
        }
        .animation(.default, value: state)
    }

    private var problems: [DrContact.Problem] { DrContact.problems(name: name, email: email, message: message) }

    private var form: some View {
        Form {
            Section {
                Text("راسلني مباشرة: كيف يمكن أن أساعدك؟").font(.headline)
            }
            Section("نوع الطلب") {
                ForEach(DrContact.topics, id: \.self) { t in
                    Button { KitHaptics.select(); topic = t } label: {
                        HStack(spacing: 12) {
                            Image(systemName: Self.details[t]?.1 ?? "envelope").frame(width: 28).foregroundStyle(KitTheme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t).font(.body.weight(.semibold)).foregroundStyle(KitTheme.textPrimary)
                                Text(Self.details[t]?.0 ?? "").font(.footnote).foregroundStyle(KitTheme.textSecondary)
                            }
                            Spacer()
                            if topic == t { Image(systemName: "checkmark.circle.fill").foregroundStyle(KitTheme.accent) }
                        }
                    }
                    .accessibilityAddTraits(topic == t ? .isSelected : [])
                }
            }
            Section("بياناتك") {
                TextField("الاسم", text: $name).textContentType(.name).focused($focus, equals: .name).submitLabel(.next).onSubmit { focus = .email }
                if showProblems && problems.contains(.name) { warn("اكتب اسمك (حرفان على الأقل).") }
                TextField("البريد الإلكتروني", text: $email).textContentType(.emailAddress).keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().focused($focus, equals: .email)
                    .environment(\.layoutDirection, .leftToRight).multilineTextAlignment(.leading).submitLabel(.next).onSubmit { focus = .message }
                if showProblems && problems.contains(.email) { warn("اكتب بريداً إلكترونياً صحيحاً.") }
            }
            Section("الرسالة") {
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $message).frame(minHeight: 140).focused($focus, equals: .message)
                    if message.isEmpty {
                        Text(Self.details[topic ?? "أخرى"]?.2 ?? "").foregroundStyle(KitTheme.textSecondary.opacity(0.7))
                            .padding(.top, 8).padding(.leading, 5).allowsHitTesting(false)
                    }
                }
                if showProblems && problems.contains(.message) { warn("الرسالة قصيرة، اكتب أكثر من عشرة أحرف.") }
            }
            Section {
                Button(action: send) {
                    HStack {
                        Spacer()
                        if state == .sending { ProgressView(); Text("جارٍ الإرسال بأمان…").font(.headline) } else { Label("إرسال", systemImage: "paperplane.fill").font(.headline) }
                        Spacer()
                    }
                }
                .disabled(state == .sending || native.contactSending)
                if case .failed(let m) = state { Label(m, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(KitTheme.danger) }
            } footer: { Text("تصل الرسالة إلى الدكتور مباشرة. لا يُحفظ بريدك إلا لأجل الرد.") }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func warn(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(KitTheme.danger)
    }

    private func success(_ reference: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark.seal.fill").font(.system(size: 54)).foregroundStyle(KitTheme.success)
            Text("وصلت رسالتك").font(.title2.weight(.bold))
            Text(reference).font(.subheadline.weight(.semibold)).environment(\.layoutDirection, .leftToRight)
                .padding(.horizontal, 18).padding(.vertical, 8).background(KitTheme.accentSoft, in: Capsule()).foregroundStyle(KitTheme.accent)
            Text("سيصلك الرد على بريدك. احتفظ بالرقم المرجعي إن أردت المتابعة.").font(.body).multilineTextAlignment(.center).foregroundStyle(KitTheme.textSecondary)
            Button("رسالة جديدة") { state = .idle; topic = nil; showProblems = false }.buttonStyle(.bordered).padding(.top, 6)
        }
        .padding(28).frame(maxWidth: 520).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(KitTheme.background.ignoresSafeArea())
        .accessibilityElement(children: .contain)
    }

    private func send() {
        focus = nil
        guard state != .sending, !native.contactSending else { return }
        let last = UserDefaults.standard.object(forKey: "dr.contact.last") as? Date
        let wait = DrContact.wait(lastSend: last)
        guard wait == 0 else { state = .failed("أرسلت رسالة قبل قليل. انتظر \(wait) ثانية ثم أعد المحاولة."); KitHaptics.warning(); return }
        guard problems.isEmpty else { showProblems = true; state = .idle; KitHaptics.warning(); return }
        state = .sending
        let ref = pendingReference ?? DrContact.reference()
        pendingReference = ref
        let (n, e, t, m) = (name, email, topic ?? "أخرى", message)
        Task {
            do {
                try await native.sendContact(name: n, email: e, topic: t, message: m, reference: ref)
                UserDefaults.standard.set(Date(), forKey: "dr.contact.last")
                pendingReference = nil
                name = ""; email = ""; message = ""
                KitHaptics.success()
                state = .done(ref)
            } catch let error as KitError {
                KitHaptics.error(); state = .failed(error.message)
            } catch { KitHaptics.error(); state = .failed("تعذّر إرسال الرسالة. حاول مرة أخرى بعد قليل.") }
        }
    }
}

// MARK: - البطاقة

struct CardScreen: View {
    let openWeb: (String) -> Void
    var embedded: Bool
    @ObservedObject private var native = DrNative.shared
    @StateObject private var card = KitResource<DrCard>()
    @State private var shareURL: URL?
    @State private var pass: PKPass?
    @State private var busy: String?
    @State private var notice: String?

    var body: some View {
        DrNav(embedded: embedded) {
            KitResourceView(resource: card, skeletonRows: 4, retry: { Task { await load() } }) { c in content(c) }
                .navigationTitle("البطاقة")
                .navigationBarTitleDisplayMode(.large)
                .toolbar { DrToolbar(openWeb: { openWeb("/card") }, refresh: { Task { await load() } }) }
        }
        .task { await load() }
        .sheet(item: $shareURL) { url in ActivityView(items: [url]).ignoresSafeArea() }
        .sheet(item: $pass) { p in AddPassView(pass: p).ignoresSafeArea() }
    }

    private func load() async {
        let api = native.session.api
        await card.load(key: "card", store: native.store) { try await api.get("/card-links.json", as: DrCard.self) }
    }

    private func content(_ c: DrCard) -> some View {
        ScrollView {
            VStack(spacing: KitTheme.Space.l) {
                VStack(spacing: 6) {
                    Text(c.name).font(.title2.weight(.bold)).foregroundStyle(.white)
                    Text(c.role).font(.subheadline).foregroundStyle(.white.opacity(0.85)).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity).padding(28)
                .background(DrPalette.field, in: RoundedRectangle(cornerRadius: KitTheme.Radius.l, style: .continuous))
                .accessibilityElement(children: .combine)
                DrAdaptiveStack(spacing: 10) {
                    cardButton("حفظ جهة الاتصال", "person.crop.circle.badge.plus", key: "vcf") { await saveContact() }
                    if PKAddPassesViewController.canAddPasses() { cardButton("إضافة إلى Wallet", "wallet.pass", key: "wallet") { await addToWallet() } }
                }
                if let notice { Label(notice, systemImage: "info.circle").font(.footnote).foregroundStyle(KitTheme.warning) }
                VStack(spacing: 0) {
                    ForEach(c.safeLinks) { l in
                        if let url = URL(string: l.url) {
                            Link(destination: url) {
                                HStack(spacing: 12) {
                                    Image(systemName: l.symbol.isEmpty ? "link" : l.symbol).frame(width: 28).foregroundStyle(KitTheme.accent)
                                    Text(l.title).foregroundStyle(KitTheme.textPrimary)
                                    Spacer()
                                    Image(systemName: "arrow.up.forward").font(.footnote).foregroundStyle(KitTheme.textSecondary)
                                }
                                .padding(.horizontal, KitTheme.Space.l).padding(.vertical, 14)
                            }
                            Divider().padding(.leading, 56)
                        }
                    }
                }.kitCard(padding: 0)
            }
            .padding(KitTheme.Space.l).frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        .background(KitTheme.background.ignoresSafeArea())
    }

    private func cardButton(_ title: String, _ symbol: String, key: String, _ run: @escaping () async -> Void) -> some View {
        Button { KitHaptics.tap(); Task { busy = key; notice = nil; await run(); busy = nil } } label: {
            HStack { if busy == key { ProgressView() } else { Image(systemName: symbol) }; Text(title).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.center) }
                .frame(maxWidth: .infinity).padding(.vertical, 12)
        }
        .buttonStyle(KitPress()).foregroundStyle(KitTheme.accent)
        .background(KitTheme.accentSoft, in: RoundedRectangle(cornerRadius: KitTheme.Radius.m, style: .continuous))
        .disabled(busy != nil)
    }

    private func saveContact() async {
        do {
            let data = try await native.session.api.raw("/card.vcf")
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("Dr-Ahmad-Alfailakawi.vcf")
            try data.write(to: url, options: .atomic)
            shareURL = url
        } catch { notice = (error as? KitError)?.message ?? "تعذّر تنزيل جهة الاتصال." }
    }

    private func addToWallet() async {
        do {
            let data = try await native.session.api.raw("/card.pkpass")
            pass = try PKPass(data: data)
        } catch { notice = "تعذّرت إضافة البطاقة إلى Wallet الآن. يمكنك حفظ جهة الاتصال بدلاً منها." }
    }
}

extension URL: @retroactive Identifiable { public var id: String { absoluteString } }
extension PKPass: @retroactive Identifiable { public var id: String { serialNumber + passTypeIdentifier } }

private struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ c: UIActivityViewController, context: Context) {}
}

private struct AddPassView: UIViewControllerRepresentable {
    let pass: PKPass
    func makeUIViewController(context: Context) -> UIViewController { PKAddPassesViewController(pass: pass) ?? UIViewController() }
    func updateUIViewController(_ c: UIViewController, context: Context) {}
}
