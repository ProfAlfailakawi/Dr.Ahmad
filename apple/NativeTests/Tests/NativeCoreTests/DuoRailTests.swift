import XCTest
import CoreGraphics
@testable import DrLogic

/// The Duo-closed gate for the rail's top capsule on web tabs: UIKit's occlusion report only, never the window's shape.
final class DuoRailTests: XCTestCase {
    private let duo = CGSize(width: 466, height: 678)
    private let clock = CGRect(x: 392, y: 20, width: 74, height: 146)   // the clock/battery column, top trailing

    func testDuoClosedIsTheTopTrailingOcclusionWithNoHinge() {
        XCTAssertTrue(DuoClosedRail.isClosed(occlusions: [clock], divisions: [], bounds: duo))
    }

    func testNoOcclusionIsNeverDuoClosedWhateverTheShape() {
        // iPad Split View ½ landscape, Stage Manager, the app on a Mac, an iPhone with the keyboard up: no report.
        for size in [CGSize(width: 590, height: 820), CGSize(width: 500, height: 700), CGSize(width: 402, height: 520), CGSize(width: 466, height: 678)] {
            XCTAssertFalse(DuoClosedRail.isClosed(occlusions: [], divisions: [], bounds: size), "\(size)")
        }
    }

    func testOpenedDuoWithAHingeIsNotClosed() {
        XCTAssertFalse(DuoClosedRail.isClosed(occlusions: [clock], divisions: [CGRect(x: 470, y: 0, width: 8, height: 951)], bounds: CGSize(width: 951, height: 669)))
    }

    func testAnOcclusionAwayFromTheTopTrailingCornerIsNotTheRail() {
        // A landscape iPhone's island sits mid-height at a side edge; one at the leading edge is not the column either.
        XCTAssertFalse(DuoClosedRail.isClosed(occlusions: [CGRect(x: 840, y: 160, width: 34, height: 120)], divisions: [], bounds: CGSize(width: 874, height: 402)))
        XCTAssertFalse(DuoClosedRail.isClosed(occlusions: [CGRect(x: 0, y: 20, width: 74, height: 146)], divisions: [], bounds: duo))
        XCTAssertFalse(DuoClosedRail.isClosed(occlusions: [.zero], divisions: [], bounds: duo))
        XCTAssertFalse(DuoClosedRail.isClosed(occlusions: [clock], divisions: [], bounds: .zero))
    }

    func testARegularIPhonesStatusBarStripIsNotTheClockColumn() {
        // What the window reports on an iPhone 17 (simulator, iOS 27.2): the status bar strip, touching the trailing edge.
        let portrait = CGSize(width: 402, height: 874), landscape = CGSize(width: 874, height: 402)
        XCTAssertFalse(DuoClosedRail.isClosed(occlusions: DuoClosedRail.sideColumns([CGRect(x: 0, y: 0, width: 402, height: 54)], in: portrait), divisions: [], bounds: portrait))
        XCTAssertFalse(DuoClosedRail.isClosed(occlusions: DuoClosedRail.sideColumns([CGRect(x: 820, y: 0, width: 54, height: 402)], in: landscape), divisions: [], bounds: landscape))
        XCTAssertFalse(DuoClosedRail.isClosed(occlusions: DuoClosedRail.sideColumns([CGRect(x: 0, y: 0, width: 54, height: 402)], in: landscape), divisions: [], bounds: landscape))
        // Duo closed keeps its column and camera circle through the same filter.
        let duoWindow = [CGRect(x: 382, y: 0, width: 84, height: 174), CGRect(x: 399.7, y: 29.3, width: 37, height: 37)]
        XCTAssertEqual(DuoClosedRail.sideColumns(duoWindow, in: duo).count, 2)
        XCTAssertTrue(DuoClosedRail.isClosed(occlusions: DuoClosedRail.sideColumns(duoWindow, in: duo), divisions: [], bounds: duo))
    }

    func testTheBarShowsOnlyOnDuoClosedWithAButtonToDraw() {
        XCTAssertTrue(DuoClosedRail.showsBar(closed: true, search: true, alerts: false))
        XCTAssertTrue(DuoClosedRail.isDuoScreen(CGSize(width: 466, height: 678)))
        XCTAssertTrue(DuoClosedRail.isDuoScreen(CGSize(width: 951, height: 669)))
        XCTAssertFalse(DuoClosedRail.isDuoScreen(CGSize(width: 440, height: 956)))
        XCTAssertFalse(DuoClosedRail.isDuoScreen(CGSize(width: 834, height: 1194)))
        XCTAssertTrue(DuoClosedRail.showsBar(closed: true, search: false, alerts: true))
        XCTAssertTrue(DuoClosedRail.showsBar(closed: true, search: false, guide: true, alerts: false))
        // Nothing to draw: no bar, so no blank band above the page.
        XCTAssertFalse(DuoClosedRail.showsBar(closed: true, search: false, guide: false, alerts: false))
        // Not Duo closed: never a bar, whatever the buttons.
        XCTAssertFalse(DuoClosedRail.showsBar(closed: false, search: true, guide: true, alerts: true))
    }

