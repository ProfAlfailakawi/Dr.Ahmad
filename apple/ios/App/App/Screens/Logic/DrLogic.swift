import Foundation

// MARK: - What the page publishes (src/native/nativeData.ts), as the native screens read it
//
// Pure logic with no UIKit or SwiftUI: it is what the unit tests run (apple/NativeTests).

struct DrArticle: Codable, Hashable, Identifiable {
    var s: String; var t: String; var d: String; var dt: String; var c: String; var e: String
    var id: String { s }
    /// «2026», from the ISO date; empty when the date is unknown.
    var year: String { d.count >= 4 ? String(d.prefix(4)) : "" }
    init(s: String, t: String, d: String = "", dt: String = "", c: String = "", e: String = "") { self.s = s; self.t = t; self.d = d; self.dt = dt; self.c = c; self.e = e }
    init(from decoder: Decoder) throws {
        let k = try decoder.container(keyedBy: Keys.self)
        s = try k.decode(String.self, forKey: .s); t = try k.decode(String.self, forKey: .t)
        d = (try? k.decode(String.self, forKey: .d)) ?? ""; dt = (try? k.decode(String.self, forKey: .dt)) ?? ""
        c = (try? k.decode(String.self, forKey: .c)) ?? ""; e = (try? k.decode(String.self, forKey: .e)) ?? ""
    }
    private enum Keys: String, CodingKey { case s, t, d, dt, c, e }
}

struct DrBook: Codable, Hashable, Identifiable {
    var s: String; var t: String; var y: String; var co: String; var pub: String; var ed: String
    var pg: String; var desc: String; var cover: String; var pdf: String; var isbn: String
    var id: String { s }
    init(s: String, t: String, y: String = "", co: String = "", pub: String = "", ed: String = "", pg: String = "", desc: String = "", cover: String = "", pdf: String = "", isbn: String = "") {
        self.s = s; self.t = t; self.y = y; self.co = co; self.pub = pub; self.ed = ed; self.pg = pg; self.desc = desc; self.cover = cover; self.pdf = pdf; self.isbn = isbn
    }
    init(from decoder: Decoder) throws {
        let k = try decoder.container(keyedBy: Keys.self)
        func str(_ key: Keys) -> String { (try? k.decode(String.self, forKey: key)) ?? "" }
        s = try k.decode(String.self, forKey: .s); t = try k.decode(String.self, forKey: .t)
        y = str(.y); co = str(.co); pub = str(.pub); ed = str(.ed); pg = str(.pg); desc = str(.desc); cover = str(.cover); pdf = str(.pdf); isbn = str(.isbn)
    }
    private enum Keys: String, CodingKey { case s, t, y, co, pub, ed, pg, desc, cover, pdf, isbn }
}

struct DrPaper: Codable, Hashable, Identifiable {
    var s: String; var t: String; var ar: String; var y: String; var meta: String; var j: String
    var abs: String; var co: String; var pdf: String; var url: String
    /// The study type the research page shows («دراسة تجريبية»…), Arabic only; empty when the page has none (an older page).
    var st: String
    var id: String { s }
    init(s: String, t: String, ar: String = "", y: String = "", meta: String = "", j: String = "", abs: String = "", co: String = "", pdf: String = "", url: String = "", st: String = "") {
        self.s = s; self.t = t; self.ar = ar; self.y = y; self.meta = meta; self.j = j; self.abs = abs; self.co = co; self.pdf = pdf; self.url = url; self.st = st
    }
    init(from decoder: Decoder) throws {
        let k = try decoder.container(keyedBy: Keys.self)
        func str(_ key: Keys) -> String { (try? k.decode(String.self, forKey: key)) ?? "" }
        s = try k.decode(String.self, forKey: .s); t = try k.decode(String.self, forKey: .t)
        ar = str(.ar); y = str(.y); meta = str(.meta); j = str(.j); abs = str(.abs); co = str(.co); pdf = str(.pdf); url = str(.url); st = str(.st)
    }
    private enum Keys: String, CodingKey { case s, t, ar, y, meta, j, abs, co, pdf, url, st }
}

/// The doctorate the research page closes with (title, university, note).
struct DrDoctorate: Codable, Hashable {
    var t: String; var u: String; var n: String
}

/// One academic profile (Google Scholar, ORCID…), as the card shows it: the page already hid the thin ones.
struct DrProfileLink: Codable, Hashable, Identifiable {
    var label: String; var url: String
    var id: String { url }
}

struct DrEpisode: Codable, Hashable, Identifiable {
    var s: String; var t: String; var c: String; var iso: String; var dt: String; var q: String; var sp: String
    var dur: Int; var src: String; var kw: String
    var id: String { s }
    var year: String { iso.count >= 4 ? String(iso.prefix(4)) : "" }
    init(s: String, t: String, c: String = "", iso: String = "", dt: String = "", q: String = "", sp: String = "", dur: Int = 0, src: String = "", kw: String = "") {
        self.s = s; self.t = t; self.c = c; self.iso = iso; self.dt = dt; self.q = q; self.sp = sp; self.dur = dur; self.src = src; self.kw = kw
    }
    init(from decoder: Decoder) throws {
        let k = try decoder.container(keyedBy: Keys.self)
        func str(_ key: Keys) -> String { (try? k.decode(String.self, forKey: key)) ?? "" }
        s = try k.decode(String.self, forKey: .s); t = try k.decode(String.self, forKey: .t)
        c = str(.c); iso = str(.iso); dt = str(.dt); q = str(.q); sp = str(.sp); src = str(.src); kw = str(.kw)
        dur = (try? k.decode(Int.self, forKey: .dur)) ?? 0
    }
    private enum Keys: String, CodingKey { case s, t, c, iso, dt, q, sp, dur, src, kw }

