import XCTest
@testable import WatchLogic

/// What Dr. Ahmad's wrist says: what is heard on the iPhone, the short list, the faces and the Smart Stack, the buttons.
/// The watch only shows and sends buttons; the iPhone's one hub (`DrLive`) plays.
final class DrWristTests: XCTestCase {
    private let zone = TimeZone(identifier: "Asia/Kuwait")!
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func playing(_ kind: DrWristKind = .listen, position: TimeInterval = 600, duration: TimeInterval = 1800,
                         state: DrWristPlayState = .playing, at anchor: Date? = nil) -> DrWristNowPlaying {
        DrWristNowPlaying(kind: kind, title: "حلقة عن التعلم", duration: duration, position: position, anchor: anchor ?? t0,
                          state: state, hasNext: true, sleep: .off, others: 0)
    }

    private func snap(_ r: DrWristReading, readAt: Date? = nil) -> WatchSnapshot {
        DrWristBuilder.snapshot(r, readAt: readAt ?? t0, now: readAt ?? t0, zone: zone)
    }

    private var dayStart: Date {
        var c = Calendar(identifier: .gregorian); c.timeZone = zone
        return c.startOfDay(for: t0)
    }

    // MARK: The owner's decision §9.5

    func testStandalonePlaybackStaysOff() {
        XCTAssertFalse(DrWristFlags.standalonePlayback, "audio plays on the iPhone only until the owner decides §9.5")
    }

    // MARK: Facts

    func testFactsRoundTripAndForeignTermsReadAsNothing() {
        let f = DrWristFacts(hasNext: true, sleep: .at(Date(timeIntervalSince1970: 1_800_000_900)), others: 2, habitHour: 21)
        XCTAssertEqual(DrWristFacts(term: f.term), f)
        XCTAssertLessThanOrEqual(f.term.count, 60, "the kit clips the term at 60")
        XCTAssertEqual(DrWristFacts(term: DrWristFacts(sleep: .endOfItem).term)?.sleep, .endOfItem)
        XCTAssertNil(DrWristFacts(term: ""))
        XCTAssertNil(DrWristFacts(term: "w1;d=5"))
        XCTAssertEqual(DrWristFacts(others: 40).term, "d1;nx=0;sl=0;ot=9")
        XCTAssertEqual(DrWristFacts(term: "d1;hb=99")?.habitHour, nil)
    }

    // MARK: State 1: first run, nothing read

    func testNothingFromTheIPhoneIsTheWaitingCard() {
        XCTAssertEqual(DrWrist.face(nil, at: t0), .state(.waiting))
        XCTAssertEqual(DrWrist.relevance(nil, at: t0), 0)
        XCTAssertEqual(DrWrist.timelineDates(nil, from: t0), [t0])
        let lines = DrWristText(arabic: true).card(for: .waiting, now: t0, zone: zone)
        XCTAssertEqual(lines?.title, "افتح تطبيق د. أحمد على الآيفون")
    }

    // MARK: What is heard

    func testPlayingRoundTripsAndCountsOnItsOwn() throws {
        let s = snap(DrWristReading(nowPlaying: playing()))
        let np = try XCTUnwrap(DrWrist.nowPlaying(s, at: t0))
        XCTAssertEqual(np.kind, .listen)
        XCTAssertEqual(np.state, .playing)
        XCTAssertEqual(np.duration, 1800, accuracy: 1)
        XCTAssertEqual(np.elapsed(at: t0), 600, accuracy: 1)
        XCTAssertEqual(np.elapsed(at: t0.addingTimeInterval(60)), 660, accuracy: 1, "the face counts by itself between readings")
        XCTAssertTrue(np.hasNext)
        guard case .nowPlaying = DrWrist.face(s, at: t0) else { return XCTFail("what is heard is the face") }
        XCTAssertEqual(DrWrist.relevance(s, at: t0), 1)
    }

    func testAPlayingItemPastItsEndSaysFinishedNeverZero() throws {
        let s = snap(DrWristReading(nowPlaying: playing(position: 1700)))
        let after = t0.addingTimeInterval(200)
        let np = try XCTUnwrap(DrWrist.nowPlaying(s, at: after))
        XCTAssertEqual(np.state, .finished)
        XCTAssertEqual(np.remaining(at: after), 0)
        XCTAssertEqual(DrWristText(arabic: true).stateWord(np), "انتهى")
        XCTAssertNil(DrWrist.nowPlaying(s, at: t0.addingTimeInterval(100 + DrWrist.finishedFor + 1)), "«انتهى» leaves after three minutes")
    }

