import XCTest
@testable import DrLogic
@testable import DrShared

final class DrLogicTests: XCTestCase {
    private let json = """
    {"v":1,"at":1,"articles":[
      {"s":"a","t":"النجاح الذي لا يفرح صاحبه","d":"2026-04-17","dt":"17 أبريل 2026","c":"التعليم","e":"تظهر النتيجة وترتفع الزغاريد"},
      {"s":"b","t":"حين يصبح الامتحان هو الهدف","d":"2026-04-10","dt":"10 أبريل 2026","c":"التعليم","e":"في ليالي الامتحانات"},
      {"s":"c","t":"جيلٌ بلا جذور","d":"2024-01-02","dt":"2 يناير 2024","c":"هوية","e":"الهويةُ الثقافية"},
      {"s":"d","t":"بلا تاريخ","c":"هوية"}],
     "books":[{"s":"encyclopedia","t":"موسوعة تكنولوجيا التعليم","y":"2016","co":"د. عبدالعزيز","cover":"/covers/x.webp"}],
     "papers":[{"s":"p1","t":"Faculty attitudes","ar":"اتجاهات الهيئة التدريسية","y":"2017","meta":"تكنولوجيا التعليم","j":"مجلة العلوم التربوية","abs":"هدفت الدراسة"}],
     "listen":[{"s":"e1","t":"النجاح","c":"التعليم","iso":"2026-04-17","dt":"17 أبريل","q":"هل تعلموا كيف يفهمون؟","dur":219,"src":"https://x/a.mp3","kw":"https://x/a-kw.mp3"},
               {"s":"e2","t":"الامتحان","c":"تقنية","iso":"2025-01-01","dur":0,"src":"/audio/e2.mp3"}]}
    """

    func testDecodesPageSnapshot() throws {
        let s = try XCTUnwrap(DrSnapshot.decode(json))
        XCTAssertEqual(s.articles.count, 4)
        XCTAssertEqual(s.articles[0].year, "2026")
        XCTAssertEqual(s.articles[3].year, "")          // a missing date is not a crash
        XCTAssertEqual(s.books.first?.t, "موسوعة تكنولوجيا التعليم")
        XCTAssertEqual(s.listen[1].dur, 0)
        XCTAssertEqual(s.listen[0].source(kuwaiti: true), "https://x/a-kw.mp3")
        XCTAssertEqual(s.listen[1].source(kuwaiti: true), "/audio/e2.mp3")   // no Kuwaiti recording: the standard one
    }

