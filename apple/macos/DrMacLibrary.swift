import SwiftUI

// MARK: - The native shelves (real content, read from the page: `window.__nativeData.snapshot()`)

struct DrMacLibrary: View {
    @ObservedObject var model: DrMacModel

    var body: some View {
        Group {
            if model.snapshot == DrSnapshot() {
                if model.feed == .failed {
                    DrState(kind: .failed, title: "تعذّر تحميل المكتبة",
                            message: "لم نتمكن من الوصول إلى الموقع. تحقق من اتصال الإنترنت ثم أعد المحاولة.",
                            actionTitle: "إعادة المحاولة", action: model.refresh)
                } else {
                    DrState(kind: .loading, title: "نُحضّر المكتبة", message: "تُقرأ المقالات والكتب والأبحاث من الموقع الآن.")
                }
            } else {
                switch model.section {
                case .home: DrMacHome(model: model)
                case .articles: DrMacArticles(model: model)
                case .books: DrMacBooks(model: model)
                case .research: DrMacResearch(model: model)
                default: DrMacSearch(model: model)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DrInk.canvas)
        .navigationTitle(model.section.title)
    }
}

/// The page every shelf sits on: one measure, generous margins, the paper colour.
struct DrPage<Content: View>: View {
    var width: CGFloat = 1160
    @ViewBuilder var content: () -> Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) { content() }
                .padding(.horizontal, 44).padding(.top, 30).padding(.bottom, 56)
                .frame(maxWidth: width, alignment: .leading)
                .frame(maxWidth: .infinity)
        }
        .background(DrInk.canvas)
    }
}

