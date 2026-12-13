import Foundation

// MARK: - What Dr. Ahmad's app says on the wrist (the reading, both ends)
//
// The watch is a remote for the iPhone's sound and a short list of what to hear next. It never plays anything itself
// (see `DrWristFlags.standalonePlayback`), it has no sign-in and it makes no network calls.
//
// The iPhone builds one `WatchSnapshot` (the shared kit's wire format) from what it already holds:
//   • what is being heard now: the one listening moment the Lock Screen card shows (`DrLive`, the single place every
//     player reports to: the council recordings, an article read aloud, the radio). Its public title, its kind, where it is,
//     whether it plays, the sleep timer;
//   • «أكمل الاستماع»: the last council recording the person played and how much of it is left;
//   • the newest council recording (its public title and the day it was published), and today's article (its title only);
//   • the hour the person usually starts listening (counted on the iPhone from their own starts, never sent anywhere else).
// Every item is a kit `WatchItem` with a fixed `source` ("np", "ls:resume", "ls:latest", "ls:article"); the few facts
// that are not items ride in `term` as `d1;nx=1;sl=0;ot=0;hb=21`. Foundation only, so the unit tests run it.
// Never on the wrist: the text of a book, mail, a message, anything typed by a person, an amount, a name.

/// Owner decision §9.5 (may sound play from the watch without the iPhone?) is not answered. Until it is, the watch only
/// controls the iPhone's player. Nothing on the watch plays sound; there is no code path for it to switch on.
enum DrWristFlags {
    static let standalonePlayback = false
}

/// What is being heard (the same three words as the iPhone's `DrAudioKind`).
enum DrWristKind: String, CaseIterable, Equatable {
    case listen, article, radio

    /// A live broadcast has no back, forward or next.
    var canSeek: Bool { self != .radio }
}

enum DrWristPlayState: String, CaseIterable, Equatable {
    case playing, paused, loading, finished
}

enum DrWristSleep: Equatable {
    case off
    case at(Date)
    case endOfItem

    /// `0` off, `e` at the end of the item, else the moment as whole seconds since 1970.
    var wire: String {
        switch self {
        case .off: return "0"
        case .endOfItem: return "e"
        case .at(let d): return String(Int(d.timeIntervalSince1970.rounded()))
        }
    }

    init(wire: String) {
        if wire == "e" { self = .endOfItem; return }
        if let n = Int(wire), n > 0 { self = .at(Date(timeIntervalSince1970: TimeInterval(n))); return }
        self = .off
    }
}

/// The one listening moment the iPhone's card shows, as the watch is told it.
struct DrWristNowPlaying: Equatable {
    var kind: DrWristKind
    /// The public title (an episode's, an article's, the programme on air). Clipped by the kit to 80 characters.
    var title: String
    var duration: TimeInterval
    /// Where it was at `anchor`.
    var position: TimeInterval
    var anchor: Date
    var state: DrWristPlayState
    var hasNext: Bool = false
    var sleep: DrWristSleep = .off
    /// Other sources that report sound at the same time (the card's «و1 غيرها»); the iPhone plays one at a time.
    var others: Int = 0

    /// Where a playing item would have started had it never paused.
    var origin: Date { anchor.addingTimeInterval(-position) }
    /// The moment it reaches its end if it keeps playing.
    var end: Date { origin.addingTimeInterval(duration) }

    func elapsed(at now: Date) -> TimeInterval {
        let e = state == .playing ? now.timeIntervalSince(origin) : (state == .finished ? duration : position)
        return min(max(e, 0), duration)
    }

    func remaining(at now: Date) -> TimeInterval { max(duration - elapsed(at: now), 0) }

    func fraction(at now: Date) -> Double { duration > 0 ? elapsed(at: now) / duration : 0 }

    /// How long a resting item stays on the wrist (the card's own rule: a paused recording an hour, the radio two minutes).
    var restsFor: TimeInterval { kind == .radio ? DrWrist.radioRestsFor : DrWrist.restsFor }
}

/// «أكمل الاستماع»: the last council recording and what is left of it.
struct DrWristResume: Equatable {
    var title: String
    var remaining: TimeInterval
}

