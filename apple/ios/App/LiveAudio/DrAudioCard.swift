import Foundation

// MARK: - The listening card, as the calm charter wants it (pure: no ActivityKit, no UI, no sound, no network)
//
// One Live Activity for the whole app, three sources that can feed it: a recording of the council played by the native player
// (`listen`), an article read aloud on the site's player (`article`), and the radio (`radio`). `LivePriorityEngine` picks the one
// that gets the card; the others are only the number in the chip («و1 غيرها»). The rules of its life come from the kit
// (`LiveLifetime`, `LiveHideMemory`, `LiveCalmSettings`, `LiveSleepTimer`). Nothing here plays anything: the controls on the card
// are app-supplied intents (`DrLiveIntents.swift`) that reach the player that is really playing.
// The kit files this uses are compiled next to it in the app, the widget and the tests (`LiveKitCalm`, `LiveKitCalmState`, `LiveKitPatterns`).

/// What can feed the card. The raw value is the static kind label the person's switches and the counters use (never an id).
enum DrAudioKind: String, CaseIterable, Equatable {
    case listen, article, radio

    /// The written order of charter section 6.3 for the visitor: the council first, then the articles, then the radio.
    var rank: Int {
        switch self {
        case .listen: return 1
        case .article: return 2
        case .radio: return 3
        }
    }

    /// The SF Symbol of the app's card for this kind (system symbols only: no logo).
    var symbol: String {
        switch self {
        case .listen: return "waveform"
        case .article: return "text.book.closed.fill"
        case .radio: return "dot.radiowaves.left.and.right"
        }
    }

    /// The card's key (`LiveCard.key`): one live card per key. A council recording keeps its slug as the key (older builds did),
    /// the others are fixed words, so the radio changing its item is an update of one card, never a new card.
    func cardKey(id: String) -> String {
        switch self {
        case .listen: return id
        case .article: return "article:" + id
        case .radio: return "radio"
        }
    }
}

/// Phase 10 (charter 4.4 to 4.6) for this app, pure.
///
/// Celebration: NONE. Charter 4.4 names four happy endings («تم التوصيل»، «تم اختبارك»، «رجع يعمل»، «تم التسليم») and a finished recording, a
/// finished article or a stopped radio is none of them, so nothing here asks the kit's celebration gate to play and the card's finished
/// state stays the still «انتهى» it always was. Seasons: Ramadan only, computed on the device by the kit's table; this app injects no exam
/// or competition dates (it has none of its own), so those seasons never happen.
enum DrAudioPhase10 {
    /// Hard kill flag (compile time). A widget extension cannot read a per-person switch without App Groups (this app has none), so
    /// rollback is this one line, not a setting. `false` draws the card exactly as it was before Phase 10.
    static let seasonsEnabled = true

    /// The season's look for `now`: the Ramadan moon, or nil (no season, or the flag is off). Never an exam or competition touch.
    static func season(now: Date, timeZone: TimeZone = .current, enabled: Bool = seasonsEnabled) -> LiveSeasonVisual? {
        guard enabled else { return nil }
        let season = LiveSeasonCalendar.current(now: now, windows: LiveSeasonWindows(), timeZone: timeZone)
        return season == .ramadan ? LiveSeasonVisual.of(season) : nil
    }
}

/// The charter's constants for this app, in one place so the tests and the settings page read the same numbers.
enum DrAudioCalm {
    /// The kinds this app registers with the kit (`LiveMetrics.record(... allowed:)`, the settings page). Fixed labels only.
    static let kinds: Set<String> = Set(DrAudioKind.allCases.map(\.rawValue))
    /// How long «انتهى» stays on the Lock Screen after a recording ran to its end (rule 5). The kit allows up to 30 minutes.
    static let policy = LiveLifetimePolicy(finalLinger: 180, hideNumberAfterStale: 30 * 60)
    /// Nobody needs a sound from a recording: there is no decisive moment, so no card of this app ever alerts (rule 3).
    static func alertVerdict(settings: LiveCalmSettings, kind: DrAudioKind, now: Date, calendar: Calendar = .current) -> LiveAlertVerdict {
        LiveAlertPolicy.verdict(decisive: false, kindAlertsOn: settings.alertsAllowed(kind: kind.rawValue), quiet: settings.quiet,
                                now: now, calendar: calendar)
    }
    /// Rules 10 and 11: when the card is not showing there is no ordinary notification in its place either (nothing here is decisive).
    static func fallback(settings: LiveCalmSettings, cardVisible: Bool, kind: DrAudioKind, now: Date) -> LiveDelivery {
        settings.fallback.delivery(cardVisible: cardVisible, alreadyNotified: false,
                                   verdict: alertVerdict(settings: settings, kind: kind, now: now))
    }
}

