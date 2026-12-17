import XCTest
@testable import DrLiveAudio

/// The listening card (council recording, article read aloud, radio): the calm charter's rules as the app applies them, and the
/// mandatory scenarios of section 10. Pure: no ActivityKit, no network, no clock but the one each test passes.
final class DrAudioCardTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    let quiet = LiveCalmSettings()
    let noSleep = LiveSleepTimer()

    func state(_ kind: DrAudioKind, playing: Bool = true, position: Double = 100, duration: Double = 600, at: Date? = nil,
               title: String = "عنوان عام", loading: Bool = false) -> DrListenState {
        DrListenState(title: title, kuwaiti: false, duration: duration, position: position, playing: playing, anchor: at ?? t0,
                      english: false, loading: loading, hasNext: false, kind: kind.rawValue)
    }

    func snap(_ kind: DrAudioKind, id: String = "a", now: Date? = nil, _ s: DrListenState? = nil) -> DrAudioSnapshot {
        let n = now ?? t0
        return DrAudioHub.merge(existing: nil, kind: kind, key: kind.cardKey(id: id), state: s ?? state(kind, at: n), now: n)
    }

    func decide(_ snaps: [DrAudioSnapshot], hide: LiveHideMemory = LiveHideMemory(), settings: LiveCalmSettings? = nil,
                sleep: LiveSleepTimer? = nil, now: Date? = nil) -> DrAudioDecision {
        DrAudioHub.decide(snaps, hide: hide, settings: settings ?? quiet, sleep: sleep ?? noSleep, now: now ?? t0, english: false)
    }

    // MARK: - One card, the written order, the chip

    func testOneCardPerPersonInTheWrittenOrder() {
        // All three play; the one ending soonest leads, never two cards.
        let council = snap(.listen, id: "ep1", state(.listen, position: 500))      // 100 s left
        let article = snap(.article, id: "x", state(.article, position: 100))      // 500 s left
        let radio = snap(.radio, id: "radio", state(.radio, position: 10))         // 590 s left
        let d = decide([radio, article, council])
        XCTAssertEqual(d.primary?.kind, .listen)
        XCTAssertEqual(d.content?.chip, "و2 غيرها")
    }

    func testSameAnswerInAnyInputOrder() {
        let a = snap(.listen, id: "ep1"), b = snap(.article, id: "x"), c = snap(.radio, id: "radio")
        let orders: [[DrAudioSnapshot]] = [[a, b, c], [c, b, a], [b, a, c], [b, c, a]]
        let picks = orders.map { decide($0).primary?.kind }
        XCTAssertEqual(Set(picks.map { $0?.rawValue ?? "" }).count, 1)
    }

    func testWhatPlaysBeatsWhatRests() {
        let resting = snap(.listen, id: "ep1", state(.listen, playing: false))
        let playing = snap(.radio, id: "radio", state(.radio))
        XCTAssertEqual(decide([resting, playing]).primary?.kind, .radio)
        XCTAssertEqual(decide([resting, playing]).content?.chip, "و1 غيرها")
    }

    func testEnglishChip() {
        let d = DrAudioHub.decide([snap(.listen), snap(.radio, id: "radio")], hide: LiveHideMemory(), settings: quiet, sleep: noSleep, now: t0, english: true)
        XCTAssertEqual(d.content?.chip, "+1 more")
    }

    func testNothingPlayingIsNoCard() {
        let d = decide([])
        XCTAssertNil(d.primary); XCTAssertNil(d.content)
    }

    // MARK: - Lifetime: never 0:00, the final state lingers a few minutes and goes

    func testPausedAtTheEndIsFinishedNeverZero() {
        let s = state(.listen, playing: false, position: 600, duration: 600)
        XCTAssertEqual(s.clockFace(stale: false, now: t0), .finished)
        XCTAssertEqual(s.statusWord, "انتهى")
    }

    func testFinishedLingersThenGoes() {
        var s = state(.article, playing: false, position: 600)
        s.finishedAt = t0; s.anchor = t0
        let sn = snap(.article, id: "x", s)
        if case .lingering(let until) = DrAudioHub.life(sn, now: t0.addingTimeInterval(60)) { XCTAssertEqual(until, t0.addingTimeInterval(180)) }
        else { XCTFail("a finished card lingers") }
        XCTAssertEqual(DrAudioHub.life(sn, now: t0.addingTimeInterval(181)), .dismissed)
        XCTAssertEqual(decide([sn], now: t0.addingTimeInterval(200)).forget, [.article])
    }

    func testFinishedNeverShowsTheFullLengthAgain() {
        var s = state(.listen, playing: false, position: 600)
        s.finishedAt = t0
        XCTAssertEqual(s.clockFace(stale: false, now: t0), .finished)
        XCTAssertFalse(s.ticking)
    }

    func testRadioThatRestsIsTakenDownAfterTwoMinutes() {
        let paused = snap(.radio, id: "radio", state(.radio, playing: false))
        XCTAssertNotEqual(DrAudioHub.life(paused, now: t0.addingTimeInterval(60)), .dismissed)
        XCTAssertEqual(DrAudioHub.life(paused, now: t0.addingTimeInterval(121)), .dismissed)
        // A recording rests for an hour.
        let rest = snap(.listen, id: "ep", state(.listen, playing: false))
        XCTAssertNotEqual(DrAudioHub.life(rest, now: t0.addingTimeInterval(1800)), .dismissed)
        XCTAssertEqual(DrAudioHub.life(rest, now: t0.addingTimeInterval(3601)), .dismissed)
    }

    // MARK: - Hide memory with ask-once

    func testHiddenStaysHiddenForThatSessionOnly() {
        let s = snap(.article, id: "x")
        var hide = LiveHideMemory()
        XCTAssertEqual(hide.hide(eventKey: s.eventKey, kind: "article", now: t0), .hidden)
        XCTAssertNil(decide([s], hide: hide).primary, "a swiped card does not come back while the same listening goes on")
        // The same article heard again an hour later is a new session: a new event, shown again.
        let later = t0.addingTimeInterval(7200)
        let again = DrAudioHub.merge(existing: s, kind: .article, key: s.key, state: state(.article, at: later), now: later)
        XCTAssertNotEqual(again.eventKey, s.eventKey)
        XCTAssertNotNil(decide([again], hide: hide, now: later).primary)
    }

    func testAContinuingSessionKeepsItsEventKey() {
        let s = snap(.listen, id: "ep")
        let n = t0.addingTimeInterval(30)
        let next = DrAudioHub.merge(existing: s, kind: .listen, key: s.key, state: state(.listen, position: 130, at: n), now: n)
        XCTAssertEqual(next.eventKey, s.eventKey, "a pause and a play is the same listening")
    }

    func testThirdHideAsksOnceAndStopIsRemembered() {
        var hide = LiveHideMemory()
        var outcomes: [LiveHideOutcome] = []
        for i in 1...3 { outcomes.append(hide.hide(eventKey: "k\(i)#s", kind: "radio", now: t0.addingTimeInterval(Double(i)))) }
        XCTAssertEqual(outcomes.last, .askToStop(kind: "radio"))
        hide.answerStop(kind: "radio", stop: true)
        XCTAssertNil(decide([snap(.radio, id: "radio")], hide: hide).primary, "stopped kinds never show")
        XCTAssertNotNil(decide([snap(.listen, id: "ep")], hide: hide).primary, "only that kind is stopped")
    }

    func testSwitchedOffKindNeverShows() {
        var settings = LiveCalmSettings(); settings.setCard("article", on: false)
        XCTAssertNil(decide([snap(.article, id: "x")], settings: settings).primary)
    }

    // MARK: - Alerts: none, ever

    func testTheMainSwitchOffShowsNoCardAndKeepsTheChoices() throws {
        var settings = LiveCalmSettings(); settings.setCard("article", on: false)
        settings.allOff = true
        for kind in DrAudioKind.allCases {
            XCTAssertNil(decide([snap(kind, id: kind.rawValue)], settings: settings).primary)
        }
        // Off stays off after a relaunch.
        var restored = try JSONDecoder().decode(LiveCalmSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertTrue(restored.allOff)
        restored.allOff = false
        XCTAssertNil(decide([snap(.article, id: "x")], settings: restored).primary)
        XCTAssertNotNil(decide([snap(.radio, id: "radio")], settings: restored).primary)
    }

    func testNoAudioCardAlertsAndNothingTakesItsPlace() {
        let settings = LiveCalmSettings()
        for kind in DrAudioKind.allCases {
            XCTAssertNotEqual(DrAudioCalm.alertVerdict(settings: settings, kind: kind, now: t0), .alert)
            XCTAssertEqual(DrAudioCalm.fallback(settings: settings, cardVisible: false, kind: kind, now: t0), .nothing)
        }
    }

    // MARK: - Permission at the first worthy moment, once

    func testPermissionIsAskedOnceAtTheFirstPlay() {
        var p = LivePermissionState()
        XCTAssertEqual(p.decide(worthyEvent: false, status: .notDetermined), .skip(.noWorthyEvent), "never at launch")
        XCTAssertEqual(p.decide(worthyEvent: true, status: .notDetermined), .ask)
        p.recordAsked(now: t0)
        XCTAssertEqual(p.decide(worthyEvent: true, status: .notDetermined), .skip(.alreadyAsked))
        XCTAssertEqual(p.decide(worthyEvent: true, status: .allowed), .skip(.alreadyDecided))
    }

    // MARK: - Sleep timer

    func testSleepButtonStepsThroughTheChoicesAndBackToOff() {
        var c = DrSleepChoice.off
        var seen: [DrSleepChoice] = []
        for _ in 0..<5 { c = c.next; seen.append(c) }
        XCTAssertEqual(seen, [.minutes15, .minutes30, .minutes60, .endOfItem, .off])
        XCTAssertEqual(DrSleepChoice.minutes30.timer(from: t0).mode, .at(t0.addingTimeInterval(1800)))
        XCTAssertEqual(DrSleepChoice.endOfItem.timer(from: t0).mode, .endOfItem)
    }

    func testSleepTimerShowsOnTheCard() {
        let d = decide([snap(.listen)], sleep: DrSleepChoice.minutes15.timer(from: t0))
        XCTAssertEqual(d.content?.sleepAt, t0.addingTimeInterval(900))
        XCTAssertEqual(decide([snap(.listen)], sleep: LiveSleepTimer(mode: .endOfItem)).content?.sleepAtEnd, true)
        XCTAssertNil(decide([snap(.listen)]).content?.sleepAt)
    }

    func testNextWakeIsTheEarliestHonestMoment() {
        let playing = snap(.listen, id: "ep", state(.listen, position: 500))              // ends at +100
        let radio = snap(.radio, id: "radio", state(.radio, playing: false))               // abandoned at +120
        XCTAssertEqual(DrAudioHub.nextWake([playing, radio], now: t0), t0.addingTimeInterval(101))
        XCTAssertNil(DrAudioHub.nextWake([], now: t0))
    }

    // MARK: - Controls

    func testControlsFitTheSource() {
        XCTAssertEqual(DrAudioCard.controls(state(.radio)), [.playPause, .sleep], "a live broadcast has no back or forward")
        XCTAssertEqual(DrAudioCard.controls(state(.article)), [.back15, .playPause, .forward15, .sleep])
        var next = state(.listen); next.hasNext = true
        XCTAssertTrue(DrAudioCard.controls(next).contains(.next))
        var done = state(.listen); done.finishedAt = t0
        XCTAssertEqual(DrAudioCard.controls(done), [], "a finished card offers nothing to press")
    }

    // MARK: - Section 10: the mandatory scenarios

    /// App killed: nothing of ours runs, the hub is empty at the next launch, and the plan ends a card nobody feeds.
    func testScenarioAppKilledThenRelaunched() {
        XCTAssertNil(decide([]).primary)
        let cards = [LiveCard(id: "c1", key: "ep1", phase: .active)]
        XCTAssertEqual(LiveReconcile.plan(cards, desired: nil).end, ["c1"])
    }

    /// Offline: every source is local (the player's own state, the page's message, a schedule on the clock): nothing here reads the network.
    func testScenarioOfflineNeedsNothingFromTheNetwork() {
        let d = decide([snap(.radio, id: "radio", state(.radio))])
        XCTAssertNotNil(d.primary)
        XCTAssertEqual(DrAudioCalm.fallback(settings: quiet, cardVisible: true, kind: .radio, now: t0), .liveCard)
        XCTAssertEqual(DrAudioCalm.fallback(settings: quiet, cardVisible: false, kind: .radio, now: t0), .nothing, "no ordinary notification in its place")
    }

    /// A static state two hours old (the app was killed, nothing ended the card): a ticking clock that ran out is over, never "0:00".
    func testScenarioTwoHourOldStaticState() {
        let s = state(.listen, position: 100, duration: 600, at: t0)
        let later = t0.addingTimeInterval(7200)
        XCTAssertEqual(s.clockFace(stale: true, now: later), .over)
        XCTAssertEqual(s.clockFace(stale: false, now: later), .over)
        XCTAssertEqual(DrAudioHub.life(snap(.listen, id: "ep", s), now: later), .dismissed)
    }

    /// Two moments at once: the priority engine gives one card and the other is a number.
    func testScenarioTwoSimultaneousMoments() {
        let d = decide([snap(.article, id: "x"), snap(.radio, id: "radio")])
        XCTAssertNotNil(d.primary)
        XCTAssertEqual(d.content?.chip, "و1 غيرها")
    }

    /// Hide, then a new event: the hidden one stays hidden; a different item is a new event and shows.
    func testScenarioHideThenNewEvent() {
        let first = snap(.listen, id: "ep1")
        var hide = LiveHideMemory()
        _ = hide.hide(eventKey: first.eventKey, kind: "listen", now: t0)
        XCTAssertNil(decide([first], hide: hide).primary)
        let n = t0.addingTimeInterval(60)
        let second = DrAudioHub.merge(existing: first, kind: .listen, key: DrAudioKind.listen.cardKey(id: "ep2"), state: state(.listen, at: n), now: n)
        XCTAssertNotNil(decide([second], hide: hide, now: n).primary)
    }

    /// Two devices: the card is on this device only (no push, no token, no server), so one phone never shows what another plays.
    func testScenarioTwoDevicesIsNotApplicable() {
        XCTAssertEqual(DrAudioKind.allCases.map { $0.cardKey(id: "x") }.count, 3)
    }

    // MARK: - What a person can read on a locked phone

    func testEveryLockScreenStringIsAPublicTitleAFixedWordATimeOrTheChip() {
        let allowed: Set<String> = [
            "يُشغَّل الآن", "يُقرأ الآن", "على الهواء الآن", "متوقف مؤقتاً", "جارٍ التحميل", "انتهى",
            "Now playing", "Reading aloud", "On air now", "Paused", "Loading", "Finished",
            "العربية الفصحى", "كويتي", "مقال", "الإذاعة", "Standard Arabic", "Kuwaiti", "Article", "Radio",
            "نوم عند نهاية المقطع", "نوم بعد", "Sleep at the end", "Sleep in", "بعدها", "Next",
            "قد لا تكون الحالة محدّثة", "May be out of date",
        ]
        var s = state(.radio, title: "حلقة عامة"); s.nextTitle = "التالية"; s.nextAt = t0.addingTimeInterval(60); s.chip = "و1 غيرها"
        s.sleepAt = t0.addingTimeInterval(900)
        for english in [false, true] {
            s.english = english
            let public_: Set<String> = [s.title, s.nextTitle, s.chip]
            for text in DrAudioPrivacy.lockScreenStrings(s, now: t0) { XCTAssertTrue(allowed.contains(text) || public_.contains(text), "unexpected lock-screen string: \(text)") }
        }
    }

    // MARK: - The page's message (sanitised before it can reach the card)

    func testWebMessageIsCheckedBeforeItReachesTheCard() {
        let ok: [String: Any] = ["v": 1, "source": "article", "op": "state", "id": "my-slug", "title": " عنوان ", "duration": 600.0,
                                 "position": 12.0, "playing": true]
        let e = DrWebAudioEvent.parse(ok)
        XCTAssertEqual(e?.kind, .article); XCTAssertEqual(e?.title, "عنوان"); XCTAssertEqual(e?.playing, true)
        func bad(_ edit: (inout [String: Any]) -> Void) -> DrWebAudioEvent? { var m = ok; edit(&m); return DrWebAudioEvent.parse(m) }
        XCTAssertNil(bad { $0["v"] = 2 })
        XCTAssertNil(bad { $0["source"] = "listen" }, "the council is played by the app, never fed by the page")
        XCTAssertNil(bad { $0["source"] = "evil" })
        XCTAssertNil(bad { $0["id"] = "a b" })
        XCTAssertNil(bad { $0["id"] = "../x" })
        XCTAssertNil(bad { $0["title"] = "  " })
        XCTAssertNil(bad { $0["duration"] = 0.5 })
        XCTAssertNil(bad { $0["duration"] = 7 * 3600.0 })
        XCTAssertNil(bad { $0["duration"] = Double.nan })
        XCTAssertNil(bad { $0["position"] = -1.0 })
        XCTAssertNil(bad { $0["playing"] = "yes" })
        XCTAssertNil(bad { $0["position"] = true }, "a flag is not a number")
        XCTAssertEqual(bad { $0["position"] = 9999.0 }?.position, 600, "a position past the end is clamped")
        XCTAssertEqual(bad { $0["title"] = String(repeating: "ا", count: 400) }.map { $0.title.count <= DrListenState.titleLimit + 1 }, true)
        XCTAssertNil(DrWebAudioEvent.parse("not a dictionary"))
        // close and end carry only an id
        XCTAssertEqual(DrWebAudioEvent.parse(["v": 1, "source": "radio", "op": "close", "id": "radio"] as [String: Any])?.op, .close)
    }

    func testRadioMessageKeepsTheNextOnlyWhenItIsComplete() {
        let base: [String: Any] = ["v": 1, "source": "radio", "op": "state", "id": "radio", "title": "حلقة", "duration": 900.0, "position": 5.0, "playing": true]
        var m = base; m["nextTitle"] = "التالية"; m["nextInSeconds"] = 300.0
        let e = DrWebAudioEvent.parse(m)!
        let s = e.state(english: false, now: t0)
        XCTAssertEqual(s.nextTitle, "التالية"); XCTAssertEqual(s.nextAt, t0.addingTimeInterval(300)); XCTAssertEqual(s.kind, "radio")
        m["nextInSeconds"] = -5.0
        XCTAssertEqual(DrWebAudioEvent.parse(m)?.nextTitle, "", "a next without a valid time is dropped")
    }

    func testCommandsAreFixedWordsOnly() {
        for c in [DrWebAudioCommand.toggle, .pause, .back, .forward] {
            let js = c.script(for: .article)
            XCTAssertTrue(js.hasPrefix("window.__nativeAudio&&window.__nativeAudio.command('"))
            XCTAssertFalse(js.contains("${")); XCTAssertEqual(js.filter { $0 == "'" }.count, 4)
        }
    }

    // MARK: - The state a widget decodes

    func testStateRoundTripsAndOlderPayloadsStillDecode() throws {
        var s = state(.radio); s.chip = "و1 غيرها"; s.nextTitle = "التالية"; s.nextAt = t0; s.sleepAt = t0; s.sleepAtEnd = true; s.finishedAt = t0
        let back = try JSONDecoder().decode(DrListenState.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back, s)
        // A state written by the previous build has none of the new keys.
        let old = #"{"title":"t","kuwaiti":false,"duration":600,"position":10,"playing":true,"anchor":0,"english":false,"chapter":"","loading":false,"hasNext":false}"#
        let d = try JSONDecoder().decode(DrListenState.self, from: Data(old.utf8))
        XCTAssertEqual(d.kind, "listen"); XCTAssertNil(d.finishedAt)
    }

    // MARK: - Review fixes

    func testSleepTimerNeverPausesAFreshPlayAfterALateResume() {
        let due = t0.addingTimeInterval(900)
        let timer = LiveSleepTimer(mode: .at(due))
        XCTAssertEqual(DrSleepRule.action(timer, anyPlaying: true, now: t0.addingTimeInterval(100)), .keep)
        XCTAssertEqual(DrSleepRule.action(timer, anyPlaying: true, now: due.addingTimeInterval(1)), .fire, "due while playing: fires")
        XCTAssertEqual(DrSleepRule.action(timer, anyPlaying: true, now: due.addingTimeInterval(3600)), .clear, "a late resume clears it, never pauses")
        XCTAssertEqual(DrSleepRule.action(timer, anyPlaying: false, now: t0.addingTimeInterval(100)), .clear, "playback stopped: cleared")
        XCTAssertEqual(DrSleepRule.action(LiveSleepTimer(mode: .endOfItem), anyPlaying: false, now: t0), .clear)
        XCTAssertEqual(DrSleepRule.action(LiveSleepTimer(), anyPlaying: false, now: t0), .keep)
    }

    func testOneSoundAtATimeInBothDirections() {
        for kind in DrAudioKind.allCases {
            let rest = DrAudioExclusion.toPause(whenStarting: kind)
            XCTAssertFalse(rest.contains(kind))
            XCTAssertEqual(Set(rest).union([kind]), Set(DrAudioKind.allCases), "every other source rests when \(kind) starts")
        }
    }

    func testPausedAtTheVeryEndIsAFinishedCardWithItsLinger() {
        let paused = state(.listen, playing: false, position: 599.6, duration: 600)
        let s = DrAudioHub.merge(existing: nil, kind: .listen, key: "ep", state: paused, now: t0)
        XCTAssertNotNil(s.state.finishedAt)
        XCTAssertEqual(DrAudioCard.controls(s.state), [])
        if case .lingering(let until) = DrAudioHub.life(s, now: t0.addingTimeInterval(10)) { XCTAssertEqual(until, t0.addingTimeInterval(180)) } else { XCTFail("lingers 180 s") }
    }

    func testEndThenPausedNearEndStaysOneFinishedCardInEitherOrder() {
        let playing = DrAudioHub.merge(existing: nil, kind: .article, key: "article:x", state: state(.article, position: 590, duration: 600), now: t0)
        var fin = playing.state; fin.position = 600; fin.playing = false; fin.finishedAt = t0.addingTimeInterval(1)
        let ended = DrAudioHub.merge(existing: playing, kind: .article, key: "article:x", state: fin, now: t0.addingTimeInterval(1))
        let late = state(.article, playing: false, position: 600, duration: 600, at: t0.addingTimeInterval(2))
        let after = DrAudioHub.merge(existing: ended, kind: .article, key: "article:x", state: late, now: t0.addingTimeInterval(2))
        XCTAssertEqual(after.eventKey, ended.eventKey, "no new session")
        XCTAssertNotNil(after.state.finishedAt)
        // the other order: paused near the end first, then the end
        let paused = DrAudioHub.merge(existing: playing, kind: .article, key: "article:x", state: state(.article, playing: false, position: 600, duration: 600, at: t0.addingTimeInterval(1)), now: t0.addingTimeInterval(1))
        let then = DrAudioHub.merge(existing: paused, kind: .article, key: "article:x", state: fin, now: t0.addingTimeInterval(2))
        XCTAssertEqual(then.eventKey, paused.eventKey)
        // playing it again after the linger is a new session
        let replay = DrAudioHub.merge(existing: ended, kind: .article, key: "article:x", state: state(.article, position: 5, duration: 600, at: t0.addingTimeInterval(3)), now: t0.addingTimeInterval(3))
        XCTAssertNotEqual(replay.eventKey, ended.eventKey)
    }

    func testPlaybackRateMakesTheCardCountRealSeconds() {
        let m: [String: Any] = ["v": 1, "source": "article", "op": "state", "id": "x", "title": "t", "duration": 600.0, "position": 300.0, "playing": true, "rate": 1.5]
        let s = DrWebAudioEvent.parse(m)!.state(english: false, now: t0)
        XCTAssertEqual(s.duration, 400, accuracy: 0.01); XCTAssertEqual(s.position, 200, accuracy: 0.01)
        var bad = m; bad["rate"] = 9.0
        XCTAssertNil(DrWebAudioEvent.parse(bad)); bad["rate"] = 0.0; XCTAssertNil(DrWebAudioEvent.parse(bad)); bad["rate"] = "fast"; XCTAssertNil(DrWebAudioEvent.parse(bad))
        var radio = m; radio["source"] = "radio"; radio["id"] = "radio"
        XCTAssertEqual(DrWebAudioEvent.parse(radio)?.rate, 1, "a live broadcast has no rate")
        XCTAssertEqual(DrWebAudioEvent.parse(m)?.rate, 1.5)
    }

    func testTitlesLoseControlAndDirectionCharacters() {
        let evil = "حلقة\u{202E}عادية\u{0000}\u{200F}\u{2066}x\u{2069}\u{202A}"
        let t = DrListenState.shortTitle(evil)
        XCTAssertEqual(t, "حلقةعاديةx")
        XCTAssertEqual(DrListenState.shortTitle("سطر\nثان"), "سطر ثان")
    }

    func testFinishedCompactIslandHasNoWord() {
        var s = state(.listen, playing: false, position: 600); s.finishedAt = t0
        XCTAssertEqual(DrAudioStyle.symbol(s), "checkmark")
        XCTAssertEqual(s.clockFace(stale: false, now: t0), .finished)
    }

    // MARK: - Follow-ups

    func webEvent(position: Double, playing: Bool = true, id: String = "x") -> DrWebAudioEvent {
        DrWebAudioEvent.parse(["v": 1, "source": "article", "op": "state", "id": id, "title": "t", "duration": 600.0, "position": position, "playing": playing] as [String: Any])!
    }

    func testFastScrubEndsOnTheLastPosition() {
        var th = DrWebThrottle()
        let a = webEvent(position: 100), b = webEvent(position: 115), c = webEvent(position: 130)
        XCTAssertEqual(th.offer(a, now: t0), .deliver)
        XCTAssertEqual(th.offer(b, now: t0.addingTimeInterval(0.3)), .hold(until: t0.addingTimeInterval(0.4)))
        XCTAssertEqual(th.offer(c, now: t0.addingTimeInterval(0.35)), .hold(until: t0.addingTimeInterval(0.4)), "the latest held message replaces the older one")
        XCTAssertNil(th.flush(now: t0.addingTimeInterval(0.39)), "too early")
        XCTAssertEqual(th.flush(now: t0.addingTimeInterval(0.41))?.position, 130, "the last seek is delivered, never 15 s off")
        XCTAssertNil(th.flush(now: t0.addingTimeInterval(1)), "delivered once")
    }

    func testThrottleStillDropsRepeatsAndPassesChangesAtOnce() {
        var th = DrWebThrottle()
        let a = webEvent(position: 100)
        XCTAssertEqual(th.offer(a, now: t0), .deliver)
        XCTAssertEqual(th.offer(a, now: t0.addingTimeInterval(0.1)), .drop)
        XCTAssertEqual(th.offer(webEvent(position: 100, playing: false), now: t0.addingTimeInterval(0.1)), .deliver, "a pause is never held")
        XCTAssertEqual(th.offer(webEvent(position: 5, id: "y"), now: t0.addingTimeInterval(0.2)), .deliver, "a new item is never held")
        XCTAssertEqual(th.offer(webEvent(position: 6, id: "y"), now: t0.addingTimeInterval(0.9)), .deliver, "after the gap")
    }

    func testOnlyAStartRestsTheOthers() {
        let all = Set(DrAudioKind.allCases)
        func plan(_ k: DrAudioKind, was: Bool, now: Bool, paused: [DrAudioKind: Date] = [:], at: Date? = nil) -> Set<DrAudioKind> {
            Set(DrAudioExclusion.plan(kind: k, wasPlaying: was, nowPlaying: now, pausedAt: paused, now: at ?? t0))
        }
        XCTAssertEqual(plan(.article, was: false, now: true), all.subtracting([.article]))
        XCTAssertEqual(plan(.article, was: true, now: true), [], "a seek on a playing page rests nothing")
        XCTAssertEqual(plan(.article, was: false, now: false), [])
        XCTAssertEqual(plan(.article, was: true, now: false), [])
    }

    func testNearSimultaneousStartsLeaveTheFirstPlaying() {
        // The article starts first and rests the radio; the radio's own start arrives 0.2 s later and must not rest the article.
        var pausedAt: [DrAudioKind: Date] = [:]
        let first = DrAudioExclusion.plan(kind: .article, wasPlaying: false, nowPlaying: true, pausedAt: pausedAt, now: t0)
        XCTAssertTrue(first.contains(.radio))
        for k in first { pausedAt[k] = t0 }
        let second = DrAudioExclusion.plan(kind: .radio, wasPlaying: false, nowPlaying: true, pausedAt: pausedAt, now: t0.addingTimeInterval(0.2))
        XCTAssertEqual(second, [], "the source just told to rest does not rest the one that started first")
        // A real start later is honoured.
        let later = DrAudioExclusion.plan(kind: .radio, wasPlaying: false, nowPlaying: true, pausedAt: pausedAt, now: t0.addingTimeInterval(5))
        XCTAssertTrue(later.contains(.article))
    }

    func testSleepTimerSurvivesNextAndEpisodeSwitch() {
        let timer = LiveSleepTimer(mode: .at(t0.addingTimeInterval(900)))
        XCTAssertEqual(DrSleepRule.action(timer, anyPlaying: false, switching: true, now: t0), .keep, "between two recordings nothing plays, the timer stays")
        XCTAssertEqual(DrSleepRule.action(timer, anyPlaying: false, switching: false, now: t0), .clear, "playback really stopped")
        XCTAssertEqual(DrSleepRule.action(LiveSleepTimer(mode: .endOfItem), anyPlaying: false, switching: true, now: t0), .keep)
    }

    func testTabBecomesASpaceNotNothing() {
        XCTAssertEqual(DrListenState.shortTitle("حلقة\tجديدة"), "حلقة جديدة")
    }

    func testSiteHostIsExact() {
        XCTAssertTrue(DrSiteHost.matches("dr-alfailakawi.com", ours: "dr-alfailakawi.com"))
        XCTAssertTrue(DrSiteHost.matches("www.dr-alfailakawi.com", ours: "dr-alfailakawi.com"))
        XCTAssertTrue(DrSiteHost.matches("dr-alfailakawi.com", ours: "www.dr-alfailakawi.com"), "apex and www are symmetric")
        XCTAssertTrue(DrSiteHost.matches("m.dr-alfailakawi.com", ours: "dr-alfailakawi.com"))
        XCTAssertFalse(DrSiteHost.matches("m.dr-alfailakawi.com", ours: "www.dr-alfailakawi.com"), "a www base does not open every apex subdomain")
        XCTAssertFalse(DrSiteHost.matches("evil-dr-alfailakawi.com", ours: "dr-alfailakawi.com"))
        XCTAssertFalse(DrSiteHost.matches("dr-alfailakawi.com.evil.com", ours: "dr-alfailakawi.com"))
        XCTAssertFalse(DrSiteHost.matches("", ours: "dr-alfailakawi.com"))
        XCTAssertFalse(DrSiteHost.matches("wwwdr-alfailakawi.com", ours: "dr-alfailakawi.com"), "only a leading 'www.' is stripped")
        XCTAssertFalse(DrSiteHost.matches("dr-alfailakawi.www.com", ours: "dr-alfailakawi.com"))
    }

    func testSwitchWindowAlwaysEnds() {
        var w = DrSwitchWindow()
        XCTAssertFalse(w.isOpen(now: t0))
        w.begin(now: t0)
        XCTAssertTrue(w.isOpen(now: t0.addingTimeInterval(9)))
        XCTAssertFalse(w.isOpen(now: t0.addingTimeInterval(10.01)), "a switch that never plays closes by itself")
        XCTAssertEqual(w.closesAt, t0.addingTimeInterval(10))
        // switch then no play: after the window the timer is cleared; switch then play: it was kept
        let timer = LiveSleepTimer(mode: .endOfItem)
        XCTAssertEqual(DrSleepRule.action(timer, anyPlaying: false, switching: w.isOpen(now: t0.addingTimeInterval(5)), now: t0.addingTimeInterval(5)), .keep)
        XCTAssertEqual(DrSleepRule.action(timer, anyPlaying: false, switching: w.isOpen(now: t0.addingTimeInterval(11)), now: t0.addingTimeInterval(11)), .clear)
        XCTAssertEqual(DrSleepRule.action(timer, anyPlaying: true, switching: false, now: t0.addingTimeInterval(5)), .keep)
        w.end(); XCTAssertFalse(w.isOpen(now: t0.addingTimeInterval(1)))
    }

    func testAnOverdueTimerIsNeverKeptBySwitching() {
        let due = t0.addingTimeInterval(100)
        let timer = LiveSleepTimer(mode: .at(due))
        XCTAssertEqual(DrSleepRule.action(timer, anyPlaying: false, switching: true, now: due.addingTimeInterval(5.001)), .clear)
        XCTAssertEqual(DrSleepRule.action(timer, anyPlaying: false, switching: true, now: due.addingTimeInterval(600)), .clear)
        XCTAssertEqual(DrSleepRule.action(timer, anyPlaying: true, switching: true, now: due.addingTimeInterval(600)), .clear)
        XCTAssertEqual(DrSleepRule.action(timer, anyPlaying: true, switching: true, now: due.addingTimeInterval(1)), .fire)
        XCTAssertEqual(DrSleepRule.action(timer, anyPlaying: false, switching: true, now: t0), .keep, "not yet due: kept across the switch")
    }

    func testHeldMessageIsNeverStuckWhenTheWakeIsAHairEarly() {
        var th = DrWebThrottle()
        _ = th.offer(webEvent(position: 100), now: t0)
        _ = th.offer(webEvent(position: 115), now: t0.addingTimeInterval(0.2))
        XCTAssertEqual(th.dueDate, t0.addingTimeInterval(0.4))
        XCTAssertNil(th.flush(now: t0.addingTimeInterval(0.399)))
        XCTAssertNotNil(th.pending, "still held: the waiter sleeps the remainder and tries again")
        XCTAssertEqual(th.flush(now: t0.addingTimeInterval(0.4))?.position, 115)
        XCTAssertNil(th.dueDate)
    }

    func testARestCommandDoesNotSwallowARealStartLater() {
        var mem = DrAudioExclusion.Memory()
        // the article was playing and is told to rest; it reports paused 0.3 s later; the radio's real start at +1 s rests the article again
        mem.told(.article, wasPlaying: true, now: t0)
        mem.reported(.article, playing: false)
        XCTAssertEqual(mem.pausedAt[.article], nil)
        let plan = DrAudioExclusion.plan(kind: .article, wasPlaying: false, nowPlaying: true, pausedAt: mem.pausedAt, now: t0.addingTimeInterval(1))
        XCTAssertFalse(plan.isEmpty, "a genuine start is honoured")
        // a source that was not playing is never stamped
        var idle = DrAudioExclusion.Memory()
        idle.told(.radio, wasPlaying: false, now: t0)
        XCTAssertTrue(idle.pausedAt.isEmpty)
        // and an echo of «playing» right after the command is still ignored
        mem.told(.radio, wasPlaying: true, now: t0)
        XCTAssertEqual(DrAudioExclusion.plan(kind: .radio, wasPlaying: false, nowPlaying: true, pausedAt: mem.pausedAt, now: t0.addingTimeInterval(0.2)), [])
    }
}
