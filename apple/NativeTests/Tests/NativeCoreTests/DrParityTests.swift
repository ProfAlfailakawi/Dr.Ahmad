import XCTest
@testable import DrLogic

/// Hybrid parity (Dec 2026): what the native screens now restore from the web pages.
final class DrParityTests: XCTestCase {

    func testCategoryLabelMatchesTheSite() {
        XCTAssertEqual(DrFilter.categoryLabel("مجتمع"), "المجتمع")
        XCTAssertEqual(DrFilter.categoryLabel("تقنية"), "تكنولوجيا")
        XCTAssertEqual(DrFilter.categoryLabel("التقنية والتعليم"), "التكنولوجيا والتعليم")
        XCTAssertEqual(DrFilter.categoryLabel("التعليم"), "التعليم")
        XCTAssertEqual(DrFilter.categoryLabel(""), "")
    }

    func testErasSplitAtTheWidestGap() {
        let eps = [DrEpisode(s: "a", t: "a", iso: "2026-01-01"), DrEpisode(s: "b", t: "b", iso: "2025-03-01"),
                   DrEpisode(s: "c", t: "c", iso: "2016-01-01"), DrEpisode(s: "d", t: "d", iso: "2015-01-01")]
        let eras = DrFilter.eras(eps)
        XCTAssertEqual(eras.map(\.label), ["2025–2026", "2015–2016"])
        XCTAssertEqual(eras.map { $0.items.map(\.s) }, [["a", "b"], ["c", "d"]])
        // No gap of three years: one unnamed group.
        let close = [DrEpisode(s: "a", t: "a", iso: "2026-01-01"), DrEpisode(s: "b", t: "b", iso: "2025-01-01")]
        XCTAssertEqual(DrFilter.eras(close).map(\.label), [""])
    }

    func testFeaturedTrioIsDistinctAndStableForAPeriod() {
        let long = String(repeating: "كلمة ", count: 10)
        let list = (0..<12).map { i in
            DrArticle(s: "a\(i)", t: "عنوان \(i)", d: "20\(10 + i)-01-01", c: ["التعليم", "مجتمع", "تقنية"][i % 3], e: long)
        } + [DrArticle(s: "short", t: "قصير", d: "2026-01-01", c: "هوية", e: "قصير")]
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let picked = DrFeatured.pick(list, now: now)
        XCTAssertEqual(picked.count, 3)
        XCTAssertEqual(Set(picked.map(\.s)).count, 3)
        XCTAssertEqual(Set(picked.map(\.c)).count, 3, "three different categories when the pool allows")
        XCTAssertFalse(picked.contains { $0.s == "short" }, "an excerpt under 30 letters is never featured")
        XCTAssertEqual(DrFeatured.pick(list, now: now).map(\.s), picked.map(\.s))
        XCTAssertEqual(DrFeatured.pick(list, category: "مجتمع", now: now).allSatisfy { $0.c == "مجتمع" }, true)
        XCTAssertTrue(DrFeatured.pick([], now: now).isEmpty)
        XCTAssertEqual(DrFeatured.quote("قصير"), "«قصير»")
        XCTAssertTrue(DrFeatured.quote(String(repeating: "ا", count: 200)).hasSuffix("…»"))
    }

