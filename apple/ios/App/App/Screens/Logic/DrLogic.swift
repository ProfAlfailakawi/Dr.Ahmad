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
    var id: String { s }
    init(s: String, t: String, ar: String = "", y: String = "", meta: String = "", j: String = "", abs: String = "", co: String = "", pdf: String = "", url: String = "") {
        self.s = s; self.t = t; self.ar = ar; self.y = y; self.meta = meta; self.j = j; self.abs = abs; self.co = co; self.pdf = pdf; self.url = url
    }
    init(from decoder: Decoder) throws {
        let k = try decoder.container(keyedBy: Keys.self)
        func str(_ key: Keys) -> String { (try? k.decode(String.self, forKey: key)) ?? "" }
        s = try k.decode(String.self, forKey: .s); t = try k.decode(String.self, forKey: .t)
        ar = str(.ar); y = str(.y); meta = str(.meta); j = str(.j); abs = str(.abs); co = str(.co); pdf = str(.pdf); url = str(.url)
    }
    private enum Keys: String, CodingKey { case s, t, ar, y, meta, j, abs, co, pdf, url }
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

    init(v: Int = 1, at: Double = 0, articles: [DrArticle] = [], books: [DrBook] = [], papers: [DrPaper] = [], listen: [DrEpisode] = []) {
        self.v = v; self.at = at; self.articles = articles; self.books = books; self.papers = papers; self.listen = listen
    }
    init(from decoder: Decoder) throws {
        let k = try decoder.container(keyedBy: Keys.self)
        v = (try? k.decode(Int.self, forKey: .v)) ?? 1
        at = (try? k.decode(Double.self, forKey: .at)) ?? 0
        articles = (try? k.decode([DrArticle].self, forKey: .articles)) ?? []
        books = (try? k.decode([DrBook].self, forKey: .books)) ?? []
        papers = (try? k.decode([DrPaper].self, forKey: .papers)) ?? []
        listen = (try? k.decode([DrEpisode].self, forKey: .listen)) ?? []
    }
    private enum Keys: String, CodingKey { case v, at, articles, books, papers, listen }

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

    static func papers(_ list: [DrPaper], query: String, year: String? = nil) -> [DrPaper] {
        let t = DrText.tokens(query)
        return list.filter { p in
            (year == nil || p.y == year) && DrText.matches([p.t, p.ar, p.meta, p.j, p.co].joined(separator: " "), tokens: t)
        }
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

struct DrCard: Codable, Equatable {
    var name: String
    var role: String
    var links: [DrCardLink]
    init(from decoder: Decoder) throws {
        let k = try decoder.container(keyedBy: Keys.self)
        name = (try? k.decode(String.self, forKey: .name)) ?? ""
        role = (try? k.decode(String.self, forKey: .role)) ?? ""
        links = (try? k.decode([DrCardLink].self, forKey: .links)) ?? []
    }
    private enum Keys: String, CodingKey { case name, role, links }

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
