import XCTest
@testable import DrLogic
@testable import DrShared

final class DrShareTests: XCTestCase {
    private let snap = DrSnapshot(
        articles: [
            DrArticle(s: "ai-classroom", t: "الذكاء الاصطناعي في الصف", d: "2026-03-01", c: "التعليم", e: "حين يدخل الذكاء الاصطناعي إلى الصف يتغير دور المعلم"),
            DrArticle(s: "exam-goal", t: "حين يصبح الامتحان هو الهدف", d: "2026-04-10", c: "التعليم", e: "الامتحان أداة لا غاية"),
        ],
        books: [DrBook(s: "encyclopedia", t: "موسوعة تكنولوجيا التعليم", y: "2020", desc: String(repeating: "و", count: 500))],
        papers: [DrPaper(s: "mobile-learning", t: "Mobile learning", ar: "التعلم المتنقل", y: "2019", j: "مجلة")])

    // MARK: Classify

    func testSiteLinksArePieces() {
        let a = URL(string: "https://dr-alfailakawi.com/articles/ai-classroom")!
        XCTAssertEqual(DrShareLogic.classify(text: nil, url: a), .piece(kind: .article, slug: "ai-classroom", url: a))
        let b = URL(string: "https://www.dr-alfailakawi.com/publications/encyclopedia/")!
        XCTAssertEqual(DrShareLogic.classify(text: "", url: b), .piece(kind: .book, slug: "encyclopedia", url: b))
        let p = URL(string: "https://dr-alfailakawi.web.app/research/mobile-learning?x=1#y")!
        XCTAssertEqual(DrShareLogic.classify(text: nil, url: p), .piece(kind: .paper, slug: "mobile-learning", url: p))
    }

    func testLinkInsideTextIsFound() {
        let input = DrShareLogic.classify(text: "اقرأ هذا: https://dr-alfailakawi.com/articles/exam-goal.", url: nil)
        XCTAssertEqual(input, .piece(kind: .article, slug: "exam-goal", url: URL(string: "https://dr-alfailakawi.com/articles/exam-goal")!))
    }

    func testOtherLinksAndPagesAreText() {
        XCTAssertNil(DrShareLogic.piece(URL(string: "https://evil.com/articles/x")!))
        XCTAssertNil(DrShareLogic.piece(URL(string: "http://dr-alfailakawi.com/articles/x")!))
        XCTAssertNil(DrShareLogic.piece(URL(string: "https://dr-alfailakawi.com/articles")!))
        XCTAssertNil(DrShareLogic.piece(URL(string: "https://dr-alfailakawi.com/articles/a/b")!))
        XCTAssertNil(DrShareLogic.piece(URL(string: "https://u:p@dr-alfailakawi.com/articles/x")!))
        XCTAssertNil(DrShareLogic.piece(URL(string: "https://dr-alfailakawi.com/articles/bad%20slug")!))
        XCTAssertEqual(DrShareLogic.classify(text: "  الذكاء   الاصطناعي  ", url: nil), .text("الذكاء الاصطناعي"))
        XCTAssertEqual(DrShareLogic.classify(text: nil, url: URL(string: "https://example.com/post")!), .text("https://example.com/post"))
        XCTAssertNil(DrShareLogic.classify(text: "   ", url: nil))
    }

    // MARK: Search

    func testSearchQueryKeepsMeaningfulWords() {
        XCTAssertEqual(DrShareLogic.searchQuery(from: "في «الذكاء» الاصطناعي، من الصف https://x.com/a"), "الذكاء الاصطناعي الصف")
        XCTAssertEqual(DrShareLogic.searchQuery(from: "واحد اثنان ثلاثة اربعة خمسة ستة"), "واحد اثنان ثلاثة اربعة خمسة")
    }

