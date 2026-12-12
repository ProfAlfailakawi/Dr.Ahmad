import SwiftUI
import XCTest
import ImageIO
import UniformTypeIdentifiers
@testable import DrLiveAudio

// The screenshot gallery of the listening card (charter 4.7): every state on every surface, light and dark, Arabic and English,
// plus the accessibility sizes. It writes PNGs and an index.html only when LIVE_GALLERY_DIR names a scratch folder (never committed):
//   LIVE_GALLERY_DIR=<scratch> ~/.appstoreconnect/rel/heavy.sh swift test --filter DrGalleryTests
// Without it only the smoke test runs: every state renders on every surface in both languages and the picture is not blank.

private let galleryNow = Date(timeIntervalSince1970: 1_800_000_000)

enum DrGallery {
    static let council = "الفكر والعمل الجاد في المجلس"
    static let article = "لماذا نقرأ؟ تأمل في معنى القراءة"
    static let radio = "حلقة عن الصبر"

    struct Entry { var name: String; var stale = false; var ramadan = false; var make: (Bool) -> DrListenState }

    static func state(_ kind: String, title: String = council, playing: Bool = true, position: Double = 420, duration: Double = 1800,
                      loading: Bool = false, chip: Bool = false, next: Bool = false,
                      mutate: @escaping (inout DrListenState) -> Void = { _ in }) -> (Bool) -> DrListenState {
        { en in
            var s = DrListenState(title: en && title == council ? "Thought and Serious Work in the Majlis" : title, kuwaiti: false, duration: duration,
                                  position: position, playing: playing, anchor: galleryNow, english: en, chapter: "", loading: loading,
                                  hasNext: next, kind: kind)
            s.chip = chip ? (en ? "+1 more" : "و1 غيرها") : ""
            mutate(&s)
            return s
        }
    }

    static var entries: [Entry] {
        let nextRadio: (inout DrListenState) -> Void = { $0.nextTitle = "حلقة عن القراءة"; $0.nextAt = galleryNow.addingTimeInterval(900) }
        return [
            Entry(name: "listen-playing", make: state("listen", next: true)),
            Entry(name: "listen-playing-chip", make: state("listen", chip: true, next: true)),
            // Phase 10: Ramadan's touch (the only season this app draws). The finished card shows it too and stays still: no celebration.
            Entry(name: "listen-playing-ramadan", ramadan: true, make: state("listen", chip: true, next: true)),
            Entry(name: "listen-finished-ramadan", ramadan: true, make: state("listen", playing: false, position: 1800) { $0.finishedAt = galleryNow }),
            Entry(name: "listen-paused", make: state("listen", playing: false, next: true)),
            Entry(name: "listen-loading", make: state("listen", loading: true)),
            Entry(name: "listen-chapter", make: state("listen") { $0.chapter = "فكرة الجدية" }),
            Entry(name: "listen-sleep-15", make: state("listen") { $0.sleepAt = galleryNow.addingTimeInterval(900) }),
            Entry(name: "listen-sleep-end", make: state("listen") { $0.sleepAtEnd = true }),
            Entry(name: "listen-stale", stale: true, make: state("listen", playing: false, next: true)),
            Entry(name: "listen-clock-ran-out", stale: true, make: state("listen", position: 1790)),
            Entry(name: "listen-finished", make: state("listen", playing: false, position: 1800) { $0.finishedAt = galleryNow }),
            Entry(name: "listen-over-an-hour", make: state("listen", position: 600, duration: 9000, next: true)),
            Entry(name: "listen-long-title", make: state("listen", title: "هذا عنوان طويل جداً لحلقة من حلقات المجلس يتكلم عن الفكر والعمل والجدية والاستمرار في الطريق", next: true)),
            Entry(name: "article-playing", make: state("article", title: article, position: 90, duration: 540)),
            Entry(name: "article-paused", make: state("article", title: article, playing: false, position: 90, duration: 540)),
            Entry(name: "article-sleep-end", make: state("article", title: article, position: 90, duration: 540) { $0.sleepAtEnd = true }),
            Entry(name: "article-finished", make: state("article", title: article, playing: false, position: 540, duration: 540) { $0.finishedAt = galleryNow }),
            Entry(name: "radio-playing-next", make: state("radio", title: radio, position: 300, duration: 1200, mutate: nextRadio)),
            Entry(name: "radio-playing-chip", make: state("radio", title: radio, position: 300, duration: 1200, chip: true, mutate: nextRadio)),
            Entry(name: "radio-paused", make: state("radio", title: radio, playing: false, position: 300, duration: 1200)),
            Entry(name: "radio-stale", stale: true, make: state("radio", title: radio, playing: false, position: 300, duration: 1200)),
            Entry(name: "radio-kuwaiti", make: state("radio", title: radio, position: 300, duration: 1200) { $0.kuwaiti = true }),
        ]
    }