    /// The recording for this dialect (the Kuwaiti one only when it exists).
    func source(kuwaiti: Bool) -> String { kuwaiti && !kw.isEmpty ? kw : src }
}

struct DrSnapshot: Codable, Equatable {
    var v: Int
    var at: Double
    var articles: [DrArticle]
    var books: [DrBook]
    var papers: [DrPaper]
    var listen: [DrEpisode]
    /// The doctorate (nil from an older page).
    var doc: DrDoctorate?
    /// The academic profiles (empty from an older page).
    var ac: [DrProfileLink]

    init(v: Int = 1, at: Double = 0, articles: [DrArticle] = [], books: [DrBook] = [], papers: [DrPaper] = [], listen: [DrEpisode] = [], doc: DrDoctorate? = nil, ac: [DrProfileLink] = []) {
        self.v = v; self.at = at; self.articles = articles; self.books = books; self.papers = papers; self.listen = listen; self.doc = doc; self.ac = ac
    }
    init(from decoder: Decoder) throws {
        let k = try decoder.container(keyedBy: Keys.self)
        v = (try? k.decode(Int.self, forKey: .v)) ?? 1
        at = (try? k.decode(Double.self, forKey: .at)) ?? 0
        articles = (try? k.decode([DrArticle].self, forKey: .articles)) ?? []
        books = (try? k.decode([DrBook].self, forKey: .books)) ?? []
        papers = (try? k.decode([DrPaper].self, forKey: .papers)) ?? []
        listen = (try? k.decode([DrEpisode].self, forKey: .listen)) ?? []
        doc = try? k.decode(DrDoctorate.self, forKey: .doc)
        if let d = doc, d.t.isEmpty { doc = nil }
        ac = ((try? k.decode([DrProfileLink].self, forKey: .ac)) ?? []).filter { URL(string: $0.url)?.scheme == "https" && !$0.label.isEmpty }
    }
    private enum Keys: String, CodingKey { case v, at, articles, books, papers, listen, doc, ac }

    /// Nil when the text is not a reading at all (never a half-empty screen).
    static func decode(_ text: String) -> DrSnapshot? {
        guard let data = text.data(using: .utf8), let s = try? JSONDecoder().decode(DrSnapshot.self, from: data) else { return nil }
        // A reading with nothing in it means the page had not loaded its content yet.
        return s.articles.isEmpty && s.books.isEmpty && s.papers.isEmpty ? nil : s
    }
}

// MARK: - Search and filters (the web's own behaviour: every word must match)

enum DrText {
    private static let marks: Set<Unicode.Scalar> = Set("\u{064B}\u{064C}\u{064D}\u{064E}\u{064F}\u{0650}\u{0651}\u{0652}\u{0670}\u{0640}".unicodeScalars)

    /// Arabic-insensitive form: no diacritics or tatweel, one alef, one yaa, one haa, Western digits, lower case.
    static func normalize(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        for u in text.unicodeScalars {
            if marks.contains(u) { continue }
            switch u {
            case "\u{0623}", "\u{0625}", "\u{0622}", "\u{0671}": out.append("\u{0627}")
            case "\u{0649}": out.append("\u{064A}")
            case "\u{0629}": out.append("\u{0647}")
            case "\u{0660}"..."\u{0669}": out.append(Unicode.Scalar(u.value - 0x0660 + 0x30)!)
            case "\u{06F0}"..."\u{06F9}": out.append(Unicode.Scalar(u.value - 0x06F0 + 0x30)!)
            default: out.append(u)
            }
        }
        return String(out).lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func tokens(_ query: String) -> [String] {
        normalize(query).split(whereSeparator: { $0.isWhitespace }).map(String.init)
    }

    static func matches(_ haystack: String, tokens: [String]) -> Bool {
        if tokens.isEmpty { return true }
        let h = normalize(haystack)
        return tokens.allSatisfy { h.contains($0) }
    }
}

enum DrFilter {
    static let all = "الكل"

    static func articles(_ list: [DrArticle], query: String, category: String? = nil, year: String? = nil) -> [DrArticle] {
        let t = DrText.tokens(query)
        return list.filter { a in
            (category == nil || a.c == category) && (year == nil || a.year == year)
                && DrText.matches([a.t, a.e, a.c].joined(separator: " "), tokens: t)
        }
    }

    /// Categories by how many articles they hold (the most used first), ties by name.
    static func categories(_ list: [DrArticle]) -> [String] {
        var count: [String: Int] = [:]
        for a in list where !a.c.isEmpty { count[a.c, default: 0] += 1 }
        return count.keys.sorted { count[$0]! != count[$1]! ? count[$0]! > count[$1]! : $0 < $1 }
    }

    static func years<T>(_ list: [T], _ year: (T) -> String) -> [String] {
        Array(Set(list.map(year).filter { !$0.isEmpty })).sorted(by: >)
    }

    /// Newest first, grouped by year (a year with no date goes last).
    static func groupedByYear(_ list: [DrArticle]) -> [(year: String, items: [DrArticle])] {
        let sorted = list.sorted { $0.d != $1.d ? $0.d > $1.d : $0.t < $1.t }
        var out: [(year: String, items: [DrArticle])] = []
        for a in sorted {
            if let i = out.firstIndex(where: { $0.year == a.year }) { out[i].items.append(a) } else { out.append((a.year, [a])) }
        }
        return out.sorted { l, r in l.year.isEmpty ? false : r.year.isEmpty ? true : l.year > r.year }
    }

