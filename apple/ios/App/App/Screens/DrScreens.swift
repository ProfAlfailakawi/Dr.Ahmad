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
                ForEach(all, id: \.self) { c in chip(DrFilter.categoryLabel(c), selected: selection == c) { selection = (selection == c) ? nil : c } }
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

// MARK: - The page head (the site's PageHead: a small label, a serif display line, one sentence)

struct DrPageHead: View {
    let label: String
    let title: String
    var sub: String = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.footnote.weight(.semibold)).foregroundStyle(KitTheme.accent)
            Text(title).font(.system(.largeTitle, design: .serif).weight(.bold)).foregroundStyle(KitTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            if !sub.isEmpty {
                Text(sub).font(.subheadline).foregroundStyle(KitTheme.textSecondary).lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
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
    /// The featured three move every quarter hour, like the page's.
    @State private var now = Date()
    @State private var showLater = false
    @ObservedObject private var shell = ShellModel.shared

    private var laterButton: some View {
        Button { KitHaptics.tap(); showLater = true } label: { Label("للقراءة لاحقاً", systemImage: "bookmark") }
            .accessibilityLabel("للقراءة لاحقاً")
    }

    var body: some View {
        DrNav(embedded: embedded) {
            KitResourceView(resource: native.feed, retry: { Task { await native.refresh() } }) { snap in
                list(snap)
            }
            .navigationTitle("المقالات")
            .navigationBarTitleDisplayMode(.large)
            .searchable(text: $query, prompt: "ابحث في عناوين المقالات ونصوصها")
            .toolbar {
                DrToolbar(openWeb: { openWeb("/articles") }, refresh: { Task { await native.refresh() } },
                          extra: AnyView(Group { archiveMenu; yearMenu; laterButton }))
                if !shell.duoSideRail {
                    ToolbarItem(placement: .primaryAction) { archiveMenu }
                    ToolbarItem(placement: .primaryAction) { yearMenu }
                    ToolbarItem(placement: .primaryAction) { laterButton }
                }
            }
        }
        .task { await native.refresh(force: false) }
        .onAppear { now = Date(); takeQuery(); takeLater() }
        .onChange(of: native.pendingQuery) { _ in takeQuery() }
        .onChange(of: native.showReadLater) { _ in takeLater() }
        .sheet(isPresented: $showLater) { ReadLaterSheet(openWeb: openWeb) }
    }

    /// «للقراءة لاحقاً» asked for from the share sheet.
    private func takeLater() {
        guard native.showReadLater else { return }
        native.showReadLater = false
        showLater = true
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
        } label: { Label(year.map { "السنة: \($0)" } ?? "تصفية بالسنة", systemImage: year == nil ? "calendar" : "calendar.badge.checkmark") }
            .accessibilityLabel(year.map { "السنة: \($0)" } ?? "تصفية بالسنة")
    }

    /// «استكشف الأرشيف»: the page's two doors to the whole archive.
    private var archiveMenu: some View {
        Menu {
            Button { openWeb("/search") } label: { Label("البحث العميق", systemImage: "text.magnifyingglass") }
            Button { openWeb("/atlas") } label: { Label("سماء المقالات", systemImage: "sparkles") }
        } label: { Label("استكشف الأرشيف", systemImage: "square.stack.3d.up") }
            .accessibilityLabel("استكشف الأرشيف")
    }

    @ViewBuilder
    private func list(_ snap: DrSnapshot) -> some View {
        let shown = DrFilter.articles(snap.articles, query: query, category: category, year: year)
        let featured = query.isEmpty ? DrFeatured.pick(snap.articles, category: category, year: year, now: now) : []
        VStack(spacing: 0) {
            DrCategoryChips(all: DrFilter.categories(snap.articles), selection: $category)
            DrCountLine(text: "\(shown.count) من \(snap.articles.count) مقالاً").padding(.bottom, 4)
        List {
            if query.isEmpty && category == nil && year == nil {
                DrPageHead(label: "المقالات الفكرية", title: "أفكارٌ تلاحق زمنها.",
                           sub: "مقالاتٌ أكتبها منذ عام 2015، أقرأ فيها تحولات التعليم والتكنولوجيا والمجتمع وما تتركه في الإنسان والممارسة.")
                    .listRowSeparator(.hidden).listRowBackground(Color.clear)
            }
            if !featured.isEmpty {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(Array(featured.enumerated()), id: \.element.s) { i, a in
                                Button { KitHaptics.tap(); openWeb(DrFormat.articlePath(a.s)) } label: { FeaturedCard(article: a, index: i) }
                                    .buttonStyle(KitPress())
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: KitTheme.Space.l, bottom: 8, trailing: KitTheme.Space.l))
                    .listRowSeparator(.hidden).listRowBackground(Color.clear)
                } header: {
                    Text(category.map { "إضاءات مختارة في قسم (\(DrFilter.categoryLabel($0)))" } ?? "إضاءات مختارة وقراءات فكرية متنوّعة")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(KitTheme.accent)
                }
            }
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
        .refreshable { now = Date(); await native.refresh() }
        }
    }
}

