import SwiftUI
import WidgetKit

// MARK: - «صفحة كتاب»
//
// The widgets' own signature, drawn here: an ivory page (deep ink at night), a hair rule under the running head,
// a wide margin, and a cloth bookmark hanging from the top edge. On the listening page the bookmark's length is
// how far into the recording the person is. Colours are DESIGN.md's tokens; no gradient, no shadow.
// Pure SwiftUI, so the package in apple/NativeTests renders every state to a picture.

enum DrPageSize { case small, medium, large }

private struct DrFlatKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// Set by the picture tests: `ImageRenderer` cannot draw a `Link`, so its label is drawn alone.
    var drFlat: Bool {
        get { self[DrFlatKey.self] }
        set { self[DrFlatKey.self] = newValue }
    }
}

struct DrTap<Label: View>: View {
    let url: URL
    @ViewBuilder var label: Label
    @Environment(\.drFlat) private var flat
    var body: some View {
        if flat { label } else { Link(destination: url) { label } }
    }
}

struct DrInk {
    let paper: Color, ink: Color, soft: Color, accent: Color, ember: Color, hair: Color
    private static func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> Color {
        Color(.sRGB, red: r / 255, green: g / 255, blue: b / 255, opacity: a)
    }
    static let day = DrInk(paper: rgb(252, 252, 250), ink: rgb(21, 22, 26), soft: rgb(78, 84, 94),
                           accent: rgb(62, 92, 120), ember: rgb(143, 90, 40), hair: rgb(21, 22, 26, 0.12))
    static let night = DrInk(paper: rgb(15, 17, 21), ink: rgb(236, 234, 228), soft: rgb(196, 199, 204),
                             accent: rgb(132, 169, 202), ember: rgb(214, 183, 143), hair: rgb(234, 234, 231, 0.14))
    static func of(_ scheme: ColorScheme) -> DrInk { scheme == .dark ? night : day }
}

/// A ribbon with a swallow tail.
struct DrRibbon: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY - r.width * 0.6))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// The frame every page shares. `mark` is the bookmark's length as a part of the page's height.
struct DrPage<Content: View>: View {
    var mark: Double = 0.2
    var heard = false
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let c = DrInk.of(scheme)
        content
            .padding(.leading, 16).padding(.trailing, 30).padding(.vertical, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .overlay(alignment: .topTrailing) {
                GeometryReader { g in
                    DrRibbon()
                        .fill(heard ? c.ember : c.accent)
                        .frame(width: 9, height: max(16, g.size.height * min(1, max(0, mark))))
                        .widgetAccentable()
                        // RTL: «trailing» is the left edge, where the book's fore-edge is.
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.trailing, 13)
                }
                .accessibilityHidden(true)
            }
            .environment(\.layoutDirection, .rightToLeft)
    }
}

/// The running head: what this page is, with a short hair rule under it.
struct DrHead: View {
    let text: String
    var heard = false
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let c = DrInk.of(scheme)
        VStack(alignment: .leading, spacing: 4) {
            Text(text).font(.caption2.weight(.bold)).foregroundStyle(heard ? c.ember : c.accent).lineLimit(1).widgetAccentable()
            Rectangle().fill(c.hair).frame(width: 28, height: 1)
        }
    }
}

private extension Font {
    static func page(_ size: CGFloat) -> Font { .system(size: size, weight: .bold, design: .serif) }
}

/// Index lines under or beside the main piece.
struct DrIndexLines<Destination>: View where Destination: Sequence, Destination.Element == (String, String, URL) {
    let lines: Destination
    var limit = 2
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let c = DrInk.of(scheme)
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(lines), id: \.0) { line in
                DrTap(url: line.2) {
                    VStack(alignment: .leading, spacing: 5) {
                        Rectangle().fill(c.hair).frame(height: 1)
                        Text(line.1).font(.footnote).foregroundStyle(c.ink).lineLimit(limit)
                            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }
}

/// «مقال اليوم» and «من تصنيف»: one title set large; medium adds a margin of two more, large an index under it.
struct DrArticlePage<Corner: View>: View {
    let head: String
    let item: DrBriefing.Item?
    var more: [DrBriefing.Item] = []
    var note = ""
    let size: DrPageSize
    @ViewBuilder var corner: Corner
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        DrPage(mark: size == .large ? 0.12 : 0.22) {
            if size == .medium, !more.isEmpty, item != nil {
                HStack(alignment: .top, spacing: 14) {
                    main.frame(maxWidth: .infinity, alignment: .leading)
                    index(2).frame(maxWidth: .infinity, alignment: .leading)
                }
            } else if size == .large, item != nil {
                VStack(alignment: .leading, spacing: 12) {
                    main.fixedSize(horizontal: false, vertical: true)
                    index(4)
                    Spacer(minLength: 0)
                }
            } else {
                main
            }
        }
    }

    private func index(_ n: Int) -> some View {
        DrIndexLines(lines: more.prefix(n).map { ($0.id, $0.title, DrShared.url(article: $0.id)) }, limit: 2)
    }

    private var main: some View {
        let c = DrInk.of(scheme)
        return VStack(alignment: .leading, spacing: 7) {
            DrHead(text: head)
            if let item {
                Text(item.title).font(.page(size == .small ? 17 : size == .medium ? 18 : 24)).foregroundStyle(c.ink)
                    .lineLimit(size == .large ? 3 : 4).minimumScaleFactor(0.85).multilineTextAlignment(.leading)
                if size != .large { Spacer(minLength: 0) }
                HStack(spacing: 6) {
                    Text(note.isEmpty ? (size == .large && !item.date.isEmpty ? "\(item.category) · \(item.date)" : item.category) : note)
                        .font(.caption2.weight(.semibold)).foregroundStyle(c.soft).lineLimit(1)
                    Spacer(minLength: 0)
                    corner
                }
            } else {
                Text("صفحة بيضاء بعد. افتح التطبيق مرة واحدة.").font(.subheadline).foregroundStyle(c.soft)
                Spacer(minLength: 0)
            }
        }
    }
}