    @MainActor static func card(_ s: DrListenState, surface: LiveSurface, stale: Bool, ramadan: Bool = false) -> AnyView {
        let season = ramadan ? LiveSeasonVisual.of(.ramadan) : nil
        let glyph: (LiveAudioControl) -> DrAudioControlGlyph = { DrAudioControlGlyph(control: $0, state: s, stale: stale, dimmed: surface == .alwaysOn) }
        switch surface {
        case .lockScreen, .expanded, .alwaysOn, .stand:
            return AnyView(DrAudioCardBody(state: s, stale: stale, surface: surface, driven: false, now: galleryNow, spoken: nil, season: season, control: glyph).background(DrPalette.deep))
        case .compact:
            return AnyView(HStack(spacing: 8) {
                DrAudioCompactLeading(state: s, stale: stale).frame(width: 24, height: 24)
                Spacer(minLength: 30)
                DrAudioCompactTrailing(state: s, stale: stale, driven: false, now: galleryNow)
            }.padding(.horizontal, 12).frame(maxHeight: .infinity).background(Capsule().fill(Color.black)))
        case .minimal:
            return AnyView(DrAudioMinimal(state: s, stale: stale, now: galleryNow).frame(width: 24, height: 24).padding(6).background(Circle().fill(Color.black)))
        case .small:
            return AnyView(DrAudioSmall(state: s, stale: stale, driven: false, now: galleryNow, season: season).background(DrPalette.deep))
        }
    }

    /// A banner is framed at the system's real cap (160 points): the real Lock Screen sizes the card to its content up to it.
    @MainActor static func framed(_ view: AnyView, surface: LiveSurface, english: Bool, scheme: ColorScheme, type: DynamicTypeSize) -> AnyView {
        let size = surface.designSize
        let tall = [LiveSurface.lockScreen, .expanded, .alwaysOn].contains(surface)
        let background: Color = surface == .small ? Color(white: 0.09) : (surface.forcesDark ? .black : (scheme == .dark ? Color(white: 0.13) : Color(white: 0.95)))
        return AnyView(view.frame(width: size.width, height: tall ? 160 : size.height).background(background).liveCardLanguage(english: english)
            .environment(\.colorScheme, surface.forcesDark ? .dark : scheme).environment(\.dynamicTypeSize, type))
    }

    @MainActor static func png(_ view: some View) -> Data? {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    static let accessibility: [(String, DynamicTypeSize)] = [("ax1", .accessibility1), ("ax3", .accessibility3)]
    static let accessibilitySurfaces: [LiveSurface] = [.lockScreen, .expanded, .small, .stand]
}

final class DrGalleryTests: XCTestCase {
    @MainActor
    func testWriteTheGallery() throws {
        guard let path = ProcessInfo.processInfo.environment["LIVE_GALLERY_DIR"], !path.isEmpty else { throw XCTSkip("Set LIVE_GALLERY_DIR to a scratch folder.") }
        let dir = URL(fileURLWithPath: path, isDirectory: true)
        var count = 0
        var html = "<!doctype html><meta charset=utf-8><style>body{font:13px system-ui;background:#888}img{max-width:420px}</style>"
        for entry in DrGallery.entries {
            let folder = dir.appendingPathComponent("dr-" + entry.name)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            html += "<h2>\(entry.name)</h2><table>"
            func write(_ surface: LiveSurface, _ en: Bool, _ scheme: ColorScheme, _ type: DynamicTypeSize, _ name: String) throws {
                let v = DrGallery.framed(DrGallery.card(entry.make(en), surface: surface, stale: entry.stale, ramadan: entry.ramadan), surface: surface, english: en, scheme: scheme, type: type)
                guard let data = DrGallery.png(v) else { throw CocoaError(.fileWriteUnknown) }
                try data.write(to: folder.appendingPathComponent(name)); count += 1
                html += "<td><img src=\"dr-\(entry.name)/\(name)\"></td>"
            }
            for surface in LiveSurface.allCases {
                html += "<tr><th>\(surface.rawValue)</th>"
                for scheme in [ColorScheme.light, .dark] { for en in [false, true] {
                    try write(surface, en, scheme, .large, "\(surface.rawValue)-\(scheme == .dark ? "dark" : "light")-\(en ? "en" : "ar").png") } }
                html += "</tr>"
            }
            for (label, size) in DrGallery.accessibility {
                for surface in DrGallery.accessibilitySurfaces {
                    html += "<tr><th>\(surface.rawValue) \(label)</th>"
                    for en in [false, true] { try write(surface, en, .light, size, "\(surface.rawValue)-light-\(en ? "en" : "ar")-\(label).png") }
                    html += "</tr>"
                }
            }
            html += "</table>"
        }
        try html.write(to: dir.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
        XCTAssertEqual(count, DrGallery.entries.count * (LiveSurface.allCases.count * 4 + DrGallery.accessibility.count * DrGallery.accessibilitySurfaces.count * 2))
    }

    /// Always runs: every state renders on every surface in both languages and the picture is not blank.
    @MainActor
    func testEveryStateRendersOnEverySurfaceInBothLanguages() throws {
        for entry in DrGallery.entries {
            for surface in LiveSurface.allCases {
                for en in [false, true] {
                    let v = DrGallery.framed(DrGallery.card(entry.make(en), surface: surface, stale: entry.stale, ramadan: entry.ramadan), surface: surface, english: en, scheme: .dark, type: .large)
                    let data = try XCTUnwrap(DrGallery.png(v), "\(entry.name) \(surface.rawValue) \(en)")
                    XCTAssertGreaterThan(data.count, 400, "\(entry.name) \(surface.rawValue) \(en) is blank")
                }
            }
        }
    }
}
