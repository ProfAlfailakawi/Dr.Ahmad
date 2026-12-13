import RelevanceKit
import SwiftUI
import WidgetKit

// MARK: - Complications and the Smart Stack
//
// Both widgets read the reading the watch app keeps in the shared keychain item (WatchVault): no network, no App Group.
// The face says one thing: what is left of what the iPhone plays (a ring and the minutes), else «جديد: حلقة», else what is
// left to continue, else the app. The timeline has an entry at each moment the meaning changes; each carries its relevance
// for the Smart Stack (1 while something plays, 0.6 for a new episode, 0.4 at the person's usual listening hour).

@main
struct DrWatchWidgets: WidgetBundle {
    var body: some Widget {
        DrFaceComplication()
        DrListenStackWidget()
    }
}

struct DrEntry: TimelineEntry {
    let date: Date
    let snapshot: WatchSnapshot?
    let relevance: TimelineEntryRelevance?
}

struct DrProvider: TimelineProvider {
    private var sample: WatchSnapshot? { DrWristSample.snapshot("playing", at: Date(), arabic: DrWristText.current.arabic) }

    func placeholder(in context: Context) -> DrEntry {
        DrEntry(date: Date(), snapshot: sample, relevance: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (DrEntry) -> Void) {
        let kept = WatchVault.read()
        completion(DrEntry(date: Date(), snapshot: context.isPreview && kept == nil ? sample : kept, relevance: nil))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DrEntry>) -> Void) {
        let now = Date()
        guard let s = WatchVault.read() else {
            completion(Timeline(entries: [DrEntry(date: now, snapshot: nil, relevance: nil)], policy: .never))
            return
        }
        let entries = DrWrist.timelineDates(s, from: now).map { date in
            DrEntry(date: date, snapshot: s, relevance: TimelineEntryRelevance(score: DrWrist.relevance(s, at: date)))
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }

    func relevance() async -> WidgetRelevance<Void> {
        WidgetRelevance(DrWrist.relevantSpans(WatchVault.read(), from: Date()).map { span in
            if #available(watchOS 26.0, *) { return WidgetRelevanceAttribute(context: .date(interval: span, kind: .scheduled)) }
            return WidgetRelevanceAttribute(context: .date(from: span.start, to: span.end))
        })
    }
}

struct DrFaceComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: DrWristKinds.face, provider: DrProvider()) { entry in
            DrFaceView(entry: entry)
        }
        .configurationDisplayName(DrWristText.current.faceName)
        .description(DrWristText.current.faceDescription)
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}

struct DrListenStackWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: DrWristKinds.stack, provider: DrProvider()) { entry in
            DrStackView(entry: entry)
        }
        .configurationDisplayName(DrWristText.current.stackName)
        .description(DrWristText.current.stackDescription)
        .supportedFamilies([.accessoryRectangular])
    }
}

// MARK: - What an entry says

private struct Glance {
    let face: DrWristFace
    let snapshot: WatchSnapshot?
    let date: Date
    let text = DrWristText.current

    init(_ entry: DrEntry) {
        face = DrWrist.face(entry.snapshot, at: entry.date)
        snapshot = entry.snapshot
        date = entry.date
    }

    var symbol: String {
        switch face {
        case .nowPlaying(let np): return np.state == .finished ? DrWristStyle.finishedSymbol : DrWristStyle.symbol(for: np.kind)
        case .newEpisode: return DrWristStyle.newSymbol
        case .resume: return DrWristStyle.resumeSymbol
        case .idle: return DrWristStyle.appSymbol
        case .state(let day): return DrWristStyle.symbol(for: day)
        }
    }

