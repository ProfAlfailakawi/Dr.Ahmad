import Foundation

// MARK: - Sample readings (Debug builds and the widget gallery only)
//
// Plainly made up and labelled as samples: they are never sent, never stored as a reading, and a Release build of the watch
// app never shows them (the app reads them only under `#if DEBUG`). The widget gallery's placeholder uses the «playing» one.

enum DrWristSample {
    static let names = ["playing", "paused", "radio", "new", "resume", "idle", "stale", "waiting"]

    static func snapshot(_ name: String, at now: Date, arabic: Bool = true) -> WatchSnapshot? {
        let zone = TimeZone.current
        let title = arabic ? "عنوان تجريبي" : "Sample title"
        var r = DrWristReading()
        var readAt = now
        switch name {
        case "waiting": return nil
        case "playing":
            r.nowPlaying = DrWristNowPlaying(kind: .listen, title: title, duration: 1800, position: 600, anchor: now, state: .playing,
                                             hasNext: true, sleep: .at(now.addingTimeInterval(900)))
        case "paused":
            r.nowPlaying = DrWristNowPlaying(kind: .article, title: title, duration: 420, position: 120, anchor: now, state: .paused)
        case "radio":
            r.nowPlaying = DrWristNowPlaying(kind: .radio, title: title, duration: 3600, position: 900, anchor: now, state: .playing, others: 1)
        case "new":
            r.latest = DrWristLatest(title: title, day: Calendar.current.startOfDay(for: now), duration: 1500)
        case "resume":
            r.resume = DrWristResume(title: title, remaining: 720)
        case "idle":
            break
        case "stale":
            readAt = now.addingTimeInterval(-3 * 24 * 3600)
            r.resume = DrWristResume(title: title, remaining: 720)
        default: return nil
        }
        if name != "stale" {
            r.resume = r.resume ?? DrWristResume(title: title, remaining: 1260)
            r.latest = r.latest ?? DrWristLatest(title: title, day: Calendar.current.startOfDay(for: now.addingTimeInterval(-5 * 24 * 3600)), duration: 1500)
        }
        return DrWristBuilder.snapshot(r, readAt: readAt, now: readAt, zone: zone)
    }
}
