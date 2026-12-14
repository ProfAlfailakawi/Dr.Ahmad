import XCTest
@testable import WatchLogic

/// What must never reach Dr. Ahmad's wrist (spec §2.6 and §6.5): no amount, person's name, address, phone, grade, rank,
/// question text, message or mail text, book text. Scanned over every shipped file of the watch app, its widgets, the shared
/// kit and the iPhone's sender (`WatchGuard` is the kit's own scan, copied here byte for byte).
final class DrWristPrivacyTests: XCTestCase {
    private let apple: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private var sender: URL { apple.appendingPathComponent("ios/App/App/DrWatchLink.swift") }
    private var wrist: [URL] { [apple.appendingPathComponent("watch"), apple.appendingPathComponent("WatchKit/Sources")] }

    /// This app's own words that must not appear in wrist code (comments are stripped first: they may say what is never sent).
    static let forbidden = #"(?i)\bemail|\bmail\b|messageText|contact|\baddress|phone ?number|\bmobile\b|excerpt|transcript|\bchapters?\b|\.q\b|nameOf|personName|نص الرسالة|البريد|العنوان|الجوال|رقم الهاتف|الرسائل"#

    static func violations(in code: String) -> [String] {
        var out: [String] = []
        var search = code.startIndex..<code.endIndex
        while let r = code.range(of: forbidden, options: .regularExpression, range: search) {
            out.append(String(code[r])); search = r.upperBound..<code.endIndex
        }
        return out
    }

