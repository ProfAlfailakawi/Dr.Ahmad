import XCTest
@testable import DrShared

/// The Live Activity's reading of the listening player: what it carries, when it is alive, when the system dims it.
final class DrLiveStateTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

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
        XCTAssertEqual(keys, ["title", "kuwaiti", "duration", "position", "playing", "anchor", "english"])
    }
}
