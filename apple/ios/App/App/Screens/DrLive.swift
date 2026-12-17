import UIKit
import os
#if canImport(ActivityKit)
import ActivityKit
#endif

// MARK: - Live Activity (Lock Screen and Dynamic Island): one card for what is being heard

/// Starts, updates and ends the one Live Activity of the app, on the device (no push, no server, no App Group).
/// Three sources can feed it: a council recording played by the native player, an article read aloud and the radio (both played by the
/// site's own player, reported through `DrWebAudio`). The calm charter decides (`DrAudioHub`): one card per person
/// (`LivePriorityEngine`; the others are only the chip «و1 غيرها»), a hidden card stays hidden for that listening session and the
/// third hide asks once, a finished item shows «انتهى» for a few minutes and goes, nothing shows a frozen number, and the card never
/// makes a sound. The rules of its life (a stale card is still live, a finished card is never ended twice) come from
/// LiveActivityKit (`LiveReconcile`).
///
/// Honest limits of an on-device card: while the app is suspended nothing of ours runs, so a paused card is taken down when the
/// app next runs (a launch, a return to the front, a button on the card) or by the system's own limit; until then it dims at the
/// stale date instead of showing an old clock as if it were fresh.
@MainActor
final class DrLive {
    static let shared = DrLive()

