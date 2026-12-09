import SwiftUI

// MARK: - «للقراءة لاحقاً» and «أكمل القراءة»
//
// One list, two sources, no new store: the site's own saved articles («مساحتي», kept by the page in the web view with
// how far each one was read), and the pieces saved from the share sheet (the shared keychain item the extension writes).
// Saved articles from the share sheet are handed to the page's list the next time the app reads the page; books and
// papers stay in the keychain item until the person removes them. Nothing leaves the device.

/// One row of the list.
struct DrLaterRow: Identifiable, Equatable {
    var kind: DrLibraryItem.Kind
    var slug: String
    var title: String
    /// 0...1, how far the article was read (the page's own `reader:progress:v2:` value); 0 for books and papers.
    var progress: Double
    var at: Double
    var id: String { kind.rawValue + ":" + slug }
}

@MainActor
final class DrLaterStore: ObservableObject {
    static let shared = DrLaterStore()

    @Published private(set) var rows: [DrLaterRow] = []
    @Published private(set) var loading = false

    private struct WebEntry: Decodable { var s: String; var t: String; var p: Double?; var at: Double? }

    private var pending: [DrLaterItem] { DrLater.decode(DrShared.readData(account: DrShared.laterAccount)) }

    private func store(_ list: [DrLaterItem]) {
        if let data = DrLater.encode(list) { DrShared.writeData(data, account: DrShared.laterAccount) }
    }

    /// The page's saved articles (nil when the page is not there or is older than this list).
    private func webList() async -> [WebEntry]? {
        guard let webView = ShellModel.shared.bridge.webView else { return nil }
        let js = "const nd = window.__nativeData; if (!nd || !nd.readLater) return null; return JSON.stringify(nd.readLater());"
        guard let text = (try? await webView.callAsyncJavaScript(js, arguments: [:], in: nil, contentWorld: .page)) as? String,
              let data = text.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode([WebEntry].self, from: data)
    }

    private func callPage(_ function: String, slug: String) async -> Bool {
        guard DrHandoff.isSlug(slug), let webView = ShellModel.shared.bridge.webView else { return false }
        let js = "const nd = window.__nativeData; return !!(nd && nd.\(function) && nd.\(function)(slug));"
        let r = try? await webView.callAsyncJavaScript(js, arguments: ["slug": slug], in: nil, contentWorld: .page)
        return (r as? Bool) ?? ((r as? NSNumber)?.boolValue ?? false)
    }

    /// The pieces the extension left (one keychain item each) join the app's own list; each item goes once taken.
    /// Only the app writes the list, so the app and the extension never overwrite each other.
    func collectDrops() {
        let drops = DrShared.drops().filter { $0.account.hasPrefix(DrShared.laterDropPrefix) }
        guard !drops.isEmpty else { return }
        let items = drops.compactMap { DrLater.decodeItem($0.data) }
        let list = DrLater.merge(items, into: pending)
        guard items.isEmpty || DrLater.encode(list).map({ DrShared.writeData($0, account: DrShared.laterAccount) }) == true else { return }
        for d in drops { DrShared.removeDrop(account: d.account) }
    }

    /// Articles saved from the share sheet join the page's own list (so «مساحتي» on the site shows them too).
    /// An article stays in the keychain item until the page took it.
    func drain() async {
        collectDrops()
        let list = pending
        guard list.contains(where: { $0.libraryKind == .article }) else { return }
        var left = list
        for item in list where item.libraryKind == .article {
            if await callPage("saveForLater", slug: item.slug) { left = DrLater.remove(id: item.id, from: left) }
        }
        if left != list { store(left) }
    }

    func load() async {
        loading = true
        defer { loading = false }
        await drain()
        let snapshot = DrNative.shared.cachedSnapshot
        var out: [DrLaterRow] = []
        for e in await webList() ?? [] where DrHandoff.isSlug(e.s) {
            out.append(DrLaterRow(kind: .article, slug: e.s, title: e.t.isEmpty ? DrLater.title(of: DrLaterItem(kind: "article", slug: e.s, title: "", at: 0), in: snapshot) : e.t,
                                  progress: min(1, max(0, e.p ?? 0)), at: (e.at ?? 0) / 1000))
        }
        for item in pending {
            guard let kind = item.libraryKind, !out.contains(where: { $0.id == item.id }) else { continue }
            out.append(DrLaterRow(kind: kind, slug: item.slug, title: DrLater.title(of: item, in: snapshot), progress: 0, at: item.at))
        }
        rows = out.sorted { $0.at > $1.at }
    }

    func remove(_ row: DrLaterRow) async {
        if row.kind == .article { _ = await callPage("removeSaved", slug: row.slug) }
        store(DrLater.remove(id: row.id, from: pending))
        rows.removeAll { $0.id == row.id }
    }
}

struct ReadLaterSheet: View {
    /// Opens a page of the site in the articles' web layer.
    let openWeb: (String) -> Void
    @ObservedObject private var store = DrLaterStore.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if store.rows.isEmpty && !store.loading {
                    KitEmptyView(symbol: "bookmark", title: "لا شيء محفوظ بعد.",
                                 message: "احفظ مقالاً من زر الحفظ في صفحته، أو شارك رابطه إلى التطبيق واختر «احفظ للقراءة لاحقاً».")
                } else {
                    List {
                        ForEach(store.rows) { row in
                            Button { open(row) } label: { label(row) }
                                .buttonStyle(.plain)
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) { Task { await store.remove(row) } } label: { Label("إزالة", systemImage: "trash") }
                                }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .overlay { if store.loading && store.rows.isEmpty { ProgressView() } }
            .navigationTitle("للقراءة لاحقاً")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { dismiss() } } }
        }
        .task { await store.load() }
    }

    private func label(_ row: DrLaterRow) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: DrLibraryItem.symbol(row.kind))
                .foregroundStyle(KitTheme.accent)
                .frame(width: 26)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(row.title).font(.body.weight(.semibold)).foregroundStyle(KitTheme.textPrimary).lineLimit(2)
                if row.kind == .article && row.progress > 0.03 {
                    ProgressView(value: row.progress).tint(KitTheme.accent).frame(maxWidth: 160)
                        .accessibilityLabel("قرأتَ").accessibilityValue(DrReading.percent(row.progress))
                } else {
                    Text(row.kind == .article ? "مقال" : row.kind == .book ? "كتاب" : "بحث")
                        .font(.footnote).foregroundStyle(KitTheme.textSecondary)
                }
            }
            Spacer(minLength: 8)
            Text(row.kind == .article ? DrLater.actionTitle(progress: row.progress) : "افتح")
                .font(.footnote.weight(.semibold)).foregroundStyle(KitTheme.accent)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }

    private func open(_ row: DrLaterRow) {
        KitHaptics.tap()
        dismiss()
        switch row.kind {
        case .article: openWeb(row.progress > 0.03 && row.progress < 0.97 ? DrLater.resumePath(slug: row.slug) : DrFormat.articlePath(row.slug))
        case .book, .paper, .episode: DrCompanion.shared.open(kind: row.kind, slug: row.slug)
        }
    }
}
