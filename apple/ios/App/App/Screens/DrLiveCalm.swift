import UIKit
import SwiftUI

// MARK: - What the calm charter remembers for this app, and the one settings page
//
// Everything here stays on the device (`UserDefaults.standard`, no App Group): the hidden events, the person's switches, the
// counters and the one permission question. The counters never leave the phone: sending them anywhere is the owner's decision.

@MainActor
final class DrLiveCalm: ObservableObject {
    static let shared = DrLiveCalm()

    private let store: LiveCalmStore
    private(set) var hide: LiveHideMemory
    private(set) var settings: LiveCalmSettings
    private(set) var metrics: LiveMetrics
    private(set) var permission: LivePermissionState
    /// A question the person is owed but could not be shown yet (the app was in the background). It is shown once the app is active.
    private var pending: [Question] = []

    enum Question: Equatable { case stop(kind: String), enable }

    init(store: LiveCalmStore = LiveCalmStore(prefix: "dr.live")) {
        self.store = store
        hide = store.load("hide", default: LiveHideMemory())
        settings = store.load("settings", default: LiveCalmSettings())
        metrics = store.load("metrics", default: LiveMetrics())
        permission = store.load("permission", default: LivePermissionState())
    }

    // MARK: Counters (rule 12)

    func record(_ event: LiveMetrics.Event, kind: DrAudioKind) {
        guard metrics.record(event, kind: kind.rawValue, allowed: DrAudioCalm.kinds) else { return }
        store.save(metrics, "metrics")
    }
    func metricsJSON() -> Data { metrics.exportJSON() }

    // MARK: «Hide» is remembered (rule 6)

    /// The person swiped the card of this event away.
    func hidden(eventKey: String, kind: DrAudioKind, now: Date = Date()) {
        let outcome = hide.hide(eventKey: eventKey, kind: kind.rawValue, now: now)
        store.save(hide, "hide")
        guard outcome != .ignored, outcome != .alreadyHidden else { return }
        record(.hidden, kind: kind)
        if case .askToStop(let k) = outcome { enqueue(.stop(kind: k)) }
    }

    func answerStop(kind: String, stop: Bool) {
        hide.answerStop(kind: kind, stop: stop)
        // «Stop» also switches the kind off in the settings page, where the person can switch it back on.
        if stop { settings.setCard(kind, on: false); store.save(settings, "settings") }
        store.save(hide, "hide")
        DrLive.shared.refresh()
    }

    // MARK: The person's switches (rule 7), quiet hours and the fallback

    func update(_ new: LiveCalmSettings) {
        let old = settings
        settings = new
        store.save(new, "settings")
        // A kind switched back on is no longer «stopped».
        for kind in DrAudioCalm.kinds where !old.cardAllowed(kind: kind) && new.cardAllowed(kind: kind) { hide.resume(kind: kind) }
        store.save(hide, "hide")
        DrLive.shared.refresh()
    }

    // MARK: Permission at its moment (rule 8)

    /// The person pressed play and the card could not show because Live Activities are switched off: the first time only, ask.
    func noteWorthyMoment(activitiesEnabled: Bool) {
        // Switched off on the «شاشة القفل» page: nothing to ask.
        guard !settings.allOff else { return }
        let status: LivePermissionStatus = activitiesEnabled ? .allowed : .notDetermined
        guard permission.decide(worthyEvent: true, status: status) == .ask else { return }
        permission.recordAsked(now: Date())
        store.save(permission, "permission")
        enqueue(.enable)
    }

    func answerEnable(yes: Bool) {
        permission.recordAnswer(yes: yes)
        store.save(permission, "permission")
        if yes, let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }

    // MARK: The questions (one at a time, only while the app is in front)

    private func enqueue(_ q: Question) {
        guard !pending.contains(q) else { return }
        pending.append(q)
        presentNext()
    }

