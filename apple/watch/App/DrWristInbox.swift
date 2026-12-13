import SwiftUI
import WatchConnectivity
import WidgetKit

// MARK: - The wire on the watch: what arrives from the iPhone, and the buttons that go back to it
//
// The kit's `WatchReceiver` taps lightly whenever a changed reading arrives while the app is on screen. A player's reading
// changes at every press (play, pause, a seek), and §6.5 names no moment worth a tap for this app, so this app takes the same
// three paths (application context, complication transfer, an answer to its own request) with the kit's own `WatchKitInbox`
// (the newest wins) and `WatchVault`, and never taps. The kit's receiver is not started.
//
// The buttons go back as a plain `sendMessage` with no reply handler (`DrWristCommand.message`). The iPhone hands each one to
// its single entry point for sound (`DrLive`), which picks the player that is really playing. The watch plays nothing itself.

@MainActor
final class DrWristInbox: NSObject, ObservableObject {
    static let shared = DrWristInbox()

    @Published private(set) var snapshot: WatchSnapshot?
    /// The iPhone can be reached now (a button can only act while it can).
    @Published private(set) var reachable = false
    /// The last button that left for the iPhone, for one short «أُرسل» line.
    @Published private(set) var lastSent: (command: DrWristCommand, at: Date)?
    private var lastAsked: Date = .distantPast

    private override init() {
        snapshot = WatchVault.read()
        super.init()
        #if DEBUG
        // `-DrWristSample playing|paused|radio|new|resume|idle|stale|waiting`: a sample reading for reviewing the screens on a simulator.
        if let name = UserDefaults.standard.string(forKey: "DrWristSample") {
            snapshot = DrWristSample.snapshot(name, at: Date(), arabic: WatchKitWords.isArabic())
        }
        #endif
    }

    private var session: WCSession? { WCSession.isSupported() ? WCSession.default : nil }

    func activate() {
        guard let s = session, s.delegate == nil else { return }
        s.delegate = self
        s.activate()
    }

    /// The app is on screen: ask the iPhone for its reading (at most once every 20 seconds unless `force`).
    func ask(force: Bool = false) {
        guard let s = session, s.activationState == .activated, s.isReachable,
              force || Date().timeIntervalSince(lastAsked) > 20 else { return }
        lastAsked = Date()
        s.sendMessage([WatchSnapshot.requestKey: 1], replyHandler: { reply in
            DrWristInbox.receive(reply)
        }, errorHandler: { error in
            NSLog("[Watch] no answer from the iPhone: %@", String(describing: error))
        })
    }

    /// A button: sent to the iPhone now, or not at all (a command never waits to be played late).
    @discardableResult
    func send(_ command: DrWristCommand) -> Bool {
        guard let s = session, s.activationState == .activated, s.isReachable else { reachable = false; return false }
        s.sendMessage(command.message(at: Date()), replyHandler: nil, errorHandler: { error in
            NSLog("[Watch] the iPhone did not take the button: %@", String(describing: error))
        })
        lastSent = (command, Date())
        // The iPhone sends its new reading by itself; asking once more a moment later covers a context that is slow to arrive.
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            self?.ask(force: true)
        }
        return true
    }

    /// The Action button may start the app: wait (two seconds at most) for the session, then send.
    func sendWhenReady(_ command: DrWristCommand) async -> Bool {
        activate()
        var tries = 0
        while tries < 20, let s = session, s.activationState != .activated || !s.isReachable {
            try? await Task.sleep(nanoseconds: 100_000_000)
            tries += 1
        }
        return send(command)
    }

    /// The system woke the app for data from the iPhone: stay until all of it has arrived (ten seconds at most).
    func drain() async {
        activate()
        guard let s = session else { return }
        var tries = 0
        while tries < 50, s.activationState != .activated || s.hasContentPending {
            try? await Task.sleep(nanoseconds: 200_000_000)
            tries += 1
        }
    }

    fileprivate func setReachable(_ value: Bool) { reachable = value }

    // MARK: Arrival

    nonisolated static func absorb(_ new: WatchSnapshot) -> Bool {
        let r = WatchKitInbox.absorb(new, into: WatchVault.shared)
        if r.kept, r.changed {
            WidgetCenter.shared.reloadAllTimelines()
            for kind in WatchKitConfig.relevanceKinds { WidgetCenter.shared.invalidateRelevance(ofKind: kind) }
        }
        return r.kept
    }

    nonisolated static func receive(_ payload: [String: Any]) {
        guard let new = WatchSnapshot.from(payload: payload), absorb(new) else { return }
        Task { @MainActor in DrWristInbox.shared.snapshot = new }
    }
}

extension DrWristInbox: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        guard activationState == .activated else { return }
        DrWristInbox.receive(session.receivedApplicationContext)
        let reachable = session.isReachable
        Task { @MainActor in
            DrWristInbox.shared.setReachable(reachable)
            DrWristInbox.shared.ask()
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in
            DrWristInbox.shared.setReachable(reachable)
            if reachable { DrWristInbox.shared.ask() }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        DrWristInbox.receive(applicationContext)
    }

    /// Complication transfers arrive here.
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        DrWristInbox.receive(userInfo)
    }
}