/// «أين وقفت»: the episode, where the bookmark is, and «أكمل». Without a bookmark, the newest episode.
struct DrListenPageView: View {
    let page: DrListenPage
    var others: [DrWidgetFeed.Episode] = []
    let size: DrPageSize
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let c = DrInk.of(scheme)
        DrPage(mark: ribbon, heard: true) {
            VStack(alignment: .leading, spacing: 7) {
                DrHead(text: head, heard: true)
                if let title {
                    Text(title).font(.page(size == .small ? 16 : size == .medium ? 19 : 24)).foregroundStyle(c.ink)
                        .lineLimit(size == .large ? 3 : size == .medium ? 2 : 3).minimumScaleFactor(0.85)
                        .multilineTextAlignment(.leading).privacySensitive(isMine)
                    if size != .large { Spacer(minLength: 0) }
                    HStack(spacing: 8) {
                        Text(detail).font(.caption2.weight(.semibold).monospacedDigit()).foregroundStyle(c.soft)
                            .lineLimit(1).minimumScaleFactor(0.8).privacySensitive(isMine)
                        Spacer(minLength: 0)
                        // A small widget has one tap, and a tap on the page never starts sound: no button there.
                        if size != .small { DrTap(url: action) {
                            HStack(spacing: 4) {
                                Image(systemName: "play.fill").font(.system(size: 9, weight: .bold))
                                Text(isMine ? "أكمل" : "استمع").font(.caption.weight(.bold)).fixedSize()
                            }
                            .foregroundStyle(c.ember)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .overlay(Capsule().strokeBorder(c.ember, lineWidth: 1))
                            .widgetAccentable()
                        } }
                    }
                } else {
                    Text("لا علامة بعد. افتح «استمع» في التطبيق.").font(.subheadline).foregroundStyle(c.soft)
                    Spacer(minLength: 0)
                }
                if size == .large, !others.isEmpty {
                    DrIndexLines(lines: others.prefix(3).map { ($0.s, $0.t, DrShared.url(episode: $0.s)) }, limit: 1)
                        .padding(.top, 6)
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private var isMine: Bool { if case .resume = page { return true }; return false }
    private var head: String {
        switch page {
        case .resume: return "وقفت هنا"
        case .latest: return "أحدث حلقة"
        case .empty: return "مجلس الفكرة"
        }
    }
    private var title: String? {
        switch page {
        case .resume(let m): return m.title
        case .latest(let e): return e.t
        case .empty: return nil
        }
    }
    private var detail: String {
        switch page {
        case .resume(let m): return size == .small ? DrListenMark.clock(m.position) : "عند \(DrListenMark.clock(m.position)) · بقي \(m.minutesLeft) د"
        case .latest(let e): return e.dur > 0 ? DrListenMark.clock(Double(e.dur)) : e.c
        case .empty: return ""
        }
    }
    private var ribbon: Double { if case .resume(let m) = page { return m.fraction }; return 0.18 }
    var action: URL {
        switch page {
        case .resume: return DrShared.resumeURL
        case .latest(let e): return DrShared.url(episode: e.s)
        case .empty: return DrShared.url(screen: "listen")
        }
    }
}

extension DrListenPage {
    /// Where a tap on the widget itself goes (every size and the Lock Screen): a page, never a playing recording.
    /// Only the «أكمل» button uses `drahmad://resume`.
    var bodyURL: URL {
        if case .latest(let e) = self { return DrShared.url(episode: e.s) }
        return DrShared.url(screen: "listen")
    }
}