    func presentNext() {
        guard UIApplication.shared.applicationState == .active, let q = pending.first, let top = Self.topController() else { return }
        pending.removeFirst()
        let en = KitConfig.english
        switch q {
        case .stop(let kind):
            let a = UIAlertController(
                title: en ? "Hide the listening card?" : "إيقاف بطاقة الاستماع؟",
                message: en ? "You hid this card three times. Stop showing it on the Lock Screen? You can turn it back on in Lock Screen."
                            : "أخفيت هذه البطاقة ثلاث مرات. نوقف ظهورها على شاشة القفل؟ تعيدها متى شئت من «شاشة القفل».",
                preferredStyle: .alert)
            a.addAction(UIAlertAction(title: en ? "Stop it" : "أوقفها", style: .default) { _ in
                Task { @MainActor in DrLiveCalm.shared.answerStop(kind: kind, stop: true); DrLiveCalm.shared.presentNext() } })
            a.addAction(UIAlertAction(title: en ? "Keep it" : "أبقها", style: .cancel) { _ in
                Task { @MainActor in DrLiveCalm.shared.answerStop(kind: kind, stop: false); DrLiveCalm.shared.presentNext() } })
            top.present(a, animated: true)
        case .enable:
            let text = LivePermissionCopy.question(english: en)
            let a = UIAlertController(
                title: text.text,
                message: en ? "Live Activities are switched off for this app, so the listening card cannot show."
                            : "بطاقات الشاشة الحيّة مغلقة لهذا التطبيق، فلا تظهر بطاقة الاستماع.",
                preferredStyle: .alert)
            a.addAction(UIAlertAction(title: text.yes, style: .default) { _ in
                Task { @MainActor in DrLiveCalm.shared.answerEnable(yes: true); DrLiveCalm.shared.presentNext() } })
            a.addAction(UIAlertAction(title: text.notNow, style: .cancel) { _ in
                Task { @MainActor in DrLiveCalm.shared.answerEnable(yes: false); DrLiveCalm.shared.presentNext() } })
            top.present(a, animated: true)
        }
    }

    private static func topController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }

    // MARK: The settings page, mounted once (rule 7)

    func controlCenterModel() -> LiveControlCenterModel {
        let en = KitConfig.english
        let kinds = [
            LiveControlKind(kind: DrAudioKind.listen.rawValue, title: en ? "Council recordings" : "تسجيلات المجلس",
                            detail: en ? "The recording you play in Listen" : "التسجيل الذي تشغّله في «استمع»",
                            symbol: DrAudioKind.listen.symbol, hasAlert: false),
            LiveControlKind(kind: DrAudioKind.article.rawValue, title: en ? "Articles read aloud" : "المقالات المسموعة",
                            detail: en ? "The article you listen to on the site" : "المقال الذي تسمعه في الموقع",
                            symbol: DrAudioKind.article.symbol, hasAlert: false),
            LiveControlKind(kind: DrAudioKind.radio.rawValue, title: en ? "Radio" : "الإذاعة",
                            detail: en ? "What is on air while you listen" : "ما يُبثّ وأنت تستمع",
                            symbol: DrAudioKind.radio.symbol, hasAlert: false)]
        return LiveControlCenterModel(kinds: kinds, settings: settings, english: en) { DrLiveCalm.shared.update($0) }
    }
}

// MARK: - «شاشة القفل»: the one page for the listening card (shared look: `LiveScreenPage`)

/// Opened from one row only: «المزيد» on the iPhone, the sidebar on iPad and an open Duo.
struct DrLockScreenPage: View {
    @StateObject private var model = DrLiveCalm.shared.controlCenterModel()

    var body: some View {
        let en = model.english
        LiveScreenPage(tint: DrPalette.blue,
                       summary: en ? "A card appears while you play a recording, an article read aloud or the radio: its title, the time left and the controls."
                                   : "تظهر البطاقة أثناء تشغيل تسجيل أو مقال مسموع أو الإذاعة، وفيها العنوان والوقت المتبقي وأزرار التحكم.",
                       privacy: en ? "It never shows your account or your name." : "لا تعرض حسابك ولا اسمك.",
                       model: model) {
            sample(english: en)
        }
    }

    /// The real card, with made-up words and a still clock.
    private func sample(english en: Bool) -> some View {
        let now = Date()
        let state = DrListenState(title: en ? "A council recording" : "تسجيل من المجلس", kuwaiti: false, duration: 1500, position: 480,
                                  playing: true, anchor: now, english: en, hasNext: true)
        return DrAudioCardBody(state: state, driven: false, now: now) { control in
            DrAudioControlGlyph(control: control, state: state)
        }
        .environment(\.layoutDirection, en ? .leftToRight : .rightToLeft)
        .background(DrPalette.deep, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