    func testSearchExactThenPartial() {
        XCTAssertEqual(DrShareLogic.search("الذكاء الصف", in: snap).map(\.id), ["article:ai-classroom"])
        // No piece has every word: the one with most of them comes back.
        XCTAssertEqual(DrShareLogic.search("الذكاء الاصطناعي المعلم كوكب", in: snap).map(\.id), ["article:ai-classroom"])
        XCTAssertTrue(DrShareLogic.search("كوكب مريخ", in: snap).isEmpty)
        XCTAssertEqual(DrShareLogic.search("المتنقل", in: snap).map(\.id), ["paper:mobile-learning"])
    }

    func testIndexRoundTripIsSlim() throws {
        let data = try XCTUnwrap(DrShareLogic.encodeIndex(snap))
        let back = try XCTUnwrap(DrShareLogic.decodeIndex(data))
        XCTAssertEqual(back.articles.map(\.s), ["exam-goal", "ai-classroom"])  // newest first
        XCTAssertEqual(back.books.first?.desc.count, DrShareLogic.excerptLimit)
        XCTAssertTrue(back.listen.isEmpty)
        XCTAssertNil(DrShareLogic.decodeIndex(Data("nope".utf8)))
        XCTAssertNil(DrShareLogic.decodeIndex(nil))
    }

    func testIndexIsCappedNewestFirst() throws {
        let many = DrSnapshot(articles: (0..<3000).map { DrArticle(s: "a\($0)", t: "عنوان \($0)", d: String(format: "2026-01-%04d", $0), e: String(repeating: "ك", count: 300)) },
                              books: [DrBook(s: "b", t: "كتاب")])
        let data = try XCTUnwrap(DrShareLogic.encodeIndex(many))
        XCTAssertLessThanOrEqual(data.count, DrShareLogic.indexMaxBytes)
        let back = try XCTUnwrap(DrShareLogic.decodeIndex(data))
        XCTAssertLessThanOrEqual(back.articles.count + back.books.count + back.papers.count, DrShareLogic.indexMaxItems)
        XCTAssertEqual(back.books.map(\.s), ["b"])
        XCTAssertEqual(back.articles.first?.s, "a2999")
        let small = try XCTUnwrap(DrShareLogic.decodeIndex(DrShareLogic.encodeIndex(many, maxItems: 10)))
        XCTAssertEqual(small.articles.count + small.books.count, 10)
        XCTAssertNil(DrShareLogic.encodeIndex(many, maxBytes: 10))
    }

