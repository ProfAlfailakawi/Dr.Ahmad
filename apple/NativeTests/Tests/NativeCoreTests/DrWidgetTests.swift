import XCTest
import SwiftUI
@testable import DrShared

/// The widgets' rules, and (with DR_GALLERY=/some/folder) a picture of every page.
final class DrWidgetTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_797_500_000)
    private func mark(_ position: Double, playing: Bool = false, finished: Bool = false, at: Date? = nil) -> DrListenMark {
        DrListenMark(slug: "a", title: "حلقة", position: position, duration: 600, playing: playing, finished: finished, at: at ?? now)
    }
    private let episodes: [DrWidgetFeed.Episode] = [.init(s: "a", t: "أ", c: "", dur: 600), .init(s: "b", t: "ب", c: "", dur: 100)]

    func testListenPage() {
        XCTAssertEqual(DrListenPage.choose(mark: mark(125), episodes: episodes, now: now), .resume(mark(125)))
        XCTAssertEqual(DrListenPage.choose(mark: mark(5), episodes: episodes, now: now), .latest(episodes[0]))
        XCTAssertEqual(DrListenPage.choose(mark: mark(595), episodes: episodes, now: now), .latest(episodes[0]))
        XCTAssertEqual(DrListenPage.choose(mark: mark(600, finished: true), episodes: episodes, now: now), .latest(episodes[0]))
        // While it plays the card has it: the widget shows another. Past the recording's end the flag is not believed.
        XCTAssertEqual(DrListenPage.choose(mark: mark(100, playing: true), episodes: episodes, now: now), .latest(episodes[1]))
        XCTAssertEqual(DrListenPage.choose(mark: mark(100, playing: true), episodes: episodes, now: now.addingTimeInterval(501)),
                       .resume(mark(100, playing: true)))
        XCTAssertEqual(DrListenPage.choose(mark: nil, episodes: [], now: now), .empty)
    }

    func testReloadOnlyWhenTheScreenWouldChange() {
        XCTAssertTrue(DrListenMark.changed(nil, mark(0)))
        XCTAssertFalse(DrListenMark.changed(mark(100, playing: true), mark(110, playing: true)))
        XCTAssertTrue(DrListenMark.changed(mark(100, playing: true), mark(110)))
        XCTAssertTrue(DrListenMark.changed(mark(100), mark(160)))
    }

    func testFeedAndShelf() throws {
        let json = #"{"v":1,"articles":[{"s":"1","t":"أ","c":"تعليم","dt":""},{"s":"2","t":"ب","c":"تقنية","dt":""},{"s":"3","t":"ج","c":"تعليم","dt":""}],"episodes":[]}"#
        let feed = try XCTUnwrap(DrWidgetFeed.decode(Data(json.utf8)))
        XCTAssertNil(DrWidgetFeed.decode(Data("<!doctype html>".utf8)))
        XCTAssertNil(DrWidgetFeed.decode(Data(#"{"v":1,"articles":[],"episodes":[]}"#.utf8)))
        XCTAssertEqual(feed.categories, ["تعليم", "تقنية"])
        let older = DrBriefing(updatedAt: now.addingTimeInterval(-10), pool: DrBriefing.sample.pool, episodeCount: 0)
        XCTAssertEqual(DrShelf.merge(app: older, feed: feed, fetchedAt: now).briefing?.pool.first?.id, "1")
        let newer = DrBriefing(updatedAt: now.addingTimeInterval(10), pool: DrBriefing.sample.pool, episodeCount: 0)
        XCTAssertEqual(DrShelf.merge(app: newer, feed: feed, fetchedAt: now).briefing, newer)
        XCTAssertEqual(DrShelf.merge(app: older, feed: nil, fetchedAt: nil).briefing, older)
        let shelf = DrShelf.merge(app: nil, feed: feed, fetchedAt: now)
        XCTAssertEqual(shelf.shelf(category: "تقنية", now: now)?.items.map(\.id), ["2"])
        let gone = try XCTUnwrap(shelf.shelf(category: "محذوف", now: now))
        XCTAssertTrue(gone.gone)
        XCTAssertNotEqual(shelf.shelf(category: nil, now: now)?.name, shelf.shelf(category: nil, now: now.addingTimeInterval(86_400))?.name)
    }

    func testBodyTapNeverResumes() {
        for page: DrListenPage in [.resume(mark(125)), .latest(episodes[0]), .empty] {
            XCTAssertNotEqual(DrShared.link(from: page.bodyURL), .resume)
        }
        XCTAssertEqual(DrShared.link(from: DrListenPage.resume(mark(125)).bodyURL), .screen("/listen"))
    }

    func testOldMarkWithoutDialectStillReads() throws {
        let json = #"{"slug":"a","title":"t","position":1,"duration":2,"playing":false,"finished":false,"at":0}"#
        XCTAssertNil(try JSONDecoder().decode(DrListenMark.self, from: Data(json.utf8)).kuwaiti)
    }

    func testLinks() {
        XCTAssertEqual(DrShared.link(from: DrShared.resumeURL), .resume)
        XCTAssertEqual(DrShared.link(from: DrShared.url(episode: "a-b")), .episode("a-b"))
    }

    @MainActor
    func testGallery() throws {
        guard let folder = ProcessInfo.processInfo.environment["DR_GALLERY"] else { throw XCTSkip("set DR_GALLERY") }
        let long = "حين يصبح الامتحان هو الهدف الوحيد للمدرسة والبيت معاً: ماذا يبقى من التعلّم بعد أن تنتهي الدرجات؟"
        let pool = DrBriefing.sample.pool + [
            .init(id: "3", title: "التوقّعات التي تصنع طالباً", category: "التعليم", date: ""),
            .init(id: "4", title: "الصفُّ الذي يخاف من الخطأ", category: "التعليم", date: ""),
            .init(id: "5", title: long, category: "التعليم", date: "")]
        let item = pool[0]
        var crowded = item; crowded.title = long
        let listening = DrListenMark(slug: "a", title: long, position: 3725, duration: 5400, playing: false, finished: false, at: now)
        let others = [DrWidgetFeed.Episode(s: "b", t: pool[1].title, c: "", dur: 200), .init(s: "c", t: pool[2].title, c: "", dur: 300),
                      .init(s: "d", t: long, c: "", dur: 90)]
        let sizes: [(String, DrPageSize, CGSize)] = [("s", .small, CGSize(width: 155, height: 155)), ("m", .medium, CGSize(width: 329, height: 155)),
                                                    ("l", .large, CGSize(width: 329, height: 345))]
        for scheme in [ColorScheme.light, .dark] {
            for (name, size, frame) in sizes {
                let pages: [(String, AnyView)] = [
                    ("article", AnyView(DrArticlePage(head: "مقال اليوم", item: item, more: Array(pool.dropFirst()), size: size) { EmptyView() })),
                    ("crowded", AnyView(DrArticlePage(head: "من التعليم", item: crowded, more: Array(pool.reversed()), size: size) { EmptyView() })),
                    ("empty", AnyView(DrArticlePage(head: "مقال اليوم", item: nil, size: size) { EmptyView() })),
                    ("resume", AnyView(DrListenPageView(page: .resume(listening), others: others, size: size))),
                    ("latest", AnyView(DrListenPageView(page: .latest(others[0]), others: Array(others.dropFirst()), size: size))),
                    ("nothing", AnyView(DrListenPageView(page: .empty, size: size)))]
                for (state, page) in pages {
                    let view = page.frame(width: frame.width, height: frame.height).background(DrInk.of(scheme).paper)
                        .clipShape(RoundedRectangle(cornerRadius: 24)).environment(\.colorScheme, scheme).environment(\.drFlat, true)
                    let r = ImageRenderer(content: view); r.scale = 2
                    let rep = NSBitmapImageRep(cgImage: try XCTUnwrap(r.cgImage))
                    try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(folder)/\(scheme == .dark ? "dark" : "light")-\(state)-\(name).png"))
                }
            }
        }
    }
}