    static func papers(_ list: [DrPaper], query: String, year: String? = nil, type: String? = nil) -> [DrPaper] {
        let t = DrText.tokens(query)
        return list.filter { p in
            (year == nil || p.y == year) && (type == nil || p.st == type)
                && DrText.matches([p.t, p.ar, p.meta, p.j, p.co, p.st].joined(separator: " "), tokens: t)
        }
    }

    /// The study types present, by name (the research page's own order).
    static func studyTypes(_ list: [DrPaper]) -> [String] {
        Array(Set(list.map(\.st).filter { !$0.isEmpty })).sorted()
    }

    /// How many papers each year holds («2021 — 4» on the research page).
    static func yearCounts(_ list: [DrPaper]) -> [String: Int] {
        var out: [String: Int] = [:]
        for p in list where !p.y.isEmpty { out[p.y, default: 0] += 1 }
        return out
    }

    /// The books page's order: the encyclopedia leads (its featured card), the rest as the page has them.
    static func orderedBooks(_ list: [DrBook]) -> [DrBook] {
        list.filter { $0.s == "encyclopedia" } + list.filter { $0.s != "encyclopedia" }
    }

    /// The name the site shows for a category (`categoryLabel`, src/lib/content-taxonomy.ts): «مجتمع» reads «المجتمع»,
    /// and «تقنية» is written «تكنولوجيا» (src/lib/system-ui-terminology.ts), in the same order of replacements.
    static func categoryLabel(_ category: String) -> String {
        if category == "مجتمع" { return "المجتمع" }
        var s = category
        let tanween = "\u{0627}\u{064B}"
        let pairs: [(String, String)] = [
            ("التقنيات", "التكنولوجيات"), ("تقنيات", "تكنولوجيات"), ("للتقنية", "للتكنولوجيا"), ("بالتقنية", "بالتكنولوجيا"),
            ("والتقنية", "والتكنولوجيا"), ("التقنية", "التكنولوجيا"), ("تقني" + tanween, "تكنولوجي" + tanween),
            ("تقنية", "تكنولوجيا"), ("تقنيّة", "تكنولوجيا"), ("تقني", "تكنولوجي"),
        ]
        for (from, to) in pairs { s = s.replacingOccurrences(of: from, with: to) }
        return s
    }

    /// The listening archive split where the widest gap between two years is (three years or more), as the page does
    /// (`splitEras`, src/pages/Listen.tsx). One unnamed group when there is no such gap.
    static func eras(_ list: [DrEpisode]) -> [(label: String, items: [DrEpisode])] {
        let years = Array(Set(list.compactMap { Int($0.year) })).sorted(by: >)
        guard years.count >= 2 else { return [("", list)] }
        var gap = 0, boundary = 0
        for i in 0..<(years.count - 1) where years[i] - years[i + 1] > gap { gap = years[i] - years[i + 1]; boundary = years[i] }
        guard gap >= 3 else { return [("", list)] }
        let recent = list.filter { (Int($0.year) ?? 0) >= boundary }
        let earlier = list.filter { (Int($0.year) ?? 0) < boundary }
        func range(_ items: [DrEpisode]) -> String {
            let ys = items.compactMap { Int($0.year) }
            guard let lo = ys.min(), let hi = ys.max() else { return "" }
            return lo == hi ? String(lo) : "\(lo)–\(hi)"
        }
        return [(range(recent), recent), (range(earlier), earlier)].filter { !$0.1.isEmpty }
    }

    static func books(_ list: [DrBook], query: String) -> [DrBook] {
        let t = DrText.tokens(query)
        return list.filter { DrText.matches([$0.t, $0.co, $0.desc].joined(separator: " "), tokens: t) }
    }

    static func episodes(_ list: [DrEpisode], query: String, category: String? = nil, kuwaitiOnly: Bool = false) -> [DrEpisode] {
        let t = DrText.tokens(query)
        return list.filter { e in
            (category == nil || e.c == category) && (!kuwaitiOnly || !e.kw.isEmpty)
                && DrText.matches([e.q, e.t, e.c].joined(separator: " "), tokens: t)
        }
    }

    static func categories(_ list: [DrEpisode]) -> [String] {
        var count: [String: Int] = [:]
        for e in list where !e.c.isEmpty { count[e.c, default: 0] += 1 }
        return count.keys.sorted { count[$0]! != count[$1]! ? count[$0]! > count[$1]! : $0 < $1 }
    }
}

// MARK: - Small formats

enum DrFormat {
    /// «3:07» or «1:02:09», Western digits like the whole site (WesternDigitsGuard).
    static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let total = Int(seconds)
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// «4 د» for the list rows.
    static func minutes(_ seconds: Int) -> String {
        seconds <= 0 ? "" : "\(max(1, Int((Double(seconds) / 60).rounded()))) د"
    }

    /// An absolute address on the site; nil for anything that is not a path of the site or an https address.
    static func absoluteURL(_ raw: String, base: URL) -> URL? {
        if raw.isEmpty { return nil }
        if raw.hasPrefix("//") { return nil }
        if raw.hasPrefix("/") { return URL(string: raw, relativeTo: base)?.absoluteURL }
        if let u = URL(string: raw), u.scheme == "https" { return u }
        return nil
    }

