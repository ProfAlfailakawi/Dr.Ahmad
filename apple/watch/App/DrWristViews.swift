import SwiftUI
import WatchKit

// MARK: - Two pages, the crown scrolls between them
//
// 1. «المشغّل»: what the iPhone is playing (one hero: what is left of it), its buttons (−15, play/pause, +15, next), the sleep
//    timer, the volume with the crown, and «افتح على الآيفون». 2. «قائمة قصيرة»: continue listening, the newest episode, today's
//    article, the radio. Nothing redraws each second except the system's own count, and that count goes when the screen dims.

struct DrWristRoot: View {
    @ObservedObject private var inbox = DrWristInbox.shared
    @Environment(\.scenePhase) private var scenePhase
    private let text = DrWristText.current

    var body: some View {
        TabView {
            TimelineView(.periodic(from: .now, by: 15)) { context in
                PlayerPage(snapshot: inbox.snapshot, now: context.date, reachable: inbox.reachable, text: text)
            }
            TimelineView(.everyMinute) { context in
                ListPage(snapshot: inbox.snapshot, now: context.date, reachable: inbox.reachable, text: text)
            }
        }
        .tabViewStyle(.verticalPage)
        .containerBackground(DrWristStyle.field, for: .tabView)
        .tint(DrWristStyle.ember)
        .watchKitTheme(DrWristStyle.theme)
        .watchLanguage(arabic: text.arabic)
        .onAppear { inbox.ask(force: true) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { inbox.ask() }
        }
    }
}

// MARK: Page 1: the player

private struct PlayerPage: View {
    let snapshot: WatchSnapshot?
    let now: Date
    let reachable: Bool
    let text: DrWristText
    @ObservedObject private var inbox = DrWristInbox.shared

    var body: some View {
        let face = DrWrist.face(snapshot, at: now)
        let np = DrWrist.nowPlaying(snapshot, at: now)
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if case .state(let day) = face, let lines = text.card(for: day, now: now, zone: snapshot?.timeZone ?? .current) {
                    WatchKitStateCard(symbol: DrWristStyle.symbol(for: day), lines: lines)
                } else if let np {
                    NowCard(np: np, now: now, text: text)
                    Controls(np: np, reachable: reachable, text: text)
                    if np.state == .playing { SleepRow(sleep: np.sleep, reachable: reachable, now: now, text: text) }
                    if reachable { PhoneVolume().frame(height: 28).accessibilityLabel(text.volume) }
                    WatchOpenOnPhone(route: route(np.kind), activityType: DrWristHandoff.activityType, words: text.kit)
                } else {
                    WatchKitStateCard(symbol: DrWristStyle.appSymbol, lines: .init(title: text.nothingPlaying, detail: text.playsOnPhone, footnote: nil))
                    if let r = DrWrist.resume(snapshot, at: now) {
                        CommandRow(symbol: DrWristStyle.resumeSymbol, title: text.resumeTitle, detail: text.left(r.remaining),
                                   command: .resume, reachable: reachable)
                    }
                }
                if !reachable, snapshot != nil {
                    Label(text.phoneAway, systemImage: "iphone.slash").font(.caption2).foregroundStyle(.secondary)
                } else if let sent = inbox.lastSent, now.timeIntervalSince(sent.at) < 4 {
                    Text(text.sent).font(.caption2).foregroundStyle(.secondary)
                }
                if let s = snapshot {
                    WatchKitUpdatedLine(readAt: s.readAt, now: now, zone: s.timeZone, words: text.kit)
                }
                WatchKitQuietHoursButton(arabic: text.kit.arabic)
            }
            .padding(.horizontal, 2)
        }
        .navigationTitle(text.appName)
    }

    private func route(_ kind: DrWristKind) -> String {
        switch kind {
        case .listen: return DrWristHandoff.listen
        case .article: return DrWristHandoff.todayArticle
        case .radio: return DrWristHandoff.radio
        }
    }
}

