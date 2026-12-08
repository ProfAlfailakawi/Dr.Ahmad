import AppKit
import CoreText
import SwiftUI

// MARK: - The site's own identity (DESIGN.md): warm paper, quiet ink, one blue for what is read,
// the ember for what is heard, hairlines instead of shadows, El Messiri for titles.

enum DrInk {
    static let canvas = dynamic(0xFCFCFA, 0x0F1115)
    static let wash = dynamic(0xF4F5F3, 0x171A1F)
    static let raised = dynamic(0xFFFFFF, 0x1F2329)
    static let ink = dynamic(0x15161A, 0xECEAE4)
    static let soft = dynamic(0x4E545E, 0xC4C7CC)
    static let accent = dynamic(0x3E5C78, 0x84A9CA)
    static let accentDeep = dynamic(0x33506B, 0xA4C2DC)
    /// The shell's blue (the iPhone app's bar and launch colour).
    static let brand = dynamic(0x2B4C7E, 0x84A9CA)
    static let ember = dynamic(0x8F5A28, 0xD6B78F)
    static let hair = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.isDark ? NSColor(srgbRed: 234 / 255, green: 234 / 255, blue: 231 / 255, alpha: 0.11)
                          : NSColor(srgbRed: 21 / 255, green: 22 / 255, blue: 26 / 255, alpha: 0.09)
    })
    static let canvasNS = dynamicNS(0xFCFCFA, 0x0F1115)

    private static func dynamicNS(_ light: Int, _ dark: Int) -> NSColor {
        NSColor(name: nil) { $0.isDark ? NSColor(hex: dark) : NSColor(hex: light) }
    }
    private static func dynamic(_ light: Int, _ dark: Int) -> Color { Color(nsColor: dynamicNS(light, dark)) }
}

private extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
}

private extension NSColor {
    convenience init(hex: Int) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// El Messiri, the site's title face, read from the site's own font file (public/fonts) bundled with the app.
/// When it cannot be registered the system face is used: nothing breaks.
enum DrType {
    private static let displayName: String? = {
        guard let url = Bundle.main.url(forResource: "el-messiri-700", withExtension: "woff2") else { return nil }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
              let first = descriptors.first else { return nil }
        return CTFontCopyPostScriptName(CTFontCreateWithFontDescriptor(first, 12, nil)) as String
    }()

    static func register() { _ = displayName }

    static func display(_ size: CGFloat) -> Font {
        if let displayName { return .custom(displayName, fixedSize: size) }
        return .system(size: size, weight: .semibold)
    }

    /// Numerals and Latin set quietly beside Arabic.
    static func numeral(_ size: CGFloat, weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .serif).monospacedDigit()
    }
}

enum DrMotion {
    /// One slow curve for the whole app, as on the site.
    static func calm(_ reduce: Bool) -> Animation? { reduce ? nil : .easeOut(duration: 0.28) }
}

// MARK: - Shared pieces

/// A paper card: a hairline, no shadow at rest; on hover the line takes the accent and the card rises a little.
struct DrPaperCard<Content: View>: View {
    var padding: CGFloat = 20
    var radius: CGFloat = 14
    var hoverable = true
    @ViewBuilder var content: () -> Content
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(DrInk.raised, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(hovering ? DrInk.accent.opacity(0.55) : DrInk.hair, lineWidth: 1))
            .shadow(color: .black.opacity(hovering ? 0.10 : 0), radius: 14, y: 6)
            .offset(y: hovering && !reduceMotion ? -2 : 0)
            .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .onHover { inside in
                guard hoverable else { return }
                withAnimation(DrMotion.calm(reduceMotion)) { hovering = inside }
            }
    }
}

struct DrEyebrow: View {
    let text: String
    var tint: Color = DrInk.accent
    var body: some View {
        Text(text).font(.system(size: 11.5, weight: .semibold)).tracking(0.3).foregroundStyle(tint).lineLimit(1)
    }
}

struct DrChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? DrInk.canvas : DrInk.ink)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(selected ? DrInk.accent : (hovering ? DrInk.wash : .clear), in: Capsule())
                .overlay(Capsule().strokeBorder(selected ? .clear : DrInk.hair))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A section's title block: a small eyebrow, the El Messiri title, one quiet line, and a hairline.