    private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "app", category: "LiveActivity")
    private let calm = DrLiveCalm.shared
    /// What each source says now. At most one per kind; a source that stops is removed.
    private(set) var snapshots: [DrAudioKind: DrAudioSnapshot] = [:]
    private var watched: Set<String> = []
    private var endedByApp: Set<String> = []
    private var wakeTask: Task<Void, Never>?
    private var sleepTask: Task<Void, Never>?
    private var sleepChoice: DrSleepChoice = .off
    private var sleepTimer = LiveSleepTimer()
    private var lastSent: [String: DrListenState] = [:]
    private var started = false
    /// When each source was last told to rest (an echo of «playing» just after is not a new start).
    private var exclusion = DrAudioExclusion.Memory()
    /// Open while a recording is about to be replaced (Next, another episode): the sleep timer is kept across it, and the window
    /// always ends (the new item plays, or `switchTask` closes it and looks again), so a switch that never plays cannot keep a timer armed.
    private var switchWindow = DrSwitchWindow()
    private var switchTask: Task<Void, Never>?
    private func isSwitching(_ now: Date) -> Bool { switchWindow.isOpen(now: now) }
    private func endSwitchWindow() { switchWindow.end(); switchTask?.cancel(); switchTask = nil }

    #if canImport(ActivityKit)

    /// Call once from `didFinishLaunching` (the app can also be launched in the background to run a button of the card).
    func start() {
        DrLiveBridge.handler = { command in DrLive.shared.perform(command) }
        guard #available(iOS 16.2, *), !started else { return }
        started = true
        reconcile()
        for activity in Activity<DrLiveAttributes>.activities { watch(activity) }
        Task { [weak self] in
            for await activity in Activity<DrLiveAttributes>.activityUpdates { self?.watch(activity) }
        }
        // The person's own switch is the system's (Settings > this app > Live Activities): switched off, the card goes now.
        Task { [weak self] in
            for await on in ActivityAuthorizationInfo().activityEnablementUpdates {
                guard let self else { return }
                if on { DrPlayer.shared.resyncLive() } else { self.endAllCards() }
            }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in DrLiveCalm.shared.presentNext() }
        }
    }

    // MARK: What the sources say

    /// The council player's state (kept under the recording's slug, as before).
    func sync(_ state: DrListenState, episode: String) {
        guard #available(iOS 16.2, *) else { return }
        exclusion.reported(.listen, playing: state.playing)
        guard state.isLive() else { drop(.listen); return }
        var s = state
        s.kind = DrAudioKind.listen.rawValue
        put(.listen, key: DrAudioKind.listen.cardKey(id: episode), state: s)
    }

    /// A council recording ran to its end: the card says «انتهى» for a few minutes, then goes.
    func finish(_ state: DrListenState, episode: String) {
        guard #available(iOS 16.2, *) else { return }
        var s = state
        let now = Date()
        s.kind = DrAudioKind.listen.rawValue
        s.position = s.duration; s.playing = false; s.loading = false; s.hasNext = false
        s.finishedAt = now; s.anchor = now
        put(.listen, key: DrAudioKind.listen.cardKey(id: episode), state: s, now: now)
    }

    /// A different recording is about to load: the old card goes now, the new one starts when the sound runs.
    func prepare(for episode: String) {
        guard #available(iOS 16.2, *) else { return }
        if let s = snapshots[.listen], s.key != DrAudioKind.listen.cardKey(id: episode) { openSwitchWindow(); drop(.listen) }
    }

    /// The council source is over (failed, closed): its snapshot goes.
    func end() {
        guard #available(iOS 16.2, *) else { return }
        drop(.listen)
    }

    @available(iOS 16.2, *)
    private func openSwitchWindow() {
        let now = Date()
        switchWindow.begin(now: now)
        switchTask?.cancel()
        guard let closes = switchWindow.closesAt else { return }
        switchTask = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: UInt64(max(0.1, closes.timeIntervalSinceNow + 0.1) * 1_000_000_000)) } catch { return }
            guard let self else { return }
            self.switchWindow.end(); self.switchTask = nil
            self.refresh()
        }
    }

    /// A message from the site's player (an article or the radio).
    func web(_ event: DrWebAudioEvent, now: Date = Date()) {
        guard #available(iOS 16.2, *) else { return }
        let key = event.kind.cardKey(id: event.id)
        switch event.op {
        case .close: drop(event.kind)
        case .end:
            guard var s = snapshots[event.kind]?.state, snapshots[event.kind]?.key == key else { return }
            s.position = s.duration; s.playing = false; s.loading = false
            s.finishedAt = now; s.anchor = now
            put(event.kind, key: key, state: s, now: now)
        case .state:
            // One player at a time: the page starting its sound pauses the native one.
            exclusion.reported(event.kind, playing: event.playing)
            // Only a start (a change to playing) rests the others; a source just told to rest is not a new start.
            let toRest = DrAudioExclusion.plan(kind: event.kind, wasPlaying: snapshots[event.kind]?.state.ticking ?? false,
                                                nowPlaying: event.playing && !event.loading, pausedAt: exclusion.pausedAt, now: now)
            for other in toRest { pause(other) }
            put(event.kind, key: key, state: event.state(english: KitConfig.english, now: now), now: now)
        }
    }

    @available(iOS 16.2, *)
    private func put(_ kind: DrAudioKind, key: String, state: DrListenState, now: Date = Date()) {
        if state.ticking, !ActivityAuthorizationInfo().areActivitiesEnabled { calm.noteWorthyMoment(activitiesEnabled: false) }
        if state.playing { endSwitchWindow() }
        snapshots[kind] = DrAudioHub.merge(existing: snapshots[kind], kind: kind, key: key, state: state, now: now)
        refresh(now: now)
    }

    private func drop(_ kind: DrAudioKind) {
        guard snapshots.removeValue(forKey: kind) != nil else { return }
        refresh()
    }

    /// Ends every card and forgets every source (the person's switch turned off).
    func endAllCards() {
        guard #available(iOS 16.2, *) else { return }
        wakeTask?.cancel(); wakeTask = nil
        snapshots.removeAll(); clearSleep()
        for card in cards() where card.phase.isLive { endCard(card.id) }
    }

    // MARK: The decision, applied

    /// Takes down what nobody is playing and shows the one card the charter picks. Needs no network.
    func refresh(now: Date = Date()) {
        guard #available(iOS 16.2, *) else { return }
        // The watch follows the same moment (debounced there; nothing is sent when nothing changed).
        defer { DrWatchLink.shared.audioChanged() }
        let decision = DrAudioHub.decide(Array(snapshots.values), hide: calm.hide, settings: calm.settings, sleep: sleepTimer,
                                         now: now, english: KitConfig.english)
        for kind in decision.forget { snapshots[kind] = nil }
        if snapshots.isEmpty, !isSwitching(now) { clearSleep() }
        scheduleWake(now: now)
        scheduleSleep(now: now)
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            // Switched off by the person: no card, and nothing in its place (no moment here is decisive, rules 10 and 11).
            _ = DrAudioCalm.fallback(settings: calm.settings, cardVisible: false, kind: decision.primary?.kind ?? .listen, now: now)
            for card in cards() where card.phase.isLive { endCard(card.id) }
            return
        }
        let plan = LiveReconcile.plan(cards(), desired: decision.primary?.key)
        for id in plan.end { endCard(id) }
        guard let primary = decision.primary, let content = decision.content, let life = decision.life else { return }
        let existing = plan.keep.flatMap { id in Activity<DrLiveAttributes>.activities.first { $0.id == id } }
        switch life {
        case .dismissed:
            if let existing { endCard(existing.id) }
        case .lingering(let until):
            // The final state stays a few minutes (never the full length again), then the system takes it away. A finished item never starts a card.
            if let existing { finalize(existing, content, until: until) }
        case .live, .stale:
            let activityContent = ActivityContent(state: content, staleDate: content.staleDate)
            if let existing {
                guard lastSent[existing.id] != content else { return }
                lastSent[existing.id] = content
                // No alert configuration: an update of this card is always silent (no decisive moment, rule 3).
                Task { await existing.update(activityContent) }
                return
            }
            // A pause, a seek or a wait for sound never starts a card by itself: only an item that is playing does.
            guard content.ticking else { return }
            begin(primary, content, activityContent)
        }
    }

    @available(iOS 16.2, *)
    private func begin(_ primary: DrAudioSnapshot, _ content: DrListenState, _ activityContent: ActivityContent<DrListenState>) {
        do {
            let activity = try Activity.request(attributes: DrLiveAttributes(episode: primary.key), content: activityContent, pushType: nil)
            lastSent[activity.id] = content
            calm.record(.shown, kind: primary.kind)
            watch(activity)
        } catch {
            log.error("Live Activity request failed: \(String(describing: error), privacy: .public)")
        }
    }

    @available(iOS 16.2, *)
    private func finalize(_ activity: Activity<DrLiveAttributes>, _ content: DrListenState, until: Date) {
        guard activity.activityState == .active || activity.activityState == .stale else { return }
        endedByApp.insert(activity.id)
        lastSent[activity.id] = nil
        Task { await activity.end(ActivityContent(state: content, staleDate: nil), dismissalPolicy: .after(until)) }
    }

    // MARK: Time: when the card must be looked at again, and the sleep timer

    /// The next moment a card's honesty needs the app: a final state leaves, a resting card is abandoned, a clock runs out.
    private func scheduleWake(now: Date) {
        wakeTask?.cancel(); wakeTask = nil
        guard let at = DrAudioHub.nextWake(Array(snapshots.values), now: now) else { return }
        wakeTask = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: UInt64(max(0.5, at.timeIntervalSinceNow) * 1_000_000_000)) } catch { return }
            self?.refresh()
        }
    }

    /// Steps the sleep timer one choice on (the button on the card): 15, 30, 60 minutes, the end of the item, off.
    func cycleSleep(now: Date = Date()) {
        // A timer only makes sense while something plays.
        guard snapshots.values.contains(where: { $0.state.playing }) else { return }
        sleepChoice = sleepChoice.next
        sleepTimer = sleepChoice.timer(from: now)
        refresh(now: now)
    }

    private func clearSleep() {
        sleepTask?.cancel(); sleepTask = nil
        sleepChoice = .off; sleepTimer = LiveSleepTimer()
    }

    private func scheduleSleep(now: Date) {
        sleepTask?.cancel(); sleepTask = nil
        // A timer that came due while the app slept, or that outlived the sound, is over: cleared, never fired on a fresh play.
        let anyPlaying = snapshots.values.contains { $0.state.playing }
        switch DrSleepRule.action(sleepTimer, anyPlaying: anyPlaying, switching: isSwitching(now), now: now) {
        case .clear: sleepChoice = .off; sleepTimer = LiveSleepTimer(); return
        case .keep, .fire: break
        }
        var fire: Date?
        switch sleepTimer.mode {
        case .off: return
        case .at(let date): fire = date
        case .endOfItem:
            // Pauses just before what is playing ends; nothing is scheduled while it rests (the next play schedules it).
            // What plays, whatever the card's switches say: the timer works with the card off too (the watch can set it).
            if let s = DrAudioHub.primary(Array(snapshots.values), hide: LiveHideMemory(), settings: LiveCalmSettings(), now: now), s.state.ticking {
                fire = s.state.endDate.addingTimeInterval(-0.5)
            }
        }
        guard let fire else { return }
        sleepTask = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: UInt64(max(0, fire.timeIntervalSinceNow) * 1_000_000_000)) } catch { return }
            self?.sleepFired()
        }
    }

    /// The timer's time came: whatever is playing is paused (never spoken, never a sound), and the timer is off again.
    private func sleepFired() {
        let now = Date()
        // Checked again at the moment: a timer that is no longer due (cleared, or a late wake) pauses nothing.
        if case .at = sleepTimer.mode, DrSleepRule.action(sleepTimer, anyPlaying: true, now: now) == .clear { clearSleep(); refresh(); return }
        for s in snapshots.values where s.state.playing { pause(s.kind) }
        clearSleep()
        refresh()
    }

    // MARK: The buttons

    /// A button on the card: the player that is really playing gets it.
    func perform(_ command: DrLiveCommand) {
        guard let s = DrAudioHub.primary(Array(snapshots.values), hide: calm.hide, settings: calm.settings, now: Date()) else {
            // The app was started only to run the button, or the item is gone: the card has nothing to control.
            endAllCards(); return
        }
        calm.record(.tapped, kind: s.kind)
        route(command, to: s.kind)
    }

    /// The one place a button reaches a player: the native one for the council, the page's own for an article or the radio.
    private func route(_ command: DrLiveCommand, to kind: DrAudioKind) {
        switch command {
        case .sleep: cycleSleep()
        case .toggle, .back, .forward, .next:
            switch kind {
            case .listen: DrPlayer.shared.perform(command)
            case .article, .radio:
                switch command {
                case .toggle: DrWebAudio.shared.send(.toggle, to: kind)
                case .back where kind == .article: DrWebAudio.shared.send(.back, to: kind)
                case .forward where kind == .article: DrWebAudio.shared.send(.forward, to: kind)
                default: break   // a live broadcast has no back, forward or next
                }
            }
        }
    }

    // MARK: The Apple Watch (a remote for this same player)

    /// What the watch shows and controls: the same one moment the card would show, with the sleep timer. It does not depend on
    /// the card being allowed or hidden (the watch is not the Lock Screen), so the person's hide and switches are not applied.
    func wristMoment(now: Date = Date()) -> (kind: DrAudioKind, state: DrListenState, others: Int)? {
        guard #available(iOS 16.2, *) else { return nil }
        let all = Array(snapshots.values)
        let d = DrAudioHub.decide(all, hide: LiveHideMemory(), settings: LiveCalmSettings(), sleep: sleepTimer, now: now, english: KitConfig.english)
        guard let p = d.primary, let content = d.content else { return nil }
        let others = all.filter { $0.kind != p.kind && DrAudioHub.life($0, now: now) != .dismissed }.count
        return (p.kind, content, others)
    }

    /// A button from the watch. With nothing playing it does nothing (it never takes the card down, unlike a stale card button).
    func performFromWatch(_ command: DrLiveCommand) {
        guard let m = wristMoment() else { return }
        route(command, to: m.kind)
    }

    /// One sound at a time, in both directions: whichever source starts, every other one rests.
    func pauseOthers(whenStarting kind: DrAudioKind) {
        for other in DrAudioExclusion.toPause(whenStarting: kind) { pause(other) }
    }

    private func pause(_ kind: DrAudioKind) {
        exclusion.told(kind, wasPlaying: snapshots[kind]?.state.ticking ?? false, now: Date())
        switch kind {
        case .listen: DrPlayer.shared.pauseForOtherSource()
        case .article, .radio: DrWebAudio.shared.send(.pause, to: kind)
        }
    }

    // MARK: Inside

    @available(iOS 16.2, *)
    private func phase(_ state: ActivityState) -> LivePhase {
        switch state {
        case .active: return .active
        case .ended: return .ended
        case .dismissed: return .dismissed
        case .stale: return .stale
        default: return .stale   // a card scheduled for later counts as live
        }
    }

    @available(iOS 16.2, *)
    private func cards() -> [LiveCard] {
        Activity<DrLiveAttributes>.activities.map { LiveCard(id: $0.id, key: $0.attributes.episode, phase: phase($0.activityState)) }
    }

    @available(iOS 16.2, *)
    private func endCard(_ id: String) {
        guard let activity = Activity<DrLiveAttributes>.activities.first(where: { $0.id == id }) else { return }
        endedByApp.insert(id)
        lastSent[id] = nil
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
    }

    /// Watches one card so a swipe by the person is told from the app's own ending. A swipe hides that listening session (rule 6).
    @available(iOS 16.2, *)
    private func watch(_ activity: Activity<DrLiveAttributes>) {
        let id = activity.id, key = activity.attributes.episode
        guard activity.activityState != .ended, activity.activityState != .dismissed, watched.insert(id).inserted else { return }
        Task { [weak self] in
            var ended = false
            for await state in activity.activityStateUpdates {
                guard let self else { return }
                switch state {
                case .ended:
                    ended = true
                case .dismissed:
                    // The system removing a card it had already ended is not a swipe.
                    if !ended, !self.endedByApp.contains(id), let s = self.snapshots.values.first(where: { $0.key == key }) {
                        self.calm.hidden(eventKey: s.eventKey, kind: s.kind)
                        self.refresh()
                    }
                    self.endedByApp.remove(id); self.watched.remove(id); self.lastSent[id] = nil
                default: break
                }
            }
        }
    }

    /// Takes down what nobody is playing (launch, return to the front, a button with nothing behind it).
    func reconcile() { refresh() }
    #else
    func start() {}
    func reconcile() {}
    func refresh(now: Date = Date()) {}
    func sync(_ state: DrListenState, episode: String) {}
    func finish(_ state: DrListenState, episode: String) {}
    func prepare(for episode: String) {}
    func end() {}
    func endAllCards() {}
    func web(_ event: DrWebAudioEvent, now: Date = Date()) {}
    func perform(_ command: DrLiveCommand) {}
    func wristMoment(now: Date = Date()) -> (kind: DrAudioKind, state: DrListenState, others: Int)? { nil }
    func performFromWatch(_ command: DrLiveCommand) {}
    #endif
}