    static func articlePath(_ slug: String) -> String { "/articles/" + (slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? slug) }
}

// MARK: - The contact form (the web form's own rules: ContactForm.tsx)

enum DrContact {
    static let topics = ["استشارة", "محاضرة أو ورشة", "لقاء إعلامي", "أخرى"]
    static let cooldown: TimeInterval = 60
    /// The web form's `maxLength`s.
    static let nameLimit = 80, emailLimit = 200, messageLimit = 3000

    /// The three services the contact page lists under «لنعمل معاً.» (title, SF Symbol).
    static let services: [(String, String)] = [
        ("استشارات في تكنولوجيا التعليم والذكاء الاصطناعي", "bubble.left.and.bubble.right"),
        ("محاضرات وورش عمل", "person.wave.2"),
        ("مشاريع تحوّل رقمي للمؤسسات التعليمية", "laptopcomputer"),
    ]

    /// The file the form offers for a topic: the training profile for consulting and talks, the media kit for the press.
    static func attachment(for topic: String?) -> (lead: String, title: String, path: String)? {
        switch topic {
        case "استشارة", "محاضرة أو ورشة": return ("للاطلاع قبل إرسال الطلب:", "ملف الاستشارات والبرامج التدريبية PDF", "/files/Dr-Ahmad-Training-Profile.pdf")
        case "لقاء إعلامي": return ("للصحافة والبرامج:", "الملف الإعلامي المعتمد PDF", "/files/Dr-Ahmad-Media-Kit.pdf")
        default: return nil
        }
    }

    /// A field cut to its limit (letters, not bytes).
    static func clamp(_ text: String, _ limit: Int) -> String { text.count > limit ? String(text.prefix(limit)) : text }

    enum Problem: Equatable { case name, email, message }

    /// Same checks as the page: name over one letter, a plausible address, a message over ten.
    static func problems(name: String, email: String, message: String) -> [Problem] {
        var out: [Problem] = []
        if name.trimmingCharacters(in: .whitespacesAndNewlines).count <= 1 { out.append(.name) }
        let e = email.trimmingCharacters(in: .whitespacesAndNewlines)
        if e.range(of: #"^\S+@\S+\.\S+$"#, options: .regularExpression) == nil { out.append(.email) }
        if message.trimmingCharacters(in: .whitespacesAndNewlines).count <= 10 { out.append(.message) }
        return out
    }

    /// Seconds still to wait after the last send (0 when free).
    static func wait(lastSend: Date?, now: Date = Date()) -> Int {
        guard let lastSend else { return 0 }
        return max(0, Int(ceil(cooldown - now.timeIntervalSince(lastSend))))
    }

    /// «AH-261206-4821»: the page's reference format.
    static func reference(now: Date = Date(), random: Int = Int.random(in: 1000...9999)) -> String {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!
        let p = c.dateComponents([.year, .month, .day], from: now)
        return String(format: "AH-%02d%02d%02d-%04d", (p.year ?? 2000) % 100, p.month ?? 1, p.day ?? 1, random)
    }
}

// MARK: - The card (card-links.json)

struct DrCardLink: Codable, Hashable, Identifiable {
    var title: String; var symbol: String; var url: String
    var id: String { url }
}

/// «احجز لقاءً» and «السيرة الذاتية» (card-links.json `booking` / `cv`).
struct DrCardAction: Codable, Hashable {
    var title: String; var url: String
}

struct DrCard: Codable, Equatable {
    var name: String
    var role: String
    var links: [DrCardLink]
    var booking: DrCardAction?
    var cv: DrCardAction?
    init(from decoder: Decoder) throws {
        let k = try decoder.container(keyedBy: Keys.self)
        name = (try? k.decode(String.self, forKey: .name)) ?? ""
        role = (try? k.decode(String.self, forKey: .role)) ?? ""
        links = (try? k.decode([DrCardLink].self, forKey: .links)) ?? []
        booking = (try? k.decode(DrCardAction.self, forKey: .booking)).flatMap { DrCard.isSafe($0.url) && !$0.title.isEmpty ? $0 : nil }
        cv = (try? k.decode(DrCardAction.self, forKey: .cv)).flatMap { DrCard.isSafe($0.url) && !$0.title.isEmpty ? $0 : nil }
    }
    private enum Keys: String, CodingKey { case name, role, links, booking, cv }

    static func isSafe(_ raw: String) -> Bool {
        guard let u = URL(string: raw), let s = u.scheme?.lowercased() else { return false }
        return ["https", "mailto", "tel"].contains(s)
    }

    /// The card's own glyph for a link: the X account gets the letter, never «xmark» (which reads as «close»).
    static func symbol(for link: DrCardLink) -> String? {
        if link.title == "X" || link.symbol == "xmark" { return nil }
        return link.symbol.isEmpty ? "link" : link.symbol
    }

    /// Only links the person can safely open (https, mailto, tel).
    var safeLinks: [DrCardLink] {
        links.filter { l in
            guard let u = URL(string: l.url), let s = u.scheme?.lowercased() else { return false }
            return ["https", "mailto", "tel"].contains(s)
        }
    }
}

// MARK: - Listening position (the page's own `audio:pos:` keys)

enum DrListening {
    /// Resume only when the person got somewhere (over 20 s) and the end is not close: the web's rule.
    static func resumePoint(position: Double, duration: Double) -> Double? {
        guard position > 20 else { return nil }
        if duration > 0, position > duration - 10 { return nil }
        return position
    }
}

// MARK: - One catalogue of the library (Shortcuts, Siri suggestions and Spotlight read it)

/// An article, a book, a paper or an episode, as the system sees it: a stable id («article:<slug>») that is the same on
/// every launch and every device, a public title and one line under it. Built from the reading the native screens
/// already use (the page's own snapshot, cached on the device); nothing private, nothing about the person.
struct DrLibraryItem: Hashable, Identifiable {
    enum Kind: String, CaseIterable { case article, book, paper, episode }
    var kind: Kind
    var slug: String
    var title: String
    var subtitle: String
    var id: String { kind.rawValue + ":" + slug }

