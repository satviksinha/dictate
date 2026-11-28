import AppIntents
import SwiftUI
import WidgetKit

@main
struct DictateControlsBundle: WidgetBundle {
    var body: some Widget {
        DictateControl()
    }
}

/// A Control Center button that opens Dictate already recording.
struct DictateControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "dictate.controls.start") {
            ControlWidgetButton(action: StartDictationIntent()) {
                Label("Start dictation", systemImage: "mic.fill")
            }
        }
        .displayName("Start dictation")
        .description("Opens Dictate and starts recording.")
    }
}