struct DrMasthead<Trailing: View>: View {
    let eyebrow: String
    let title: String
    let subtitle: String
    @ViewBuilder var trailing: () -> Trailing
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .lastTextBaseline, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    DrEyebrow(text: eyebrow, tint: DrInk.ember)
                    Text(title).font(DrType.display(38)).foregroundStyle(DrInk.ink)
                    if !subtitle.isEmpty { Text(subtitle).font(.system(size: 14)).foregroundStyle(DrInk.soft) }
                }
                Spacer(minLength: 12)
                trailing()
            }
            Rectangle().fill(DrInk.hair).frame(height: 1)
        }
        .accessibilityElement(children: .contain)
    }
}

struct DrCount: View {
    let value: Int
    let unit: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text("\(value)").font(DrType.numeral(24)).foregroundStyle(DrInk.ink)
            Text(unit).font(.system(size: 12)).foregroundStyle(DrInk.soft)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Loading, empty, failed: one designed state for each, never a blank pane.
struct DrState: View {
    enum Kind { case loading, empty, failed, noResults }
    let kind: Kind
    var title: String
    var message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().fill(DrInk.wash).frame(width: 76, height: 76)
                Circle().strokeBorder(DrInk.hair).frame(width: 76, height: 76)
                if kind == .loading { ProgressView().controlSize(.regular) }
                else { Image(systemName: symbol).font(.system(size: 28, weight: .light)).foregroundStyle(DrInk.accent) }
            }
            Text(title).font(DrType.display(22)).foregroundStyle(DrInk.ink)
            Text(message).font(.system(size: 13.5)).foregroundStyle(DrInk.soft).multilineTextAlignment(.center).frame(maxWidth: 380)
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(.borderedProminent).tint(DrInk.accent).controlSize(.large).padding(.top, 4)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, minHeight: 360)
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        switch kind {
        case .loading: "hourglass"
        case .empty: "tray"
        case .failed: "wifi.exclamationmark"
        case .noResults: "text.magnifyingglass"
        }
    }
}

/// A book's cover with a paper edge and a soft spine; a typeset cover when the picture is missing.
struct DrCover: View {
    let book: DrBook
    var width: CGFloat = 170
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let height = width * 1.42
        Group {
            if let url = DrFormat.absoluteURL(book.cover, base: DrMacModel.home) {
                AsyncImage(url: url, transaction: Transaction(animation: reduceMotion ? nil : .easeOut(duration: 0.3))) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() } else { typeset }
                }
            } else { typeset }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay(alignment: .leading) {
            // The spine sits on the right in a right-to-left book: `.leading` follows the layout direction.
            LinearGradient(colors: [.black.opacity(0.22), .black.opacity(0.02), .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: 12).allowsHitTesting(false)
        }
        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(DrInk.hair))
        .shadow(color: .black.opacity(hovering ? 0.28 : 0.16), radius: hovering ? 18 : 9, y: hovering ? 12 : 6)
        .offset(y: hovering && !reduceMotion ? -4 : 0)
        .onHover { inside in withAnimation(DrMotion.calm(reduceMotion)) { hovering = inside } }
        .accessibilityHidden(true)
    }

    private var typeset: some View {
        ZStack {
            DrInk.brand
            VStack(spacing: 10) {
                Rectangle().fill(.white.opacity(0.35)).frame(width: 34, height: 1)
                Text(book.t).font(DrType.display(max(13, width / 10))).foregroundStyle(.white)
                    .multilineTextAlignment(.center).lineLimit(5).minimumScaleFactor(0.7)
                Rectangle().fill(.white.opacity(0.35)).frame(width: 34, height: 1)
                if !book.y.isEmpty { Text(book.y).font(DrType.numeral(11)).foregroundStyle(.white.opacity(0.8)) }
            }
            .padding(14)
        }
    }
}

/// A thin line of the accent: how far the reader has come.
struct DrProgressLine: View {
    let progress: Double
    var tint: Color = DrInk.accent
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(DrInk.hair)
                Capsule().fill(tint).frame(width: max(0, min(1, progress)) * geo.size.width)
            }
        }
        .frame(height: 3)
        .accessibilityLabel("ما قُرئ")
        .accessibilityValue(DrReading.percent(progress))
    }
}