// MARK: - The sleep timer on the card (one button: it steps through the choices)

enum DrSleepChoice: Int, CaseIterable, Equatable {
    case off, minutes15, minutes30, minutes60, endOfItem

    /// The next press of the button. After the last one the timer is off again.
    var next: DrSleepChoice { DrSleepChoice(rawValue: (rawValue + 1) % DrSleepChoice.allCases.count) ?? .off }

    func timer(from now: Date) -> LiveSleepTimer {
        switch self {
        case .off: return LiveSleepTimer()
        case .minutes15: return .after(minutes: 15, from: now)
        case .minutes30: return .after(minutes: 30, from: now)
        case .minutes60: return .after(minutes: 60, from: now)
        case .endOfItem: return LiveSleepTimer(mode: .endOfItem)
        }
    }
}

/// What the sleep timer must do now (pure, so a late resume can never pause the sound the person just started).
enum DrSleepRule {
    enum Action: Equatable { case keep, clear, fire }
    /// A timer that came due while the app was not running is over: it is cleared, never fired on a fresh play. Only a timer that is
    /// due within the last few seconds while something plays fires. A timer with nothing playing is cleared (playback stopped).
    static let grace: TimeInterval = 5
    static func action(_ timer: LiveSleepTimer, anyPlaying: Bool, switching: Bool = false, now: Date) -> Action {
        switch timer.mode {
        case .off: return .keep
        case .endOfItem:
            // `switching` (Next or another recording) waives only the «nothing plays» clear: the old one stopped, the new one is coming.
            return anyPlaying || switching ? .keep : .clear
        case .at(let date):
            // A timer that is due is judged first, switching or not: it fires if something plays and it is fresh, else it is over
            // (a timer that expires inside the switch window with nothing playing has nothing to pause: it ends, it is not kept).
            if date <= now { return anyPlaying && now.timeIntervalSince(date) <= grace ? .fire : .clear }
            return anyPlaying || switching ? .keep : .clear
        }
    }
}

/// The few seconds between «Next» (or another recording) and the new sound, in which a running sleep timer is kept. It always ends:
/// by the new item playing, or by `length` passing (the controller wakes then), so a switch that never plays cannot keep a timer armed.
struct DrSwitchWindow: Equatable {
    static let length: TimeInterval = 10
    private(set) var since: Date?
    mutating func begin(now: Date) { since = now }
    mutating func end() { since = nil }
    func isOpen(now: Date) -> Bool { since.map { now.timeIntervalSince($0) < Self.length } ?? false }
    var closesAt: Date? { since?.addingTimeInterval(Self.length) }
}

/// One sound at a time: which kinds must pause when `kind` starts.
enum DrAudioExclusion {
    static func toPause(whenStarting kind: DrAudioKind) -> [DrAudioKind] { DrAudioKind.allCases.filter { $0 != kind } }

    /// How long a source that was just told to pause is expected to still report «playing» (its last message before it rests).
    static let echo: TimeInterval = 1.5

    /// Remembers which sources were just told to rest. Only a source that was really playing is stamped, and the stamp ends as soon as
    /// that source reports that it stopped, so a genuine start a moment later is never swallowed.
    struct Memory: Equatable {
        private(set) var pausedAt: [DrAudioKind: Date] = [:]
        mutating func told(_ kind: DrAudioKind, wasPlaying: Bool, now: Date) { if wasPlaying { pausedAt[kind] = now } }
        mutating func reported(_ kind: DrAudioKind, playing: Bool) { if !playing { pausedAt[kind] = nil } }
    }

    /// What to pause for one message: only a transition to playing starts a sound, and a source we just paused is not a new start
    /// (so two near-simultaneous starts end with the first one playing, never both paused).
    static func plan(kind: DrAudioKind, wasPlaying: Bool, nowPlaying: Bool, pausedAt: [DrAudioKind: Date], now: Date) -> [DrAudioKind] {
        guard nowPlaying, !wasPlaying else { return [] }
        if let t = pausedAt[kind], now.timeIntervalSince(t) < echo { return [] }
        return toPause(whenStarting: kind)
    }
}

// MARK: - The moments that could be the card

/// One source's listening moment, as the hub keeps it.
struct DrAudioSnapshot: Equatable {
    var kind: DrAudioKind
    /// The card's key (`DrAudioKind.cardKey`).
    var key: String
    /// Names this listening session. A hidden session stays hidden; the same item heard again later is a new session (rule 6).
    var session: String
    var state: DrListenState
    var touchedAt: Date

    var eventKey: String { key + "#" + session }
}

