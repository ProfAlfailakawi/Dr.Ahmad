#if os(iOS)   // the app and the widget extension; the unit-test package (macOS) compiles this folder too
import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Control Center: «للقراءة لاحقاً»
//
// Compiled into the app and into the widget extension. The extension only draws the control; pressing it brings the
// app forward and the app runs `perform()`: «المقالات» with the read-later list open. Nothing is saved or sent.

@available(iOS 18.0, *)
struct DrOpenReadLaterIntent: AppIntent {
    static var title: LocalizedStringResource = "للقراءة لاحقاً"
    static var description = IntentDescription("يفتح قائمة «للقراءة لاحقاً» في تطبيق د. أحمد.")
    /// iOS 18–25. From iOS 26 `supportedModes` below is the declaration the system reads.
    static var openAppWhenRun = true
    static var isDiscoverable = false

    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    init() {}

    func perform() async throws -> some IntentResult {
        #if !DR_WIDGETS_EXTENSION
        await MainActor.run { DrCompanion.shared.open(.later) }
        #endif
        return .result()
    }
}
#endif