/// One of «إضاءات مختارة»: its lens (الأبرز / من الأرشيف / زاوية مختلفة), a serif title and the opening words, quoted.
private struct FeaturedCard: View {
    let article: DrArticle
    let index: Int
    @Environment(\.dynamicTypeSize) private var size
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(article.c.isEmpty ? "مقال" : DrFilter.categoryLabel(article.c)) · \(DrFeatured.labels[min(index, 2)])")
                    .font(.caption.weight(.semibold)).foregroundStyle(KitTheme.accent)
                Spacer(minLength: 8)
                Text("0\(index + 1)").font(.caption.weight(.semibold)).foregroundStyle(KitTheme.textSecondary)
                    .environment(\.layoutDirection, .leftToRight)
            }
            Text(article.t).font(.system(.title3, design: .serif).weight(.bold)).foregroundStyle(KitTheme.textPrimary)
                .multilineTextAlignment(.leading).lineLimit(4)
            Text(DrFeatured.quote(article.e)).font(.system(.subheadline, design: .serif)).foregroundStyle(KitTheme.textSecondary)
                .multilineTextAlignment(.leading).lineLimit(4).lineSpacing(3)
            Spacer(minLength: 0)
            Image(systemName: "arrow.left").font(.subheadline).foregroundStyle(KitTheme.accent)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(18)
        .frame(width: size.isAccessibilitySize ? 320 : 270, alignment: .topLeading)
        .frame(minHeight: 230, alignment: .topLeading)
        .background(KitTheme.surfaceRaised, in: RoundedRectangle(cornerRadius: KitTheme.Radius.l, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: KitTheme.Radius.l, style: .continuous).strokeBorder(KitTheme.separator, lineWidth: 0.5))
        .accessibilityElement(children: .combine)
        .accessibilityHint("يفتح المقال في القارئ")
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
                    if !article.c.isEmpty { Text(DrFilter.categoryLabel(article.c)).font(.caption.weight(.semibold)).foregroundStyle(KitTheme.accent) }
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

