import XCTest
@testable import DrLogic
@testable import DrShared

/// Shortcuts/Spotlight catalogue, the widget's «مقال آخر» step, and the Handoff note (apple features, Dec 2026).
final class DrFeaturesTests: XCTestCase {
    private let base = URL(string: "https://dr-alfailakawi.com")!

    private var snapshot: DrSnapshot {
        DrSnapshot(articles: [DrArticle(s: "old-one", t: "مقال قديم", d: "2020-01-01", dt: "1 يناير 2020", c: "التعليم"),
                              DrArticle(s: "new-one", t: "النجاح الذي لا يفرح صاحبه", d: "2026-04-17", dt: "17 أبريل 2026", c: "التعليم", e: "مقتطف")],
                   books: [DrBook(s: "book-1", t: "كتاب الفكرة", y: "2019")],
                   papers: [DrPaper(s: "paper-1", t: "An English Title", ar: "عنوان عربي", y: "2021", j: "مجلة")],
                   listen: [DrEpisode(s: "ep-1", t: "حلقة", c: "تربية", iso: "2025-01-01", q: "ما الامتحان؟", dur: 240)])
    }

    // MARK: Catalogue

    func testStableIDsRoundTrip() {
        let items = DrCatalog.items(snapshot, kinds: Set(DrLibraryItem.Kind.allCases))
        XCTAssertEqual(items.map(\.id), ["article:new-one", "article:old-one", "book:book-1", "paper:paper-1", "episode:ep-1"])
        for i in items {
            XCTAssertEqual(DrLibraryItem.parse(i.id)?.kind, i.kind)
            XCTAssertEqual(DrLibraryItem.parse(i.id)?.slug, i.slug)
        }
    }

    func testParseRefusesForeignOrUnsafeIDs() {
        for bad in ["", "article", "article:", "video:x", "article:../etc", "article:a b", "article:a/b", ":x"] {
            XCTAssertNil(DrLibraryItem.parse(bad), bad)
        }
    }

    func testLookupKeepsOrderAndDropsMissing() {
        let found = DrCatalog.lookup(["paper:paper-1", "article:gone", "article:old-one"], in: snapshot)
        XCTAssertEqual(found.map(\.id), ["paper:paper-1", "article:old-one"])
    }

    func testMappingUsesArabicTitleAndQuestion() {
        let items = DrCatalog.items(snapshot, kinds: [.paper, .episode])
        XCTAssertEqual(items.first?.title, "عنوان عربي")
        XCTAssertEqual(items.first?.subtitle, "بحث · 2021 · مجلة")
        XCTAssertEqual(items.last?.title, "ما الامتحان؟")
        XCTAssertEqual(items.last?.subtitle, "مجلس الفكرة · تربية · 4 د")
    }

    func testSearchIsArabicInsensitiveAndScoped() {
        XCTAssertEqual(DrCatalog.search("النجاح", in: snapshot).map(\.id), ["article:new-one"])
        XCTAssertEqual(DrCatalog.search("الفكره", in: snapshot).map(\.id), ["book:book-1"])
        XCTAssertEqual(DrCatalog.search("الامتحان", in: snapshot).map(\.id), [])            // episodes are not in the default kinds
        XCTAssertEqual(DrCatalog.search("الامتحان", in: snapshot, kinds: [.episode]).map(\.id), ["episode:ep-1"])
        XCTAssertEqual(DrCatalog.search("", in: snapshot, limit: 2).count, 2)
    }

    func testSpotlightIDsKeepTheOldPrefixes() {
        let article = DrCatalog.items(snapshot, kinds: [.article]).first!
        XCTAssertEqual(DrCatalog.spotlightID(article), "dr.article:new-one")
        XCTAssertEqual(DrCatalog.parseSpotlightID("dr.book:book-1")?.kind, .book)
        XCTAssertEqual(DrCatalog.parseSpotlightID("dr.episode:ep-1")?.slug, "ep-1")
        XCTAssertNil(DrCatalog.parseSpotlightID("shell:/articles"))
        XCTAssertNil(DrCatalog.parseSpotlightID("dr.article:a/b"))
        XCTAssertEqual(DrCatalog.keywords(article), ["مقال", "التعليم", "الفيلكاوي"])
    }

    func testSitePaths() {
        let items = DrCatalog.items(snapshot, kinds: Set(DrLibraryItem.Kind.allCases))
        XCTAssertEqual(items.map(DrCatalog.sitePath), ["/articles/new-one", "/articles/old-one", "/publications/book-1", "/research/paper-1", "/listen"])
    }

    // MARK: Widget «مقال آخر»