    /// `article:<slug>` → (kind, slug); nil for anything else.
    static func parse(_ id: String) -> (kind: Kind, slug: String)? {
        guard let colon = id.firstIndex(of: ":"), let kind = Kind(rawValue: String(id[..<colon])) else { return nil }
        let slug = String(id[id.index(after: colon)...])
        guard slug.range(of: #"^[A-Za-z0-9_-]{1,200}$"#, options: .regularExpression) != nil else { return nil }
        return (kind, slug)
    }

    /// The SF Symbol of each kind (the same ones the screens use).
    static func symbol(_ kind: Kind) -> String {
        switch kind {
        case .article: return "doc.text"
        case .book: return "book.closed"
        case .paper: return "doc.text.magnifyingglass"
        case .episode: return "headphones"
        }
    }
}

enum DrCatalog {
    static func item(_ a: DrArticle) -> DrLibraryItem {
        DrLibraryItem(kind: .article, slug: a.s, title: a.t, subtitle: [a.c, a.dt].filter { !$0.isEmpty }.joined(separator: " · "))
    }
    static func item(_ b: DrBook) -> DrLibraryItem {
        DrLibraryItem(kind: .book, slug: b.s, title: b.t, subtitle: ["كتاب", b.y].filter { !$0.isEmpty }.joined(separator: " · "))
    }
    static func item(_ p: DrPaper) -> DrLibraryItem {
        DrLibraryItem(kind: .paper, slug: p.s, title: p.ar.isEmpty ? p.t : p.ar,
                      subtitle: ["بحث", p.y, p.j].filter { !$0.isEmpty }.joined(separator: " · "))
    }
    static func item(_ e: DrEpisode) -> DrLibraryItem {
        DrLibraryItem(kind: .episode, slug: e.s, title: e.q.isEmpty ? e.t : e.q,
                      subtitle: ["مجلس الفكرة", e.c, DrFormat.minutes(e.dur)].filter { !$0.isEmpty }.joined(separator: " · "))
    }

    /// Everything of the asked kinds: the newest articles first, then the books, then the papers, then the episodes.
    static func items(_ s: DrSnapshot, kinds: Set<DrLibraryItem.Kind> = [.article, .book, .paper]) -> [DrLibraryItem] {
        var out: [DrLibraryItem] = []
        if kinds.contains(.article) { out += s.articles.sorted { $0.d != $1.d ? $0.d > $1.d : $0.t < $1.t }.map(item) }
        if kinds.contains(.book) { out += s.books.map(item) }
        if kinds.contains(.paper) { out += s.papers.map(item) }
        if kinds.contains(.episode) { out += s.listen.sorted { $0.iso > $1.iso }.map(item) }
        return out
    }

    /// The items with these ids, in the order asked; an id the reading no longer holds is left out.
    static func lookup(_ ids: [String], in s: DrSnapshot) -> [DrLibraryItem] {
        var byID: [String: DrLibraryItem] = [:]
        let kinds = Set(ids.compactMap { DrLibraryItem.parse($0)?.kind })
        for i in items(s, kinds: kinds) where byID[i.id] == nil { byID[i.id] = i }
        return ids.compactMap { byID[$0] }
    }

    /// The site's own search rule (every word must match, Arabic-insensitive), over the same fields the screens search.
    static func search(_ query: String, in s: DrSnapshot, kinds: Set<DrLibraryItem.Kind> = [.article, .book, .paper], limit: Int = 40) -> [DrLibraryItem] {
        var out: [DrLibraryItem] = []
        if kinds.contains(.article) { out += DrFilter.articles(s.articles, query: query).sorted { $0.d > $1.d }.map(item) }
        if kinds.contains(.book) { out += DrFilter.books(s.books, query: query).map(item) }
        if kinds.contains(.paper) { out += DrFilter.papers(s.papers, query: query).map(item) }
        if kinds.contains(.episode) { out += DrFilter.episodes(s.listen, query: query).map(item) }
        return Array(out.prefix(max(0, limit)))
    }

    /// Spotlight's id for an item: «dr.article:<slug>», «dr.book:…», «dr.paper:…», «dr.episode:…» (the first three are the
    /// ids the app always used, so results already on the device keep opening).
    static func spotlightID(_ item: DrLibraryItem) -> String { "dr." + item.id }

    static func parseSpotlightID(_ raw: String) -> (kind: DrLibraryItem.Kind, slug: String)? {
        guard raw.hasPrefix("dr.") else { return nil }
        return DrLibraryItem.parse(String(raw.dropFirst(3)))
    }

    /// Words Spotlight also matches an item by (its kind in Arabic, its category, the author's name).
    static func keywords(_ item: DrLibraryItem) -> [String] {
        let kind: String
        switch item.kind {
        case .article: kind = "مقال"
        case .book: kind = "كتاب"
        case .paper: kind = "بحث"
        case .episode: kind = "استمع"
        }
        let category = item.subtitle.components(separatedBy: " · ").first ?? ""
        var out: [String] = []
        for w in [kind, category, "الفيلكاوي"] where !w.isEmpty && !out.contains(w) { out.append(w) }
        return out
    }