/// The newest council recording: its title, the day it was published and its length.
struct DrWristLatest: Equatable {
    var title: String
    /// The start of its publication day.
    var day: Date
    var duration: TimeInterval
}

/// Today's article (the iPhone widget's «مقال اليوم»): its title only, and the day it belongs to.
struct DrWristArticle: Equatable {
    var title: String
    var dayStart: Date
    var dayEnd: Date
}

/// Everything the iPhone hands over in one reading.
struct DrWristReading: Equatable {
    var nowPlaying: DrWristNowPlaying?
    var resume: DrWristResume?
    var latest: DrWristLatest?
    var article: DrWristArticle?
    /// The hour (0 to 23, the iPhone's clock) the person usually starts listening; nil until it is clear.
    var habitHour: Int?
}

// MARK: - The facts that are not items

struct DrWristFacts: Equatable {
    var hasNext = false
    var sleep: DrWristSleep = .off
    var others = 0
    var habitHour: Int?

    static let tag = "d1"

    var term: String {
        var parts = [Self.tag, "nx=\(hasNext ? 1 : 0)", "sl=\(sleep.wire)", "ot=\(min(max(others, 0), 9))"]
        if let h = habitHour, (0...23).contains(h) { parts.append("hb=\(h)") }
        return parts.joined(separator: ";")
    }

    init(hasNext: Bool = false, sleep: DrWristSleep = .off, others: Int = 0, habitHour: Int? = nil) {
        self.hasNext = hasNext; self.sleep = sleep; self.others = others; self.habitHour = habitHour
    }

    /// Anything that is not this version's term reads as «no facts», never as a guess.
    init?(term: String) {
        let parts = term.split(separator: ";").map(String.init)
        guard parts.first == Self.tag else { return nil }
        var f = DrWristFacts()
        for p in parts.dropFirst() {
            let kv = p.split(separator: "=", maxSplits: 1).map(String.init)
            guard kv.count == 2 else { continue }
            switch kv[0] {
            case "nx": f.hasNext = kv[1] == "1"
            case "sl": f.sleep = DrWristSleep(wire: kv[1])
            case "ot": f.others = min(max(Int(kv[1]) ?? 0, 0), 9)
            case "hb": if let h = Int(kv[1]), (0...23).contains(h) { f.habitHour = h }
            default: break
            }
        }
        self = f
    }
}

// MARK: - The iPhone side

enum DrWristBuilder {
    static let nowSource = "np"
    static let resumeSource = "ls:resume"
    static let latestSource = "ls:latest"
    static let articleSource = "ls:article"
    /// List entries that have no time of their own sit at the start of 1970 (the kit's timeline ignores them).
    static let markerStart = Date(timeIntervalSince1970: 0)
    static let markerEnd = Date(timeIntervalSince1970: 1)

    static func snapshot(_ r: DrWristReading, readAt: Date, now: Date, zone: TimeZone) -> WatchSnapshot {
        var items: [WatchItem] = []
        var facts = DrWristFacts(habitHour: r.habitHour)
        if let np = r.nowPlaying, np.duration >= 1 {
            facts.hasNext = np.hasNext && np.kind == .listen
            facts.sleep = np.sleep
            facts.others = np.others
            items.append(WatchItem(id: nowSource, source: nowSource, title: np.title, code: np.kind.rawValue, place: "",
                                   start: np.origin, end: np.end, state: np.state.rawValue,
                                   count: Int(min(max(np.position, 0), np.duration).rounded(.down))))
        }
        if let res = r.resume, res.remaining >= 60 {
            items.append(WatchItem(id: resumeSource, source: resumeSource, title: res.title, code: DrWristKind.listen.rawValue, place: "",
                                   start: markerStart, end: markerEnd, count: Int(res.remaining.rounded(.down))))
        }
        if let l = r.latest {
            items.append(WatchItem(id: latestSource, source: latestSource, title: l.title, code: DrWristKind.listen.rawValue, place: "",
                                   start: l.day, end: l.day.addingTimeInterval(DrWrist.newFor), count: Int(max(l.duration, 0).rounded(.down))))
        }
        if let a = r.article, a.dayEnd > a.dayStart {
            items.append(WatchItem(id: articleSource, source: articleSource, title: a.title, code: DrWristKind.article.rawValue, place: "",
                                   start: a.dayStart, end: a.dayEnd))
        }
        return .make(readAt: readAt, sentAt: now, zone: zone, term: facts.term, weekend: false, all: items, badge: nil)
    }
}