    func testTranscriptAddressAndDecode() {
        XCTAssertEqual(DrTranscript.address(forAudio: "/audio/x.dialogue.mp3?v=abc"), "/audio/x.dialogue.json")
        XCTAssertEqual(DrTranscript.address(forAudio: "https://cdn.example/audio/x.dialogue-kw.mp3"), "https://cdn.example/audio/x.dialogue-kw.json")
        XCTAssertNil(DrTranscript.address(forAudio: "/audio/x.mp3"))
        let json = #"{"chapters":[{"index":2,"title":"ثانياً","startSec":30,"endSec":60},{"index":1,"title":"أولاً","startSec":0,"endSec":30}],"utterances":[{"speaker":"فهد","text":"مرحباً","startSec":0},{"speaker":"نورة","text":"أهلاً","startSec":12.5},{"text":""}]}"#
        let t = DrTranscript.decode(Data(json.utf8))
        XCTAssertEqual(t?.lines.count, 2)
        XCTAssertEqual(t?.chapters.map(\.title), ["أولاً", "ثانياً"])
        XCTAssertNil(t?.activeLine(at: -1))
        XCTAssertEqual(t?.activeLine(at: 13), 1)
        XCTAssertEqual(t?.activeChapter(at: 45), 1)
        let spoken = #"{"lines":[[0,1,"سطر"],[5,0,"آخر"]]}"#
        XCTAssertEqual(DrTranscript.decode(Data(spoken.utf8))?.lines.map(\.speaker), ["نورة", "فهد"])
        XCTAssertNil(DrTranscript.decode(Data("{}".utf8)))
    }

    func testPapersFilterByStudyTypeAndCountYears() {
        let ps = [DrPaper(s: "1", t: "A", y: "2021", st: "دراسة تجريبية"), DrPaper(s: "2", t: "B", y: "2021", st: "دراسة وصفية"), DrPaper(s: "3", t: "C", y: "2019")]
        XCTAssertEqual(DrFilter.papers(ps, query: "", type: "دراسة وصفية").map(\.s), ["2"])
        XCTAssertEqual(DrFilter.studyTypes(ps), ["دراسة تجريبية", "دراسة وصفية"])
        XCTAssertEqual(DrFilter.yearCounts(ps), ["2021": 2, "2019": 1])
    }

    func testSnapshotReadsNewFieldsAndToleratesOldPages() throws {
        let new = #"{"v":1,"at":0,"articles":[{"s":"a","t":"t"}],"books":[],"papers":[{"s":"p","t":"P","st":"دراسة"}],"listen":[],"doc":{"t":"Thesis","u":"UNC","n":"note"},"ac":[{"label":"ORCID","url":"https://orcid.org/x"},{"label":"Bad","url":"javascript:alert(1)"}]}"#
        let s = try XCTUnwrap(DrSnapshot.decode(new))
        XCTAssertEqual(s.papers.first?.st, "دراسة")
        XCTAssertEqual(s.doc?.u, "UNC")
        XCTAssertEqual(s.ac.map(\.label), ["ORCID"])
        let old = #"{"v":1,"at":0,"articles":[{"s":"a","t":"t"}],"books":[],"papers":[{"s":"p","t":"P"}],"listen":[]}"#
        let o = try XCTUnwrap(DrSnapshot.decode(old))
        XCTAssertEqual(o.papers.first?.st, "")
        XCTAssertNil(o.doc)
        XCTAssertTrue(o.ac.isEmpty)
    }

    func testCardDecodesBookingAndCVSafely() throws {
        let json = #"{"name":"د","role":"r","links":[{"title":"X","symbol":"xmark","url":"https://x.com/a"},{"title":"YouTube","symbol":"play.rectangle","url":"https://youtube.com"}],"booking":{"title":"احجز لقاءً","url":"https://dr-alfailakawi.com/contact#booking-form"},"cv":{"title":"السيرة الذاتية","url":"javascript:x"}}"#
        let c = try JSONDecoder().decode(DrCard.self, from: Data(json.utf8))
        XCTAssertEqual(c.booking?.title, "احجز لقاءً")
        XCTAssertNil(c.cv, "an unsafe address is dropped")
        XCTAssertNil(DrCard.symbol(for: c.links[0]), "X shows its letter, not a close glyph")
        XCTAssertEqual(DrCard.symbol(for: c.links[1]), "play.rectangle")
    }

