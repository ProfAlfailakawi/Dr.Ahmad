import UIKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - «د. أحمد الفيلكاوي» in the share sheet
//
// Text or one link, shared from any app. The extension never opens the app and never sends anything:
//  • a page of the site that is an article, a book or a paper → «احفظ للقراءة لاحقاً»;
//  • anything else → «ابحث في أرشيف د. أحمد» (results shown here; a tap saves the piece for later or copies its link),
//    and «راسل د. أحمد بهذا» (the words wait as a draft; the app's contact form shows them the next time it opens,
//    and the person sends the message from there himself).
// What it leaves for the app are separate keychain items in the group the widget already uses (no App Group, no network).

final class ShareViewController: UIViewController {
    private let model = ShareModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        model.close = { [weak self] in self?.extensionContext?.completeRequest(returningItems: nil) }
        let host = UIHostingController(rootView: ShareSheet(model: model).environment(\.layoutDirection, .rightToLeft))
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        host.didMove(toParent: self)
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        Task { await model.load(items) }
    }
}

// MARK: - What was shared, and what the person can do with it

@MainActor
final class ShareModel: ObservableObject {
    @Published private(set) var input: DrShareInput?
    @Published private(set) var loaded = false
    @Published var query = "" { didSet { if query != oldValue { runSearch() } } }
    @Published private(set) var results: [DrLibraryItem] = []
    /// Ids («article:<slug>») saved in this sheet.
    @Published private(set) var saved: Set<String> = []
    @Published private(set) var copied: String?
    @Published private(set) var drafted = false
    @Published private(set) var failed = false
    /// Nil when the app was never opened on this device (nothing to search yet).
    @Published private(set) var index: DrSnapshot?
    private(set) var sharedLink: URL?

    var close: () -> Void = {}

    static let savedLine = "حُفظ — تجده في التطبيق ضمن «للقراءة لاحقاً»."

    func load(_ items: [NSExtensionItem]) async {
        var text = ""
        var link: URL?
        for item in items {
            if let t = item.attributedContentText?.string, !t.isEmpty, text.isEmpty { text = t }
            for provider in item.attachments ?? [] {
                if link == nil, provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                   let value = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier) {
                    if let u = value as? URL, !u.isFileURL { link = u }
                    else if let d = value as? Data, let u = URL(dataRepresentation: d, relativeTo: nil), !u.isFileURL { link = u }
                }
                if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                   let value = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) {
                    let t = (value as? String) ?? (value as? Data).flatMap { String(data: $0, encoding: .utf8) } ?? ""
                    if !t.isEmpty, !text.contains(t) { text = text.isEmpty ? t : text + " " + t }
                }
            }
        }
        text = String(text.prefix(DrShareLogic.textLimit * 2))
        input = DrShareLogic.classify(text: text, url: link)
        sharedLink = link
        // The reading is read and decoded off the main actor (up to ~300 KB).
        index = await Task.detached(priority: .userInitiated) {
            DrShareLogic.decodeIndex(DrShared.readData(account: DrShared.indexAccount))
        }.value
        if case .text(let words)? = input { query = DrShareLogic.searchQuery(from: words) }
        loaded = true
        runSearch()
    }

    private func runSearch() {
        guard let index, !query.trimmingCharacters(in: .whitespaces).isEmpty else { results = []; return }
        results = DrShareLogic.search(query, in: index, limit: 20)
    }

    /// The piece's title when the app's reading knows it.
    func title(kind: DrLibraryItem.Kind, slug: String) -> String? {
        guard let index else { return nil }
        return DrCatalog.lookup([kind.rawValue + ":" + slug], in: index).first?.title
    }

    /// One keychain item per save (never a read-modify-write): the app joins it to its list when it next comes up.
    func save(kind: DrLibraryItem.Kind, slug: String) {
        let item = DrLaterItem(kind: kind.rawValue, slug: slug, title: title(kind: kind, slug: slug) ?? "", at: Date().timeIntervalSince1970)
        guard DrLater.add(item, to: []).count == 1, let data = try? JSONEncoder().encode(item),
              DrShared.drop(data, account: DrShared.laterDropPrefix + UUID().uuidString) else { failed = true; return }
        saved.insert(item.id)
    }

    func copyLink(_ item: DrLibraryItem) {
        guard let url = URL(string: DrCatalog.sitePath(item), relativeTo: URL(string: "https://dr-alfailakawi.com"))?.absoluteURL else { return }
        UIPasteboard.general.url = url
        copied = item.id
    }

    /// The draft waits for the app (one item, the newest draft wins); the app's contact form shows it next time.
    func draftContact() {
        guard case .text(let words)? = input else { return }
        let message = DrShareLogic.contactMessage(text: words, url: sharedLink)
        guard !message.isEmpty, DrShared.drop(Data(message.utf8), account: DrShared.contactDropAccount) else { failed = true; return }
        drafted = true
    }
}

// MARK: - The sheet