    func testRejectsNonReadingsAndEmptyOnes() {
        XCTAssertNil(DrSnapshot.decode("not json"))
        XCTAssertNil(DrSnapshot.decode(#"{"v":1,"articles":[],"books":[],"papers":[]}"#))
        XCTAssertNotNil(DrSnapshot.decode(#"{"articles":[{"s":"x","t":"y"}]}"#))
    }

    func testSnapshotRoundTripsThroughTheCache() throws {
        let s = try XCTUnwrap(DrSnapshot.decode(json))
        let data = try JSONEncoder().encode(s)
        XCTAssertEqual(try JSONDecoder().decode(DrSnapshot.self, from: data), s)
    }

    func testArabicNormalizationIgnoresMarksAndLetterVariants() {
        XCTAssertEqual(DrText.normalize("أَبقِي الإِنسانَ"), DrText.normalize("ابقي الانسان"))
        XCTAssertEqual(DrText.normalize("مدرسة"), DrText.normalize("مدرسه"))
        XCTAssertEqual(DrText.normalize("على"), DrText.normalize("علي"))
        XCTAssertEqual(DrText.normalize("٢٠٢٦"), "2026")
        XCTAssertEqual(DrText.normalize("الـهـويـة"), DrText.normalize("الهوية"))
    }

    func testArticleSearchNeedsEveryWord() throws {
        let a = try XCTUnwrap(DrSnapshot.decode(json)).articles
        XCTAssertEqual(DrFilter.articles(a, query: "").count, 4)
        XCTAssertEqual(DrFilter.articles(a, query: "الامتحان").map(\.s), ["b"])
        XCTAssertEqual(DrFilter.articles(a, query: "الامتحان الهدف").map(\.s), ["b"])
        XCTAssertEqual(DrFilter.articles(a, query: "الامتحان جذور").count, 0)
        XCTAssertEqual(DrFilter.articles(a, query: "الزغاريد").map(\.s), ["a"])   // the excerpt is searched too
        XCTAssertEqual(DrFilter.articles(a, query: "", category: "هوية").map(\.s), ["c", "d"])
        XCTAssertEqual(DrFilter.articles(a, query: "", year: "2026").map(\.s), ["a", "b"])
        XCTAssertEqual(DrFilter.articles(a, query: "", category: "التعليم", year: "2024").count, 0)
    }

    func testCategoriesByUseAndYearsNewestFirst() throws {
        let a = try XCTUnwrap(DrSnapshot.decode(json)).articles
        XCTAssertEqual(DrFilter.categories(a), ["التعليم", "هوية"].sorted { l, r in
            let c = { (x: String) in a.filter { $0.c == x }.count }
            return c(l) != c(r) ? c(l) > c(r) : l < r })
        XCTAssertEqual(DrFilter.years(a) { $0.year }, ["2026", "2024"])
    }

    func testGroupingByYearPutsNoDateLastAndSortsNewestFirst() throws {
        let a = try XCTUnwrap(DrSnapshot.decode(json)).articles
        let g = DrFilter.groupedByYear(a)
        XCTAssertEqual(g.map(\.year), ["2026", "2024", ""])
        XCTAssertEqual(g[0].items.map(\.s), ["a", "b"])
    }

    func testPaperBookAndEpisodeSearch() throws {
        let s = try XCTUnwrap(DrSnapshot.decode(json))
        XCTAssertEqual(DrFilter.papers(s.papers, query: "الهيئه التدريسيه").count, 1)   // taa marbuta and haa are one letter
        XCTAssertEqual(DrFilter.papers(s.papers, query: "", year: "2018").count, 0)
        XCTAssertEqual(DrFilter.books(s.books, query: "موسوعه").count, 1)
        XCTAssertEqual(DrFilter.episodes(s.listen, query: "يفهمون").map(\.s), ["e1"])
        XCTAssertEqual(DrFilter.episodes(s.listen, query: "", kuwaitiOnly: true).map(\.s), ["e1"])
        XCTAssertEqual(DrFilter.episodes(s.listen, query: "", category: "تقنية").map(\.s), ["e2"])
        XCTAssertEqual(DrFilter.categories(s.listen).count, 2)
    }

    func testClockAndMinutesUseWesternDigits() {
        XCTAssertEqual(DrFormat.clock(0), "0:00")
        XCTAssertEqual(DrFormat.clock(-5), "0:00")
        XCTAssertEqual(DrFormat.clock(.nan), "0:00")
        XCTAssertEqual(DrFormat.clock(187), "3:07")
        XCTAssertEqual(DrFormat.clock(3729), "1:02:09")
        XCTAssertEqual(DrFormat.minutes(219), "4 د")
        XCTAssertEqual(DrFormat.minutes(10), "1 د")
        XCTAssertEqual(DrFormat.minutes(0), "")
    }

    func testAbsoluteURLOnlyAcceptsSitePathsAndHTTPS() {
        let base = URL(string: "https://dr-alfailakawi.com")!
        XCTAssertEqual(DrFormat.absoluteURL("/covers/x.webp", base: base)?.absoluteString, "https://dr-alfailakawi.com/covers/x.webp")
        XCTAssertEqual(DrFormat.absoluteURL("https://a.r2.dev/x.mp3", base: base)?.host, "a.r2.dev")
        XCTAssertNil(DrFormat.absoluteURL("http://evil.example/x", base: base))
        XCTAssertNil(DrFormat.absoluteURL("//evil.example/x", base: base))
        XCTAssertNil(DrFormat.absoluteURL("javascript:alert(1)", base: base))
        XCTAssertNil(DrFormat.absoluteURL("", base: base))
    }

    func testArticlePathIsEncoded() {
        XCTAssertEqual(DrFormat.articlePath("plain-slug"), "/articles/plain-slug")
        XCTAssertEqual(DrFormat.articlePath("a b/ج"), "/articles/a%20b%2F%D8%AC".replacingOccurrences(of: "%2F", with: "/"))
    }

    // MARK: Contact

    func testContactValidationMatchesTheWebForm() {
        XCTAssertEqual(DrContact.problems(name: "أ", email: "a@b.co", message: "رسالة طويلة بما يكفي"), [.name])
        XCTAssertEqual(DrContact.problems(name: "أحمد", email: "not-an-email", message: "رسالة طويلة بما يكفي"), [.email])
        XCTAssertEqual(DrContact.problems(name: "أحمد", email: "a@b.co", message: "قصيرة"), [.message])
        XCTAssertEqual(DrContact.problems(name: "  ", email: " ", message: ""), [.name, .email, .message])
        XCTAssertEqual(DrContact.problems(name: "أحمد", email: " a@b.co ", message: "رسالة طويلة بما يكفي"), [])
    }

    func testContactCooldownIsOneMinute() {
        let now = Date()
        XCTAssertEqual(DrContact.wait(lastSend: nil, now: now), 0)
        XCTAssertEqual(DrContact.wait(lastSend: now.addingTimeInterval(-10), now: now), 50)
        XCTAssertEqual(DrContact.wait(lastSend: now.addingTimeInterval(-61), now: now), 0)
    }

    func testContactReferenceFormat() {
        let day = Date(timeIntervalSince1970: 1_796_572_800)   // 2026-12-06 UTC
        XCTAssertEqual(DrContact.reference(now: day, random: 4821), "AH-261206-4821")
        let r = DrContact.reference()
        XCTAssertNotNil(r.range(of: #"^AH-\d{6}-\d{4}$"#, options: .regularExpression))
    }

    // MARK: Card, listening

    func testCardKeepsOnlySafeLinks() throws {
        let c = try JSONDecoder().decode(DrCard.self, from: Data(#"""
        {"name":"د. أحمد","role":"أستاذ","links":[
          {"title":"الموقع","symbol":"globe","url":"https://dr-alfailakawi.com"},
          {"title":"بريد","symbol":"envelope","url":"mailto:a@b.co"},
          {"title":"سيئ","symbol":"x","url":"javascript:alert(1)"},
          {"title":"ملف","symbol":"x","url":"file:///etc/passwd"},
          {"title":"http","symbol":"x","url":"http://plain.example"}]}
        """#.utf8))
        XCTAssertEqual(c.safeLinks.map(\.title), ["الموقع", "بريد"])
    }

    func testResumeRule() {
        XCTAssertNil(DrListening.resumePoint(position: 5, duration: 200))
        XCTAssertNil(DrListening.resumePoint(position: 20, duration: 200))
        XCTAssertEqual(DrListening.resumePoint(position: 90, duration: 200), 90)
        XCTAssertNil(DrListening.resumePoint(position: 195, duration: 200))       // the end is close
        XCTAssertEqual(DrListening.resumePoint(position: 90, duration: 0), 90)    // unknown length
    }
}

final class DrSharedTests: XCTestCase {
    private func briefing(_ n: Int) -> DrBriefing {
        DrBriefing(updatedAt: Date(timeIntervalSince1970: 0), pool: (0..<n).map { .init(id: "s\($0)", title: "t\($0)", category: "c", date: "d") }, episodeCount: 3)
    }
    private func kuwait(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Kuwait")!
        return c.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    func testTodaysArticleIsStableAllDayAndMovesAtKuwaitMidnight() {
        let b = briefing(7)
        let morning = b.featured(now: kuwait(2026, 12, 6, 0, 5))
        let night = b.featured(now: kuwait(2026, 12, 6, 23, 55))
        let next = b.featured(now: kuwait(2026, 12, 7, 0, 5))
        XCTAssertEqual(morning, night)
        XCTAssertNotEqual(morning, next)
        XCTAssertEqual(b.pool.firstIndex(of: next!)!, (b.pool.firstIndex(of: morning!)! + 1) % 7)
    }

    func testEmptyPoolHasNoArticleOfTheDay() { XCTAssertNil(briefing(0).featured()) }

    func testNextMidnightIsKuwaitMidnight() {
        let n = DrBriefing.nextMidnight(after: kuwait(2026, 12, 6, 15, 30))
        XCTAssertEqual(n, kuwait(2026, 12, 7, 0, 0))
        XCTAssertEqual(DrBriefing.nextMidnight(after: kuwait(2026, 12, 6, 0, 0)), kuwait(2026, 12, 7, 0, 0))
    }

    func testBriefingRoundTripsAsTheKeychainStoresIt() throws {
        let e = JSONEncoder(); e.dateEncodingStrategy = .secondsSince1970
        let d = JSONDecoder(); d.dateDecodingStrategy = .secondsSince1970
        let b = briefing(3)
        XCTAssertEqual(try d.decode(DrBriefing.self, from: try e.encode(b)), b)
        XCTAssertEqual(b.latest.count, 3)
        XCTAssertEqual(briefing(10).latest.count, 3)
    }

    func testLinksOnlyOpenKnownScreensAndSafeSlugs() {
        XCTAssertEqual(DrShared.link(from: URL(string: "drahmad://open/articles")!), .screen("/articles"))
        XCTAssertEqual(DrShared.link(from: URL(string: "drahmad://open/listen")!), .screen("/listen"))
        XCTAssertEqual(DrShared.link(from: URL(string: "drahmad://open/research")!), .screen("/publications"))
        XCTAssertNil(DrShared.link(from: URL(string: "drahmad://open/admin")!))
        XCTAssertNil(DrShared.link(from: URL(string: "drahmad://open/")!))
        XCTAssertNil(DrShared.link(from: URL(string: "https://dr-alfailakawi.com/articles")!))
        XCTAssertNil(DrShared.link(from: URL(string: "otherapp://open/articles")!))
        XCTAssertEqual(DrShared.link(from: URL(string: "drahmad://article/some-slug")!), .article("some-slug"))
        XCTAssertNil(DrShared.link(from: URL(string: "drahmad://article/")!))
    }

    func testArticleLinkRoundTripsAnEncodedSlug() {
        let slug = "نجاح-1"
        XCTAssertEqual(DrShared.link(from: DrShared.url(article: slug)), .article(slug))
        XCTAssertEqual(DrShared.link(from: DrShared.url(screen: "contact")), .screen("/contact"))
    }

    func testTheCardsNextRecordingFollowsTheListTheCardsOwnerSees() {
        let list = [DrEpisode(s: "e1", t: "أول", kw: "k1"), DrEpisode(s: "e2", t: "ثان"), DrEpisode(s: "e3", t: "ثالث", kw: "k3")]
        XCTAssertEqual(DrEpisodeQueue.next(after: "e1", in: list, kuwaiti: false)?.s, "e2")
        XCTAssertEqual(DrEpisodeQueue.next(after: "e1", in: list, kuwaiti: true)?.s, "e3", "only the Kuwaiti recordings when that dialect is chosen")
        XCTAssertNil(DrEpisodeQueue.next(after: "e3", in: list, kuwaiti: false), "nothing after the last one")
        XCTAssertNil(DrEpisodeQueue.next(after: "missing", in: list, kuwaiti: false))
        XCTAssertNil(DrEpisodeQueue.next(after: "e2", in: list, kuwaiti: true), "a recording outside the Kuwaiti list has no next there")
    }
}
