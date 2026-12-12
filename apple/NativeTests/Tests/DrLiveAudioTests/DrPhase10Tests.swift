import SwiftUI
import XCTest
@testable import DrLiveAudio

// Phase 10 wiring for the listening card: Ramadan's touch (seasons), the tinted look, and the things that must stay absent
// (a celebration, a sound, a per-person switch the extension cannot read). The scans cover WHOLE shipped directories, so a new
// file added later is checked too.

final class DrPhase10Tests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!
    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        var c = Calendar(identifier: .gregorian); c.timeZone = utc
        return c.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    // MARK: Seasons

    func testRamadanGivesTheMoonAndNothingElseDoes() throws {
        let inside = try XCTUnwrap(DrAudioPhase10.season(now: date(2026, 2, 25), timeZone: utc, enabled: true))
        XCTAssertEqual(inside.symbol, "moon.stars.fill")
        XCTAssertNil(DrAudioPhase10.season(now: date(2026, 12, 12), timeZone: utc, enabled: true))
        XCTAssertNil(DrAudioPhase10.season(now: date(2026, 2, 17), timeZone: utc, enabled: true), "the day before Ramadan")
        XCTAssertNil(DrAudioPhase10.season(now: date(2026, 3, 22), timeZone: utc, enabled: true), "the day after Ramadan")
        XCTAssertNil(DrAudioPhase10.season(now: date(2060, 3, 1), timeZone: utc, enabled: true), "outside the kit's table: never a guess")
    }

    func testTheKillFlagTurnsTheSeasonOff() {
        XCTAssertNil(DrAudioPhase10.season(now: date(2026, 2, 25), timeZone: utc, enabled: false))
        XCTAssertTrue(DrAudioPhase10.seasonsEnabled, "shipping default")
    }

    func testThisAppInjectsNoExamOrCompetitionWindows() throws {
        // The app has no dates of its own, so only the default (empty) windows may ever reach the kit.
        let card = try source("LiveAudio/DrAudioCard.swift")
        XCTAssertFalse(card.contains("LiveSeasonWindows(exams"), "no exam dates")
        XCTAssertFalse(card.contains("competitions:"), "no competition dates")
        for dir in ["LiveAudio", "DrWidgets", "Shared", "App"] { for f in try swiftFiles(dir) {
            XCTAssertFalse(try String(contentsOf: f, encoding: .utf8).contains("LiveSeasonWindows(exams"), f.lastPathComponent)
        } }
    }

    // MARK: Nothing celebrates

    func testNoShippedFileAsksForACelebration() throws {
        // Charter 4.4 names four endings and a finished recording, article or radio is none of them.
        for dir in ["LiveAudio", "DrWidgets", "Shared", "App", "DrShare", "Clip"] { for f in try swiftFiles(dir) {
            let text = try String(contentsOf: f, encoding: .utf8)
            for word in ["liveCelebration(", "LiveCelebrationRequest", "LiveCelebrationGate", "LiveCelebrationEnding", "celebrationEnabled"] {
                XCTAssertFalse(text.contains(word), "\(f.lastPathComponent) uses \(word)")
            }
        } }
    }

    func testTheFinishedCardIsStillWithAndWithoutRamadan() throws {
        var s = DrListenState(title: "t", kuwaiti: false, duration: 100, position: 100, playing: false, anchor: Date(), english: false,
                              chapter: "", loading: false, hasNext: false, kind: "listen")
        s.finishedAt = Date()
        XCTAssertEqual(DrAudioStyle.symbol(s), "checkmark")
        // The card takes the season as plain data; nothing in it can start motion (no phase is set anywhere in the app's files).
        for dir in ["LiveAudio", "DrWidgets"] { for f in try swiftFiles(dir) {
            XCTAssertFalse(try String(contentsOf: f, encoding: .utf8).contains("liveCelebrationPhase"), f.lastPathComponent)
        } }
    }

    // MARK: No sound, no autoplay in the card

    func testTheCardAndItsWidgetMakeNoSoundAndPlayNothing() throws {
        let banned = ["AVSpeech", "AudioServicesPlay", "AudioToolbox", "AVAudioPlayer", "AVPlayer", "AVAudioEngine", ".play()", "SystemSoundID"]
        for dir in ["LiveAudio", "DrWidgets"] { for f in try swiftFiles(dir) {
            let text = try String(contentsOf: f, encoding: .utf8)
            for word in banned { XCTAssertFalse(text.contains(word), "\(f.lastPathComponent) contains \(word)") }
        } }
    }

    func testNoPerPersonSwitchIsReadInTheWidgetWithoutAShareChannel() throws {
        // This app has no App Groups: a switch set in the app is invisible to the widget extension, so Phase 10 has a kill flag only.
        for f in try swiftFiles("DrWidgets") {
            let text = try String(contentsOf: f, encoding: .utf8)
            XCTAssertFalse(text.contains("suiteName"), f.lastPathComponent)
            XCTAssertFalse(text.contains("seasonsEnabled ="), f.lastPathComponent)
        }
        let entitlements = try String(contentsOf: appDir.appendingPathComponent("DrWidgets/DrWidgets.entitlements"), encoding: .utf8)
        XCTAssertFalse(entitlements.contains("application-groups"))
    }

    // MARK: Tinted and clear

    func testTintedStyleDropsTheEmberAndFullColourKeepsIt() {
        XCTAssertEqual(DrAudioStyle.styled(DrAudioStyle.ember, .fullColor), DrAudioStyle.ember)
        XCTAssertNotEqual(DrAudioStyle.styled(DrAudioStyle.ember, .accented), DrAudioStyle.ember)
        XCTAssertNotEqual(DrAudioStyle.styled(DrAudioStyle.ember, .vibrant), DrAudioStyle.ember)
    }

    func testTheSeasonColourOnTheDeepGroundHasEnoughContrast() throws {
        let v = try XCTUnwrap(LiveSeasonVisual.of(.ramadan))
        let deep = LiveSeasonVisual.RGB(r: 0.082, g: 0.086, b: 0.102)
        XCTAssertGreaterThanOrEqual(LiveSeasonVisual.contrast(v.dark, deep), 3, "WCAG 1.4.11 for a graphic")
    }

    // MARK: Project plumbing (every target that compiles the kit's views compiles what the new views need)

    func testEveryTargetThatCompilesTheKitViewsAlsoCompilesTheNewKitFiles() throws {
        let project = try String(contentsOf: appDir.appendingPathComponent("App.xcodeproj/project.pbxproj"), encoding: .utf8)
        let phases = project.components(separatedBy: "isa = PBXSourcesBuildPhase;").dropFirst().map { $0.components(separatedBy: "runOnlyForDeploymentPostprocessing").first ?? "" }
        let needed = ["LiveKitCalmState.swift", "LiveKitSeasons.swift", "LiveKitCelebration.swift", "LiveKitCelebrationViews.swift",
                      "LiveKitPatternViews.swift", "LiveKitViews.swift", "LiveKitPatterns.swift", "LiveKitCalm.swift", "LiveKitCore.swift"]
        var checked = 0
        for phase in phases where phase.contains("LiveKitPatternViews.swift in Sources") || phase.contains("LiveKitViews.swift in Sources") {
            checked += 1
            for name in needed { XCTAssertTrue(phase.contains("\(name) in Sources"), "a target compiles the kit's views but not \(name)") }
        }
        XCTAssertEqual(checked, 2, "the app and the widget extension")
    }

    func testTheGalleryAndTestsPackageHaveTheNewKitFiles() throws {
        let dir = appDir.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("NativeTests/Sources/DrLiveAudio")
        for name in ["LiveKitSeasons.swift", "LiveKitCelebration.swift", "LiveKitCelebrationViews.swift", "LiveKitCalmState.swift", "LiveKitPatternViews.swift"] {
            XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent(name).path), name)
        }
    }

    // MARK: helpers

    private var appDir: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("ios/App")
    }
    private func source(_ relative: String) throws -> String { try String(contentsOf: appDir.appendingPathComponent(relative), encoding: .utf8) }
    private func swiftFiles(_ dir: String) throws -> [URL] {
        let root = appDir.appendingPathComponent(dir)
        guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return [] }
        return e.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
    }
}
