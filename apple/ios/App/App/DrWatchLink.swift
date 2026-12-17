import Foundation
import WidgetKit
#if canImport(WatchConnectivity)
import WatchConnectivity
#endif

// MARK: - The Apple Watch, seen from the iPhone
//
// The watch is a remote for the ONE player hub the phone already has (`DrLive`): the council recordings play on the native
// player, an article read aloud and the radio play in the page, and `DrLive` is the only place that knows which of them is the
// moment. The watch reads that moment and sends its buttons back to the same place; it never talks to a player directly.
//
// What leaves the phone: the title of what is heard (an episode's own title, an article's title, the radio's), its length and
// position, play/pause, the sleep timer, the newest episode's title, today's article title, and the usual listening hour.
// Nothing else: no account, no name, no address, no message, no book text. The watch makes no network call.
// Playback stays on the phone: `DrWristFlags.standalonePlayback` is false (owner decision §9.5 not taken).

@MainActor
final class DrWatchLink {
    static let shared = DrWatchLink()
    private init() {}

    private let resumeKey = "dr.wrist.resume"
    private let habitKey = "dr.wrist.habit"
    private var wasPlaying = false
    private var lastResumeWrite: Date = .distantPast

    /// At launch, before `DrLive.start()`: the app may be started in the background only to answer the watch.
    func activate() {
        #if canImport(WatchConnectivity)
        WatchKitPhoneLink.shared.source = { now in DrWatchLink.shared.snapshot(at: now) }
        WatchKitPhoneLink.shared.onCommand = { message in
            guard let command = DrWristCommand.from(message, now: Date()) else { return }
            DrWatchLink.shared.perform(command)
        }
        WatchKitPhoneLink.shared.activate()
        #endif
    }

    // MARK: Changes on the phone

    /// The hub looked at the players again (a start, a pause, a seek, a new item, an end).
    func audioChanged(now: Date = Date()) {
        let moment = DrLive.shared.wristMoment(now: now)
        let playing = moment.map { $0.state.ticking && !$0.state.isFinished } ?? false
        if playing, !wasPlaying { recordHabit(now) }
        wasPlaying = playing
        rememberResume(now: now)
        push()
    }

    /// A new public reading (episodes, articles): the newest episode and today's article may have changed.
    func readingChanged() { push() }

    private func push() {
        #if canImport(WatchConnectivity)
        WatchKitPhoneLink.shared.schedulePush()
        #endif
    }

    // MARK: What the watch is told

    func snapshot(at now: Date) -> WatchSnapshot {
        DrWristBuilder.snapshot(reading(at: now), readAt: now, now: now, zone: .current)
    }

    func reading(at now: Date) -> DrWristReading {
        let episodes = DrNative.shared.cachedSnapshot.listen
        var r = DrWristReading()
        if let m = DrLive.shared.wristMoment(now: now) {
            r.nowPlaying = Self.nowPlaying(kind: m.kind, state: m.state, others: m.others,
                                           title: Self.title(of: m.kind, state: m.state, episodes: episodes))
        }
        if let saved = savedResume(), let e = episodes.first(where: { $0.s == saved.slug }),
           DrListening.resumePoint(position: saved.position, duration: saved.duration) != nil {
            r.resume = DrWristResume(title: e.t, remaining: max(saved.duration - saved.position, 0))
        }
        if let newest = Self.newest(episodes), let day = Self.kuwaitDay(of: newest.iso) {
            r.latest = DrWristLatest(title: newest.t, day: day, duration: TimeInterval(newest.dur))
        }
        if let a = DrShared.readBriefing()?.featured(now: now) {
            let end = DrBriefing.nextMidnight(after: now)
            r.article = DrWristArticle(title: a.title, dayStart: end.addingTimeInterval(-86_400), dayEnd: end)
        }
        r.habitHour = habit().usualHour(now: now, zone: .current)
        return r
    }

    static func nowPlaying(kind: DrAudioKind, state s: DrListenState, others: Int, title: String) -> DrWristNowPlaying {
        let k: DrWristKind = kind == .listen ? .listen : kind == .article ? .article : .radio
        let st: DrWristPlayState = s.isFinished ? .finished : s.loading ? .loading : s.playing ? .playing : .paused
        let sleep: DrWristSleep = s.sleepAtEnd ? .endOfItem : s.sleepAt.map { .at($0) } ?? .off
        return DrWristNowPlaying(kind: k, title: title, duration: s.duration, position: s.position, anchor: s.anchor, state: st,
                                 hasNext: s.hasNext, sleep: sleep, others: others)
    }

    /// An episode is named by its own title (not the long question it answers); an article or the radio by what the card says.
    private static func title(of kind: DrAudioKind, state: DrListenState, episodes: [DrEpisode]) -> String {
        if kind == .listen, let slug = DrLive.shared.snapshots[.listen]?.key, let e = episodes.first(where: { $0.s == slug }) { return e.t }
        return state.title
    }

    private static func newest(_ episodes: [DrEpisode]) -> DrEpisode? {
        episodes.filter { $0.iso.count >= 10 }.max { $0.iso < $1.iso }
    }

