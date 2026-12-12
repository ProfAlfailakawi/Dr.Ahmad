import UIKit
import WebKit

// MARK: - The site's own player, as a source of the listening card
//
// An article read aloud and the radio play inside the page (an `<audio>` element). The page tells the app, in a small checked
// message, when that sound starts, pauses, seeks, changes item or ends (`DrWebAudioEvent`); the card's buttons come back as a
// fixed command that the page runs on its own player. The app never reads the page, never sends it page data, and never plays
// the sound itself: one player, the page's, feeds the card.
//
// Not verified on a device: whether a button pressed while the app is suspended can make the page start its `<audio>` again
// (WebKit may refuse a play() that no touch started). Pause, back and forward on a playing page need no such permission.

@MainActor
final class DrWebAudio {
    static let shared = DrWebAudio()
    static let handlerName = "nativeAudio"

    private weak var webView: WKWebView?
    private var handler: Handler?
    /// Per kind: drops a repeat and keeps a chatty page to a few messages a second, holding the latest instead of losing it.
    private var throttles: [DrAudioKind: DrWebThrottle] = [:]

    func install(on webView: WKWebView) {
        self.webView = webView
        let controller = webView.configuration.userContentController
        controller.removeScriptMessageHandler(forName: Self.handlerName)
        let h = Handler()
        handler = h
        controller.add(h, name: Self.handlerName)
    }

    private final class Handler: NSObject, WKScriptMessageHandler {
        func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, DrWebAudio.isOurSite(host: message.frameInfo.securityOrigin.host) else { return }
            let body = message.body
            Task { @MainActor in DrWebAudio.shared.receive(body) }
        }
    }

    /// Only the site the app loads may feed the card (a page that was navigated elsewhere cannot).
    static func isOurSite(host: String) -> Bool {
        guard let ours = DrConfig.baseURL.host else { return false }
        return DrSiteHost.matches(host, ours: ours)
    }

    func receive(_ body: Any, now: Date = Date()) {
        guard let event = DrWebAudioEvent.parse(body) else { return }
        var t = throttles[event.kind] ?? DrWebThrottle()
        let hadPending = t.pending != nil
        let verdict = t.offer(event, now: now)
        throttles[event.kind] = t
        switch verdict {
        case .drop: return
        case .deliver: DrLive.shared.web(event, now: now)
        case .hold:
            // One waiting task per source: the latest held message is delivered when the gap is over (a fast scrub ends on its last position).
            guard !hadPending else { return }
            let kind = event.kind
            Task { [weak self] in
                while let self, let due = self.throttles[kind]?.dueDate {
                    let wait = due.timeIntervalSinceNow
                    if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000) + 5_000_000) }
                    guard var th = self.throttles[kind] else { return }
                    if let e = th.flush(now: Date()) { self.throttles[kind] = th; DrLive.shared.web(e, now: Date()); return }
                    // Woke a hair early (the sleep and the date use different clocks): wait the remainder again.
                    if th.pending == nil { return }
                }
            }
        }
    }

    /// A button on the card: a fixed command the page runs on its own player.
    func send(_ command: DrWebAudioCommand, to kind: DrAudioKind) {
        webView?.evaluateJavaScript(command.script(for: kind), completionHandler: nil)
    }
}