/// The two lists are native; a book's or a paper's own page is the web's (table of contents, evidence passport,
/// citations, related works), opened in the web layer with the app's Handoff entry and Quick Look file kept (DrHost).
struct LibraryScreen: View {
    let openWeb: (String) -> Void
    var embedded: Bool
    @ObservedObject private var native = DrNative.shared
    @State private var part = 0
    @State private var query = ""
    @State private var year: String?
    @State private var studyType: String?
    @State private var moreYears = false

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
        }
        .task { await native.refresh(force: false) }
        .onChange(of: part) { _ in query = ""; year = nil; studyType = nil }
    }

    private func open(_ piece: DrWebPiece) {
        KitHaptics.tap()
        native.webPiece = piece
        openWeb(piece.path)
    }

    private func searchInBook(_ b: DrBook) {
        KitHaptics.tap()
        openWeb("/search?tab=askbook&book=" + (b.s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? b.s))
    }

    @ViewBuilder
    private func books(_ snap: DrSnapshot) -> some View {
        let shown = DrFilter.orderedBooks(DrFilter.books(snap.books, query: query))
        if shown.isEmpty {
            KitEmptyView(symbol: "books.vertical", title: "لا كتب مطابقة.", message: "جرّب كلمة أخرى.", actionTitle: "مسح البحث") { query = "" }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if query.isEmpty {
                        DrPageHead(label: "المؤلفات العلمية والفكرية", title: "كتبٌ تبني مشروعاً واحداً.",
                                   sub: "مؤلفات ترسم مساراً بدأ عام 2015؛ من التعليم والتكنولوجيا إلى أسئلة التحول المجتمعي ومكان الإنسان في العصر الرقمي.")
                        BookFigures(stats: DrBookStats(snap.books))
                    }
                    if let lead = shown.first, lead.s == "encyclopedia" {
                        FeaturedBookCard(book: lead, open: { open(DrWebPiece(book: lead)) }, search: { searchInBook(lead) })
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 260), spacing: 16, alignment: .top)], spacing: 22) {
                        ForEach(Array(shown.filter { $0.s != "encyclopedia" }.enumerated()), id: \.element.s) { i, b in
                            BookCard(book: b, order: i, open: { open(DrWebPiece(book: b)) }, search: { searchInBook(b) })
                        }
                    }
                    if query.isEmpty {
                        Button { KitHaptics.tap(); openWeb("/publications") } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "point.3.connected.trianglepath.dotted").font(.title3).foregroundStyle(KitTheme.accent).frame(width: 32)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("خريطة العقل").font(.headline).foregroundStyle(KitTheme.textPrimary)
                                    Text("جسور المفاهيم بين الكتب، في صفحة الكتب كاملة").font(.footnote).foregroundStyle(KitTheme.textSecondary)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(KitTheme.textSecondary)
                            }
                            .kitCard()
                        }
                        .buttonStyle(KitPress())
                    }
                }
                .padding(KitTheme.Space.l)
                .frame(maxWidth: 980)
                .frame(maxWidth: .infinity)
            }
            .refreshable { await native.refresh() }
        }
    }

    @ViewBuilder
    private func papers(_ snap: DrSnapshot) -> some View {
        let years = DrFilter.years(snap.papers) { $0.y }
        let counts = DrFilter.yearCounts(snap.papers)
        let types = DrFilter.studyTypes(snap.papers)
        let shown = DrFilter.papers(snap.papers, query: query, year: year, type: studyType)
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if !types.isEmpty {
                        Menu {
                            Button { studyType = nil } label: { Label("كل الأنواع", systemImage: studyType == nil ? "checkmark" : "square.grid.2x2") }
                            ForEach(types, id: \.self) { t in
                                Button { studyType = t } label: { Label(t, systemImage: studyType == t ? "checkmark" : "doc.text") }
                            }
                        } label: {
                            KitChip(text: studyType ?? "نوع الدراسة", tint: KitTheme.accent, filled: studyType != nil)
                        }
                        .accessibilityLabel(studyType.map { "نوع الدراسة: \($0)" } ?? "تصفية بنوع الدراسة")
                    }
                    yearChip("الكل — \(snap.papers.count)", selected: year == nil) { year = nil }
                    let visible = moreYears ? years : Array(years.prefix(8))
                    ForEach(visible, id: \.self) { y in yearChip("\(y) — \(counts[y] ?? 0)", selected: year == y) { year = (year == y) ? nil : y } }
                    if years.count > 8 {
                        Button { KitHaptics.select(); moreYears.toggle() } label: { KitChip(text: moreYears ? "أقل" : "المزيد", tint: KitTheme.textSecondary) }
                            .buttonStyle(KitPress())
                    }
                }.padding(.horizontal, KitTheme.Space.l).padding(.vertical, 6)
            }
            DrCountLine(text: "\(shown.count) من \(snap.papers.count) بحثاً").padding(.bottom, 4)
        List {
            if query.isEmpty && year == nil && studyType == nil {
                DrPageHead(label: "المساهمات العلمية", title: "مسارٌ من السؤال إلى الدليل.", sub: "الأرشيف العلمي المحكّم: سؤال كل دراسة ومنهجها ونتيجتها وحدودها، مع وصول مباشر بمصادر أصلية.")
                    .listRowSeparator(.hidden).listRowBackground(Color.clear)
            }
            if shown.isEmpty {
                KitEmptyView(symbol: "magnifyingglass", title: "لا أبحاث مطابقة.", message: "جرّب كلمة أخرى أو أعد الفلاتر إلى «الكل».",
                             actionTitle: "مسح البحث والتصفية") { query = ""; year = nil; studyType = nil }
                    .listRowSeparator(.hidden).listRowBackground(Color.clear)
            } else {
                ForEach(Array(shown.enumerated()), id: \.element.s) { i, p in
                    PaperRow(paper: p, number: i + 1, open: { open(DrWebPiece(paper: p)) },
                             understand: { KitHaptics.tap(); native.webPiece = DrWebPiece(paper: p); openWeb(DrWebPiece(paper: p).path) })
                }
            }
            if let doc = snap.doc, query.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("أطروحة الدكتوراه").font(.caption.weight(.semibold)).foregroundStyle(KitTheme.textSecondary)
                    Text(doc.t).font(.headline).foregroundStyle(KitTheme.textPrimary)
                        .environment(\.layoutDirection, .leftToRight).frame(maxWidth: .infinity, alignment: .leading)
                    if !doc.u.isEmpty { Text(doc.u).font(.subheadline).foregroundStyle(KitTheme.textSecondary) }
                    if !doc.n.isEmpty { Text(doc.n).font(.subheadline).foregroundStyle(KitTheme.textSecondary) }
                }
                .padding(.vertical, 12)
                .listRowBackground(Color.clear)
                .accessibilityElement(children: .combine)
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