    /// The one line a face may carry: «يُشغَّل الآن · 12 د», «جديد: حلقة», «أكمل الاستماع · 21 د», «استمع», or the state's short line.
    var line: String {
        switch face {
        case .nowPlaying(let np):
            return np.state == .finished ? text.finished : text.stateWord(np) + " · " + text.minutesShort(np.remaining(at: date))
        case .newEpisode: return text.newEpisode
        case .resume(let r): return text.resumeTitle + " · " + text.minutesShort(r.remaining)
        case .idle: return text.listen
        case .state(let day): return text.shortLine(for: day)
        }
    }

    /// A big short value for the circle and the corner: the minutes left.
    var number: String? {
        switch face {
        case .nowPlaying(let np): return np.state == .finished ? nil : text.minutesShort(np.remaining(at: date))
        case .resume(let r): return text.minutesShort(r.remaining)
        default: return nil
        }
    }

    /// The public title shown under the line on the larger shapes (what plays, the new episode, what to continue).
    var title: String? {
        switch face {
        case .nowPlaying(let np): return np.title.isEmpty ? text.kindWord(np.kind) : np.title
        case .newEpisode(let l): return l.title
        case .resume(let r): return r.title
        default: return nil
        }
    }

    /// The ring: how far what plays has gone (a still value; the system redraws it at each entry).
    var fraction: Double? {
        guard case .nowPlaying(let np) = face, np.state != .finished else { return nil }
        return np.fraction(at: date)
    }

    /// The live count to the end, only while it plays.
    var countdown: ClosedRange<Date>? {
        guard case .nowPlaying(let np) = face, np.state == .playing, np.end > date else { return nil }
        return date...np.end
    }
}

struct DrFaceView: View {
    let entry: DrEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let g = Glance(entry)
        content(g)
            .watchLanguage(arabic: g.text.arabic)
            .containerBackground(for: .widget) { DrWristStyle.field }
    }

    @ViewBuilder
    private func content(_ g: Glance) -> some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                if case .nowPlaying(let np) = g.face, np.state == .playing, g.countdown != nil {
                    ProgressView(timerInterval: np.origin...np.end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                        .progressViewStyle(.circular).tint(DrWristStyle.ember)
                } else if let f = g.fraction {
                    ProgressView(value: f).progressViewStyle(.circular).tint(DrWristStyle.ember)
                } else {
                    AccessoryWidgetBackground()
                }
                VStack(spacing: 0) {
                    Image(systemName: g.symbol).font(.system(size: 10)).widgetAccentable()
                    if let n = g.number {
                        Text(verbatim: n).font(.system(.footnote, design: .rounded).weight(.semibold).monospacedDigit()).minimumScaleFactor(0.6).lineLimit(1)
                    }
                }
            }
        case .accessoryCorner:
            Image(systemName: g.symbol)
                .font(.title3)
                .widgetAccentable()
                .widgetLabel { Text(g.line) }
        case .accessoryInline:
            Label(g.line, systemImage: g.symbol)
        default:
            RectLines(g: g)
        }
    }
}

struct DrStackView: View {
    let entry: DrEntry

    var body: some View {
        let g = Glance(entry)
        RectLines(g: g)
            .watchLanguage(arabic: g.text.arabic)
            .containerBackground(for: .widget) { DrWristStyle.field }
    }
}

/// Three lines: what it is, the public title, and the live count (or how old the reading is).
private struct RectLines: View {
    let g: Glance

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label(g.line, systemImage: g.symbol)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(DrWristStyle.ember)
                .widgetAccentable()
                .lineLimit(1)
            if let title = g.title {
                Text(title).font(.headline).lineLimit(1)
            } else if case .state(.stale(let read)) = g.face {
                Text(g.text.lastUpdate(g.text.kit.when(read, now: g.date, zone: g.snapshot?.timeZone ?? .current)))
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            } else {
                Text(g.text.appName).font(.headline).lineLimit(1)
            }
            if let r = g.countdown {
                Text(timerInterval: r, countsDown: true).font(.caption2).monospacedDigit().foregroundStyle(DrWristStyle.ember).clockDirection().fixedSize()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
