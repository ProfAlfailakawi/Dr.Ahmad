import SwiftUI

struct DrMacLibrary: View {
    @ObservedObject var model: DrMacModel
    @State private var query = ""
    private let blue = Color(red: 0.17, green: 0.30, blue: 0.49)
    private let gold = Color(red: 0.56, green: 0.35, blue: 0.16)
    private let columns = [GridItem(.adaptive(minimum: 260, maximum: 390), spacing: 18)]

    private var articles: [DrArticle] { DrFilter.articles(model.snapshot.articles, query: query) }
    private var books: [DrBook] { DrFilter.books(model.snapshot.books, query: query) }
    private var papers: [DrPaper] {
        let tokens = DrText.tokens(query)
        return model.snapshot.papers.filter {
            DrText.matches([$0.t, $0.ar, $0.j, $0.y].joined(separator: " "), tokens: tokens)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                header
                if model.snapshot.articles.isEmpty && model.snapshot.books.isEmpty && model.snapshot.papers.isEmpty {
                    ContentUnavailableView("جاري تحضير المكتبة", systemImage: "books.vertical", description: Text("انتظر اكتمال تحميل المحتوى أو حدّث الصفحة."))
                        .frame(maxWidth: .infinity, minHeight: 320)
                } else {
                    switch model.section {
                    case .articles: articleGrid
                    case .books: bookGrid
                    case .research: paperGrid
                    case .website: EmptyView()
                    }
                }
            }
            .padding(32)
            .frame(maxWidth: 1280, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .searchable(text: $query, prompt: "ابحث في \(model.section.rawValue)")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("مكتبة د. أحمد الفيلكاوي")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(gold)
            HStack(alignment: .bottom, spacing: 20) {
                VStack(alignment: .leading, spacing: 7) {
                    Text(model.section.rawValue)
                        .font(.system(size: 38, weight: .bold, design: .serif))
                    Text(subtitle)
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(countLabel)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(blue)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(blue.opacity(0.09), in: Capsule())
            }
            Rectangle().fill(gold.opacity(0.32)).frame(height: 2)
        }
        .accessibilityElement(children: .combine)
    }

    private var subtitle: String {
        switch model.section {
        case .articles: "أفكار وقراءات في التعليم والمعرفة"
        case .books: "إصدارات وكتب للقراءة والتعمق"
        case .research: "دراسات وأوراق علمية منشورة"
        case .website: ""
        }
    }
    private var countLabel: String {
        switch model.section {
        case .articles: "\(articles.count) مقال"
        case .books: "\(books.count) كتاب"
        case .research: "\(papers.count) بحث"
        case .website: ""
        }
    }

    private var articleGrid: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
            ForEach(articles) { article in
                Button { model.open("/articles/\(article.s)") } label: {
                    tile(symbol: "text.alignright", eyebrow: [article.c, article.year].filter { !$0.isEmpty }.joined(separator: " · "), title: article.t, detail: article.e)
                }
                .buttonStyle(.plain)
            }
        }
        .overlay { if articles.isEmpty { emptySearch } }
    }

    private var bookGrid: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
            ForEach(books) { book in
                Button { model.open("/publications/\(book.s)") } label: {
                    tile(symbol: "books.vertical", eyebrow: [book.y, book.pub].filter { !$0.isEmpty }.joined(separator: " · "), title: book.t, detail: book.desc)
                }
                .buttonStyle(.plain)
            }
        }
        .overlay { if books.isEmpty { emptySearch } }
    }

    private var paperGrid: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
            ForEach(papers) { paper in
                Button { model.open("/research/\(paper.s)") } label: {
                    tile(symbol: "doc.richtext", eyebrow: [paper.y, paper.j].filter { !$0.isEmpty }.joined(separator: " · "), title: paper.ar.isEmpty ? paper.t : paper.ar, detail: paper.abs)
                }
                .buttonStyle(.plain)
            }
        }
        .overlay { if papers.isEmpty { emptySearch } }
    }

    private var emptySearch: some View {
        ContentUnavailableView.search(text: query)
            .frame(maxWidth: .infinity, minHeight: 280)
    }

    private func tile(symbol: String, eyebrow: String, title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            Image(systemName: symbol)
                .font(.system(size: 23, weight: .medium))
                .foregroundStyle(gold)
                .frame(width: 48, height: 48)
                .background(gold.opacity(0.10), in: RoundedRectangle(cornerRadius: 13))
            Text(eyebrow.isEmpty ? "مكتبة المعرفة" : eyebrow)
                .font(.caption.weight(.medium))
                .foregroundStyle(gold)
                .lineLimit(1)
            Text(title)
                .font(.system(size: 21, weight: .semibold, design: .serif))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(detail.isEmpty ? "افتح لقراءة التفاصيل" : detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
            Label("اقرأ المزيد", systemImage: "arrow.up.left")
                .font(.caption.weight(.semibold))
                .foregroundStyle(blue)
        }
        .frame(maxWidth: .infinity, minHeight: 220, alignment: .topLeading)
        .padding(20)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(gold.opacity(0.14)))
        .contentShape(RoundedRectangle(cornerRadius: 20))
    }
}