private struct DrShelfTitle: View {
    let title: String
    var tint: Color = DrInk.ink
    var actionTitle: String?
    var action: (() -> Void)?
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(DrType.display(23)).foregroundStyle(tint)
            Spacer()
            if let actionTitle, let action {
                Button(action: action) {
                    HStack(spacing: 4) { Text(actionTitle); Image(systemName: "chevron.forward").font(.system(size: 9, weight: .semibold)) }
                        .font(.system(size: 12.5, weight: .medium)).foregroundStyle(DrInk.accent)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private func sitePath(_ prefix: String, _ slug: String) -> String {
    prefix + (slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? slug)
}

// MARK: - المكتبة

struct DrMacHome: View {
    @ObservedObject var model: DrMacModel

    private var latest: [DrArticle] {
        Array(model.snapshot.articles.sorted { $0.d != $1.d ? $0.d > $1.d : $0.t < $1.t }.prefix(5))
    }
    private var papers: [DrPaper] { Array(model.snapshot.papers.sorted { $0.y > $1.y }.prefix(3)) }
    private var shelf: [DrReadingEntry] { Array(DrReading.shelf(model.reading).prefix(6)) }

    var body: some View {
        DrPage {
            DrMasthead(eyebrow: "مكتبة المعرفة", title: "د. أحمد حسين الفيلكاوي",
                       subtitle: "مقالات وكتب وأبحاث في التعليم والمعرفة، للقراءة على مهل.") {
                HStack(spacing: 22) {
                    DrCount(value: model.snapshot.articles.count, unit: "مقال")
                    DrCount(value: model.snapshot.books.count, unit: "كتاب")
                    DrCount(value: model.snapshot.papers.count, unit: "بحث")
                }
            }

            if !shelf.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    DrShelfTitle(title: "تابع القراءة")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 270, maximum: 420), spacing: 16)], alignment: .leading, spacing: 16) {
                        ForEach(shelf) { entry in DrContinueCard(model: model, entry: entry) }
                    }
                }
            }

            if let lead = latest.first {
                VStack(alignment: .leading, spacing: 14) {
                    DrShelfTitle(title: "أحدث المقالات", actionTitle: "كل المقالات") { model.go(.articles) }
                    HStack(alignment: .top, spacing: 18) {
                        Button { model.open(.article(lead)) } label: {
                            DrPaperCard(padding: 28) {
                                VStack(alignment: .leading, spacing: 14) {
                                    DrEyebrow(text: [lead.c, lead.dt].filter { !$0.isEmpty }.joined(separator: " · "))
                                    Text(lead.t).font(DrType.display(30)).foregroundStyle(DrInk.ink)
                                        .multilineTextAlignment(.leading).lineSpacing(4)
                                    if !lead.e.isEmpty {
                                        Text(lead.e).font(.system(size: 15)).foregroundStyle(DrInk.soft).lineSpacing(6).lineLimit(5)
                                            .multilineTextAlignment(.leading)
                                    }
                                    Spacer(minLength: 8)
                                    Label("اقرأ المقال", systemImage: "book").font(.system(size: 13, weight: .semibold)).foregroundStyle(DrInk.accent)
                                }
                                .frame(maxWidth: .infinity, minHeight: 250, alignment: .topLeading)
                            }
                        }
                        .buttonStyle(.plain)
                        .frame(maxWidth: .infinity)

                        VStack(spacing: 0) {
                            ForEach(Array(latest.dropFirst().enumerated()), id: \.element.id) { index, article in
                                if index > 0 { Rectangle().fill(DrInk.hair).frame(height: 1) }
                                DrCompactRow(eyebrow: [article.c, article.dt].filter { !$0.isEmpty }.joined(separator: " · "), title: article.t) {
                                    model.open(.article(article))
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }

            if !model.snapshot.books.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    DrShelfTitle(title: "رفّ الكتب", actionTitle: "كل الكتب") { model.go(.books) }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 26) {
                            ForEach(model.snapshot.books) { book in
                                Button { model.open(.book(book)) } label: { DrBookTile(book: book, width: 138) }
                                    .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 12).padding(.horizontal, 4)
                    }
                    .padding(.horizontal, -4)
                }
            }

            if !papers.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    DrShelfTitle(title: "من الأبحاث", actionTitle: "كل الأبحاث") { model.go(.research) }
                    VStack(spacing: 10) { ForEach(papers) { paper in DrPaperRow(model: model, paper: paper) } }
                }
            }

            if !model.snapshot.listen.isEmpty {
                Button { model.go(.listen) } label: {
                    DrPaperCard(padding: 22) {
                        HStack(spacing: 16) {
                            Image(systemName: "waveform").font(.system(size: 26, weight: .light)).foregroundStyle(DrInk.ember)
                                .frame(width: 52, height: 52).background(DrInk.ember.opacity(0.10), in: Circle())
                            VStack(alignment: .leading, spacing: 4) {
                                Text("مجلس الفكرة").font(DrType.display(20)).foregroundStyle(DrInk.ink)
                                Text(verbatim: "\(model.snapshot.listen.count) حلقة صوتية. يبدأ الصوت حين تضغط التشغيل فقط.")
                                    .font(.system(size: 13)).foregroundStyle(DrInk.soft)
                            }
                            Spacer()
                            Label("افتح قسم «استمع»", systemImage: "headphones").font(.system(size: 13, weight: .semibold)).foregroundStyle(DrInk.ember)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct DrContinueCard: View {
    @ObservedObject var model: DrMacModel
    let entry: DrReadingEntry

    private var kindTitle: String {
        switch entry.kind {
        case .article: "مقال"
        case .book: "كتاب"
        case .paper: "بحث"
        }
    }
    private var place: String {
        entry.kind == .article ? "قرأتَ \(DrReading.percent(entry.progress))"
                               : "الصفحة \(entry.position + 1) من \(entry.total)"
    }

    var body: some View {
        Button { model.resume(entry) } label: {
            DrPaperCard(padding: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    DrEyebrow(text: kindTitle, tint: DrInk.ember)
                    Text(entry.title).font(DrType.display(17)).foregroundStyle(DrInk.ink).lineLimit(2)
                        .multilineTextAlignment(.leading).frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
                    DrProgressLine(progress: entry.progress)
                    HStack {
                        Text(verbatim: place).font(.system(size: 11.5).monospacedDigit()).foregroundStyle(DrInk.soft)
                        Spacer()
                        Text("تابع").font(.system(size: 12, weight: .semibold)).foregroundStyle(DrInk.accent)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .contextMenu { Button("إزالة من «تابع القراءة»") { model.forgetReading(entry) } }
        .accessibilityLabel("\(kindTitle): \(entry.title)، \(place)")
    }
}

private struct DrCompactRow: View {
    let eyebrow: String
    let title: String
    let action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 5) {
                if !eyebrow.isEmpty { DrEyebrow(text: eyebrow) }
                Text(title).font(DrType.display(17)).foregroundStyle(hovering ? DrInk.accentDeep : DrInk.ink)
                    .multilineTextAlignment(.leading).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 13).padding(.horizontal, 8)
            .background(hovering ? DrInk.wash : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct DrBookTile: View {
    let book: DrBook
    var width: CGFloat
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DrCover(book: book, width: width)
            Text(book.t).font(.system(size: 13, weight: .medium)).foregroundStyle(DrInk.ink).lineLimit(2)
                .multilineTextAlignment(.leading)
            if !book.y.isEmpty { Text(verbatim: book.y).font(DrType.numeral(11.5)).foregroundStyle(DrInk.soft) }
        }
        .frame(width: width, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - المقالات

struct DrMacArticles: View {
    @ObservedObject var model: DrMacModel
    @State private var category: String?

    private var filtered: [DrArticle] { DrFilter.articles(model.snapshot.articles, query: model.query, category: category) }

    var body: some View {
        let groups = DrFilter.groupedByYear(filtered)
        DrPage {
            DrMasthead(eyebrow: "مكتبة المعرفة", title: "المقالات", subtitle: "أفكار وقراءات في التعليم والمعرفة") {
                DrCount(value: filtered.count, unit: "مقال")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    DrChip(title: DrFilter.all, selected: category == nil) { category = nil }
                    ForEach(DrFilter.categories(model.snapshot.articles), id: \.self) { name in
                        DrChip(title: name, selected: category == name) { category = category == name ? nil : name }
                    }
                }
                .padding(.vertical, 2)
            }
            if groups.isEmpty {
                DrState(kind: .noResults, title: "لا مقالات مطابقة", message: "جرّب كلمة أخرى أو اختر «الكل».",
                        actionTitle: "عرض كل المقالات") { category = nil; model.query = "" }
            }
            ForEach(groups, id: \.year) { group in
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .center, spacing: 14) {
                        Text(verbatim: group.year.isEmpty ? "بلا تاريخ" : group.year)
                            .font(group.year.isEmpty ? DrType.display(20) : DrType.numeral(28, weight: .regular)).foregroundStyle(DrInk.ember)
                        Rectangle().fill(DrInk.hair).frame(height: 1)
                        Text(verbatim: "\(group.items.count)").font(DrType.numeral(12)).foregroundStyle(DrInk.soft)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 300, maximum: 520), spacing: 16)], alignment: .leading, spacing: 16) {
                        ForEach(group.items) { article in DrArticleCard(model: model, article: article) }
                    }
                }
            }
        }
    }
}

struct DrArticleCard: View {
    @ObservedObject var model: DrMacModel
    let article: DrArticle
    var body: some View {
        let progress = DrReading.entry(.article, slug: article.s, in: model.reading)?.progress ?? 0
        Button { model.open(.article(article)) } label: {
            DrPaperCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        DrEyebrow(text: article.c.isEmpty ? "مقال" : article.c)
                        Spacer()
                        if !article.dt.isEmpty { Text(verbatim: article.dt).font(.system(size: 11.5)).foregroundStyle(DrInk.soft) }
                    }
                    Text(article.t).font(DrType.display(19)).foregroundStyle(DrInk.ink).lineLimit(3).lineSpacing(3)
                        .multilineTextAlignment(.leading)
                    if !article.e.isEmpty {
                        Text(article.e).font(.system(size: 13.5)).foregroundStyle(DrInk.soft).lineLimit(3).lineSpacing(4)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                    if progress > 0 { DrProgressLine(progress: progress) }
                }
                .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - الكتب

struct DrMacBooks: View {
    @ObservedObject var model: DrMacModel
    private var filtered: [DrBook] { DrFilter.books(model.snapshot.books, query: model.query) }

    var body: some View {
        DrPage {
            DrMasthead(eyebrow: "مكتبة المعرفة", title: "الكتب", subtitle: "إصدارات للقراءة والتعمّق") {
                DrCount(value: filtered.count, unit: "كتاب")
            }
            if filtered.isEmpty {
                DrState(kind: .noResults, title: "لا كتب مطابقة", message: "جرّب كلمة أخرى من عنوان الكتاب أو وصفه.",
                        actionTitle: "عرض كل الكتب") { model.query = "" }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 180, maximum: 230), spacing: 30)], alignment: .leading, spacing: 38) {
                ForEach(filtered) { book in
                    Button { model.open(.book(book)) } label: { DrBookTile(book: book, width: 170) }.buttonStyle(.plain)
                }
            }
            .padding(.top, 6)
        }
    }
}

struct DrMacBookDetail: View {
    @ObservedObject var model: DrMacModel
    let book: DrBook

    private var facts: [(String, String)] {
        [("سنة النشر", book.y), ("الناشر", book.pub), ("الطبعة", book.ed), ("عدد الصفحات", book.pg),
         ("بالاشتراك مع", book.co), ("ISBN", book.isbn)].filter { !$0.1.isEmpty }
    }

    var body: some View {
        let document = model.document(for: book)
        let saved = DrReading.entry(.book, slug: book.s, in: model.reading)
        DrPage(width: 1040) {
            HStack(alignment: .top, spacing: 44) {
                DrCover(book: book, width: 250)
                VStack(alignment: .leading, spacing: 18) {
                    DrEyebrow(text: "كتاب", tint: DrInk.ember)
                    Text(book.t).font(DrType.display(34)).foregroundStyle(DrInk.ink).lineSpacing(5).textSelection(.enabled)
                    if !facts.isEmpty {
                        Grid(alignment: .leading, horizontalSpacing: 22, verticalSpacing: 9) {
                            ForEach(facts, id: \.0) { fact in
                                GridRow {
                                    Text(fact.0).font(.system(size: 12.5)).foregroundStyle(DrInk.soft)
                                    Text(verbatim: fact.1).font(.system(size: 13.5)).foregroundStyle(DrInk.ink).textSelection(.enabled)
                                }
                            }
                        }
                        .padding(.vertical, 14)
                        .overlay(alignment: .top) { Rectangle().fill(DrInk.hair).frame(height: 1) }
                        .overlay(alignment: .bottom) { Rectangle().fill(DrInk.hair).frame(height: 1) }
                    }
                    if !book.desc.isEmpty {
                        Text(book.desc).font(.system(size: 15)).foregroundStyle(DrInk.ink).lineSpacing(8).textSelection(.enabled)
                    }
                    HStack(spacing: 12) {
                        if let document {
                            Button { model.open(.pdf(document)) } label: {
                                Label(saved.map { $0.position > 0 ? "تابع من الصفحة \($0.position + 1)" : "اقرأ الكتاب" } ?? "اقرأ الكتاب", systemImage: "book")
                            }
                            .buttonStyle(.borderedProminent).tint(DrInk.accent)
                        }
                        Button { model.openWeb(sitePath("/publications/", book.s)) } label: { Label("صفحة الكتاب في الموقع", systemImage: "globe") }
                            .buttonStyle(.bordered)
                    }
                    .controlSize(.large)
                    .padding(.top, 4)
                    if let saved, saved.position > 0 { DrProgressLine(progress: saved.progress).frame(maxWidth: 320) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .navigationTitle(book.t)
    }
}

// MARK: - الأبحاث

struct DrMacResearch: View {
    @ObservedObject var model: DrMacModel
    @State private var year: String?
    private var filtered: [DrPaper] {
        DrFilter.papers(model.snapshot.papers, query: model.query, year: year).sorted { $0.y != $1.y ? $0.y > $1.y : $0.t < $1.t }
    }

    var body: some View {
        DrPage {
            DrMasthead(eyebrow: "مكتبة المعرفة", title: "الأبحاث", subtitle: "دراسات وأوراق علمية منشورة") {
                DrCount(value: filtered.count, unit: "بحث")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    DrChip(title: DrFilter.all, selected: year == nil) { year = nil }
                    ForEach(DrFilter.years(model.snapshot.papers) { $0.y }, id: \.self) { y in
                        DrChip(title: y, selected: year == y) { year = year == y ? nil : y }
                    }
                }
                .padding(.vertical, 2)
            }
            if filtered.isEmpty {
                DrState(kind: .noResults, title: "لا أبحاث مطابقة", message: "جرّب كلمة أخرى أو اختر «الكل».",
                        actionTitle: "عرض كل الأبحاث") { year = nil; model.query = "" }
            }
            LazyVStack(spacing: 10) { ForEach(filtered) { paper in DrPaperRow(model: model, paper: paper) } }
        }
    }
}

struct DrPaperRow: View {
    @ObservedObject var model: DrMacModel
    let paper: DrPaper
    var body: some View {
        Button { model.open(.paper(paper)) } label: {
            DrPaperCard(padding: 18) {
                HStack(alignment: .top, spacing: 20) {
                    Text(verbatim: paper.y.isEmpty ? "—" : paper.y).font(DrType.numeral(20, weight: .regular)).foregroundStyle(DrInk.ember)
                        .frame(width: 58, alignment: .leading)
                    VStack(alignment: .leading, spacing: 6) {
                        if !paper.ar.isEmpty {
                            Text(paper.ar).font(DrType.display(17)).foregroundStyle(DrInk.ink).multilineTextAlignment(.leading).lineLimit(3)
                        }
                        Text(verbatim: paper.t)
                            .font(paper.ar.isEmpty ? .system(size: 16, weight: .medium, design: .serif) : .system(size: 13, design: .serif))
                            .foregroundStyle(paper.ar.isEmpty ? DrInk.ink : DrInk.soft).lineLimit(3)
                            .environment(\.layoutDirection, .leftToRight)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .multilineTextAlignment(.leading)
                        if !paper.j.isEmpty { Text(paper.j).font(.system(size: 12)).foregroundStyle(DrInk.soft).lineLimit(1) }
                    }
                    if model.document(for: paper) != nil {
                        Text(verbatim: "PDF").font(.system(size: 10, weight: .bold)).foregroundStyle(DrInk.accent)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .overlay(Capsule().strokeBorder(DrInk.accent.opacity(0.4)))
                            .accessibilityLabel("له ملف PDF")
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }
}

struct DrMacPaperDetail: View {
    @ObservedObject var model: DrMacModel
    let paper: DrPaper

    var body: some View {
        let document = model.document(for: paper)
        let saved = DrReading.entry(.paper, slug: paper.s, in: model.reading)
        DrPage(width: 820) {
            VStack(alignment: .leading, spacing: 16) {
                DrEyebrow(text: ["بحث", paper.y, paper.meta].filter { !$0.isEmpty }.joined(separator: " · "), tint: DrInk.ember)
                if !paper.ar.isEmpty {
                    Text(paper.ar).font(DrType.display(30)).foregroundStyle(DrInk.ink).lineSpacing(5).textSelection(.enabled)
                }
                Text(verbatim: paper.t)
                    .font(.system(size: paper.ar.isEmpty ? 26 : 17, weight: paper.ar.isEmpty ? .semibold : .regular, design: .serif))
                    .foregroundStyle(paper.ar.isEmpty ? DrInk.ink : DrInk.soft)
                    .environment(\.layoutDirection, .leftToRight)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                Rectangle().fill(DrInk.hair).frame(height: 1)
                if !paper.j.isEmpty { Label(paper.j, systemImage: "text.book.closed").font(.system(size: 13.5)).foregroundStyle(DrInk.soft) }
                if !paper.co.isEmpty { Label(paper.co, systemImage: "person.2").font(.system(size: 13.5)).foregroundStyle(DrInk.soft) }
            }
            if !paper.abs.isEmpty {
                DrPaperCard(padding: 26, hoverable: false) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("الملخص").font(DrType.display(20)).foregroundStyle(DrInk.ink)
                        Text(paper.abs).font(.system(size: 15.5)).foregroundStyle(DrInk.ink).lineSpacing(9).textSelection(.enabled)
                    }
                }
            }
            HStack(spacing: 12) {
                if let document {
                    Button { model.open(.pdf(document)) } label: {
                        Label(saved.map { $0.position > 0 ? "تابع من الصفحة \($0.position + 1)" : "اقرأ البحث" } ?? "اقرأ البحث", systemImage: "doc.richtext")
                    }
                    .buttonStyle(.borderedProminent).tint(DrInk.accent)
                }
                Button { model.openWeb(sitePath("/research/", paper.s)) } label: { Label("صفحة البحث في الموقع", systemImage: "globe") }
                    .buttonStyle(.bordered)
                if let external = URL(string: paper.url), external.scheme?.lowercased() == "https" {
                    Button { model.openInBrowser(paper.url) } label: { Label("المصدر في المتصفح", systemImage: "arrow.up.forward.square") }
                        .buttonStyle(.bordered)
                }
            }
            .controlSize(.large)
        }
        .navigationTitle(paper.ar.isEmpty ? paper.t : paper.ar)
    }
}

// MARK: - بحث (the whole library at once)

struct DrMacSearch: View {
    @ObservedObject var model: DrMacModel

    var body: some View {
        let query = model.query.trimmingCharacters(in: .whitespaces)
        let articles = query.isEmpty ? [] : DrFilter.articles(model.snapshot.articles, query: query)
        let books = query.isEmpty ? [] : DrFilter.books(model.snapshot.books, query: query)
        let papers = query.isEmpty ? [] : DrFilter.papers(model.snapshot.papers, query: query)
        let episodes = query.isEmpty ? [] : DrFilter.episodes(model.snapshot.listen, query: query)
        let total = articles.count + books.count + papers.count + episodes.count
        DrPage(width: 940) {
            DrMasthead(eyebrow: "مكتبة المعرفة", title: "بحث", subtitle: query.isEmpty ? "في المقالات والكتب والأبحاث والحلقات معاً" : "نتائج «\(query)»") {
                if !query.isEmpty { DrCount(value: total, unit: "نتيجة") }
            }
            if query.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    Text("اكتب في خانة البحث أعلى النافذة (⌘F)، أو ابدأ من موضوع:").font(.system(size: 14)).foregroundStyle(DrInk.soft)
                    DrFlow(spacing: 8) {
                        ForEach(Array(DrFilter.categories(model.snapshot.articles).prefix(14)), id: \.self) { name in
                            DrChip(title: name, selected: false) { model.query = name }
                        }
                    }
                }
            } else if total == 0 {
                DrState(kind: .noResults, title: "لا نتائج", message: "لم نجد «\(query)» في المكتبة. جرّب كلمة أقصر أو مرادفاً.",
                        actionTitle: "مسح البحث") { model.query = "" }
            } else {
                if !articles.isEmpty {
                    group("المقالات", articles.count) {
                        ForEach(articles.prefix(40)) { a in
                            DrCompactRow(eyebrow: [a.c, a.dt].filter { !$0.isEmpty }.joined(separator: " · "), title: a.t) { model.open(.article(a)) }
                        }
                    }
                }
                if !books.isEmpty {
                    group("الكتب", books.count) {
                        ForEach(books) { b in
                            DrCompactRow(eyebrow: [b.y, b.pub].filter { !$0.isEmpty }.joined(separator: " · "), title: b.t) { model.open(.book(b)) }
                        }
                    }
                }
                if !papers.isEmpty {
                    group("الأبحاث", papers.count) {
                        ForEach(papers.prefix(40)) { p in
                            DrCompactRow(eyebrow: [p.y, p.j].filter { !$0.isEmpty }.joined(separator: " · "), title: p.ar.isEmpty ? p.t : p.ar) { model.open(.paper(p)) }
                        }
                    }
                }
                if !episodes.isEmpty {
                    group("مجلس الفكرة", episodes.count, tint: DrInk.ember) {
                        ForEach(episodes.prefix(20)) { e in
                            DrCompactRow(eyebrow: [e.c, DrFormat.minutes(e.dur)].filter { !$0.isEmpty }.joined(separator: " · "), title: e.q.isEmpty ? e.t : e.q) {
                                model.go(.listen)
                            }
                        }
                    }
                }
            }
        }
    }

    private func group<Rows: View>(_ title: String, _ count: Int, tint: Color = DrInk.ink, @ViewBuilder rows: () -> Rows) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title).font(DrType.display(21)).foregroundStyle(tint)
                Text(verbatim: "\(count)").font(DrType.numeral(13)).foregroundStyle(DrInk.soft)
            }
            Rectangle().fill(DrInk.hair).frame(height: 1)
            rows()
        }
    }
}

/// Chips that wrap onto as many lines as they need.
struct DrFlow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: rows.last.map { $0.y + $0.height } ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0; var y: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            var row = rows[rows.count - 1]
            let needed = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            if needed > width, !row.indices.isEmpty {
                rows.append(Row(indices: [index], width: size.width, height: size.height, y: row.y + row.height + spacing))
            } else {
                row.indices.append(index); row.width = needed; row.height = max(row.height, size.height)
                rows[rows.count - 1] = row
            }
        }
        return rows.filter { !$0.indices.isEmpty }
    }
}
