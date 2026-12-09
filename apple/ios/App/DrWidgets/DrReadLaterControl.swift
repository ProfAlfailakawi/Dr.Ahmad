import AppIntents
import SwiftUI
import WidgetKit

/// Control Center, the Lock Screen and the Action button: one press opens «للقراءة لاحقاً».
@available(iOS 18.0, *)
struct DrReadLaterControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.dralfailakawi.library.read-later") {
            ControlWidgetButton(action: DrOpenReadLaterIntent()) {
                Label("للقراءة لاحقاً", systemImage: "bookmark")
            }
        }
        .displayName("للقراءة لاحقاً")
        .description("افتح ما حفظته للقراءة لاحقاً.")
    }
}