private enum ShareInk {
    /// The site's blue (#2B4C7E) and its evening blue (#84A9CA) for the dark theme: the app's own accent, unchanged.
    static let accent = Color(UIColor { t in
        t.userInterfaceStyle == .dark ? UIColor(red: 0.518, green: 0.663, blue: 0.792, alpha: 1) : UIColor(red: 0.169, green: 0.298, blue: 0.494, alpha: 1)
    })
}

struct ShareSheet: View {
    @ObservedObject var model: ShareModel

    var body: some View {
        NavigationStack {
            Group {
                if !model.loaded {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    switch model.input {
                    case .piece(let kind, let slug, let url)?: piece(kind, slug, url)
                    case .text(let words)?: text(words)
                    case nil: nothingShared
                    }
                }
            }
            .navigationTitle("د. أحمد الفيلكاوي")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("تم") { model.close() } } }
            .alert("تعذّر الحفظ على هذا الجهاز.", isPresented: .constant(model.failed)) { Button("حسناً") { model.close() } }
        }
        .tint(ShareInk.accent)
    }

    private func kindWord(_ kind: DrLibraryItem.Kind) -> String {
        switch kind { case .article: return "مقال"; case .book: return "كتاب"; case .paper: return "بحث"; case .episode: return "حلقة" }
    }

    // A piece of the site

    private func piece(_ kind: DrLibraryItem.Kind, _ slug: String, _ url: URL) -> some View {
        Form {
            Section {
                Label {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(model.title(kind: kind, slug: slug) ?? url.absoluteString).font(.headline).lineLimit(3)
                        Text(kindWord(kind) + " من موقع د. أحمد الفيلكاوي").font(.footnote).foregroundStyle(.secondary)
                    }
                } icon: { Image(systemName: DrLibraryItem.symbol(kind)).foregroundStyle(ShareInk.accent) }
            }
            Section {
                if model.saved.contains(kind.rawValue + ":" + slug) {
                    Label(ShareModel.savedLine, systemImage: "bookmark.fill").foregroundStyle(.secondary)
                } else {
                    Button { model.save(kind: kind, slug: slug) } label: { Label("احفظ للقراءة لاحقاً", systemImage: "bookmark") }
                }
            } footer: {
                Text("القائمة على جهازك وحده، في «المقالات» عند زر الحفظ.")
            }
        }
    }

    // Anything else

    private func text(_ words: String) -> some View {
        Form {
            Section {
                Text(words).font(.callout).lineLimit(5).foregroundStyle(.secondary)
            } header: { Text("ما شاركته") }

            Section {
                TextField("كلمات البحث", text: $model.query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if model.index == nil {
                    Text("افتح التطبيق مرة واحدة ليجهّز الأرشيف للبحث من هنا.").font(.footnote).foregroundStyle(.secondary)
                } else if model.results.isEmpty {
                    Text(model.query.isEmpty ? "اكتب كلمة للبحث." : "لا نتائج مطابقة. جرّب كلمة أخرى.").font(.footnote).foregroundStyle(.secondary)
                } else {
                    ForEach(model.results) { item in result(item) }
                }
            } header: { Text("ابحث في أرشيف د. أحمد") } footer: {
                if model.index != nil && !model.results.isEmpty { Text("اضغط نتيجة لحفظها للقراءة لاحقاً، أو اضغط مطوّلاً لنسخ رابطها.") }
            }

            Section {
                if model.drafted {
                    Label("حُفظت المسودة. افتح التطبيق: يظهر نموذج التواصل والنص فيه، وترسله أنت من هناك.", systemImage: "checkmark.circle")
                        .foregroundStyle(.secondary)
                } else {
                    Button { model.draftContact() } label: { Label("راسل د. أحمد بهذا", systemImage: "envelope") }
                }
            } footer: {
                Text("لا يُرسل شيء من هنا. تُحفظ الرسالة مسودةً في نموذج التواصل داخل التطبيق، وترسلها أنت بنفسك.")
            }
        }
    }

    private func result(_ item: DrLibraryItem) -> some View {
        let isSaved = model.saved.contains(item.id)
        return Button { if !isSaved { model.save(kind: item.kind, slug: item.slug) } } label: {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).foregroundStyle(.primary).lineLimit(2)
                    Text(isSaved ? ShareModel.savedLine : model.copied == item.id ? "نُسخ الرابط." : (item.kind == .article ? "مقال" + (item.subtitle.isEmpty ? "" : " · " + item.subtitle) : item.subtitle))
                        .font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                }
            } icon: { Image(systemName: isSaved ? "bookmark.fill" : DrLibraryItem.symbol(item.kind)) }
        }
        .contextMenu {
            Button { model.save(kind: item.kind, slug: item.slug) } label: { Label("احفظ للقراءة لاحقاً", systemImage: "bookmark") }
            Button { model.copyLink(item) } label: { Label("انسخ الرابط", systemImage: "link") }
        }
    }

    private var nothingShared: some View {
        VStack(spacing: 12) {
            Image(systemName: "text.badge.xmark").font(.largeTitle).foregroundStyle(ShareInk.accent)
            Text("لم يصل نص أو رابط يمكن استعماله.").font(.headline)
            Button("إغلاق") { model.close() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
