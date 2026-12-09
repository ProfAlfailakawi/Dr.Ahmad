import Foundation

// MARK: - The share extension and «للقراءة لاحقاً» (pure Foundation: the app, the extension and the tests compile it)
//
// Nothing here sends anything. The extension only reads what the person shared, searches the public reading the app
// left in the shared keychain group, and hands the app a `drahmad://` link or one saved piece. No App Group.

/// What the person shared, as the extension understands it.
enum DrShareInput: Equatable {
    /// A page of the site that is one piece: an article, a book or a paper.
    case piece(kind: DrLibraryItem.Kind, slug: String, url: URL)
    /// Anything else: words, or a link to another site (with whatever text came with it).
    case text(String)
}

enum DrShareLogic {
    /// The site's own hosts (the live domain, its www form, and the Firebase Hosting alias).
    static let hosts: Set<String> = ["dr-alfailakawi.com", "www.dr-alfailakawi.com", "dr-alfailakawi.web.app"]
    /// The longest piece of shared text the extension keeps (the contact form takes 3000 letters).
    static let textLimit = 3000

    /// The piece a link of the site names: `/articles/<slug>`, `/publications/<slug>`, `/research/<slug>`. Nil for any
    /// other host or page (the lists, a search, the home page), for http, and for links with credentials or a port.
    static func piece(_ url: URL) -> (kind: DrLibraryItem.Kind, slug: String)? {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil, url.port == nil || url.port == 443,
              let host = url.host?.lowercased(), hosts.contains(host) else { return nil }
        if let found = DrCatalog.piece(atPath: url.path) { return found }
        var path = url.path
        if path.hasSuffix("/") { path.removeLast() }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].isEmpty, parts[1] == "articles" else { return nil }
        let slug = String(parts[2]).removingPercentEncoding ?? String(parts[2])
        guard let parsed = DrLibraryItem.parse("article:" + slug) else { return nil }
        return (parsed.kind, parsed.slug)
    }

    /// The first https link written inside a text (Safari and Notes often share «title https://…» as one string).
    static func firstLink(in text: String) -> URL? {
        guard let range = text.range(of: #"https://[^\s«»"<>]+"#, options: .regularExpression) else { return nil }
        var raw = String(text[range])
        while let last = raw.last, ".,،؛;:!?)]}".contains(last) { raw.removeLast() }
        return URL(string: raw)
    }

    /// The shared text with its links taken out and its spaces folded, cut to `textLimit`.
    static func plainText(_ text: String) -> String {
        let noLinks = text.replacingOccurrences(of: #"https?://\S+"#, with: " ", options: .regularExpression)
        let folded = noLinks.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return String(folded.prefix(textLimit))
    }

    /// A shared link of the site's pieces wins; anything else is text (with the link kept in it when it is another site's).
    static func classify(text: String?, url: URL?) -> DrShareInput? {
        let raw = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        for candidate in [url, firstLink(in: raw)].compactMap({ $0 }) {
            if let p = piece(candidate) { return .piece(kind: p.kind, slug: p.slug, url: candidate) }
        }
        var words = plainText(raw)
        if words.isEmpty, let url, url.scheme?.lowercased() == "https" { words = url.absoluteString }
        if words.isEmpty { return nil }
        return .text(String(words.prefix(textLimit)))
    }

    /// The words to look for first: up to five of the longest-standing words of the text (three letters or more),
    /// in their order, so a pasted paragraph still finds the piece it came from. The person can edit them.
    static func searchQuery(from text: String, maxWords: Int = 5) -> String {
        let trimmed = plainText(text)
        var out: [String] = []
        for raw in trimmed.split(whereSeparator: { $0.isWhitespace }) {
            let word = raw.trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.symbols).union(CharacterSet(charactersIn: "«»")))
            guard word.count >= 3, !out.contains(word) else { continue }
            out.append(word)
            if out.count == maxWords { break }
        }
        return out.joined(separator: " ")
    }

    /// The site's search (every word must match). When nothing matches every word, the pieces that match most of the
    /// words come next (at least two, and at least half of them), most words first: a quoted sentence rarely matches whole.
    static func search(_ query: String, in s: DrSnapshot, limit: Int = 20) -> [DrLibraryItem] {
        let exact = DrCatalog.search(query, in: s, limit: limit)
        if !exact.isEmpty { return exact }
        let tokens = Array(Set(DrText.tokens(query)))
        guard tokens.count >= 2 else { return [] }
        var hits: [String: (item: DrLibraryItem, count: Int, order: Int)] = [:]
        var order = 0
        for t in tokens.sorted() {
            for item in DrCatalog.search(t, in: s, limit: 400) {
                if let old = hits[item.id] { hits[item.id] = (old.item, old.count + 1, old.order) }
                else { hits[item.id] = (item, 1, order); order += 1 }
            }
        }
        let need = max(2, Int((Double(tokens.count) / 2).rounded(.up)))
        return hits.values.filter { $0.count >= need }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.order < $1.order }
            .prefix(max(0, limit)).map(\.item)
    }

    /// What «راسل د. أحمد بهذا» puts in the message field: the shared words and link, nothing else. The person reads it,
    /// adds a word, and presses send himself.
    static func contactMessage(text: String, url: URL?) -> String {
        let body = plainText(text)
        var lines: [String] = []
        if !body.isEmpty { lines.append("«\(body)»") }
        if let url, url.scheme?.lowercased() == "https", !body.contains(url.absoluteString) { lines.append(url.absoluteString) }
        return String(lines.joined(separator: "\n").prefix(textLimit))
    }

    /// A message the form already holds keeps its words: the shared text goes after it.
    static func prefill(draft: String, with message: String) -> String {
        let d = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let m = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if m.isEmpty || d.contains(m) { return String(draft.prefix(textLimit)) }
        return String((d.isEmpty ? m : d + "\n\n" + m).prefix(textLimit))
    }

    // MARK: The reading the extension searches

    /// The public reading cut down for the shared keychain item: titles and the searched words, short excerpts, no
    /// episodes, no files. The same content for everybody; nothing about the person.
    static let excerptLimit = 160
    /// The keychain item stays small: at most this many pieces and this many bytes, whichever is smaller.
    static let indexMaxItems = 1500
    static let indexMaxBytes = 300_000

    /// Books and papers first (few, and not dated), then the newest articles, up to `maxItems` in all.
    static func slim(_ s: DrSnapshot, maxItems: Int = indexMaxItems) -> DrSnapshot {
        func cut(_ text: String) -> String { text.count > excerptLimit ? String(text.prefix(excerptLimit)) : text }
        let cap = max(0, maxItems)
        let books = Array(s.books.prefix(cap))
        let papers = Array(s.papers.prefix(cap - books.count))
        let articles = s.articles.sorted { $0.d != $1.d ? $0.d > $1.d : $0.t < $1.t }.prefix(cap - books.count - papers.count)
        return DrSnapshot(
            v: s.v, at: s.at,
            articles: articles.map { DrArticle(s: $0.s, t: $0.t, d: $0.d, dt: $0.dt, c: $0.c, e: cut($0.e)) },
            books: books.map { DrBook(s: $0.s, t: $0.t, y: $0.y, co: $0.co, desc: cut($0.desc)) },
            papers: papers.map { DrPaper(s: $0.s, t: $0.t, ar: $0.ar, y: $0.y, meta: cut($0.meta), j: $0.j, co: $0.co, st: $0.st) })
    }

    /// The slim reading within both caps: fewer (older) pieces until it fits. Nil when nothing fits.
    static func encodeIndex(_ s: DrSnapshot, maxItems: Int = indexMaxItems, maxBytes: Int = indexMaxBytes) -> Data? {
        var cap = maxItems
        while cap > 0 {
            guard let data = try? JSONEncoder().encode(slim(s, maxItems: cap)) else { return nil }
            if data.count <= maxBytes { return data }
            cap = cap * 3 / 4
        }
        return nil
    }

    static func decodeIndex(_ data: Data?) -> DrSnapshot? {
        guard let data, let text = String(data: data, encoding: .utf8) else { return nil }
        return DrSnapshot.decode(text)
    }
}