    /// The book or paper a page of the site is (`/publications/<slug>`, `/research/<slug>`), the inverse of `sitePath`;
    /// nil for any other page (the books list, a search, an article). A query or fragment does not change the answer.
    static func piece(atPath raw: String) -> (kind: DrLibraryItem.Kind, slug: String)? {
        var path = raw
        if let cut = path.firstIndex(where: { $0 == "?" || $0 == "#" }) { path = String(path[..<cut]) }
        if path.hasSuffix("/") { path.removeLast() }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].isEmpty else { return nil }
        let kind: DrLibraryItem.Kind
        switch parts[1] {
        case "publications": kind = .book
        case "research": kind = .paper
        default: return nil
        }
        let slug = String(parts[2]).removingPercentEncoding ?? String(parts[2])
        guard let parsed = DrLibraryItem.parse(kind.rawValue + ":" + slug) else { return nil }
        return (parsed.kind, parsed.slug)
    }

    /// The site's page for an item (episodes live on «استمع»).
    static func sitePath(_ item: DrLibraryItem) -> String {
        let enc = item.slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? item.slug
        switch item.kind {
        case .article: return "/articles/" + enc
        case .book: return "/publications/" + enc
        case .paper: return "/research/" + enc
        case .episode: return "/listen"
        }
    }
}

// MARK: - «إضاءات مختارة» (the articles page's featured trio, src/pages/Articles.tsx)

enum DrFeatured {
    static let labels = ["الأبرز", "من الأرشيف", "زاوية مختلفة"]

    /// FNV-1a over the UTF-8 bytes: a stable order for one period (the page uses its own stable hash; the rule is the same).
    static func hash(_ text: String) -> UInt32 {
        var h: UInt32 = 2_166_136_261
        for b in text.utf8 { h ^= UInt32(b); h = h &* 16_777_619 }
        return h
    }

    /// «2026-12-09-14-2»: the quarter hour in Kuwait, so the three change every fifteen minutes like the page's.
    static func period(_ now: Date) -> String {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Kuwait") ?? TimeZone(secondsFromGMT: 3 * 3600)!
        let p = c.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        return String(format: "%04d-%02d-%02d-%02d-%d", p.year ?? 0, p.month ?? 0, p.day ?? 0, p.hour ?? 0, (p.minute ?? 0) / 15)
    }

    /// Three articles of the filtered pool with an excerpt of 30 letters or more: one of the newest twenty, then one of
    /// another category and year, then a third likewise (falling back as the page does when the pool is narrow).
    static func pick(_ list: [DrArticle], category: String? = nil, year: String? = nil, now: Date = Date()) -> [DrArticle] {
        let pool = list.filter { (category == nil || $0.c == category) && (year == nil || $0.year == year) }
        let eligible = pool.filter { !$0.t.isEmpty && $0.e.trimmingCharacters(in: .whitespacesAndNewlines).count >= 30 }
        guard !eligible.isEmpty else { return [] }
        let p = period(now)
        func rank(_ items: [DrArticle], _ salt: String) -> [DrArticle] {
            items.sorted { hash("\(p):\(salt):\($0.s)") < hash("\(p):\(salt):\($1.s)") }
        }
        var chosen: [DrArticle] = []
        let dated = eligible.sorted { $0.d > $1.d }
        if let first = rank(Array(dated.prefix(20)), "recent").first { chosen.append(first) }
        for salt in ["card2", "card3"] {
            let rest = rank(eligible.filter { a in !chosen.contains { $0.s == a.s } }, salt)
            let otherCat = { (a: DrArticle) in !chosen.contains { $0.c == a.c } }
            let otherYear = { (a: DrArticle) in !chosen.contains { $0.year == a.year } }
            if let best = rest.first(where: { otherCat($0) && otherYear($0) }) ?? rest.first(where: otherCat) ?? rest.first(where: otherYear) ?? rest.first {
                chosen.append(best)
            }
        }
        return chosen
    }

    /// «…» around the first 150 letters of the excerpt, as the page quotes it.
    static func quote(_ excerpt: String) -> String {
        let e = excerpt.trimmingCharacters(in: .whitespacesAndNewlines)
        return "«" + String(e.prefix(150)) + (e.count > 150 ? "…" : "") + "»"
    }
}

// MARK: - The episode's own text and chapters (`/audio/<slug>.dialogue.json`, read by AudioPlayer.tsx)

/// What is said in an episode, line by line, with the chapters («محاور الحلقة») the editor marked. It is read, never spoken:
/// the recording is the only sound. Lines without times stay readable but cannot be jumped to.
struct DrTranscript: Equatable {
    struct Line: Equatable { var speaker: String; var text: String; var start: Double? }
    struct Chapter: Equatable { var index: Int; var title: String; var start: Double }
    var chapters: [Chapter]
    var lines: [Line]

    /// The text file that sits beside a recording: `…/x.dialogue.mp3?v=…` → `…/x.dialogue.json`, `…dialogue-kw.mp3` → `…dialogue-kw.json`.
    static func address(forAudio src: String) -> String? {
        let bare = src.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? src
        guard bare.hasSuffix(".dialogue.mp3") || bare.hasSuffix(".dialogue-kw.mp3") else { return nil }
        return String(bare.dropLast(4)) + ".json"
    }

    /// The lighter text the page falls back to (`/spoken/<slug>.json`), for the standard recording only.
    static func fallbackAddress(slug: String) -> String {
        "/spoken/" + (slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? slug) + ".json"
    }