// MARK: - The wrist side

enum DrWristFace: Equatable {
    /// Something is playing, resting, or just finished on the iPhone.
    case nowPlaying(DrWristNowPlaying)
    /// A council recording published within two days.
    case newEpisode(DrWristLatest)
    /// The last recording can be continued.
    case resume(DrWristResume)
    /// Nothing is playing and nothing is new: the app's name and «استمع».
    case idle
    /// Nothing from the iPhone yet, or a reading too old to say anything from.
    case state(WatchDay)
}

enum DrWrist {
    /// A resting recording or article stays this long (the Lock Screen card's `abandonedAfter`); the radio much less.
    static let restsFor: TimeInterval = 3600
    static let radioRestsFor: TimeInterval = 120
    /// «انتهى» stays this long after the end (the card's `finalLinger`).
    static let finishedFor: TimeInterval = 180
    /// A recording counts as new for two days from the start of the day it was published.
    static let newFor: TimeInterval = 2 * 24 * 3600
    /// What is playing is only trusted from a reading younger than this (the kit's counter rule).
    static let trustFor: TimeInterval = WatchKitFreshness.counterTrustFor
    /// The list (resume, newest, today's article) is only offered from a reading younger than this.
    static let listFor: TimeInterval = 2 * 24 * 3600

    static func facts(of s: WatchSnapshot?) -> DrWristFacts {
        s.flatMap { DrWristFacts(term: $0.term) } ?? DrWristFacts()
    }

    private static func item(_ s: WatchSnapshot, _ source: String) -> WatchItem? { s.items.first { $0.source == source } }

    /// The moment on the iPhone, as it stands at `now`, or nil when there is none (or it is over, or too old to trust).
    static func nowPlaying(_ s: WatchSnapshot?, at now: Date) -> DrWristNowPlaying? {
        guard let s, s.status == .signedIn, WatchKitFreshness.age(of: s.readAt, at: now) <= trustFor,
              let i = item(s, DrWristBuilder.nowSource), let kind = DrWristKind(rawValue: i.code),
              let state = DrWristPlayState(rawValue: i.state) else { return nil }
        let f = facts(of: s)
        let duration = i.end.timeIntervalSince(i.start)
        let position = min(Double(i.count), duration)
        var np = DrWristNowPlaying(kind: kind, title: i.title, duration: duration, position: position,
                                   anchor: i.start.addingTimeInterval(position), state: state,
                                   hasNext: f.hasNext && kind == .listen, sleep: f.sleep, others: f.others)
        switch state {
        case .finished:
            return now.timeIntervalSince(np.anchor) <= finishedFor ? np : nil
        case .playing:
            if now < np.end { return np }
            // It ran out with no newer word from the iPhone: «انتهى» for a few minutes, never a frozen «0:00».
            guard now.timeIntervalSince(np.end) <= finishedFor else { return nil }
            np.state = .finished
            np.position = duration
            np.anchor = np.end
            return np
        case .paused, .loading:
            return now.timeIntervalSince(np.anchor) < np.restsFor ? np : nil
        }
    }

    static func listTrusted(_ s: WatchSnapshot, at now: Date) -> Bool {
        WatchKitFreshness.age(of: s.readAt, at: now) <= listFor
    }

    static func resume(_ s: WatchSnapshot?, at now: Date) -> DrWristResume? {
        guard let s, listTrusted(s, at: now), let i = item(s, DrWristBuilder.resumeSource), i.count >= 60 else { return nil }
        return DrWristResume(title: i.title, remaining: TimeInterval(i.count))
    }

    static func latest(_ s: WatchSnapshot?, at now: Date) -> DrWristLatest? {
        guard let s, listTrusted(s, at: now), let i = item(s, DrWristBuilder.latestSource) else { return nil }
        return DrWristLatest(title: i.title, day: i.start, duration: TimeInterval(i.count))
    }