    /// The start of the Kuwait day an ISO date («2026-12-13…») names.
    static func kuwaitDay(of iso: String) -> Date? {
        guard iso.count >= 10 else { return nil }
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Asia/Kuwait")
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: String(iso.prefix(10)))
    }

    // MARK: Kept on the phone only

    private struct Resume: Codable { var slug: String; var position: Double; var duration: Double; var kuwaiti: Bool }

    private func savedResume() -> Resume? {
        if let r = UserDefaults.standard.data(forKey: resumeKey).flatMap({ try? JSONDecoder().decode(Resume.self, from: $0) }) { return r }
        // After a reinstall the defaults are gone but the widget's bookmark (keychain) is still there.
        return DrShared.readListenMark().map {
            Resume(slug: $0.slug, position: $0.finished ? $0.duration : $0.position, duration: $0.duration, kuwaiti: $0.kuwaiti ?? false)
        }
    }

    /// Where the council recording stands, kept so the watch can offer «أكمل الاستماع» (written at most every 10 s).
    private func rememberResume(now: Date) {
        guard let snap = DrLive.shared.snapshots[.listen] else { restMark(now: now); return }
        let s = snap.state
        let position = s.ticking ? min(s.position + max(now.timeIntervalSince(s.anchor), 0), s.duration) : s.position
        mark(snap.key, state: s, position: s.isFinished ? s.duration : position, now: now)
        guard !s.ticking || now.timeIntervalSince(lastResumeWrite) >= 10 else { return }
        lastResumeWrite = now
        let r = Resume(slug: snap.key, position: s.isFinished ? s.duration : position, duration: s.duration, kuwaiti: s.kuwaiti)
        if let data = try? JSONEncoder().encode(r) { UserDefaults.standard.set(data, forKey: resumeKey) }
    }

    // MARK: The Home Screen's bookmark («أين وقفت»)

    private var lastMark: DrListenMark?
    private var lastMarkWrite: Date = .distantPast

    private func mark(_ slug: String, state s: DrListenState, position: Double, now: Date) {
        let title = DrNative.shared.cachedSnapshot.listen.first { $0.s == slug }?.t ?? s.title
        save(DrListenMark(slug: slug, title: title, position: position, duration: s.duration,
                          playing: s.playing && !s.isFinished, finished: s.isFinished, at: now, kuwaiti: s.kuwaiti), now: now)
    }

    /// The player saved its place (every ten seconds of sound, and on pause): the bookmark follows.
    func playerSaved(_ e: DrEpisode, kuwaiti: Bool, position: Double, duration: Double, playing: Bool, now: Date = Date()) {
        guard duration > 0 else { return }
        save(DrListenMark(slug: e.s, title: e.t, position: min(max(position, 0), duration), duration: duration,
                          playing: playing, finished: false, at: now, kuwaiti: kuwaiti), now: now, always: true)
    }

    /// The player closed: whatever was marked as playing is now resting where it was last seen.
    private func restMark(now: Date) {
        guard var m = lastMark, m.playing else { return }
        m.position = min(m.position + max(now.timeIntervalSince(m.at), 0), m.duration); m.playing = false; m.at = now
        save(m, now: now)
    }

    private func save(_ m: DrListenMark, now: Date, always: Bool = false) {
        let changed = DrListenMark.changed(lastMark, m)
        guard always || changed || now.timeIntervalSince(lastMarkWrite) >= 10 else { return }
        lastMark = m; lastMarkWrite = now
        DrShared.writeListenMark(m)
        if changed { WidgetCenter.shared.reloadTimelines(ofKind: "DrQuickAccess") }
    }

    private func habit() -> DrWristHabit {
        UserDefaults.standard.data(forKey: habitKey).flatMap { try? JSONDecoder().decode(DrWristHabit.self, from: $0) } ?? DrWristHabit()
    }

    private func recordHabit(_ now: Date) {
        var h = habit()
        h.record(now)
        if let data = try? JSONEncoder().encode(h) { UserDefaults.standard.set(data, forKey: habitKey) }
    }

    // MARK: Buttons from the watch

    func perform(_ command: DrWristCommand) {
        switch command {
        case .toggle: DrLive.shared.performFromWatch(.toggle)
        case .back: DrLive.shared.performFromWatch(.back)
        case .forward: DrLive.shared.performFromWatch(.forward)
        case .next: DrLive.shared.performFromWatch(.next)
        case .sleep: DrLive.shared.performFromWatch(.sleep)
        case .resume:
            guard let saved = savedResume(),
                  let e = DrNative.shared.cachedSnapshot.listen.first(where: { $0.s == saved.slug }) else { return }
            UserDefaults.standard.set(e.s, forKey: "dr.listen.last")
            DrPlayer.shared.play(e, kuwaiti: saved.kuwaiti && !e.kw.isEmpty,
                                 resumeAt: DrListening.resumePoint(position: saved.position, duration: saved.duration))
        case .latest:
            guard let e = Self.newest(DrNative.shared.cachedSnapshot.listen) else { return }
            UserDefaults.standard.set(e.s, forKey: "dr.listen.last")
            DrPlayer.shared.play(e, kuwaiti: false, resumeAt: nil)
        }
        push()
    }

    // MARK: «افتح على الهاتف»

    static let activityType = "com.dralfailakawi.library.watch.open"
    static let routeKey = "route"

    /// The watch asked the phone to open a page (Handoff). Only three fixed routes; anything else is ignored.
    func open(activity: NSUserActivity) -> Bool {
        guard activity.activityType == Self.activityType else { return false }
        switch activity.userInfo?[Self.routeKey] as? String {
        case "listen":
            DrCompanion.shared.open(.screen("/listen"))
        case "today-article":
            if let a = DrShared.readBriefing()?.featured(now: Date()) { DrCompanion.shared.open(.article(a.id)) }
            else { DrCompanion.shared.open(.screen("/articles")) }
        case "radio":
            let web = NSUserActivity(activityType: NSUserActivityTypeBrowsingWeb)
            web.webpageURL = DrConfig.baseURL.appendingPathComponent("radio")
            if !ShellContinuity.shared.continueActivity(web) { DrCompanion.shared.open(.screen("/listen")) }
        default:
            DrCompanion.shared.open(.screen("/listen"))
        }
        return true
    }
}
