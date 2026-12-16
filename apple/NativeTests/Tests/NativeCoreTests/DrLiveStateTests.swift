import XCTest
@testable import DrShared

/// The Live Activity's reading of the listening player: what it carries, when it is alive, when the system dims it.
final class DrLiveStateTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func testRadioPreviewExpiresAtItsScheduledStart() {
        var s = DrListenState(title: "الإذاعة", kuwaiti: false, duration: 600, position: 0, playing: true, anchor: t0)
        s.kind = "radio"
        s.nextTitle = "المجلس التالي"
        s.nextAt = t0.addingTimeInterval(60)
        XCTAssertEqual(s.upcomingRadioTitle(now: t0, stale: false), "المجلس التالي")
        XCTAssertNil(s.upcomingRadioTitle(now: t0, stale: true))
        XCTAssertNil(s.upcomingRadioTitle(now: t0.addingTimeInterval(60), stale: false))
        XCTAssertFalse(s.spokenParts(now: t0.addingTimeInterval(61)).contains("بعدها: المجلس التالي"))
    }

    private func state(playing: Bool = true, position: Double = 60, duration: Double = 600) -> DrListenState {
        DrListenState(title: "هل الامتحان هو الهدف؟", kuwaiti: false, duration: duration, position: position, playing: playing, anchor: t0)
    }

    func testPlayingEndsWhenTheRecordingEnds() {
        let s = state()
        XCTAssertEqual(s.endDate, t0.addingTimeInterval(540))
        XCTAssertEqual(s.originDate, t0.addingTimeInterval(-60))
        XCTAssertTrue(s.isLive(at: t0.addingTimeInterval(539)))
        XCTAssertFalse(s.isLive(at: t0.addingTimeInterval(541)), "a playing recording past its end is over")
        XCTAssertEqual(s.staleDate, t0.addingTimeInterval(560))
    }

    func testPausedStaysAliveButGoesStaleAfterHalfAnHour() {
        let s = state(playing: false)
        XCTAssertTrue(s.isLive(at: t0.addingTimeInterval(86_400)), "paused does not expire by itself; the stale date dims it")
        XCTAssertEqual(s.staleDate, t0.addingTimeInterval(1800))
    }

    func testUnknownLengthNeverStarts() {
        XCTAssertFalse(state(duration: 0).isLive(at: t0))
        XCTAssertFalse(state(position: -1).isLive(at: t0))
    }

    func testFractionIsClamped() {
        XCTAssertEqual(state(position: 150).fraction(at: t0), 0.25, accuracy: 0.0001)
        XCTAssertEqual(state(position: 150).fraction(at: t0.addingTimeInterval(150)), 0.5, accuracy: 0.0001)
        XCTAssertEqual(state(position: 590).fraction(at: t0.addingTimeInterval(500)), 1)
        XCTAssertEqual(state(playing: false, position: 150).fraction(at: t0.addingTimeInterval(500)), 0.25, accuracy: 0.0001)
        XCTAssertEqual(state(duration: 0).fraction(at: t0), 0)
    }

    func testClockUsesLatinDigitsAndHours() {
        XCTAssertEqual(DrListenState.clock(0), "0:00")
        XCTAssertEqual(DrListenState.clock(425), "7:05")
        XCTAssertEqual(DrListenState.clock(3729), "1:02:09")
        XCTAssertEqual(DrListenState.clock(.nan), "0:00")
        XCTAssertEqual(DrListenState.clock(-5), "0:00")
    }

    func testLongTitlesAreCutAtAWord() {
        let long = String(repeating: "سؤال طويل جدا ", count: 20)
        let short = DrListenState.shortTitle(long)
        XCTAssertLessThanOrEqual(short.count, DrListenState.titleLimit + 1)
        XCTAssertTrue(short.hasSuffix("…"))
        XCTAssertEqual(DrListenState.shortTitle("  سؤال\nقصير "), "سؤال قصير")
    }

    func testStateRoundTripsAndCarriesNothingPersonal() throws {
        let s = state()
        let data = try JSONEncoder().encode(s)
        XCTAssertEqual(try JSONDecoder().decode(DrListenState.self, from: data), s)
        let keys = Set((try JSONSerialization.jsonObject(with: data) as! [String: Any]).keys)
        XCTAssertEqual(keys, ["title", "kuwaiti", "duration", "position", "playing", "anchor", "english", "chapter", "loading", "hasNext", "kind", "chip", "nextTitle", "sleepAtEnd"])
    }

    // MARK: Loading, chapters, the next recording

    func testWaitingForSoundIsNotTickingAndNeverStartsTheClock() {
        var s = state()
        s.loading = true
        XCTAssertTrue(s.playing)
        XCTAssertFalse(s.ticking)
        XCTAssertEqual(s.fraction(at: t0.addingTimeInterval(300)), 0.1, accuracy: 0.0001, "the bar rests while the audio has not started")
        XCTAssertTrue(s.isLive(at: t0.addingTimeInterval(86_400)), "a wait does not make the card end by itself")
        XCTAssertEqual(s.staleDate, t0.addingTimeInterval(1800), "a waiting card dims like a paused one, not at the recording's end")
    }

    func testOnlyARestingCardIsAbandonedAfterAnHour() {
        let playing = state()
        XCTAssertFalse(playing.isAbandoned(at: t0.addingTimeInterval(7200)), "a playing card is ended by the recording, not by this")
        let paused = state(playing: false)
        XCTAssertFalse(paused.isAbandoned(at: t0.addingTimeInterval(3599)))
        XCTAssertTrue(paused.isAbandoned(at: t0.addingTimeInterval(3600)))
        var waiting = state(); waiting.loading = true
        XCTAssertTrue(waiting.isAbandoned(at: t0.addingTimeInterval(3601)), "a card stuck on loading is taken down too")
    }

    func testAnOlderCardStillDecodes() throws {
        let old = #"{"title":"سؤال","kuwaiti":true,"duration":600,"position":10,"playing":true,"anchor":0}"#.data(using: .utf8)!
        let s = try JSONDecoder().decode(DrListenState.self, from: old)
        XCTAssertEqual(s.title, "سؤال")
        XCTAssertFalse(s.english); XCTAssertEqual(s.chapter, ""); XCTAssertFalse(s.loading); XCTAssertFalse(s.hasNext)
    }

    func testSpokenSentenceIsOneFlowingLineInBothLanguages() {
        var s = DrListenState(title: "سؤال", kuwaiti: false, duration: 600, position: 60, playing: true, anchor: t0, chapter: "المحور الأول")
        XCTAssertEqual(s.spokenParts(), ["يُشغَّل الآن", "سؤال", "المحور: المحور الأول"], "a running clock is not spoken: it would be old")
        s.playing = false
        XCTAssertEqual(s.spokenParts(), ["متوقف مؤقتاً", "سؤال", "المحور: المحور الأول", "المتبقي 9:00"])
        s.loading = true; s.playing = true
        XCTAssertEqual(s.spokenParts().first, "جارٍ التحميل")
        s.english = true; s.loading = false; s.playing = false; s.chapter = ""
        XCTAssertEqual(s.spokenParts(stale: true), ["Paused", "سؤال", "Remaining 9:00", "May be out of date"])
    }

    func testCardCarriesNothingPersonalEvenWithChapter() throws {
        let s = DrListenState(title: "عنوان عام", kuwaiti: false, duration: 60, position: 0, playing: true, anchor: t0, chapter: "فصل", hasNext: true)
        let json = String(data: try JSONEncoder().encode(s), encoding: .utf8) ?? ""
        for word in ["email", "token", "uid", "name", "phone"] { XCTAssertFalse(json.lowercased().contains("\"" + word), word) }
    }

    func testARunOutClockIsNeverAFrozenZero() {
        let s = state()   // playing, 540 s left at t0
        XCTAssertEqual(s.clockFace(stale: false, now: t0.addingTimeInterval(10)), .counting)
        XCTAssertEqual(s.clockFace(stale: true, now: t0.addingTimeInterval(10)), .over, "the system marked it stale: no counting digits")
        XCTAssertEqual(s.clockFace(stale: false, now: t0.addingTimeInterval(541)), .over, "past the end with no news: over, not «0:00»")
        XCTAssertEqual(state(playing: false).clockFace(stale: true, now: t0.addingTimeInterval(7200)), .resting("9:00"))
        var waiting = state(); waiting.loading = true
        XCTAssertEqual(waiting.clockFace(stale: false, now: t0), .resting("9:00"), "a wait rests on the time left")
        XCTAssertEqual(state(playing: false, position: 600).clockFace(stale: false, now: t0), .finished, "a recording paused at its very end is finished, never a resting «0:00»")
    }

    func testButtonsAreTheFourTheCardOffers() {
        XCTAssertEqual(Set(DrLiveCommand.allCases.map(\.rawValue)), ["toggle", "back", "forward", "next", "sleep"])
        XCTAssertEqual(DrLiveCommand.step, 15)
    }
}