    /// `{chapters:[{index,title,startSec}], utterances:[{speaker,text,startSec}]}`; nil when there are no lines.
    static func decode(_ data: Data) -> DrTranscript? {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let raw = o["utterances"] as? [[String: Any]] {
            let lines = raw.compactMap { u -> Line? in
                guard let text = u["text"] as? String, !text.isEmpty else { return nil }
                return Line(speaker: (u["speaker"] as? String) ?? "", text: text, start: (u["startSec"] as? NSNumber)?.doubleValue)
            }
            let chapters = ((o["chapters"] as? [[String: Any]]) ?? []).compactMap { c -> Chapter? in
                guard let title = c["title"] as? String, let start = (c["startSec"] as? NSNumber)?.doubleValue else { return nil }
                return Chapter(index: (c["index"] as? NSNumber)?.intValue ?? 0, title: title, start: start)
            }.sorted { $0.start < $1.start }
            return lines.isEmpty ? nil : DrTranscript(chapters: chapters, lines: lines)
        }
        // The lighter form: `{lines:[[startSec, speaker 0|1, text]]}` (1 is نورة, 0 is فهد, as the page reads it).
        if let rows = o["lines"] as? [[Any]] {
            let lines = rows.compactMap { r -> Line? in
                guard r.count >= 3, let start = (r[0] as? NSNumber)?.doubleValue, let text = r[2] as? String else { return nil }
                return Line(speaker: (r[1] as? NSNumber)?.intValue == 1 ? "نورة" : "فهد", text: text, start: start)
            }
            return lines.isEmpty ? nil : DrTranscript(chapters: [], lines: lines)
        }
        return nil
    }

    /// The line being heard at `seconds` (the last one that started), nil before the first or when there are no times.
    func activeLine(at seconds: Double) -> Int? {
        var found: Int?
        for (i, l) in lines.enumerated() { if let s = l.start, s <= seconds { found = i } }
        return found
    }

    /// The chapter being heard at `seconds`.
    func activeChapter(at seconds: Double) -> Int? {
        guard chapters.count > 1 else { return nil }
        return chapters.lastIndex { $0.start <= seconds }
    }
}

// MARK: - The card's «التالي»

enum DrEpisodeQueue {
    /// The recording after `slug` in the list the person sees on «استمع» (only the Kuwaiti recordings when that dialect is
    /// chosen), or nil at the end of it or when `slug` is not in it.
    static func next(after slug: String, in list: [DrEpisode], kuwaiti: Bool) -> DrEpisode? {
        let pool = DrFilter.episodes(list, query: "", category: nil, kuwaitiOnly: kuwaiti)
        guard let i = pool.firstIndex(where: { $0.s == slug }), i + 1 < pool.count else { return nil }
        return pool[i + 1]
    }
}

// MARK: - «استمع على» (src/components/PodcastPlatforms.tsx: only the platforms with a confirmed link)

enum DrPlatforms {
    static let all: [(name: String, url: String, symbol: String)] = [
        ("Apple Podcasts", "https://podcasts.apple.com/podcast/id6801329645", "mic"),
        ("Deezer", "https://www.deezer.com/show/1003473582", "chart.bar"),
    ]
}

// MARK: - The books in figures (src/lib/count-tiles.ts, what the books page counts)

struct DrBookStats: Equatable {
    var total: Int
    var pages: Int
    /// Books per year, oldest first.
    var years: [(year: String, count: Int)]
    static func == (l: DrBookStats, r: DrBookStats) -> Bool {
        l.total == r.total && l.pages == r.pages && l.years.map(\.year) == r.years.map(\.year) && l.years.map(\.count) == r.years.map(\.count)
    }

