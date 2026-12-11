import UIKit
import os
#if canImport(ActivityKit)
import ActivityKit
#endif

// MARK: - Live Activity (Lock Screen and Dynamic Island)

/// Starts, updates and ends the one Live Activity of the listening player, on the device (no push, no server, no App Group).
/// It exists only while a recording is loaded and has not ended; it carries the episode's public title, the chapter and the
/// progress, never speech. The rules of its life (one card per recording, a stale card is still live, a finished card is never
/// ended twice) come from LiveActivityKit (`LiveReconcile`), shared with the other apps.
///
/// Honest limits of an on-device card: while the app is suspended nothing of ours runs, so a paused card is taken down when
/// the app next runs (a launch, a return to the front, a button on the card) or by the system's own limit; until then it dims
/// at the stale date instead of showing an old clock as if it were fresh.
@MainActor
final class DrLive {
    static let shared = DrLive()

    private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "app", category: "LiveActivity")
    /// The recording whose card the person swiped away: it stays away until another recording plays.
    private var hidden: String?
    private var watched: Set<String> = []
    private var endedByApp: Set<String> = []
    private var abandonTimer: Task<Void, Never>?
    private var lastState: DrListenState?
    private var started = false

    #if canImport(ActivityKit)

    /// Call once from `didFinishLaunching` (the app can also be launched in the background to run a button of the card).
    func start() {
        DrLiveBridge.handler = { command in DrPlayer.shared.perform(command) }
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
                if on { DrPlayer.shared.resyncLive() } else { self.end() }
            }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.reconcile() }
        }
    }

    /// Takes down what nobody is playing: a card left by a run that was killed, a duplicate, a paused card nobody came back to.
    /// A live card of the recording that is playing is never touched. Needs no network.
    func reconcile() {
        guard #available(iOS 16.2, *) else { return }
        if let s = lastState, s.isAbandoned() { end(); return }
        let plan = LiveReconcile.plan(cards(), desired: DrPlayer.shared.current?.s)
        for id in plan.end { endCard(id) }
    }

    func sync(_ state: DrListenState, episode: String) {
        guard #available(iOS 16.2, *) else { return }
        guard state.isLive(), ActivityAuthorizationInfo().areActivitiesEnabled else { end(); return }
        lastState = state
        scheduleAbandon(state)
        let content = ActivityContent(state: state, staleDate: state.staleDate)
        // One live card per recording, and a stale one is still live: it is updated in place, never rebuilt.
        let plan = LiveReconcile.plan(cards(), desired: episode)
        for id in plan.end { endCard(id) }
        if let id = plan.keep, let activity = Activity<DrLiveAttributes>.activities.first(where: { $0.id == id }) {
            Task { await activity.update(content) }
            return
        }
        // A pause, a seek or a wait for sound never starts a card by itself: only a recording that is playing does.
        guard state.ticking else { return }
        if hidden != nil, hidden != episode { hidden = nil }
        guard !LiveHide.isHidden(key: episode, stored: hidden) else { return }
        do {
            let activity = try Activity.request(attributes: DrLiveAttributes(episode: episode), content: content, pushType: nil)
            watch(activity)
        } catch {
            log.error("Live Activity request failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// A different recording is about to load: the old card goes now, the new one starts when the sound runs.
    func prepare(for episode: String) {
        guard #available(iOS 16.2, *) else { return }
        for id in LiveReconcile.plan(cards(), desired: episode).end { endCard(id) }
    }

    /// Ends every live card (a finished recording, a failed one, the person's switch turned off). A card that already ended
    /// is left alone: it keeps the time it was given.
    func end() {
        guard #available(iOS 16.2, *) else { return }
        abandonTimer?.cancel(); abandonTimer = nil
        lastState = nil
        for card in cards() where card.phase.isLive { endCard(card.id) }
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
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
    }

    /// A resting card (paused, or waiting for sound) is taken down after an hour if the app is still running then.
    private func scheduleAbandon(_ state: DrListenState) {
        abandonTimer?.cancel(); abandonTimer = nil
        guard !state.ticking else { return }
        let wait = max(0, state.abandonDate.timeIntervalSinceNow)
        abandonTimer = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) } catch { return }
            // The player stays where it was; pressing play on the screen starts a new card.
            self?.end()
        }
    }

    /// Watches one card so a swipe by the person is told from the app's own ending.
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
                    if !ended, !self.endedByApp.contains(id) { self.hidden = key }
                    self.endedByApp.remove(id); self.watched.remove(id)
                default: break
                }
            }
        }
    }
    #else
    func start() {}
    func reconcile() {}
    func sync(_ state: DrListenState, episode: String) {}
    func prepare(for episode: String) {}
    func end() {}
    #endif
}