    func testAPausedRecordingRestsAnHourTheRadioTwoMinutes() {
        let paused = snap(DrWristReading(nowPlaying: playing(state: .paused)))
        XCTAssertNotNil(DrWrist.nowPlaying(paused, at: t0.addingTimeInterval(3000)))
        XCTAssertNil(DrWrist.nowPlaying(paused, at: t0.addingTimeInterval(3601)))
        XCTAssertEqual(DrWrist.relevance(paused, at: t0), 0.5)
        let radio = snap(DrWristReading(nowPlaying: playing(.radio, state: .paused)))
        XCTAssertNotNil(DrWrist.nowPlaying(radio, at: t0.addingTimeInterval(100)))
        XCTAssertNil(DrWrist.nowPlaying(radio, at: t0.addingTimeInterval(121)))
    }

    func testTheRadioHasNoSeekAndNoNext() {
        let radio = playing(.radio)
        XCTAssertTrue(DrWristCommand.available(.toggle, for: radio))
        XCTAssertFalse(DrWristCommand.available(.back, for: radio))
        XCTAssertFalse(DrWristCommand.available(.forward, for: radio))
        XCTAssertFalse(DrWristCommand.available(.next, for: radio))
        let s = snap(DrWristReading(nowPlaying: radio))
        XCTAssertEqual(DrWrist.facts(of: s).hasNext, false, "only a council recording has a next one")
    }

    func testTwoSourcesAtOnceShowOneAndCountTheOther() throws {
        var np = playing(.article)
        np.others = 1
        let s = snap(DrWristReading(nowPlaying: np))
        let got = try XCTUnwrap(DrWrist.nowPlaying(s, at: t0))
        XCTAssertEqual(got.kind, .article)
        XCTAssertEqual(got.others, 1)
        XCTAssertEqual(DrWristText(arabic: true).others(got.others), "و1 غيرها")
        XCTAssertEqual(s.items.filter { $0.source == DrWristBuilder.nowSource }.count, 1, "one moment, never two")
    }

    func testSleepTimerTravels() throws {
        var np = playing()
        np.sleep = .at(t0.addingTimeInterval(900))
        let s = snap(DrWristReading(nowPlaying: np))
        XCTAssertEqual(try XCTUnwrap(DrWrist.nowPlaying(s, at: t0)).sleep, .at(t0.addingTimeInterval(900)))
        XCTAssertEqual(DrWristText(arabic: false).sleepLine(.at(t0.addingTimeInterval(900)), now: t0), "Sleep in 15 minutes")
        XCTAssertEqual(DrWristText(arabic: true).sleepLine(.endOfItem, now: t0), "نوم عند نهاية المقطع")
    }

    // MARK: State: stale from yesterday, phone far

    func testAReadingTooOldIsNeverShownAsNow() {
        let s = snap(DrWristReading(nowPlaying: playing(duration: 20 * 3600), latest: nil), readAt: t0)
        XCTAssertNil(DrWrist.nowPlaying(s, at: t0.addingTimeInterval(DrWrist.trustFor + 1)), "no frozen counter from an old reading")
        let old = t0.addingTimeInterval(DrWrist.listFor + 60)
        XCTAssertEqual(DrWrist.face(s, at: old), .state(.stale(t0)))
    }

    func testAStaleCardSaysWhenItWasRead() {
        let lines = DrWristText(arabic: true).card(for: .stale(t0), now: t0.addingTimeInterval(86_400), zone: zone)
        XCTAssertEqual(lines?.title, "لم تصل قراءة جديدة بعد")
        XCTAssertNotNil(lines?.footnote)
    }

    // MARK: The short list

    func testResumeNewestAndTodaysArticle() throws {
        let r = DrWristReading(resume: DrWristResume(title: "حلقة سابقة", remaining: 900),
                               latest: DrWristLatest(title: "حلقة جديدة", day: dayStart, duration: 1500),
                               article: DrWristArticle(title: "مقال اليوم", dayStart: dayStart, dayEnd: dayStart.addingTimeInterval(86_400)))
        let s = snap(r)
        XCTAssertEqual(DrWrist.resume(s, at: t0)?.remaining, 900)
        XCTAssertEqual(DrWrist.latest(s, at: t0)?.title, "حلقة جديدة")
        XCTAssertEqual(DrWrist.article(s, at: t0)?.title, "مقال اليوم")
        XCTAssertNil(DrWrist.article(s, at: dayStart.addingTimeInterval(86_400)), "today's article only on its own day")
        guard case .newEpisode = DrWrist.face(s, at: t0) else { return XCTFail("a new episode is the face") }
        XCTAssertEqual(DrWrist.relevance(s, at: t0), 0.6)
        // Two days later it is no longer new: «أكمل الاستماع» is the face.
        let later = dayStart.addingTimeInterval(DrWrist.newFor + 60)
        guard case .resume = DrWrist.face(snap(r, readAt: later), at: later) else { return XCTFail("resume follows") }
    }

    func testAResumeUnderAMinuteIsNotOffered() {
        let s = snap(DrWristReading(resume: DrWristResume(title: "x", remaining: 30)))
        XCTAssertNil(DrWrist.resume(s, at: t0))
        XCTAssertEqual(DrWrist.face(s, at: t0), .idle)
    }

    // MARK: The usual listening hour (Smart Stack)