    /// New: published within two days of `now` (and not in the future, which a wrong clock could say).
    static func isNew(_ l: DrWristLatest, at now: Date) -> Bool {
        now >= l.day && now < l.day.addingTimeInterval(newFor)
    }

    /// Today's article, only on its own day.
    static func article(_ s: WatchSnapshot?, at now: Date) -> DrWristArticle? {
        guard let s, let i = item(s, DrWristBuilder.articleSource), i.start <= now, now < i.end else { return nil }
        return DrWristArticle(title: i.title, dayStart: i.start, dayEnd: i.end)
    }

    /// The one thing the face shows: what is heard, else a new recording, else «أكمل الاستماع», else the app.
    static func face(_ s: WatchSnapshot?, at now: Date) -> DrWristFace {
        guard let s else { return .state(.waiting) }
        if let np = nowPlaying(s, at: now) { return .nowPlaying(np) }
        guard listTrusted(s, at: now) else { return .state(.stale(s.readAt)) }
        if let l = latest(s, at: now), isNew(l, at: now) { return .newEpisode(l) }
        if let r = resume(s, at: now) { return .resume(r) }
        return .idle
    }

    // MARK: The usual listening hour

    /// The window around the usual hour in which the Smart Stack may offer the card: a quarter hour before to an hour after.
    static func habitWindows(_ s: WatchSnapshot?, from now: Date) -> [DateInterval] {
        guard let s, let h = facts(of: s).habitHour, listTrusted(s, at: now),
              resume(s, at: now) != nil || latest(s, at: now) != nil else { return [] }
        let cal = s.calendar
        let today = cal.startOfDay(for: now)
        return [0, 1].compactMap { d -> DateInterval? in
            guard let day = cal.date(byAdding: .day, value: d, to: today),
                  let at = cal.date(bySettingHour: h, minute: 0, second: 0, of: day) else { return nil }
            let w = DateInterval(start: at.addingTimeInterval(-15 * 60), end: at.addingTimeInterval(3600))
            return w.end > now ? w : nil
        }
    }

    // MARK: Complications and the Smart Stack

    /// How much the Smart Stack wants the card at `now`: 1 while something plays, 0.6 for a new recording, 0.5 while one rests,
    /// 0.4 at the usual listening hour, 0.2 for «انتهى», 0 otherwise.
    static func relevance(_ s: WatchSnapshot?, at now: Date) -> Float {
        if let np = nowPlaying(s, at: now) {
            switch np.state {
            case .playing: return 1
            case .paused, .loading: return 0.5
            case .finished: return 0.2
            }
        }
        if let l = latest(s, at: now), isNew(l, at: now) { return 0.6 }
        if habitWindows(s, from: now).contains(where: { $0.contains(now) }) { return 0.4 }
        return 0
    }

    /// The spans the Smart Stack should consider: while something plays, while a recording is new, around the usual hour.
    static func relevantSpans(_ s: WatchSnapshot?, from now: Date) -> [DateInterval] {
        var out: [DateInterval] = []
        if let np = nowPlaying(s, at: now) {
            let until = np.state == .playing ? np.end : np.anchor.addingTimeInterval(np.state == .finished ? finishedFor : np.restsFor)
            if until > now { out.append(DateInterval(start: now, end: until)) }
        }
        if let l = latest(s, at: now), isNew(l, at: now) {
            out.append(DateInterval(start: now, end: l.day.addingTimeInterval(newFor)))
        }
        out += habitWindows(s, from: now).map { DateInterval(start: max($0.start, now), end: $0.end) }
        return out
    }