    init(_ books: [DrBook]) {
        total = books.count
        pages = books.compactMap { b in Int(DrText.normalize(b.pg).filter(\.isNumber)) }.reduce(0, +)
        var count: [String: Int] = [:]
        for b in books { if let y = b.y.range(of: #"(19|20)\d\d"#, options: .regularExpression) { count[String(b.y[y]), default: 0] += 1 } }
        years = count.keys.sorted().map { ($0, count[$0]!) }
    }

    /// The covers are landscape plates (1024 × 700), never portrait: the page boxes them at this ratio.
    static let coverAspect: Double = 1024.0 / 700.0
}

// MARK: - A book or paper asked for from outside, waiting for the reading

enum DrPendingRoute {
    enum Decision: Equatable { case open, wait, drop }
    /// Open it once the reading holds it; while only the cached (or a stale) reading is there, wait; once a fresh reading of
    /// the page has arrived without it, drop it, so a later refresh never jumps the person to a page they asked for long ago.
    static func decide(found: Bool, freshReading: Bool) -> Decision {
        found ? .open : (freshReading ? .drop : .wait)
    }
}

// MARK: - The Mac: a book's or a paper's site page over its shelf

/// On the Mac a book or a paper opens as the site's own page (table of contents, citations, previous/next), as on the
/// iPhone. «رجوع» first walks back through the links followed inside that page, and closes it once on the page it
/// opened with (or when the page has no history of its own).
enum DrShelfPage {
    enum Back: Equatable { case web, close }

    static func back(currentPath: String?, startPath: String, webCanGoBack: Bool) -> Back {
        guard webCanGoBack, let currentPath else { return .close }
        return trimmed(currentPath) == trimmed(startPath) ? .close : .web
    }

    private static func trimmed(_ path: String) -> String {
        let decoded = path.removingPercentEncoding ?? path
        return decoded.count > 1 && decoded.hasSuffix("/") ? String(decoded.dropLast()) : decoded
    }
}


// MARK: - iPhone Duo closed (the side tab rail)

/// The only gate for the rail's top capsule on web tabs: UIKit's own report (iOS 27.1+, `reservedRegions`), never a
/// guess from the window's shape (which misfires on iPad Split View, Stage Manager, the app on a Mac, the keyboard).
/// Duo closed = an active occlusion region (the system's clock/battery column) at the top trailing corner, and no hinge.
enum DuoClosedRail {
    /// Only the column-shaped occlusions may stand for Duo's clock column. A window (unlike the page's own view) also
    /// reports the status bar strip on a regular iPhone: {0, 0, 402, 54} in portrait and {820, 0, 54, 402} in one
    /// landscape, both touching the trailing edge at the top. Passed to isClosed as is, every iPhone looked like Duo
    /// closed. A side column is under half the width and under half the height (Duo's is 84 x 174 of 466 x 678).
    static func sideColumns(_ occlusions: [CGRect], in bounds: CGSize) -> [CGRect] {
        occlusions.filter { $0.size.width > 0 && $0.size.width < bounds.width / 2 && $0.size.height < bounds.height / 2 }
    }

    /// iPhone Duo's two screens are near square (466×678 closed, 669×951 open); no regular iPhone is.
    static func isDuoScreen(_ size: CGSize) -> Bool {
        let short = min(size.width, size.height), long = max(size.width, size.height)
        return short >= 400 && short <= 720 && long / short <= 1.62
    }

    static func isClosed(occlusions: [CGRect], divisions: [CGRect], bounds: CGSize) -> Bool {
        guard bounds.width > 0, bounds.height > 0, divisions.isEmpty else { return false }
        let trailing: CGFloat = bounds.width - 1
        let topBand: CGFloat = bounds.height * 0.25
        return occlusions.contains { (r: CGRect) -> Bool in
            guard r.size.width > 0, r.size.height > 0 else { return false }
            return r.origin.x + r.size.width >= trailing && r.origin.y < topBand
        }
    }

    /// The bar above a web tab is shown only on Duo closed AND when at least one rail button is drawn:
    /// an empty bar would be a blank band above the page.
    static func showsBar(closed: Bool, search: Bool, guide: Bool = false, alerts: Bool) -> Bool {
        closed && (search || guide || alerts)
    }

    /// With the bar shown, the web tab's page starts below it (a visible bar takes the touches across its frame,
    /// so nothing tappable may sit under it); without the bar the page runs under the top edge as always.
    static func ignoresTopSafeArea(bar: Bool) -> Bool { !bar }

    /// Where the single web view is shown. Only a top-level web tab starts its page below the rail bar; «المزيد»
    /// pages and a native screen's web layer still run under a titled bar, so their page keeps its own inset.
    enum Place: Equatable { case webTab, more, nativeScreen, split, elsewhere }

    /// The page drops its own top inset (data-duo-rail) only in a web tab whose rail bar is shown.
    static func marksPage(bar: Bool, place: Place) -> Bool { bar && place == .webTab }

    /// The page is told so it drops its own top inset (no double gap). Allow-listed: one fixed attribute, value
    /// "1" or removed, mirrored in sessionStorage so a reload re-applies it at document start (documentStartScript)
    /// before the first paint; nothing from outside reaches either script.
    static let railAttribute = "data-duo-rail"
    static func attributeScript(mark: Bool) -> String {
        mark ? "document.documentElement.setAttribute('data-duo-rail','1');try{sessionStorage.setItem('duo-rail','1')}catch(e){}"
             : "document.documentElement.removeAttribute('data-duo-rail');try{sessionStorage.removeItem('duo-rail')}catch(e){}"
    }
    static let documentStartScript =
        "try{if(sessionStorage.getItem('duo-rail')==='1')document.documentElement.setAttribute('data-duo-rail','1')}catch(e){}"

    // MARK: One search control per screen

    /// The page drops its own top-bar search (html[data-native-search]) only where a native search control already
    /// sits on the same screen: the rail capsule over a web tab (Duo closed), the navigation bar over a web page under
    /// «المزيد» (ShellRailButtons), or the split view's sidebar while it is shown (its «بحث» row or search button).
    /// `search`: that native control is drawn at all. Native screens keep the page's own search.
    static func pageDropsSearch(search: Bool, bar: Bool, place: Place, sidebarShown: Bool) -> Bool {
        guard search else { return false }
        switch place {
        case .webTab: return bar
        case .more: return true
        case .split: return true   // the sidebar while shown, the detail's title bar while it is away
        case .nativeScreen, .elsewhere: return false
        }
    }

    /// Same allow-listed shape as the rail mark: one fixed attribute, "1" or removed, mirrored for a reload.
    static let searchAttribute = "data-native-search"
    static func searchAttributeScript(mark: Bool) -> String {
        mark ? "document.documentElement.setAttribute('data-native-search','1');try{sessionStorage.setItem('native-search','1')}catch(e){}"
             : "document.documentElement.removeAttribute('data-native-search');try{sessionStorage.removeItem('native-search')}catch(e){}"
    }
    static let searchStartScript =
        "try{if(sessionStorage.getItem('native-search')==='1')document.documentElement.setAttribute('data-native-search','1')}catch(e){}"

    /// The search page is already one of the destinations (a «بحث» row in «المزيد» / the sidebar): the shell then adds
    /// no second «بحث سريع» row or sidebar search button that opens the same page.
    static func listsSearch(_ destinationIDs: [String]) -> Bool {
        destinationIDs.contains { $0 == "/search" }
    }
}