    func testHabitNeedsThreeDaysAndOneSittingCountsOnce() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = zone
        var h = DrWristHabit()
        let day0 = cal.date(bySettingHour: 21, minute: 10, second: 0, of: t0.addingTimeInterval(-4 * 86_400))!
        h.record(day0)
        h.record(day0.addingTimeInterval(600))
        XCTAssertEqual(h.starts.count, 1, "a pause and a restart in the same sitting is one start")
        h.record(day0.addingTimeInterval(86_400))
        XCTAssertNil(h.usualHour(now: t0, zone: zone))
        h.record(day0.addingTimeInterval(2 * 86_400))
        XCTAssertEqual(h.usualHour(now: t0, zone: zone), 21)
        XCTAssertNil(h.usualHour(now: t0.addingTimeInterval(30 * 86_400), zone: zone), "three weeks on, the habit is forgotten")
    }

    func testTheStackRisesAtTheUsualHourOnlyWithSomethingToOffer() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = zone
        let hour = cal.component(.hour, from: t0)
        let withResume = snap(DrWristReading(resume: DrWristResume(title: "x", remaining: 600), habitHour: hour))
        XCTAssertEqual(DrWrist.relevance(withResume, at: t0), 0.4)
        XCTAssertFalse(DrWrist.relevantSpans(withResume, from: t0).isEmpty)
        let nothing = snap(DrWristReading(habitHour: hour))
        XCTAssertEqual(DrWrist.relevance(nothing, at: t0), 0)
    }

    func testTimelineStartsNowAndStaysShort() {
        let s = snap(DrWristReading(nowPlaying: playing(), latest: DrWristLatest(title: "n", day: dayStart, duration: 60), habitHour: 21))
        let dates = DrWrist.timelineDates(s, from: t0)
        XCTAssertEqual(dates.first, t0)
        XCTAssertEqual(dates, dates.sorted())
        XCTAssertLessThanOrEqual(dates.count, 60)
        XCTAssertTrue(dates.contains(playing().end), "the face changes when the recording ends")
    }

    // MARK: More than 60 items, account switch

    func testTheReadingNeverGrowsPastFourItems() {
        let r = DrWristReading(nowPlaying: playing(), resume: DrWristResume(title: "r", remaining: 600),
                               latest: DrWristLatest(title: "l", day: dayStart, duration: 60),
                               article: DrWristArticle(title: "a", dayStart: dayStart, dayEnd: dayStart.addingTimeInterval(86_400)))
        XCTAssertLessThanOrEqual(snap(r).items.count, 4)
        XCTAssertLessThanOrEqual(snap(r).items.count, WatchSnapshot.limit)
    }

    func testLongTitlesAreClipped() throws {
        var np = playing()
        np.title = String(repeating: "س", count: 300)
        let s = snap(DrWristReading(nowPlaying: np))
        XCTAssertLessThanOrEqual(try XCTUnwrap(DrWrist.nowPlaying(s, at: t0)).title.count, 81)
    }

    // MARK: Buttons

    func testCommandsRoundTripAndOldOnesAreDropped() {
        for c in DrWristCommand.allCases {
            XCTAssertEqual(DrWristCommand.from(c.message(at: t0), now: t0), c)
        }
        XCTAssertNil(DrWristCommand.from(DrWristCommand.toggle.message(at: t0), now: t0.addingTimeInterval(11)), "never played late")
        XCTAssertNil(DrWristCommand.from(["dr.wrist.cmd": "delete"], now: t0))
        XCTAssertNil(DrWristCommand.from(["other": "toggle"], now: t0))
    }

    func testButtonsFollowWhatIsHeard() {
        XCTAssertFalse(DrWristCommand.available(.toggle, for: nil))
        XCTAssertTrue(DrWristCommand.available(.resume, for: nil))
        let done = playing(state: .finished)
        XCTAssertFalse(DrWristCommand.available(.toggle, for: done))
        XCTAssertFalse(DrWristCommand.available(.back, for: done))
        XCTAssertTrue(DrWristCommand.available(.sleep, for: playing()))
        XCTAssertFalse(DrWristCommand.available(.sleep, for: playing(state: .paused)))
    }

    // MARK: Words: Arabic and English, Latin digits

    func testWordsInBothLanguagesUseLatinDigits() {
        let ar = DrWristText(arabic: true), en = DrWristText(arabic: false)
        XCTAssertEqual(ar.newEpisode, "جديد: حلقة")
        XCTAssertEqual(en.newEpisode, "New: episode")
        XCTAssertEqual(ar.minutesShort(12 * 60), "12 د")
        XCTAssertEqual(en.minutesShort(90 * 60), "1 h")
        let arabicIndic = CharacterSet(charactersIn: "٠١٢٣٤٥٦٧٨٩")
        for s in DrWristPrivacyTests.everyWristString(ar) + DrWristPrivacyTests.everyWristString(en) {
            XCTAssertNil(s.rangeOfCharacter(from: arabicIndic), s)
        }
    }
}