    func testTheScannerCatchesWhatItIsFor() {
        XCTAssertFalse(Self.violations(in: "Text(episode.q)").isEmpty)
        XCTAssertFalse(Self.violations(in: "let e = article.excerpt").isEmpty)
        XCTAssertFalse(Self.violations(in: #"Text("الرسائل")"#).isEmpty)
        XCTAssertTrue(Self.violations(in: WatchGuard.strippingComments("Text(np.title) // never a mail")).isEmpty)
    }

    func testTheShippedWatchFilesAreFound() throws {
        let names = try WatchGuard.swiftFiles(under: wrist + [sender]).map(\.lastPathComponent)
        for expected in ["DrWatchApp.swift", "DrWristViews.swift", "DrWristInbox.swift", "DrWatchWidgets.swift", "DrWrist.swift",
                         "DrWristText.swift", "WatchKitSnapshot.swift", "DrWatchLink.swift"] {
            XCTAssertTrue(names.contains(expected), "\(expected) is scanned")
        }
    }

    func testMainPlayerPageOffersQuietHoursSettings() throws {
        let code = try String(contentsOf: apple.appendingPathComponent("watch/App/DrWristViews.swift"), encoding: .utf8)
        let playerStart = try XCTUnwrap(code.range(of: "private struct PlayerPage: View"))
        let listStart = try XCTUnwrap(code.range(of: "// MARK: Page 2: the short list", range: playerStart.upperBound..<code.endIndex))
        let playerPage = code[playerStart.lowerBound..<listStart.lowerBound]
        XCTAssertTrue(playerPage.contains("WatchKitQuietHoursButton(arabic: text.kit.arabic)"))
    }

    /// The kit's scan: no money, no grades or rank, no speech or played sound, no loud effect, no network, no other haptic engine.
    func testNoMoneyScoresSoundOrNetworkOnTheWrist() throws {
        XCTAssertEqual(try WatchGuard.violations(under: wrist), [])
    }

    /// No haptic at all in this app (§6.5 names no haptic moment for Dr. Ahmad); the kit's player is the only device caller.
    func testNoHapticIsPlayedByThisApp() throws {
        XCTAssertEqual(try WatchGuard.deviceCallSites(under: wrist + [sender]), ["WatchKitHapticPlayer.swift": 1])
        for f in try WatchGuard.swiftFiles(under: [apple.appendingPathComponent("watch")]) {
            let code = try WatchGuard.code(of: f)
            XCTAssertFalse(code.contains("WatchKitHaptic"), "\(f.lastPathComponent) plays no haptic")
            XCTAssertFalse(code.contains("WatchReceiver"), "\(f.lastPathComponent) uses its own inbox (the kit's receiver taps on arrival)")
        }
    }

    func testNoMailMessageBookTextOrPersonOnTheWrist() throws {
        var found: [String] = []
        for f in try WatchGuard.swiftFiles(under: [apple.appendingPathComponent("watch"), sender]) {
            let v = Self.violations(in: try WatchGuard.code(of: f))
            if !v.isEmpty { found.append("\(f.lastPathComponent): \(v)") }
        }
        XCTAssertEqual(found, [])
    }

    /// The watch never plays: no player, no address of a recording, no network (§9.5 not decided).
    func testTheWatchHasNoPlayerAndNoRecordingAddress() throws {
        for f in try WatchGuard.swiftFiles(under: [apple.appendingPathComponent("watch")]) {
            let code = try WatchGuard.code(of: f)
            for word in ["AVPlayer", "AVQueuePlayer", "https://", ".mp3", ".m4a", "src"] {
                XCTAssertFalse(code.contains(word), "\(f.lastPathComponent) has no \(word)")
            }
        }
    }

    /// The iPhone's sender reads the one hub, never a player's own state, and sends the episode's title, not its question.
    func testTheSenderTalksToTheOneHub() throws {
        let code = try WatchGuard.code(of: sender)
        XCTAssertTrue(code.contains("DrLive.shared.wristMoment"))
        XCTAssertTrue(code.contains("DrLive.shared.performFromWatch"))
        for word in ["DrWebAudio", "cookie", "password", "token", "session.setIdentity"] {
            XCTAssertFalse(code.contains(word), "DrWatchLink never touches \(word)")
        }
        let live = try WatchGuard.code(of: apple.appendingPathComponent("ios/App/App/Screens/DrLive.swift"))
        XCTAssertTrue(live.contains("func performFromWatch"))
        XCTAssertTrue(live.contains("DrWatchLink.shared.audioChanged()"))
    }

    /// The watch link is activated at launch, before the listening card, inside `didFinishLaunching`.
    func testTheLinkStartsAtLaunch() throws {
        let code = try WatchGuard.code(of: apple.appendingPathComponent("ios/App/App/AppDelegate.swift"))
        let link = try XCTUnwrap(code.range(of: "DrWatchLink.shared.activate()"))
        let live = try XCTUnwrap(code.range(of: "DrLive.shared.start()"))
        XCTAssertTrue(link.upperBound < live.lowerBound)
        let plist = try String(contentsOf: apple.appendingPathComponent("ios/App/App/Info.plist"), encoding: .utf8)
        XCTAssertTrue(plist.contains("com.dralfailakawi.library.watch.open"), "«افتح على الهاتف» is a declared activity")
    }

    /// `WatchGuard.swift` here is a copy of the kit's file: they must not drift apart.
    func testTheGuardIsTheKitsOwnFile() throws {
        let kit = try Data(contentsOf: apple.appendingPathComponent("WatchKit/Tests/WatchKitTests/WatchGuard.swift"))
        let here = try Data(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("WatchGuard.swift"))
        XCTAssertEqual(kit, here)
    }

    // MARK: Every fixed string the wrist can show

    static func everyWristString(_ t: DrWristText) -> [String] {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let np = DrWristNowPlaying(kind: .listen, title: "", duration: 60, position: 0, anchor: now, state: .playing)
        var all = [t.appName, t.waiting, t.waitingDetail, t.stale, t.staleDetail, t.nothingPlaying, t.listen, t.finished,
                   t.onPhone, t.play, t.pause, t.back15, t.forward15, t.next, t.volume, t.phoneAway, t.sent, t.sleepTitle,
                   t.listTitle, t.resumeTitle, t.latestTitle, t.newEpisode, t.articleTitle, t.radioTitle, t.playsOnPhone,
                   t.readOnPhone, t.faceName, t.faceDescription, t.stackName, t.stackDescription,
                   t.others(2), t.left(600), t.minutesShort(600), t.sleepLine(.off, now: now), t.sleepLine(.endOfItem, now: now),
                   t.sleepLine(.at(now.addingTimeInterval(900)), now: now)]
        all += DrWristKind.allCases.map(t.kindWord)
        for s in DrWristPlayState.allCases { var p = np; p.state = s; all.append(t.stateWord(p)) }
        for k in DrWristKind.allCases { var p = np; p.kind = k; all.append(t.stateWord(p)) }
        return all
    }

    /// The full list, read here so a reviewer sees every wrist string in one place; none names money, a grade, a person, mail.
    func testEveryWristStringIsListedAndClean() {
        let words = #"(?i)\b(kwd|price|amount|payment|grade|rank|score|email|mail|message|address|phone number)\b|دينار|المبلغ|درجة|الترتيب|البريد|الرسائل|العنوان|رقم الهاتف"#
        for arabic in [true, false] {
            let list = Self.everyWristString(DrWristText(arabic: arabic))
            XCTAssertGreaterThanOrEqual(list.count, 40)
            for s in list {
                XCTAssertFalse(s.isEmpty)
                XCTAssertNil(s.range(of: words, options: .regularExpression), s)
            }
        }
    }
}
