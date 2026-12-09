import UIKit
import WebKit

/// Handoff: the page the person is on can be continued on their other device (or in Safari on the Mac).
/// Only the address travels (see KitContinuity.safeURL: same host, https, no query, route-like fragment).
/// Signed out, or on a page whose address names a secret: nothing is offered. No server, no App Group.
@MainActor
final class ShellContinuity {
    static let shared = ShellContinuity()
    private var observation: NSKeyValueObservation?
    private weak var watched: WKWebView?
    private var current: NSUserActivity?
    /// A native page of one piece (a book, a paper) is on screen: that piece is offered instead of the page underneath.
    private var reading: (entry: DrReadingEntry, document: Bool)?

    private var bundleID: String { Bundle.main.bundleIdentifier ?? "app" }

    /// Called whenever the page publishes to the shell (the web view exists by then).
    func pageChanged() {
        if let web = ShellModel.shared.bridge.webView, web !== watched {
            watched = web
            observation = web.observe(\.url, options: [.new]) { [weak self] web, _ in
                let url = web.url
                Task { @MainActor in
                    DrNative.shared.pageURLChanged(url)
                    self?.refresh()
                }
            }
        }
        refresh()
    }

    /// Offer this piece to the person's other devices (the Mac opens it in its own reader, its file if `document`).
    func showReading(_ kind: DrReadingEntry.Kind, slug: String, title: String, document: Bool) {
        reading = (DrReadingEntry(kind: kind, slug: slug, title: title, position: 0, total: 0, at: Date()), document)
        refresh()
    }

    /// The piece's page closed: the page underneath is offered again.
    func endReading(slug: String) {
        guard reading?.entry.slug == slug else { return }
        reading = nil
        refresh()
    }

    func refresh() {
        let model = ShellModel.shared
        guard model.signedIn, let web = model.bridge.webView else { stop(); return }
        let base = KitConfig.current.baseURL
        if let reading, let path = DrHandoff.sitePath(kind: reading.entry.kind, slug: reading.entry.slug),
           let next = KitContinuity.activity(bundleID: bundleID, title: reading.entry.title, page: URL(string: path, relativeTo: base)?.absoluteURL, base: base) {
            next.userInfo = DrHandoff.userInfo(reading.entry, document: reading.document)
            if current?.webpageURL == next.webpageURL, current?.title == next.title,
               (current?.userInfo?[DrHandoff.Key.document] as? Bool) == reading.document { return }
            install(next)
            return
        }
        let title = model.active.map { model.label(for: $0) } ?? KitConfig.current.appName
        guard let next = KitContinuity.activity(bundleID: bundleID, title: title, page: web.url, base: base) else { stop(); return }
        if current?.webpageURL == next.webpageURL, current?.title == next.title, current?.userInfo?[DrHandoff.Key.kind] == nil { return }
        install(next)
    }

    private func install(_ next: NSUserActivity) {
        let model = ShellModel.shared
        current?.invalidate()
        current = next
        model.bridge.userActivity = next
        next.becomeCurrent()
    }

    func stop() {
        guard current != nil else { return }
        current?.invalidate()
        current = nil
        ShellModel.shared.bridge.userActivity = nil
    }

    /// The person continued this app's page from another device: open the same page once signed in.
    func continueActivity(_ activity: NSUserActivity) -> Bool {
        // Handoff from the person's other device, or a link to the site tapped elsewhere (universal link).
        let base = KitConfig.current.baseURL
        guard let url = KitContinuity.incoming(activity, bundleID: bundleID, base: base)
                ?? KitContinuity.universalLink(activity, base: base) else { return false }
        let literal = (try? JSONSerialization.data(withJSONObject: [url.absoluteString])).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
        ShellModel.shared.whenSignedIn {
            // `literal` is a one-element JSON array holding the validated address.
            ShellModel.shared.bridge.webView?.evaluateJavaScript("window.location.assign(\(literal)[0])", completionHandler: nil)
        }
        return true
    }
}