    func testContactLimitsAndAttachments() {
        XCTAssertEqual(DrContact.clamp(String(repeating: "a", count: 90), DrContact.nameLimit).count, 80)
        XCTAssertEqual(DrContact.clamp("short", DrContact.nameLimit), "short")
        XCTAssertEqual(DrContact.attachment(for: "استشارة")?.path, "/files/Dr-Ahmad-Training-Profile.pdf")
        XCTAssertEqual(DrContact.attachment(for: "محاضرة أو ورشة")?.path, "/files/Dr-Ahmad-Training-Profile.pdf")
        XCTAssertEqual(DrContact.attachment(for: "لقاء إعلامي")?.path, "/files/Dr-Ahmad-Media-Kit.pdf")
        XCTAssertNil(DrContact.attachment(for: "أخرى"))
        XCTAssertNil(DrContact.attachment(for: nil))
    }

    func testBookStatsAndOrder() {
        let books = [DrBook(s: "b", t: "B", y: "2019", pg: "200"), DrBook(s: "encyclopedia", t: "E", y: "2024", pg: "١٠٠ صفحة"), DrBook(s: "c", t: "C", y: "2019")]
        let st = DrBookStats(books)
        XCTAssertEqual(st.total, 3)
        XCTAssertEqual(st.pages, 300)
        XCTAssertEqual(st.years.map(\.year), ["2019", "2024"])
        XCTAssertEqual(st.years.map(\.count), [2, 1])
        XCTAssertEqual(DrFilter.orderedBooks(books).map(\.s), ["encyclopedia", "b", "c"])
        XCTAssertEqual(DrBookStats.coverAspect, 1024.0 / 700.0, accuracy: 0.0001)
    }

    func testPieceAtPathFollowsThePageShown() {
        XCTAssertEqual(DrCatalog.piece(atPath: "/publications/encyclopedia")?.kind, .book)
        XCTAssertEqual(DrCatalog.piece(atPath: "/publications/encyclopedia/")?.slug, "encyclopedia")
        XCTAssertEqual(DrCatalog.piece(atPath: "/research/paper-1#research-passport")?.kind, .paper)
        XCTAssertEqual(DrCatalog.piece(atPath: "/research/paper-1?x=1")?.slug, "paper-1")
        for other in ["/publications", "/research", "/articles/a", "/search?tab=askbook&book=x", "/publications/a/b", "/publications/../x", "", "/"] {
            XCTAssertNil(DrCatalog.piece(atPath: other), other)
        }
        // The inverse of sitePath.
        let item = DrLibraryItem(kind: .paper, slug: "p_2", title: "", subtitle: "")
        XCTAssertEqual(DrCatalog.piece(atPath: DrCatalog.sitePath(item))?.slug, "p_2")
    }

    func testPendingRouteWaitsThenDrops() {
        XCTAssertEqual(DrPendingRoute.decide(found: true, freshReading: false), .open)
        XCTAssertEqual(DrPendingRoute.decide(found: true, freshReading: true), .open)
        XCTAssertEqual(DrPendingRoute.decide(found: false, freshReading: false), .wait)
        XCTAssertEqual(DrPendingRoute.decide(found: false, freshReading: true), .drop)
    }
}

final class DrShelfPageTests: XCTestCase {
    func testBackClosesOnTheOpeningPageAndWalksBackElsewhere() {
        XCTAssertEqual(DrShelfPage.back(currentPath: "/publications/a", startPath: "/publications/a", webCanGoBack: true), .close)
        XCTAssertEqual(DrShelfPage.back(currentPath: "/publications/a/", startPath: "/publications/a", webCanGoBack: true), .close)
        XCTAssertEqual(DrShelfPage.back(currentPath: "/research/%D8%A8", startPath: "/research/ب", webCanGoBack: true), .close, "encoded and decoded paths are the same page")
        XCTAssertEqual(DrShelfPage.back(currentPath: "/research/b", startPath: "/publications/a", webCanGoBack: true), .web, "a link followed inside the page goes back first")
        XCTAssertEqual(DrShelfPage.back(currentPath: "/research/b", startPath: "/publications/a", webCanGoBack: false), .close)
        XCTAssertEqual(DrShelfPage.back(currentPath: nil, startPath: "/publications/a", webCanGoBack: true), .close)
    }
}