// MARK: - «للقراءة لاحقاً»

/// One piece the person saved from the share sheet (the extension writes it into the shared keychain group; the app
/// reads it). Articles also go into the site's own saved list («مساحتي») the next time the app reads the page.
struct DrLaterItem: Codable, Equatable, Identifiable {
    var kind: String        // "article", "book", "paper"
    var slug: String
    var title: String
    var at: Double          // seconds since 1970
    var id: String { kind + ":" + slug }
    var libraryKind: DrLibraryItem.Kind? { DrLibraryItem.parse(id)?.kind }
}

enum DrLater {
    static let limit = 60
    static let titleLimit = 200

    /// A piece saved again moves to the top (its newer title kept); the list never grows past `limit`.
    static func add(_ item: DrLaterItem, to list: [DrLaterItem]) -> [DrLaterItem] {
        guard let kind = item.libraryKind, kind != .episode else { return list }
        var clean = item
        clean.title = String(item.title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(titleLimit))
        return Array(([clean] + list.filter { $0.id != item.id }).prefix(limit))
    }

    static func remove(id: String, from list: [DrLaterItem]) -> [DrLaterItem] { list.filter { $0.id != id } }

    /// Only well-formed entries survive a read (a damaged item is dropped, never trusted).
    static func decode(_ data: Data?) -> [DrLaterItem] {
        guard let data, let list = try? JSONDecoder().decode([DrLaterItem].self, from: data) else { return [] }
        return Array(list.filter { $0.libraryKind != nil && $0.libraryKind != .episode }.prefix(limit))
    }

    static func encode(_ list: [DrLaterItem]) -> Data? { try? JSONEncoder().encode(list) }

    /// One piece the extension left as its own keychain item (nil when damaged or not a piece).
    static func decodeItem(_ data: Data) -> DrLaterItem? {
        guard let item = try? JSONDecoder().decode(DrLaterItem.self, from: data), let kind = item.libraryKind, kind != .episode else { return nil }
        return item
    }

    /// The pieces the extension left, joined to the app's list in the order they were saved (the newest ends on top).
    static func merge(_ drops: [DrLaterItem], into list: [DrLaterItem]) -> [DrLaterItem] {
        drops.sorted { $0.at < $1.at }.reduce(list) { add($1, to: $0) }
    }

    /// The title a saved piece shows: the reading's own when the app knows the piece, else what was saved with it.
    static func title(of item: DrLaterItem, in s: DrSnapshot) -> String {
        if let found = DrCatalog.lookup([item.id], in: s).first, !found.title.isEmpty { return found.title }
        return item.title.isEmpty ? "بلا عنوان" : item.title
    }

    /// «أكمل القراءة» when the person got somewhere and is not at the end, «اقرأ» otherwise (the reader's own 3%…97%).
    static func actionTitle(progress: Double) -> String { progress > 0.03 && progress < 0.97 ? "أكمل القراءة" : "اقرأ" }

    /// The article's page, asking the reader to go back to where the person stopped.
    static func resumePath(slug: String) -> String { DrFormat.articlePath(slug) + "?resume=1" }
}