    /// When what the faces say changes: the end of what plays, the end of «انتهى», a resting item leaving, a recording no
    /// longer new, today's article leaving, the usual hour, and the next midnight. `now` comes first.
    static func timelineDates(_ s: WatchSnapshot?, from now: Date, limit: Int = 60) -> [Date] {
        guard let s else { return [now] }
        var dates: Set<Date> = [s.nextDay(after: now), s.readAt.addingTimeInterval(trustFor), s.readAt.addingTimeInterval(listFor)]
        if let np = nowPlaying(s, at: now) {
            switch np.state {
            case .playing: dates.formUnion([np.end, np.end.addingTimeInterval(finishedFor)])
            case .finished: dates.insert(np.anchor.addingTimeInterval(finishedFor))
            case .paused, .loading: dates.insert(np.anchor.addingTimeInterval(np.restsFor))
            }
        }
        if let l = latest(s, at: now) { dates.formUnion([l.day, l.day.addingTimeInterval(newFor)]) }
        if let a = article(s, at: now) { dates.insert(a.dayEnd) }
        for w in habitWindows(s, from: now) { dates.formUnion([w.start, w.end]) }
        return [now] + dates.filter { $0 > now }.sorted().prefix(max(limit - 1, 0))
    }
}

// MARK: - What the watch asks the iPhone to do

/// A button on the wrist. Every one goes to the iPhone's single entry point for sound (`DrLive`), which hands it to the player
/// that is really playing. Nothing here approves, deletes, pays or sends anything.
enum DrWristCommand: String, CaseIterable, Equatable {
    /// Play or pause, back 15 seconds, forward 15 seconds, the next recording, the sleep timer's next step.
    case toggle, back, forward, next, sleep
    /// «أكمل الاستماع»: the last council recording, from where it was left.
    case resume
    /// The newest council recording, from its start.
    case latest

    static let key = "dr.wrist.cmd"
    static let atKey = "dr.wrist.at"
    /// A command that waited longer than this (the watch was out of reach) is dropped, never played late.
    static let freshFor: TimeInterval = 10

    /// The message the watch sends (`sendMessage`, no reply handler).
    func message(at now: Date) -> [String: Any] { [Self.key: rawValue, Self.atKey: now.timeIntervalSince1970] }

    /// The command in a message from the watch, or nil (not ours, unknown, or too old).
    static func from(_ message: [String: Any], now: Date) -> DrWristCommand? {
        guard let raw = message[key] as? String, let c = DrWristCommand(rawValue: raw) else { return nil }
        if let at = message[atKey] as? Double, abs(now.timeIntervalSince1970 - at) > freshFor { return nil }
        return c
    }

    /// Whether the button means anything for what is heard now (a live broadcast has no back, forward or next).
    static func available(_ c: DrWristCommand, for np: DrWristNowPlaying?) -> Bool {
        switch c {
        case .resume, .latest: return true
        case .toggle: return np.map { $0.state != .finished } ?? false
        case .sleep: return np.map { $0.state == .playing } ?? false
        case .back, .forward: return np.map { $0.kind.canSeek && $0.state != .finished } ?? false
        case .next: return np.map { $0.hasNext && $0.kind == .listen } ?? false
        }
    }
}

// MARK: - The usual listening hour (kept on the iPhone only)

/// The moments the person started listening, kept on the iPhone. The usual hour is the hour of the day in which they
/// started on at least three different days within three weeks. Nothing about what was heard is kept: only the moments.
struct DrWristHabit: Codable, Equatable {
    var starts: [Date] = []

    static let keep = 40
    static let window: TimeInterval = 21 * 24 * 3600
    /// Starts closer than this to the previous one are the same sitting.
    static let sitting: TimeInterval = 30 * 60
    static let minDays = 3

    mutating func record(_ date: Date) {
        if let last = starts.last, date.timeIntervalSince(last) < Self.sitting, date >= last { return }
        starts.append(date)
        starts.sort()
        if starts.count > Self.keep { starts.removeFirst(starts.count - Self.keep) }
    }

    func usualHour(now: Date, zone: TimeZone) -> Int? {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        var days: [Int: Set<String>] = [:]
        for d in starts where d <= now && now.timeIntervalSince(d) <= Self.window {
            let h = cal.component(.hour, from: d)
            days[h, default: []].insert(WatchSnapshot.dayKey(d, zone: zone))
        }
        let best = days.filter { $0.value.count >= Self.minDays }.max { a, b in
            a.value.count != b.value.count ? a.value.count < b.value.count : a.key > b.key
        }
        return best?.key
    }
}