/// «الكتب بالأرقام»: how many, the pages together, and the books by year of publication.
private struct BookFigures: View {
    let stats: DrBookStats
    var body: some View {
        if stats.total > 0 {
            VStack(alignment: .leading, spacing: 12) {
                Text("الكتب بالأرقام").font(.footnote.weight(.semibold)).foregroundStyle(KitTheme.textSecondary)
                DrAdaptiveStack(spacing: 18) {
                    figure("\(stats.total)", "كتب منشورة")
                    if stats.pages > 0 { figure("\(stats.pages)", "صفحة مجموعاً") }
                    if let first = stats.years.first?.year, let last = stats.years.last?.year {
                        figure(first == last ? first : "\(first)–\(last)", "سنوات النشر")
                    }
                }
                if stats.years.count > 1 {
                    let top = max(1, stats.years.map(\.count).max() ?? 1)
                    HStack(alignment: .bottom, spacing: 6) {
                        ForEach(stats.years, id: \.year) { y in
                            VStack(spacing: 4) {
                                Capsule().fill(KitTheme.accent.opacity(0.75))
                                    .frame(width: 14, height: CGFloat(10 + 46 * y.count / top))
                                Text(String(y.year.suffix(2))).font(.caption2.monospacedDigit()).foregroundStyle(KitTheme.textSecondary)
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(y.year): \(y.count)")
                        }
                    }
                    .environment(\.layoutDirection, .leftToRight)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .kitCard()
        }
    }
    private func figure(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(.title2, design: .serif).weight(.bold)).foregroundStyle(KitTheme.accent).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(KitTheme.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The cover plate: landscape (1024 × 700) like the page's, on white, never stretched.
private struct CoverPlate: View {
    let book: DrBook
    var corner: CGFloat = 12
    var delay: Double = 0
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Color.white
            .aspectRatio(DrBookStats.coverAspect, contentMode: .fit)
            .overlay { Cover(path: book.cover, title: book.t, onLoad: { reveal() }).padding(4) }
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(KitTheme.separator, lineWidth: 0.5))
            .shadow(color: .black.opacity(0.12), radius: 8, y: 4)
            .opacity(shown || reduceMotion ? 1 : 0.001)
            .scaleEffect(shown || reduceMotion ? 1 : 0.97)
    }
    /// The cover shows when it has arrived, not before (the page's staged reveal), at once under Reduce Motion.
    private func reveal() {
        guard !shown else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.5).delay(delay)) { shown = true }
    }
}

private struct BookCard: View {
    let book: DrBook
    let order: Int
    let open: () -> Void
    let search: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: open) { CoverPlate(book: book, delay: Double(min(order, 6)) * 0.09) }
                .buttonStyle(KitPress())
                .accessibilityLabel(book.t)
                .accessibilityHint("يفتح صفحة الكتاب")
            HStack(alignment: .top, spacing: 8) {
                Button(action: open) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(book.t).font(.system(.subheadline, design: .serif).weight(.semibold)).foregroundStyle(KitTheme.textPrimary)
                            .lineLimit(3).multilineTextAlignment(.leading)
                        if !book.y.isEmpty { Text(book.y).font(.caption).foregroundStyle(KitTheme.textSecondary) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                SearchInBookButton(title: book.t, action: search)
            }
        }
    }
}

/// «ابحث داخل هذا الكتاب»: the page's round search button beside each title.
private struct SearchInBookButton: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "magnifyingglass").font(.footnote.weight(.semibold)).foregroundStyle(KitTheme.accent)
                .frame(width: 40, height: 40)
                .overlay(Circle().strokeBorder(KitTheme.accent.opacity(0.35), lineWidth: 1))
        }
        .buttonStyle(KitPress())
        .accessibilityLabel("ابحث داخل كتاب \(title)")
    }
}

/// The encyclopedia leads the page across the whole width, its cover beside its title on wide screens.
private struct FeaturedBookCard: View {
    let book: DrBook
    let open: () -> Void
    let search: () -> Void
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 24) {
                Button(action: open) { CoverPlate(book: book, corner: 16) }.buttonStyle(KitPress()).frame(maxWidth: 420)
                text.frame(minWidth: 260)
            }
            VStack(alignment: .leading, spacing: 14) {
                Button(action: open) { CoverPlate(book: book, corner: 16) }.buttonStyle(KitPress())
                text
            }
        }
        .padding(16)
        .background(KitTheme.surfaceRaised, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(KitTheme.accent.opacity(0.15), lineWidth: 1))
        .shadow(color: .black.opacity(0.08), radius: 14, y: 6)
    }
    private var text: some View {
        HStack(alignment: .top, spacing: 10) {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("الموسوعة").font(.caption.weight(.semibold)).foregroundStyle(KitTheme.accent)
                    Text(book.t).font(.system(.title2, design: .serif).weight(.heavy)).foregroundStyle(KitTheme.textPrimary)
                        .multilineTextAlignment(.leading)
                    if !book.y.isEmpty { Text(book.y).font(.footnote).foregroundStyle(KitTheme.textSecondary) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .accessibilityHint("يفتح صفحة الموسوعة")
            SearchInBookButton(title: book.t, action: search)
        }
    }
}