struct DrAudioDecision: Equatable {
    /// The moment that gets the card, and the content to show (its state with the chip and the sleep timer applied).
    var primary: DrAudioSnapshot?
    var content: DrListenState?
    /// What the lifetime rules say about the primary: live, stale, lingering (a final «انتهى» on screen) or dismissed.
    var life: LiveLifetime.State?
    /// Kinds whose snapshot is over (dismissed by the lifetime rules) and must be forgotten by the hub.
    var forget: [DrAudioKind]
}

enum DrAudioHub {
    /// How long after an item finished a late "paused at the end" message is still the same finished card (order-independent).
    static let recentFinish: TimeInterval = 300

    /// A source that keeps the same item (key) within an hour stays one session; a new item, a source that was gone, or a long gap is a new one.
    /// A recording that rests at its very end is finished (never a live card with live buttons), whichever message said so first.
    static func merge(existing: DrAudioSnapshot?, kind: DrAudioKind, key: String, state: DrListenState, now: Date) -> DrAudioSnapshot {
        var s = state
        let nearEnd = !s.ticking && !s.playing && s.duration - s.position < 1
        if let e = existing, e.key == key, let f = e.state.finishedAt, now.timeIntervalSince(f) < recentFinish {
            // «End» then «paused near the end» (or the other way round): one finished card, never a new live session.
            if s.finishedAt != nil { return DrAudioSnapshot(kind: kind, key: key, session: e.session, state: s, touchedAt: now) }
            if nearEnd { return e }
        }
        if s.finishedAt == nil, nearEnd { s.finishedAt = now; s.anchor = now }
        if let e = existing, e.key == key, !e.state.isFinished, now.timeIntervalSince(e.touchedAt) < DrListenState.abandonedAfter {
            return DrAudioSnapshot(kind: kind, key: key, session: e.session, state: s, touchedAt: now)
        }
        return DrAudioSnapshot(kind: kind, key: key, session: String(Int(now.timeIntervalSince1970)), state: s, touchedAt: now)
    }

    /// The lifetime of one snapshot (rules 5 and 13). A resting card nobody came back to is over; a finished one lingers.
    static func life(_ s: DrAudioSnapshot, now: Date) -> LiveLifetime.State {
        let st = s.state
        if !st.isFinished, !st.isLive(at: now) { return .dismissed }
        if st.isAbandoned(at: now) { return .dismissed }
        return LiveLifetime.state(isFinal: st.isFinished, finalAt: st.finishedAt, staleDate: st.staleDate, now: now, policy: DrAudioCalm.policy)
    }

    static func candidate(_ s: DrAudioSnapshot, now: Date) -> LiveCandidate {
        let st = s.state
        let running = st.playing && !st.isFinished
        // What is playing now counts as the one that ends soonest; what rests, or already ended, is only followed.
        return LiveCandidate(
            key: s.key, kind: s.kind.rawValue,
            priority: running ? .endsSoonest : .followOnly,
            endsAt: running ? st.endDate : nil,
            rank: s.kind.rank,
            // The most recently touched first, whatever the input order.
            tiebreak: String(format: "%020d", max(0, Int.max / 2 - Int(s.touchedAt.timeIntervalSince1970))),
            eventKey: s.eventKey)
    }

    /// Rules 1, 2, 5, 6: one card, the highest in the written order, none that was hidden or switched off, none that is over.
    static func decide(_ snapshots: [DrAudioSnapshot], hide: LiveHideMemory, settings: LiveCalmSettings, sleep: LiveSleepTimer,
                       now: Date, english: Bool) -> DrAudioDecision {
        var alive: [DrAudioSnapshot] = []
        var forget: [DrAudioKind] = []
        for s in snapshots {
            if life(s, now: now) == .dismissed { forget.append(s.kind) } else { alive.append(s) }
        }
        let byKey = Dictionary(alive.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        let pick = LivePriorityEngine.pick(alive.map { candidate($0, now: now) }, hide: hide, settings: settings)
        guard let primary = pick.primary.flatMap({ byKey[$0.key] }) else {
            return DrAudioDecision(primary: nil, content: nil, life: nil, forget: forget.sorted { $0.rawValue < $1.rawValue })
        }
        var content = primary.state
        content.chip = pick.chip(english: english) ?? ""
        switch sleep.mode {
        case .off: content.sleepAt = nil; content.sleepAtEnd = false
        case .endOfItem: content.sleepAt = nil; content.sleepAtEnd = true
        case let .at(date): content.sleepAt = date; content.sleepAtEnd = false
        }
        return DrAudioDecision(primary: primary, content: content, life: life(primary, now: now),
                               forget: forget.sorted { $0.rawValue < $1.rawValue })
    }
}

extension DrAudioHub {
    /// The moment that has the card now (nil when nothing should show). The buttons go to it.
    static func primary(_ snapshots: [DrAudioSnapshot], hide: LiveHideMemory, settings: LiveCalmSettings, now: Date) -> DrAudioSnapshot? {
        decide(snapshots, hide: hide, settings: settings, sleep: LiveSleepTimer(), now: now, english: false).primary
    }

