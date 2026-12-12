// swift-tools-version:5.9
// Unit tests for the native screens' logic (cookies, JSON, cache, session, content search, contact form, widget reading, links).
// The sources are symlinks to the app's own files, so the tests run the code that ships.
// Run: cd apple/NativeTests && swift test
import PackageDescription

let package = Package(
    name: "NativeCore",
    platforms: [.macOS(.v13), .iOS(.v16)],
    targets: [
        .target(name: "NativeKit", path: "Sources/NativeKit"),
        .target(name: "DrLogic", path: "Sources/DrLogic"),
        .target(name: "DrShared", path: "Sources/DrShared"),
        // The listening card (council recording, article read aloud, radio): the kit's files, the state and the card's own pure code as ONE
        // module (the kit's types are internal), so the tests run the code that ships.
        .target(name: "DrLiveAudio", path: "Sources/DrLiveAudio"),
        .testTarget(name: "DrLiveAudioTests", dependencies: ["DrLiveAudio"], path: "Tests/DrLiveAudioTests"),
        .testTarget(name: "NativeCoreTests", dependencies: ["NativeKit", "DrLogic", "DrShared"], path: "Tests/NativeCoreTests"),
    ]
)
