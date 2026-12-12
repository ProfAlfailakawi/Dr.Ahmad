import Foundation

// MARK: - What the site's player tells the app (pure: no WebKit, so it runs in `swift test`)
//
// The page posts a small message to the native handler `nativeAudio` when something changes in the sound it plays: a start, a
// pause, a seek, a new item, the end. Never every tick, never a transcript, never a name. The app does not trust it: every field
// is checked and clamped here, a message that does not pass is dropped, and nothing in it can reach the card except as a
// public title, two numbers and a few flags.

struct DrWebAudioEvent: Equatable {
    enum Op: String { case state, end, close }

    var op: Op
    var kind: DrAudioKind
    /// The item's id on the site (an article's or a recording's slug). The radio uses a fixed word.
    var id: String
    var title: String
    var duration: Double
    var position: Double
    var playing: Bool
    var loading: Bool
    var kuwaiti: Bool
    /// The page's playback rate (1 = normal). The card counts in real seconds, so it divides media time by it.
    var rate: Double
    /// The radio only: what follows, and how many seconds from now it starts (relative, so a wrong clock cannot move it).
    var nextTitle: String
    var nextInSeconds: Double?

    static let longestItem: Double = 6 * 3600
    static let idLimit = 160

    /// A message that is valid, or nil. Unknown keys are ignored; known keys of the wrong type make the message invalid.
    static func parse(_ body: Any) -> DrWebAudioEvent? {
        guard let m = body as? [String: Any], number(m["v"]) == 1,
              let opRaw = m["op"] as? String, let op = Op(rawValue: opRaw),
              let kindRaw = m["source"] as? String, let kind = DrAudioKind(rawValue: kindRaw) else { return nil }
        // The council is played by the native player. A web recording is followed, but only articles and the radio are fed by the page.
        guard kind != .listen else { return nil }
        guard let id = m["id"] as? String, isSafeID(id) else { return nil }
        if op != .state {
            return DrWebAudioEvent(op: op, kind: kind, id: id, title: "", duration: 0, position: 0, playing: false, loading: false,
                                   kuwaiti: false, rate: 1, nextTitle: "", nextInSeconds: nil)
        }
        guard let rawTitle = m["title"] as? String else { return nil }
        let title = DrListenState.shortTitle(rawTitle)
        guard !title.isEmpty else { return nil }
        guard let duration = number(m["duration"]), duration >= 1, duration <= longestItem else { return nil }
        guard let position = number(m["position"]), position >= 0 else { return nil }
        guard let playing = m["playing"] as? Bool else { return nil }
        let loading = (m["loading"] as? Bool) ?? false
        let kuwaiti = (m["kuwaiti"] as? Bool) ?? false
        var rate = 1.0
        if m["rate"] != nil {
            guard let r = number(m["rate"]), r >= 0.5, r <= 3 else { return nil }
            rate = r
        }
        var nextTitle = ""
        var nextIn: Double?
        if kind == .radio {
            if let t = m["nextTitle"] as? String { nextTitle = DrListenState.shortTitle(t) }
            if let n = number(m["nextInSeconds"]), n >= 0, n <= 86_400 { nextIn = n }
            if nextIn == nil { nextTitle = "" }
        }
        return DrWebAudioEvent(op: .state, kind: kind, id: id, title: title, duration: duration, position: min(position, duration),
                               playing: playing, loading: loading, kuwaiti: kuwaiti, rate: kind == .radio ? 1 : rate, nextTitle: nextTitle, nextInSeconds: nextIn)
    }

    private static func number(_ v: Any?) -> Double? {
        // JSON booleans arrive as NSNumber too: a flag is not a number.
        guard let n = v as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite else { return nil }
        return n.doubleValue
    }

    /// An id is a slug: letters, digits, `-`, `_`, `.`, `%`, and Arabic letters (slugs of the site can be Arabic). No spaces or slashes.
    static func isSafeID(_ id: String) -> Bool {
        guard !id.isEmpty, id.count <= idLimit else { return false }
        return id.unicodeScalars.allSatisfy { u in
            CharacterSet.alphanumerics.contains(u) || u == "-" || u == "_" || u == "." || u == "%"
        }
    }

    /// The listening state the card shows for this message.
    func state(english: Bool, now: Date) -> DrListenState {
        // At 1.5x a 10-minute article lasts 6 2/3 minutes: the clock and the bar count real seconds.
        let r = rate > 0 ? rate : 1
        var s = DrListenState(title: title, kuwaiti: kuwaiti, duration: duration / r, position: position / r, playing: playing, anchor: now,
                              english: english, loading: loading && playing, hasNext: false, kind: kind.rawValue)
        if kind == .radio, let n = nextInSeconds, !nextTitle.isEmpty {
            s.nextTitle = nextTitle
            s.nextAt = now.addingTimeInterval(n)
        }
        return s
    }
}

/// What the app asks the page to do, and the one place its script is written. Only fixed words go into it (never page data).
enum DrWebAudioCommand: String {
    case toggle, pause, back, forward

    func script(for kind: DrAudioKind) -> String {
        "window.__nativeAudio&&window.__nativeAudio.command('\(rawValue)','\(kind.rawValue)')"
    }
}

/// Which host may feed the card: the site's own, with or without a leading "www." and any subdomain of it (pure, so it is tested).
enum DrSiteHost {
    /// The app's own site only: the exact host, or its apex/www twin. A subdomain is accepted only below the host the app is configured
    /// with (a `www` base URL does not open every `*.apex` subdomain).
    static func matches(_ host: String, ours: String) -> Bool {
        func bare(_ x: String) -> String { let l = x.lowercased(); return l.hasPrefix("www.") ? String(l.dropFirst(4)) : l }
        let h = host.lowercased(), o = ours.lowercased()
        guard !h.isEmpty, !o.isEmpty else { return false }
        let apex = bare(o)
        return h == apex || h == "www." + apex || h.hasSuffix("." + o)
    }
}

/// Keeps a chatty page to a few messages a second WITHOUT losing the last word: a message that comes too soon is held, and the
/// latest held one is delivered when the gap is over (two +15 s seeks 0.3 s apart end on the second one, never 15 s off).
struct DrWebThrottle {
    enum Verdict: Equatable { case deliver, hold(until: Date), drop }
    static let minimumGap: TimeInterval = 0.4
    private(set) var last: (event: DrWebAudioEvent, at: Date)?
    private(set) var pending: DrWebAudioEvent?

    mutating func offer(_ event: DrWebAudioEvent, now: Date) -> Verdict {
        guard let p = last else { return deliver(event, now) }
        if event == p.event { pending = nil; return .drop }
        if event.op != .state || p.event.op != .state { return deliver(event, now) }
        if event.id != p.event.id || event.playing != p.event.playing || event.loading != p.event.loading { return deliver(event, now) }
        if now.timeIntervalSince(p.at) >= Self.minimumGap { return deliver(event, now) }
        pending = event
        return .hold(until: p.at.addingTimeInterval(Self.minimumGap))
    }

    /// When the held message may be delivered (nil when nothing is held).
    var dueDate: Date? { pending == nil ? nil : last.map { $0.at.addingTimeInterval(Self.minimumGap) } }

    /// The held message, once its time has come (nil when nothing is held or it is too early).
    mutating func flush(now: Date) -> DrWebAudioEvent? {
        guard let e = pending, let p = last, now >= p.at.addingTimeInterval(Self.minimumGap) else { return nil }
        pending = nil; last = (e, now)
        return e
    }

    private mutating func deliver(_ e: DrWebAudioEvent, _ now: Date) -> Verdict { pending = nil; last = (e, now); return .deliver }
}