    func testDropsMergeInSaveOrder() throws {
        let one = DrLaterItem(kind: "article", slug: "x", title: "س", at: 5)
        XCTAssertEqual(DrLater.decodeItem(try JSONEncoder().encode(one)), one)
        XCTAssertNil(DrLater.decodeItem(Data(#"{"kind":"episode","slug":"e","title":"","at":0}"#.utf8)))
        XCTAssertNil(DrLater.decodeItem(Data("x".utf8)))
        let list = [DrLaterItem(kind: "book", slug: "b", title: "", at: 1)]
        let merged = DrLater.merge([DrLaterItem(kind: "paper", slug: "p", title: "", at: 9), one], into: list)
        XCTAssertEqual(merged.map(\.id), ["paper:p", "article:x", "book:b"])
    }

    // MARK: Contact

    func testContactMessageAndPrefill() {
        let url = URL(string: "https://example.com/p")!
        XCTAssertEqual(DrShareLogic.contactMessage(text: "فكرة  جميلة", url: url), "«فكرة جميلة»\nhttps://example.com/p")
        XCTAssertEqual(DrShareLogic.contactMessage(text: "", url: url), "https://example.com/p")
        XCTAssertEqual(DrShareLogic.prefill(draft: "", with: "جديد"), "جديد")
        XCTAssertEqual(DrShareLogic.prefill(draft: "مسودة", with: "جديد"), "مسودة\n\nجديد")
        XCTAssertEqual(DrShareLogic.prefill(draft: "مسودة\n\nجديد", with: "جديد"), "مسودة\n\nجديد")
        XCTAssertEqual(DrShareLogic.contactMessage(text: String(repeating: "ا", count: 5000), url: nil).count, DrShareLogic.textLimit)
    }

    // MARK: Read later

    func testLaterListAddsMovesAndCaps() {
        var list: [DrLaterItem] = []
        list = DrLater.add(DrLaterItem(kind: "article", slug: "a", title: " أ ", at: 1), to: list)
        list = DrLater.add(DrLaterItem(kind: "book", slug: "b", title: "ب", at: 2), to: list)
        list = DrLater.add(DrLaterItem(kind: "article", slug: "a", title: "أ", at: 3), to: list)
        XCTAssertEqual(list.map(\.id), ["article:a", "book:b"])
        XCTAssertEqual(list.first?.title, "أ")
        XCTAssertEqual(DrLater.add(DrLaterItem(kind: "episode", slug: "e", title: "", at: 0), to: list), list)
        XCTAssertEqual(DrLater.add(DrLaterItem(kind: "article", slug: "../x", title: "", at: 0), to: list), list)
        for i in 0..<100 { list = DrLater.add(DrLaterItem(kind: "paper", slug: "p\(i)", title: "", at: Double(i)), to: list) }
        XCTAssertEqual(list.count, DrLater.limit)
        XCTAssertEqual(DrLater.decode(DrLater.encode(list)), list)
        XCTAssertEqual(DrLater.remove(id: "paper:p99", from: list).count, DrLater.limit - 1)
        let bad = Data(#"[{"kind":"episode","slug":"x","title":"","at":0},{"kind":"book","slug":"ok","title":"","at":0}]"#.utf8)
        XCTAssertEqual(DrLater.decode(bad).map(\.id), ["book:ok"])
    }

    func testLaterTitlesAndActions() {
        XCTAssertEqual(DrLater.title(of: DrLaterItem(kind: "article", slug: "exam-goal", title: "قديم", at: 0), in: snap), "حين يصبح الامتحان هو الهدف")
        XCTAssertEqual(DrLater.title(of: DrLaterItem(kind: "article", slug: "gone", title: "", at: 0), in: snap), "بلا عنوان")
        XCTAssertEqual(DrLater.actionTitle(progress: 0.4), "أكمل القراءة")
        XCTAssertEqual(DrLater.actionTitle(progress: 0), "اقرأ")
        XCTAssertEqual(DrLater.actionTitle(progress: 0.99), "اقرأ")
        XCTAssertEqual(DrLater.resumePath(slug: "exam-goal"), "/articles/exam-goal?resume=1")
    }

    // MARK: Links

    func testNewLinksRoundTrip() {
        XCTAssertEqual(DrShared.link(from: DrShared.url(piece: "book", slug: "encyclopedia")), .book("encyclopedia"))
        XCTAssertEqual(DrShared.link(from: DrShared.url(piece: "paper", slug: "mobile-learning")), .paper("mobile-learning"))
        XCTAssertEqual(DrShared.link(from: DrShared.url(piece: "article", slug: "a1")), .article("a1"))
        XCTAssertEqual(DrShared.link(from: DrShared.url(contact: "«نص» & ? = +\nسطر")), .contact("«نص» & ? = +\nسطر"))
        XCTAssertEqual(DrShared.link(from: DrShared.url(search: "الذكاء الاصطناعي")), .search("الذكاء الاصطناعي"))
        XCTAssertEqual(DrShared.link(from: DrShared.laterURL), .later)
        XCTAssertNil(DrShared.link(from: URL(string: "drahmad://contact?m=%20")!))
        XCTAssertNil(DrShared.link(from: URL(string: "drahmad://book/")!))
        XCTAssertNil(DrShared.link(from: URL(string: "other://later")!))
        let long = String(repeating: "ب", count: 4000)
        if case .contact(let m)? = DrShared.link(from: DrShared.url(contact: long)) { XCTAssertEqual(m.count, DrShared.textLimit) } else { XCTFail() }
    }
}