    func testWidgetStepMovesOnAndResetsNextDay() {
        let b = DrBriefing(updatedAt: Date(), pool: (0..<3).map { .init(id: "a\($0)", title: "t\($0)", category: "", date: "") }, episodeCount: 0)
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        let today = b.featured(now: now)
        var stored = DrWidgetBrowse.next(nil, count: 3, now: now)
        XCTAssertEqual(DrWidgetBrowse.step(stored, now: now), 1)
        XCTAssertNotEqual(b.featured(now: now, step: 1)?.id, today?.id)
        stored = DrWidgetBrowse.next(stored, count: 3, now: now)
        stored = DrWidgetBrowse.next(stored, count: 3, now: now)
        XCTAssertEqual(stored.step, 0)                                   // wraps round the pool
        XCTAssertEqual(b.featured(now: now, step: stored.step)?.id, today?.id)
        let tomorrow = DrBriefing.nextMidnight(after: now).addingTimeInterval(1)
        XCTAssertEqual(DrWidgetBrowse.step(DrWidgetBrowse(day: DrBriefing.dayNumber(now), step: 2), now: tomorrow), 0)
        XCTAssertEqual(DrWidgetBrowse.next(nil, count: 0, now: now).step, 0)
        XCTAssertEqual(b.featured(now: now, step: -1)?.id, b.featured(now: now, step: 2)?.id)
    }

    // MARK: Handoff

    func testHandoffRoundTrip() {
        let e = DrReadingEntry(kind: .book, slug: "book-1", title: "كتاب الفكرة", position: 47, total: 210, at: Date())
        let info = DrHandoff.userInfo(e, document: true)
        let r = DrHandoff.reading(userInfo: info, url: URL(string: "https://dr-alfailakawi.com/publications/book-1"), base: base)
        XCTAssertEqual(r?.entry.kind, .book)
        XCTAssertEqual(r?.entry.position, 47)
        XCTAssertEqual(r?.entry.total, 210)
        XCTAssertEqual(r?.document, true)
        XCTAssertEqual(DrHandoff.whereLine(r!.entry), "الصفحة 48 من 210")
        let www = DrHandoff.reading(userInfo: info, url: URL(string: "https://www.dr-alfailakawi.com/publications/book-1"), base: base)
        XCTAssertNotNil(www)
    }

    func testHandoffNoteMustMatchItsAddress() {
        let e = DrReadingEntry(kind: .paper, slug: "paper-1", title: "x", position: 2, total: 10, at: Date())
        let info = DrHandoff.userInfo(e, document: false)
        for bad in ["https://dr-alfailakawi.com/research/other",          // another piece
                    "https://dr-alfailakawi.com/articles/paper-1",         // another shelf
                    "https://evil.example/research/paper-1",               // another host
                    "http://dr-alfailakawi.com/research/paper-1",          // not https
                    "https://dr-alfailakawi.com/research/paper-1?x=1"] {   // a query
            XCTAssertNil(DrHandoff.reading(userInfo: info, url: URL(string: bad), base: base), bad)
        }
        XCTAssertNil(DrHandoff.reading(userInfo: nil, url: URL(string: "https://dr-alfailakawi.com/research/paper-1"), base: base))
    }

    func testHandoffRefusesOutOfRangeAndBadVersion() {
        let url = URL(string: "https://dr-alfailakawi.com/articles/new-one")
        var info: [String: Any] = [DrHandoff.Key.version: 1, DrHandoff.Key.kind: "article", DrHandoff.Key.slug: "new-one", DrHandoff.Key.position: 12, DrHandoff.Key.total: 5]
        XCTAssertNil(DrHandoff.reading(userInfo: info, url: url, base: base))      // past the end
        info[DrHandoff.Key.position] = -1
        XCTAssertNil(DrHandoff.reading(userInfo: info, url: url, base: base))
        info[DrHandoff.Key.position] = 3; info[DrHandoff.Key.version] = 2
        XCTAssertNil(DrHandoff.reading(userInfo: info, url: url, base: base))
        info[DrHandoff.Key.version] = 1; info[DrHandoff.Key.kind] = "video"
        XCTAssertNil(DrHandoff.reading(userInfo: info, url: url, base: base))
        info[DrHandoff.Key.kind] = "article"
        let ok = DrHandoff.reading(userInfo: info, url: url, base: base)
        XCTAssertEqual(ok?.entry.position, 3)
        XCTAssertEqual(ok?.document, false)
        XCTAssertEqual(DrHandoff.whereLine(ok!.entry), "الفقرة 4 من 5")
        XCTAssertNil(DrHandoff.whereLine(DrReadingEntry(kind: .article, slug: "a", title: "", position: 0, total: 5, at: Date())))
    }

    func testHandoffSitePathsAndClamping() {
        XCTAssertEqual(DrHandoff.sitePath(kind: .paper, slug: "p-1"), "/research/p-1")
        XCTAssertNil(DrHandoff.sitePath(kind: .article, slug: "../x"))
        let long = DrReadingEntry(kind: .article, slug: "a", title: String(repeating: "ب", count: 500), position: 1, total: 2, at: Date())
        XCTAssertEqual((DrHandoff.userInfo(long, document: false)[DrHandoff.Key.title] as? String)?.count, DrHandoff.titleLimit)
    }
}