private struct Cover: View {
    let path: String
    var title: String = ""
    var onLoad: () -> Void = {}
    var body: some View {
        if let url = DrFormat.absoluteURL(path, base: DrConfig.baseURL) {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image): image.resizable().scaledToFit().onAppear(perform: onLoad)
                case .failure: placeholder.onAppear(perform: onLoad)
                default: placeholder.overlay(ProgressView())
                }
            }
        } else { placeholder.onAppear(perform: onLoad) }
    }
    private var placeholder: some View {
        ZStack {
            KitTheme.surface
            if title.isEmpty { Image(systemName: "book.closed").font(.largeTitle).foregroundStyle(KitTheme.textSecondary.opacity(0.5)) }
            else { Text(title).font(.system(.headline, design: .serif)).foregroundStyle(KitTheme.textSecondary).multilineTextAlignment(.center).padding() }
        }
    }
}

/// A paper as the research page lists it: its number, its type, the title (English as written), the Arabic title,
/// the journal and year capsules, and «افهم هذا البحث».
private struct PaperRow: View {
    let paper: DrPaper
    let number: Int
    let open: () -> Void
    let understand: () -> Void
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(String(format: "%02d", number)).font(.system(.subheadline, design: .serif).weight(.bold)).foregroundStyle(KitTheme.accent)
                .frame(width: 30, alignment: .leading).padding(.top, 2)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                if !paper.st.isEmpty {
                    Text(paper.st).font(.caption.weight(.semibold)).foregroundStyle(KitTheme.accent)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(KitTheme.accentSoft, in: Capsule())
                }
                Button(action: open) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(paper.t).font(.headline).foregroundStyle(KitTheme.textPrimary).lineLimit(5).multilineTextAlignment(.leading)
                        if !paper.ar.isEmpty, paper.ar != paper.t {
                            Text(paper.ar).font(.subheadline).foregroundStyle(KitTheme.textSecondary).multilineTextAlignment(.leading)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                DrAdaptiveStack(spacing: 6) {
                    if !paper.j.isEmpty { capsule(paper.j, "book", tint: KitTheme.textSecondary) }
                    if !paper.y.isEmpty { capsule(paper.y, "calendar", tint: KitTheme.accent) }
                }
                Button(action: understand) {
                    Label("افهم هذا البحث", systemImage: "arrow.left").labelStyle(TrailingIconLabel())
                        .font(.subheadline.weight(.semibold)).foregroundStyle(KitTheme.accent)
                }
                .buttonStyle(.plain)
                .accessibilityHint("يفتح جواز البحث في صفحته")
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .contain)
    }
    private func capsule(_ text: String, _ symbol: String, tint: Color) -> some View {
        Label(text, systemImage: symbol).font(.caption.weight(.medium)).foregroundStyle(tint).lineLimit(2)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(KitTheme.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(KitTheme.separator, lineWidth: 0.5))
    }
}