/// One hero: what is left of what plays (a live count while it plays and the screen is lit; a still word otherwise).
private struct NowCard: View {
    let np: DrWristNowPlaying
    let now: Date
    let text: DrWristText
    @Environment(\.isLuminanceReduced) private var dimmed
    @Environment(\.watchKitTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(text.kindWord(np.kind), systemImage: DrWristStyle.symbol(for: np.kind))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(theme.highlight)
            if !np.title.isEmpty {
                Text(np.title)
                    .font(.headline)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(text.stateWord(np)).font(.footnote).foregroundStyle(.secondary)
            if np.state == .finished {
                Label(text.finished, systemImage: DrWristStyle.finishedSymbol)
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                    .foregroundStyle(theme.highlight)
            } else if np.state == .playing, !dimmed, np.end > now {
                ProgressView(timerInterval: np.origin...np.end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                    .tint(theme.highlight)
                Text(timerInterval: now...np.end, countsDown: true)
                    .font(.system(.title2, design: .rounded).weight(.semibold).monospacedDigit())
                    .foregroundStyle(theme.highlight)
                    .clockDirection()
            } else {
                ProgressView(value: np.fraction(at: now)).tint(theme.highlight)
                Text(text.left(np.remaining(at: now)))
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                    .foregroundStyle(theme.highlight)
            }
            if np.others > 0 {
                Text(text.others(np.others)).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.card) }
        .accessibilityElement(children: .combine)
    }
}

/// −15 · play/pause · +15, then «التالي» when the recording has a next one. A live broadcast has play and pause only.
private struct Controls: View {
    let np: DrWristNowPlaying
    let reachable: Bool
    let text: DrWristText

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                key(.back, symbol: "gobackward.15", label: text.back15)
                key(.toggle, symbol: np.state == .playing || np.state == .loading ? "pause.fill" : "play.fill",
                    label: np.state == .playing || np.state == .loading ? text.pause : text.play)
                key(.forward, symbol: "goforward.15", label: text.forward15)
            }
            // The arrows always point the way time runs on the clock, inside Arabic too.
            .environment(\.layoutDirection, .leftToRight)
            if DrWristCommand.available(.next, for: np) {
                Button { DrWristInbox.shared.send(.next) } label: { Label(text.next, systemImage: "forward.end.fill") }
                    .disabled(!reachable)
            }
        }
    }

    @ViewBuilder
    private func key(_ command: DrWristCommand, symbol: String, label: String) -> some View {
        if DrWristCommand.available(command, for: np) {
            Button { DrWristInbox.shared.send(command) } label: { Image(systemName: symbol).font(.title3) }
                .accessibilityLabel(label)
                .disabled(!reachable)
        }
    }
}

/// The sleep timer: one button that steps through 15, 30, 60 minutes, the end of the item, and off (the card's own button).
private struct SleepRow: View {
    let sleep: DrWristSleep
    let reachable: Bool
    let now: Date
    let text: DrWristText

    var body: some View {
        Button { DrWristInbox.shared.send(.sleep) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Label(text.sleepTitle, systemImage: "moon.zzz")
                Text(text.sleepLine(sleep, now: now)).font(.caption2).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .disabled(!reachable)
    }
}

/// The iPhone's own volume, turned with the Digital Crown (the system's control for the paired iPhone).
private struct PhoneVolume: WKInterfaceObjectRepresentable {
    func makeWKInterfaceObject(context: Context) -> WKInterfaceVolumeControl {
        WKInterfaceVolumeControl(origin: .companion)
    }

    func updateWKInterfaceObject(_ object: WKInterfaceVolumeControl, context: Context) {}
}

// MARK: Page 2: the short list

private struct ListPage: View {
    let snapshot: WatchSnapshot?
    let now: Date
    let reachable: Bool
    let text: DrWristText

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text(text.listTitle).font(.caption.weight(.semibold)).foregroundStyle(DrWristStyle.accent)
                if case .state(let day) = DrWrist.face(snapshot, at: now), let lines = text.card(for: day, now: now, zone: snapshot?.timeZone ?? .current) {
                    WatchKitStateCard(symbol: DrWristStyle.symbol(for: day), lines: lines)
                }
                if let r = DrWrist.resume(snapshot, at: now) {
                    CommandRow(symbol: DrWristStyle.resumeSymbol, title: text.resumeTitle, detail: r.title + " · " + text.left(r.remaining),
                               command: .resume, reachable: reachable)
                }
                if let l = DrWrist.latest(snapshot, at: now) {
                    CommandRow(symbol: DrWrist.isNew(l, at: now) ? DrWristStyle.newSymbol : DrWristStyle.symbol(for: .listen),
                               title: DrWrist.isNew(l, at: now) ? text.newEpisode : text.latestTitle, detail: l.title,
                               command: .latest, reachable: reachable)
                }
                if let a = DrWrist.article(snapshot, at: now) {
                    OpenRow(symbol: DrWristStyle.symbol(for: .article), title: text.articleTitle, detail: a.title,
                            route: DrWristHandoff.todayArticle, text: text)
                }
                OpenRow(symbol: DrWristStyle.symbol(for: .radio), title: text.radioTitle, detail: text.readOnPhone,
                        route: DrWristHandoff.radio, text: text)
                if !reachable, snapshot != nil {
                    Label(text.phoneAway, systemImage: "iphone.slash").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 2)
        }
        .navigationTitle(text.listTitle)
    }
}

/// A row that asks the iPhone to start something (it plays on the iPhone, never on the watch).
private struct CommandRow: View {
    let symbol: String
    let title: String
    let detail: String
    let command: DrWristCommand
    let reachable: Bool

    var body: some View {
        Button { DrWristInbox.shared.send(command) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Label(title, systemImage: symbol).font(.footnote.weight(.semibold)).foregroundStyle(DrWristStyle.ember)
                Text(detail).font(.caption2).lineLimit(2).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .disabled(!reachable)
    }
}

/// A row that only opens on the iPhone (an article and the radio play in the site's own player there).
private struct OpenRow: View {
    let symbol: String
    let title: String
    let detail: String
    let route: String
    let text: DrWristText
    @Environment(\.watchKitTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol).font(.footnote.weight(.semibold)).foregroundStyle(theme.highlight)
            Text(detail).font(.caption2).lineLimit(2).foregroundStyle(.secondary)
            WatchOpenOnPhone(route: route, activityType: DrWristHandoff.activityType, words: text.kit)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.card) }
    }
}
