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
    /// The last accepted message per kind, to drop a repeat and to keep a chatty page to a few messages a second.
    private var last: [DrAudioKind: (event: DrWebAudioEvent, at: Date)] = [:]
    static let minimumGap: TimeInterval = 0.4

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
        guard let ours = DrConfig.baseURL.host?.lowercased() else { return false }
        let h = host.lowercased()
        return h == ours || h.hasSuffix("." + ours) || h == "www." + ours.replacingOccurrences(of: "www.", with: "")
    }

    /// Whether a message is worth passing on: a change that matters, or one that is not too close to the last.
    static func shouldAccept(_ event: DrWebAudioEvent, after previous: (event: DrWebAudioEvent, at: Date)?, now: Date) -> Bool {
        guard let p = previous else { return true }
        if event == p.event { return false }
        if event.op != .state || p.event.op != .state { return true }
        if event.id != p.event.id || event.playing != p.event.playing || event.loading != p.event.loading { return true }
        return now.timeIntervalSince(p.at) >= minimumGap
    }

    func receive(_ body: Any, now: Date = Date()) {
        guard let event = DrWebAudioEvent.parse(body), Self.shouldAccept(event, after: last[event.kind], now: now) else { return }
        last[event.kind] = (event, now)
        DrLive.shared.web(event, now: now)
    }

    /// A button on the card: a fixed command the page runs on its own player.
    func send(_ command: DrWebAudioCommand, to kind: DrAudioKind) {
        webView?.evaluateJavaScript(command.script(for: kind), completionHandler: nil)
    }
}