private struct TrailingIconLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) { configuration.title; configuration.icon }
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
    @StateObject private var attachment = DrPDFPreview()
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
        .quickLookPreview($attachment.url)
        .onChange(of: attachment.url) { u in if u == nil { attachment.discard() } }
        .alert("تعذّر فتح الملف", isPresented: $attachment.failed) {
            Button("حسناً", role: .cancel) {}
        } message: { Text("تحقق من الاتصال ثم أعد المحاولة.") }
        // The web form's limits: nothing longer reaches the server.
        .onChange(of: name) { v in if v.count > DrContact.nameLimit { name = DrContact.clamp(v, DrContact.nameLimit) } }
        .onChange(of: email) { v in if v.count > DrContact.emailLimit { email = DrContact.clamp(v, DrContact.emailLimit) } }
        .onChange(of: message) { v in if v.count > DrContact.messageLimit { message = DrContact.clamp(v, DrContact.messageLimit) } }
    }

    /// The page's opening: the portrait, «لنعمل معاً.» and the three services.
    private var hero: some View {
        VStack(spacing: 12) {
            AsyncImage(url: URL(string: "/portrait.webp", relativeTo: DrConfig.baseURL)?.absoluteURL) { phase in
                if case .success(let image) = phase { image.resizable().scaledToFill() } else { KitTheme.surface }
            }
            .frame(width: 96, height: 96, alignment: .top)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(KitTheme.separator, lineWidth: 1))
            .accessibilityHidden(true)
            Text("للاستشارة أو التعاون").font(.footnote.weight(.semibold)).foregroundStyle(KitTheme.accent)
            Text("لنعمل معاً.").font(.system(.largeTitle, design: .serif).weight(.bold)).foregroundStyle(KitTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(DrContact.services, id: \.0) { s in
                    HStack(spacing: 12) {
                        Image(systemName: s.1).font(.body).foregroundStyle(KitTheme.accent)
                            .frame(width: 40, height: 40)
                            .background(KitTheme.surface, in: Circle())
                            .overlay(Circle().strokeBorder(KitTheme.separator, lineWidth: 0.5))
                            .accessibilityHidden(true)
                        Text(s.0).font(.subheadline).foregroundStyle(KitTheme.textPrimary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private var problems: [DrContact.Problem] { DrContact.problems(name: name, email: email, message: message) }

    private var form: some View {
        Form {
            Section { hero }.listRowBackground(Color.clear)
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
                if let a = DrContact.attachment(for: topic), let url = URL(string: a.path, relativeTo: DrConfig.baseURL)?.absoluteURL {
                    Button { KitHaptics.tap(); attachment.open(url) } label: {
                        HStack(spacing: 10) {
                            if attachment.downloading { ProgressView().controlSize(.small) } else { Image(systemName: "doc.richtext").foregroundStyle(KitTheme.accent) }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(a.lead).font(.footnote).foregroundStyle(KitTheme.textSecondary)
                                Text(a.title).font(.subheadline.weight(.semibold)).foregroundStyle(KitTheme.accent)
                            }
                        }
                    }
                    .disabled(attachment.downloading)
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
    @State private var saved = false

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
            LuxeCard(card: c, academic: native.snapshot.ac, saved: saved, busy: busy, notice: notice,
                     canAddPass: PKAddPassesViewController.canAddPasses(),
                     saveContact: { run("vcf") { await saveContact() } },
                     addToWallet: { run("wallet") { await addToWallet() } },
                     openWeb: openWeb)
                .padding(KitTheme.Space.l).frame(maxWidth: 520).frame(maxWidth: .infinity)
        }
        .background(KitTheme.background.ignoresSafeArea())
    }

    private func run(_ key: String, _ work: @escaping () async -> Void) {
        KitHaptics.tap()
        Task { busy = key; notice = nil; await work(); busy = nil }
    }

    private func saveContact() async {
        do {
            let data = try await native.session.api.raw("/card.vcf")
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("Dr-Ahmad-Alfailakawi.vcf")
            try data.write(to: url, options: .atomic)
            shareURL = url
            saved = true
        } catch { notice = (error as? KitError)?.message ?? "تعذّر تنزيل جهة الاتصال." }
    }

    private func addToWallet() async {
        do {
            let data = try await native.session.api.raw("/card.pkpass")
            pass = try PKPass(data: data)
        } catch { notice = "تعذّرت إضافة البطاقة إلى Wallet الآن. يمكنك حفظ جهة الاتصال بدلاً منها." }
    }
}

/// The card's «luxe» face (src/pages/card-luxe.css): night blue, gold rings behind the portrait, a gold rule, gold and
/// ghost pills, the site's address as a signature. Dark in both appearances, like the page. Each part arrives in turn;
/// under Reduce Motion everything is simply there.
private struct LuxeCard: View {
    let card: DrCard
    let academic: [DrProfileLink]
    let saved: Bool
    let busy: String?
    let notice: String?
    let canAddPass: Bool
    let saveContact: () -> Void
    let addToWallet: () -> Void
    let openWeb: (String) -> Void
    @State private var appeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let gold = Color(red: 0.839, green: 0.722, blue: 0.486)      // #d6b87c
    static let goldHi = Color(red: 0.953, green: 0.886, blue: 0.714)    // #f3e2b6
    static let goldLo = Color(red: 0.659, green: 0.502, blue: 0.247)    // #a8803f
    static let ivory = Color(red: 0.945, green: 0.929, blue: 0.894)     // #f1ede4
    static let mist = Color(red: 0.663, green: 0.749, blue: 0.839)      // #a9bfd6

    var body: some View {
        VStack(spacing: 0) {
            portrait.staged(0, appeared, reduceMotion)
            Text(card.name).font(.system(.title, design: .serif).weight(.bold))
                .foregroundStyle(LinearGradient(colors: [Color(red: 0.85, green: 0.82, blue: 0.76), Self.ivory, Self.goldHi, Self.ivory],
                                                startPoint: .leading, endPoint: .trailing))
                .multilineTextAlignment(.center).padding(.top, 18)
                .accessibilityAddTraits(.isHeader)
                .staged(1, appeared, reduceMotion)
            LinearGradient(colors: [.clear, Self.gold, .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: 80, height: 2).padding(.vertical, 12)
                .accessibilityHidden(true)
                .staged(2, appeared, reduceMotion)
            Text(card.role).font(.subheadline).foregroundStyle(Self.mist).multilineTextAlignment(.center)
                .staged(2, appeared, reduceMotion)
            VStack(spacing: 10) {
                Button(action: saveContact) {
                    HStack(spacing: 8) {
                        if busy == "vcf" { ProgressView().tint(.black) } else { Image(systemName: saved ? "checkmark" : "person.crop.circle.badge.plus") }
                        Text(saved ? "حُفظت جهة الاتصال" : "احفظ جهة الاتصال").font(.headline)
                    }
                    .foregroundStyle(Color(red: 0.09, green: 0.075, blue: 0.043))
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(LinearGradient(colors: [Self.goldHi, Self.gold, Self.goldLo], startPoint: .top, endPoint: .bottom), in: Capsule())
                    .shadow(color: Self.gold.opacity(0.45), radius: 14, y: 8)
                }
                .buttonStyle(KitPress()).disabled(busy != nil)
                Text("تُضاف إلى جهات اتصال هاتفك مباشرةً مع الصورة والروابط.").font(.caption).foregroundStyle(Self.mist.opacity(0.75))
                    .multilineTextAlignment(.center)
                if canAddPass {
                    Button(action: addToWallet) {
                        HStack(spacing: 8) {
                            if busy == "wallet" { ProgressView().tint(.white) } else { Image(systemName: "wallet.pass") }
                            Text("أضف إلى Apple Wallet").font(.subheadline.weight(.bold))
                        }
                        .foregroundStyle(.white).frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(Color.black, in: Capsule())
                        .overlay(Capsule().strokeBorder(Self.gold.opacity(0.35), lineWidth: 1))
                    }
                    .buttonStyle(KitPress()).disabled(busy != nil)
                }
                if let notice { Label(notice, systemImage: "info.circle").font(.footnote).foregroundStyle(Self.goldHi).multilineTextAlignment(.center) }
            }
            .padding(.top, 22)
            .staged(3, appeared, reduceMotion)
            if !academic.isEmpty {
                FlowChips(items: academic) { a in
                    if let url = URL(string: a.url) {
                        Link(destination: url) {
                            Text(a.label).font(.caption.weight(.semibold)).foregroundStyle(Self.goldHi)
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(Color.white.opacity(0.03), in: Capsule())
                                .overlay(Capsule().strokeBorder(Self.gold.opacity(0.28), lineWidth: 1))
                        }
                    }
                }
                .padding(.top, 26)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("الملفات الأكاديمية")
                .staged(4, appeared, reduceMotion)
            }
            VStack(spacing: 10) {
                ForEach(Array(card.safeLinks.enumerated()), id: \.element.id) { i, l in
                    if let url = URL(string: l.url) {
                        Link(destination: url) {
                            HStack(spacing: 12) {
                                Group {
                                    if let symbol = DrCard.symbol(for: l) { Image(systemName: symbol) }
                                    else { Text("X").font(.system(.subheadline, design: .rounded).weight(.black)) }
                                }
                                .foregroundStyle(Self.gold)
                                .frame(width: 32, height: 32)
                                .overlay(Circle().strokeBorder(Self.gold.opacity(0.3), lineWidth: 1))
                                Text(l.title).font(.subheadline.weight(.semibold)).foregroundStyle(Self.ivory)
                                Spacer(minLength: 0)
                                Image(systemName: "arrow.left").font(.footnote).foregroundStyle(Self.gold.opacity(0.7))
                            }
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .background(LinearGradient(colors: [Color.white.opacity(0.055), Color.white.opacity(0.02)], startPoint: .top, endPoint: .bottom),
                                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.07), lineWidth: 1))
                        }
                        .staged(5 + i, appeared, reduceMotion)
                    }
                }
            }
            .padding(.top, 20)
            if card.booking != nil || card.cv != nil {
                HStack(spacing: 12) {
                    if let b = card.booking {
                        Button { KitHaptics.tap(); openWeb("/contact") } label: {
                            Text(b.title).font(.subheadline.weight(.bold)).foregroundStyle(Self.goldHi)
                                .padding(.horizontal, 20).padding(.vertical, 10)
                                .overlay(Capsule().strokeBorder(Self.gold, lineWidth: 1))
                        }
                        .buttonStyle(KitPress())
                    }
                    if let cv = card.cv {
                        Button { KitHaptics.tap(); openWeb("/cv") } label: {
                            Text(cv.title).font(.subheadline.weight(.bold)).foregroundStyle(Self.mist)
                                .padding(.horizontal, 20).padding(.vertical, 10)
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
                        }
                        .buttonStyle(KitPress())
                    }
                }
                .padding(.top, 26)
                .staged(6 + card.safeLinks.count, appeared, reduceMotion)
            }
            Text("DR-ALFAILAKAWI.COM").font(.caption2.weight(.medium)).tracking(2.2)
                .foregroundStyle(Self.gold.opacity(0.55)).environment(\.layoutDirection, .leftToRight)
                .padding(.top, 24)
                .staged(7 + card.safeLinks.count, appeared, reduceMotion)
        }
        .padding(.horizontal, 22).padding(.vertical, 30)
        .frame(maxWidth: .infinity)
        .background(
            RadialGradient(colors: [Color(red: 0.137, green: 0.165, blue: 0.227), Color(red: 0.082, green: 0.094, blue: 0.125), Color(red: 0.047, green: 0.051, blue: 0.067)],
                           center: .top, startRadius: 0, endRadius: 620),
            in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(Self.gold.opacity(0.18), lineWidth: 1))
        .shadow(color: Color(red: 0.03, green: 0.04, blue: 0.06).opacity(0.5), radius: 30, y: 20)
        .environment(\.colorScheme, .dark)
        .onAppear { if !appeared { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.01)) { appeared = true } } }
    }

    /// The portrait inside its gold ring, with the three dashed rings and the soft glow behind.
    private var portrait: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [Self.gold.opacity(0.22), .clear], center: .center, startRadius: 0, endRadius: 120))
                .frame(width: 240, height: 240).blur(radius: 6)
            Canvas { ctx, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                let rings: [(CGFloat, [CGFloat])] = [(0.475, [60, 14, 18, 14, 110, 14]), (0.405, [22, 12, 70, 12, 36, 12]), (0.335, [90, 14, 20, 14])]
                let scale = size.width / 400
                for (r, dash) in rings {
                    let radius = size.width * r
                    let path = Path(ellipseIn: CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2))
                    ctx.stroke(path, with: .color(Self.gold.opacity(0.35)),
                               style: StrokeStyle(lineWidth: 3 * scale, lineCap: .round, dash: dash.map { $0 * scale }))
                }
            }
            .frame(width: 230, height: 230)
            AsyncImage(url: URL(string: "/portrait.webp", relativeTo: DrConfig.baseURL)?.absoluteURL) { phase in
                if case .success(let image) = phase { image.resizable().scaledToFill() }
                else { Color(red: 0.07, green: 0.08, blue: 0.1).overlay(Image(systemName: "person.fill").font(.largeTitle).foregroundStyle(Self.gold.opacity(0.5))) }
            }
            .frame(width: 120, height: 120, alignment: .top)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(Color(red: 0.07, green: 0.078, blue: 0.1), lineWidth: 4))
            .padding(4)
            .background(AngularGradient(colors: [Self.goldHi, Self.goldLo, Self.goldHi, Self.goldLo, Self.goldHi], center: .center, angle: .degrees(210)), in: Circle())
            .shadow(color: Self.gold.opacity(0.45), radius: 20, y: 12)
        }
        .frame(height: 220)
        .accessibilityHidden(true)
    }
}