    /// The next time the app must look at the cards again without being told: a clock that runs out, a final state that leaves, a
    /// resting card that nobody came back to. Nil when nothing needs it.
    static func nextWake(_ snapshots: [DrAudioSnapshot], now: Date) -> Date? {
        var times: [Date] = []
        for s in snapshots {
            let st = s.state
            if let f = st.finishedAt { times.append(f.addingTimeInterval(DrAudioCalm.policy.finalLinger)) }
            else if st.ticking { times.append(st.endDate.addingTimeInterval(1)) }
            else { times.append(st.anchor.addingTimeInterval(st.abandonedAfterSeconds)) }
        }
        return times.filter { $0 > now }.min()
    }
}

// MARK: - The card's picture, from the kit's audio pattern

enum DrAudioCard {
    /// The kit's audio model for a state: where it is, whether it plays, whether there is a next item, the sleep timer.
    static func model(_ s: DrListenState, now: Date) -> LiveAudio {
        var sleep = LiveSleepTimer()
        if s.sleepAtEnd { sleep = LiveSleepTimer(mode: .endOfItem) }
        else if let at = s.sleepAt, at.timeIntervalSince(now) >= 1 { sleep = LiveSleepTimer(mode: .at(at)) }
        return LiveAudio(title: s.title, position: s.isFinished ? s.duration : s.position, duration: s.duration, isPlaying: s.ticking,
                         hasNext: s.hasNext && s.kind == "listen", sleep: sleep, positionAsOf: s.anchor)
    }

    /// The summary every still surface (and the compact island) draws. A stale card is drawn old, never as fresh (rule 13).
    static func summary(_ s: DrListenState, stale: Bool, now: Date) -> LivePatternSummary {
        var out = model(s, now: now).summary(now: now, english: s.english)
        out.stateWord = s.statusWord
        out.chip = s.chip.isEmpty ? nil : s.chip
        if stale { out.isOld = true; out.tone = .muted }
        if let title = s.upcomingRadioTitle(now: now, stale: stale), out.footnote == nil {
            out.footnote = (s.english ? "Next: " : "بعدها: ") + title
        }
        if s.loading { out.compactValue = ""; out.compactGlyph = "hourglass" }
        return out
    }

    /// The controls the card offers for a state: a radio is a live broadcast (no back, forward or next), a card that finished
    /// offers none. The sleep timer is offered while something is playing or resting.
    static func controls(_ s: DrListenState) -> [LiveAudioControl] {
        if s.isFinished { return [] }
        switch s.kind {
        case "radio": return [.playPause, .sleep]
        case "article": return [.back15, .playPause, .forward15, .sleep]
        default: return s.hasNext ? [.back15, .playPause, .forward15, .next, .sleep] : [.back15, .playPause, .forward15, .sleep]
        }
    }
}

/// The app's identity on the card, from its existing colours (the site's ember on its deep ground). No image, no logo.
enum DrAudioIdentity {
    static let ember = (r: 0.84, g: 0.72, b: 0.56)   // #D6B78F, the site's ember on dark
    static let sky = (r: 0.55, g: 0.70, b: 0.90)     // DrPalette.sky
}

// MARK: - Every string a card can put on a Lock Screen (the privacy review)

enum DrAudioPrivacy {
    /// Every piece of text a state can show on any surface, in its own language. The review in the PR is this list, and the
    /// test fails if a string appears that is not one of: a public title, a fixed word, a time, or the chip.
    static func lockScreenStrings(_ s: DrListenState, now: Date) -> [String] {
        var out = [s.title, s.statusWord, s.kindWord]
        if !s.chapter.isEmpty { out.append(s.chapter) }
        if !s.nextTitle.isEmpty { out.append(s.nextTitle) }
        if !s.chip.isEmpty { out.append(s.chip) }
        if s.sleepAtEnd { out.append(s.english ? "Sleep at the end" : "نوم عند نهاية المقطع") }
        else if s.sleepAt != nil { out.append(s.english ? "Sleep in" : "نوم بعد") }
        if s.kind == "radio", !s.nextTitle.isEmpty { out.append(s.english ? "Next" : "بعدها") }
        out.append(s.english ? "May be out of date" : "قد لا تكون الحالة محدّثة")
        return out
    }
}
