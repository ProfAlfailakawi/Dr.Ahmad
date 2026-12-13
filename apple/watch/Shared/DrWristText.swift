import Foundation

// MARK: - The wrist's words (د. أحمد الفيلكاوي)
//
// Arabic first, with English; short lines for a glance; Latin digits. Everything here is a fixed word or a number. The only
// free text the wrist ever shows is a public title the iPhone already shows on the Lock Screen (an episode, an article, the
// programme on air), clipped by the kit. Never the text of a book, mail or a message.

struct DrWristText {
    let arabic: Bool

    static var current: DrWristText { DrWristText(arabic: WatchKitWords.isArabic()) }

    var appName: String { arabic ? "د. أحمد" : "Dr. Ahmad" }

    var kit: WatchKitWords {
        WatchKitWords(arabic: arabic, appName: appName, nothingToday: nothingPlaying, nothingShort: listen,
                      dayDone: finished, holiday: arabic ? "عطلة" : "It's a day off")
    }

    // The seven states, in this app's words (2, 4 and 5 never happen here: the site is public and the reading is small).
    var waiting: String { arabic ? "افتح تطبيق د. أحمد على الآيفون" : "Open Dr. Ahmad on your iPhone" }
    var waitingDetail: String { arabic ? "يصل ما تسمعه إلى الساعة بعد أول فتح." : "What you hear comes over after you open it once." }
    var stale: String { arabic ? "لم تصل قراءة جديدة بعد" : "No new reading yet" }
    var staleDetail: String { arabic ? "افتح التطبيق على الآيفون لتصل." : "Open the app on your iPhone to bring it over." }
    var nothingPlaying: String { arabic ? "لا شيء يُسمع الآن" : "Nothing playing" }
    var listen: String { arabic ? "استمع" : "Listen" }
    var finished: String { arabic ? "انتهى" : "Finished" }
    var openOnPhone: String { kit.openOnPhone }
    var openPhoneShort: String { kit.openPhoneShort }
    func lastUpdate(_ when: String) -> String { kit.lastUpdate(when) }

    func card(for day: WatchDay, now: Date, zone: TimeZone) -> WatchKitWords.Lines? {
        switch day {
        case .waiting: return .init(title: waiting, detail: waitingDetail, footnote: nil)
        case .stale(let read): return .init(title: stale, detail: staleDetail, footnote: lastUpdate(kit.when(read, now: now, zone: zone)))
        default: return kit.card(for: day, now: now, zone: zone)
        }
    }

    func shortLine(for day: WatchDay) -> String {
        switch day {
        case .waiting, .stale, .partial, .signedOut: return openPhoneShort
        default: return kit.shortLine(for: day)
        }
    }

    // What is heard
    func kindWord(_ k: DrWristKind) -> String {
        switch k {
        case .listen: return arabic ? "مجلس الفكرة" : "The Council"
        case .article: return arabic ? "مقال مسموع" : "Article read aloud"
        case .radio: return arabic ? "الإذاعة" : "Radio"
        }
    }

    func stateWord(_ np: DrWristNowPlaying) -> String {
        switch np.state {
        case .finished: return finished
        case .loading: return arabic ? "جارٍ التحميل" : "Loading"
        case .paused: return arabic ? "متوقف مؤقتاً" : "Paused"
        case .playing:
            switch np.kind {
            case .radio: return arabic ? "على الهواء الآن" : "On air now"
            case .article: return arabic ? "يُقرأ الآن" : "Reading aloud"
            case .listen: return arabic ? "يُشغَّل الآن" : "Now playing"
            }
        }
    }

    var onPhone: String { arabic ? "على الآيفون" : "On the iPhone" }
    func others(_ n: Int) -> String { arabic ? "و\(n) غيرها" : "+\(n) more" }
    func left(_ seconds: TimeInterval) -> String { arabic ? "باقٍ \(kit.duration(seconds))" : "\(kit.duration(seconds)) left" }
    /// «12 د» / "12 min": the remaining minutes, rounded up, for a face.
    func minutesShort(_ seconds: TimeInterval) -> String {
        let m = max(Int((max(seconds, 0) / 60).rounded(.up)), 0)
        if m >= 60 { return arabic ? "\(m / 60) س" : "\(m / 60) h" }
        return arabic ? "\(m) د" : "\(m) min"
    }

    // The buttons
    var play: String { arabic ? "تشغيل" : "Play" }
    var pause: String { arabic ? "إيقاف مؤقت" : "Pause" }
    var back15: String { arabic ? "رجوع 15 ثانية" : "Back 15 seconds" }
    var forward15: String { arabic ? "تقدّم 15 ثانية" : "Forward 15 seconds" }
    var next: String { arabic ? "التالي" : "Next" }
    var volume: String { arabic ? "مستوى الصوت بالتاج" : "Volume with the Crown" }
    var phoneAway: String { arabic ? "الآيفون غير متصل الآن" : "The iPhone is out of reach" }
    var sent: String { arabic ? "أُرسل إلى الآيفون" : "Sent to the iPhone" }

    // The sleep timer (each press steps through 15, 30, 60 minutes, the end of the item, off: the card's own button)
    var sleepTitle: String { arabic ? "مؤقت النوم" : "Sleep timer" }
    func sleepLine(_ s: DrWristSleep, now: Date) -> String {
        switch s {
        case .off: return arabic ? "مؤقت النوم: لا" : "Sleep timer: off"
        case .endOfItem: return arabic ? "نوم عند نهاية المقطع" : "Sleep at the end"
        case .at(let d): return arabic ? "نوم بعد \(kit.duration(d.timeIntervalSince(now)))" : "Sleep in \(kit.duration(d.timeIntervalSince(now)))"
        }
    }

    // The short list
    var listTitle: String { arabic ? "قائمة قصيرة" : "Up next" }
    var resumeTitle: String { arabic ? "أكمل الاستماع" : "Continue listening" }
    var latestTitle: String { arabic ? "أحدث حلقة" : "Newest episode" }
    var newEpisode: String { arabic ? "جديد: حلقة" : "New: episode" }
    var articleTitle: String { arabic ? "مقال اليوم" : "Today's article" }
    var radioTitle: String { arabic ? "الإذاعة" : "Radio" }
    var playsOnPhone: String { arabic ? "يُشغَّل على الآيفون" : "Plays on the iPhone" }
    var readOnPhone: String { arabic ? "يُفتح على الآيفون" : "Opens on the iPhone" }

    // Widget gallery
    var faceName: String { arabic ? "ما تسمعه" : "Now listening" }
    var faceDescription: String { arabic ? "ما يُسمع الآن على الآيفون، أو حلقة جديدة، أو ما تكمله." : "What plays on your iPhone, a new episode, or what to continue." }
    var stackName: String { arabic ? "استمع" : "Listen" }
    var stackDescription: String { arabic ? "تصعد في المجموعة الذكية أثناء الاستماع، وعند حلقة جديدة، وفي وقت استماعك المعتاد." : "Rises in the Smart Stack while you listen, when an episode is new, and at your usual listening time." }
}