private extension View {
    /// One step of the card's entrance: a short rise and fade, 70 ms after the one before; nothing under Reduce Motion.
    func staged(_ index: Int, _ appeared: Bool, _ reduceMotion: Bool) -> some View {
        self.opacity(appeared || reduceMotion ? 1 : 0)
            .offset(y: appeared || reduceMotion ? 0 : 10)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.45).delay(0.07 * Double(index)), value: appeared)
    }
}

/// Small chips that wrap onto as many lines as they need (the academic profiles), centred.
private struct FlowChips<Item: Identifiable, Content: View>: View {
    let items: [Item]
    @ViewBuilder let content: (Item) -> Content
    var body: some View {
        FlowLayout(spacing: 8) { ForEach(items) { content($0) } }
    }
}

private struct FlowLayout: Layout {
    var spacing: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(proposal.width ?? .infinity, subviews)
        let h = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: h)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(bounds.width, subviews) {
            var x = bounds.midX - row.width / 2
            for i in row.items {
                let s = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
                x += s.width + spacing
            }
            y += row.height + spacing
        }
    }
    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> [(items: [Int], width: CGFloat, height: CGFloat)] {
        var rows: [(items: [Int], width: CGFloat, height: CGFloat)] = []
        var cur: (items: [Int], width: CGFloat, height: CGFloat) = ([], 0, 0)
        for i in subviews.indices {
            let s = subviews[i].sizeThatFits(.unspecified)
            let w = cur.items.isEmpty ? s.width : cur.width + spacing + s.width
            if w > width, !cur.items.isEmpty { rows.append(cur); cur = ([i], s.width, s.height) }
            else { cur.items.append(i); cur.width = w; cur.height = max(cur.height, s.height) }
        }
        if !cur.items.isEmpty { rows.append(cur) }
        return rows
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
