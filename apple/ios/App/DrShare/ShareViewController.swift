import UIKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - «د. أحمد الفيلكاوي» in the share sheet
//
// Text or one link, shared from any app:
//  • a page of the site that is an article, a book or a paper → «افتح في التطبيق» / «احفظ للقراءة لاحقاً»;
//  • anything else → «ابحث في أرشيف د. أحمد» (the public reading the app left in the shared keychain group) and
//    «راسل د. أحمد بهذا» (the app's contact form opens with the words in it; the person sends it himself).
// Nothing is sent from here, nothing is spoken, no network. No App Group: the app and this extension share only the
// keychain access group the widget already uses.

final class ShareViewController: UIViewController {
    private let model = ShareModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        model.close = { [weak self] in self?.extensionContext?.completeRequest(returningItems: nil) }
        model.openApp = { [weak self] url in self?.openApp(url) }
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

    /// The app opens on its own `drahmad://` link. The documented call first; a share extension is not always allowed it,
    /// so the app object is then asked through the responder chain (the person pressed the button: nothing opens by itself).
    private func openApp(_ url: URL) {
        guard url.scheme == DrShared.scheme else { return }
        extensionContext?.open(url) { [weak self] opened in
            DispatchQueue.main.async {
                guard let self else { return }
                if !opened { self.openThroughResponders(url) }
                self.extensionContext?.completeRequest(returningItems: nil)
            }
        }
    }

    private func openThroughResponders(_ url: URL) {
        typealias OpenURL = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, AnyObject?) -> Void
        let selector = NSSelectorFromString("openURL:options:completionHandler:")
        var responder: UIResponder? = self
        while let current = responder {
            if let app = current as? UIApplication, app.responds(to: selector) {
                let open = unsafeBitCast(app.method(for: selector), to: OpenURL.self)
                open(app, selector, url as NSURL, NSDictionary(), nil)
                return
            }
            responder = current.next
        }
    }
}

// MARK: - What was shared, and what the person can do with it

@MainActor
final class ShareModel: ObservableObject {
    @Published private(set) var input: DrShareInput?
    @Published private(set) var loaded = false
    @Published var query = "" { didSet { if query != oldValue { runSearch() } } }
    @Published private(set) var results: [DrLibraryItem] = []
    @Published private(set) var saved = false
    /// Nil when the app was never opened on this device (nothing to search yet).
    private(set) var index: DrSnapshot?

    var close: () -> Void = {}
    var openApp: (URL) -> Void = { _ in }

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
        index = DrShareLogic.decodeIndex(DrShared.readData(account: DrShared.indexAccount))
        if case .text(let words)? = input { query = DrShareLogic.searchQuery(from: words) }
        sharedLink = link
        loaded = true
        runSearch()
    }

    private(set) var sharedLink: URL?

    private func runSearch() {
        guard let index, !query.trimmingCharacters(in: .whitespaces).isEmpty else { results = []; return }
        results = DrShareLogic.search(query, in: index, limit: 20)
    }

    /// The piece's title when the app's reading knows it.
    func title(kind: DrLibraryItem.Kind, slug: String) -> String? {
        guard let index else { return nil }
        return DrCatalog.lookup([kind.rawValue + ":" + slug], in: index).first?.title
    }

    func open(kind: DrLibraryItem.Kind, slug: String) {
        openApp(DrShared.url(piece: kind.rawValue, slug: slug))
    }

    func save(kind: DrLibraryItem.Kind, slug: String) {
        let item = DrLaterItem(kind: kind.rawValue, slug: slug, title: title(kind: kind, slug: slug) ?? "", at: Date().timeIntervalSince1970)
        let list = DrLater.add(item, to: DrLater.decode(DrShared.readData(account: DrShared.laterAccount)))
        if let data = DrLater.encode(list), DrShared.writeData(data, account: DrShared.laterAccount) { saved = true }
    }

    func contact() {
        guard case .text(let words)? = input else { return }
        let message = DrShareLogic.contactMessage(text: words, url: sharedLink)
        guard !message.isEmpty else { return }
        openApp(DrShared.url(contact: message))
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
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { model.close() } } }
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
                        Text(model.title(kind: kind, slug: slug) ?? url.absoluteString)
                            .font(.headline).lineLimit(3)
                        Text(kindWord(kind) + " من موقع د. أحمد الفيلكاوي").font(.footnote).foregroundStyle(.secondary)
                    }
                } icon: { Image(systemName: DrLibraryItem.symbol(kind)).foregroundStyle(ShareInk.accent) }
            }
            Section {
                Button { model.open(kind: kind, slug: slug) } label: {
                    Label("افتح في التطبيق", systemImage: "arrow.up.forward.app")
                }
                if model.saved {
                    Label("حُفظ في «للقراءة لاحقاً»", systemImage: "bookmark.fill").foregroundStyle(.secondary)
                    Button { model.openApp(DrShared.laterURL) } label: { Label("افتح القائمة في التطبيق", systemImage: "list.bullet") }
                } else {
                    Button { model.save(kind: kind, slug: slug) } label: { Label("احفظ للقراءة لاحقاً", systemImage: "bookmark") }
                }
            } footer: {
                Text("القائمة على جهازك وحده، وتجدها في «المقالات» عند زر الحفظ.")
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
                    Button { model.openApp(DrShared.url(search: model.query)) } label: {
                        Label("ابحث في التطبيق", systemImage: "magnifyingglass")
                    }
                    .disabled(model.query.trimmingCharacters(in: .whitespaces).isEmpty)
                } else if model.results.isEmpty {
                    Text(model.query.isEmpty ? "اكتب كلمة للبحث." : "لا نتائج مطابقة. جرّب كلمة أخرى.").font(.footnote).foregroundStyle(.secondary)
                } else {
                    ForEach(model.results) { item in
                        Button { model.open(kind: item.kind, slug: item.slug) } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title).foregroundStyle(.primary).lineLimit(2)
                                    Text(item.subtitle).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                                }
                            } icon: { Image(systemName: DrLibraryItem.symbol(item.kind)) }
                        }
                    }
                }
            } header: { Text("ابحث في أرشيف د. أحمد") }

            Section {
                Button { model.contact() } label: { Label("راسل د. أحمد بهذا", systemImage: "envelope") }
            } footer: {
                Text("يفتح نموذج التواصل في التطبيق والنص فيه. لا يُرسل شيء حتى تضغط «إرسال» بنفسك.")
            }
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