    func testWithTheBarThePageStartsBelowItAndWithoutItRunsUnderTheTopEdgeAsBefore() {
        XCTAssertFalse(DuoClosedRail.ignoresTopSafeArea(bar: true))
        XCTAssertTrue(DuoClosedRail.ignoresTopSafeArea(bar: false))
    }

    func testOnlyAWebTabWithTheBarMarksThePage() {
        XCTAssertTrue(DuoClosedRail.marksPage(bar: true, place: .webTab))
        // «المزيد» pages and a native screen's web layer run under a titled bar: never marked.
        XCTAssertFalse(DuoClosedRail.marksPage(bar: true, place: .more))
        XCTAssertFalse(DuoClosedRail.marksPage(bar: true, place: .nativeScreen))
        XCTAssertFalse(DuoClosedRail.marksPage(bar: true, place: .elsewhere))
        XCTAssertFalse(DuoClosedRail.marksPage(bar: false, place: .webTab))
    }

    func testThePageIsToldOnlyThroughOneFixedAttribute() {
        XCTAssertEqual(DuoClosedRail.railAttribute, "data-duo-rail")
        XCTAssertEqual(DuoClosedRail.attributeScript(mark: true),
                       "document.documentElement.setAttribute('data-duo-rail','1');try{sessionStorage.setItem('duo-rail','1')}catch(e){}")
        XCTAssertEqual(DuoClosedRail.attributeScript(mark: false),
                       "document.documentElement.removeAttribute('data-duo-rail');try{sessionStorage.removeItem('duo-rail')}catch(e){}")
        // A reload re-applies the mark before the first paint, and only the same fixed attribute.
        XCTAssertEqual(DuoClosedRail.documentStartScript,
                       "try{if(sessionStorage.getItem('duo-rail')==='1')document.documentElement.setAttribute('data-duo-rail','1')}catch(e){}")
    }

    // MARK: One search control per screen

    func testThePageDropsItsSearchOnlyWhereANativeSearchSitsOnTheSameScreen() {
        // Duo closed web tab: the rail capsule's search replaces the top bar's.
        XCTAssertTrue(DuoClosedRail.pageDropsSearch(search: true, bar: true, place: .webTab, sidebarShown: false))
        // A web tab with no capsule (a regular iPhone, Duo open): the page's search is the only one.
        XCTAssertFalse(DuoClosedRail.pageDropsSearch(search: true, bar: false, place: .webTab, sidebarShown: false))
        // A web page under «المزيد» sits under a bar that carries search on every iPhone.
        XCTAssertTrue(DuoClosedRail.pageDropsSearch(search: true, bar: false, place: .more, sidebarShown: false))
        // The split view: only while its sidebar (with «بحث») is on screen.
        XCTAssertTrue(DuoClosedRail.pageDropsSearch(search: true, bar: false, place: .split, sidebarShown: true))
        XCTAssertTrue(DuoClosedRail.pageDropsSearch(search: true, bar: false, place: .split, sidebarShown: false))
        // A native screen's web layer and anything else keep the page's search.
        XCTAssertFalse(DuoClosedRail.pageDropsSearch(search: true, bar: true, place: .nativeScreen, sidebarShown: true))
        XCTAssertFalse(DuoClosedRail.pageDropsSearch(search: true, bar: true, place: .elsewhere, sidebarShown: true))
        // No native search drawn (the English site): never.
        for place in [DuoClosedRail.Place.webTab, .more, .split, .nativeScreen, .elsewhere] {
            XCTAssertFalse(DuoClosedRail.pageDropsSearch(search: false, bar: true, place: place, sidebarShown: true), "\(place)")
        }
        // The split view never marks the page for the rail inset.
        XCTAssertFalse(DuoClosedRail.marksPage(bar: true, place: .split))
    }

    func testTheSearchMarkIsOneFixedAttributeToo() {
        XCTAssertEqual(DuoClosedRail.searchAttribute, "data-native-search")
        XCTAssertEqual(DuoClosedRail.searchAttributeScript(mark: true),
                       "document.documentElement.setAttribute('data-native-search','1');try{sessionStorage.setItem('native-search','1')}catch(e){}")
        XCTAssertEqual(DuoClosedRail.searchAttributeScript(mark: false),
                       "document.documentElement.removeAttribute('data-native-search');try{sessionStorage.removeItem('native-search')}catch(e){}")
        XCTAssertEqual(DuoClosedRail.searchStartScript,
                       "try{if(sessionStorage.getItem('native-search')==='1')document.documentElement.setAttribute('data-native-search','1')}catch(e){}")
    }

    func testASearchDestinationMeansNoSecondSearchEntry() {
        XCTAssertTrue(DuoClosedRail.listsSearch(["/", "/articles", "/search", "/contact"]))
        XCTAssertFalse(DuoClosedRail.listsSearch(["/en", "/en/cv", "/"]))
        XCTAssertFalse(DuoClosedRail.listsSearch(["/search-tips"]))
    }
}
