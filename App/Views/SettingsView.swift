import DictationCore
import SwiftUI

struct SettingsView: View {
    let model: AppModel
    @State private var confirmingClear = false

    var body: some View {
        @Bindable var settings = model.settings
        Form {
            Section {
                Toggle("Start recording when the app opens", isOn: $settings.autoStart).tint(Theme.accentText)
            }

            Section {
                Picker("Clean up with", selection: $settings.cleanerPreference) {
                    Text("Open model").tag(CleanerPreference.openModel)
                    Text("Apple's model").tag(CleanerPreference.apple)
                }
                modelRow
                if !AppleCleaner.isAvailable {
                    Text("Apple's model is not available on this device right now.")
                        .font(.footnote).foregroundStyle(Theme.secondary)
                }
            } header: {
                Text("Cleanup")
            } footer: {
                Text("Both run on this iPhone. If the one you pick isn't ready, the other is used. With neither, you get the plain transcript.")
            }

            Section {
                NavigationLink {
                    DictionaryView(model: model)
                } label: {
                    LabeledContent("Dictionary", value: "\(model.dictionary.entries.count) words")
                }
            } footer: {
                Text("Names and terms the transcriber gets wrong.")
            }

            Section {
                NavigationLink("Compare models") { EvalView(model: model) }
            } footer: {
                Text("Score each model on your own test cases.")
            }

            Section {
                Toggle("Listen when Dictate opens", isOn: $settings.listenOnOpen).tint(Theme.accentText)
                Picker("Keep listening for", selection: $settings.sessionMinutes) {
                    ForEach(Settings.sessionChoices, id: \.self) { minutes in
                        Text(Self.describe(minutes)).tag(minutes)
                    }
                }
                if model.bridge.isListening {
                    Button("Stop listening") { Task { await model.bridge.stopListening() } }
                } else {
                    Button("Listen for the keyboard now") { Task { await model.bridge.startListening() } }
                }
            } header: {
                Text("Keyboard fallback")
            } footer: {
                Text("The keyboard records by itself, so you can leave this off. It is only used if recording inside the keyboard stops working: the app then listens in the background and records for the keyboard. While listening is on, iOS shows its orange dot. Nothing is kept unless you dictate.")
            }

            Section {
                Button("Set up again") { model.onboarding.open() }
            } footer: {
                Text("Goes through every setup screen again, including the keyboard guide that floats over Settings.")
            }

            Section {
                Button("Clear history", role: .destructive) { confirmingClear = true }
            } footer: {
                Text("Recordings made in the app are deleted after 7 days. The keyboard keeps no recordings. Text stays until you delete it.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            "Delete every dictation, recording and test case?", isPresented: $confirmingClear,
            titleVisibility: .visible
        ) {
            Button("Delete everything", role: .destructive) { model.clearHistory() }
        }
    }

    static func describe(_ minutes: Int) -> String {
        switch minutes {
        case 0: "Until I turn it off"
        case 60: "1 hour"
        case let m where m > 60: "\(m / 60) hours"
        default: "\(minutes) minutes"
        }
    }

    @ViewBuilder private var modelRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(model.settings.openModelID).font(.footnote.monospaced()).foregroundStyle(Theme.secondary)
            switch model.downloader.state {
            case .notDownloaded:
                Button("Download model (about \(Settings.defaultOpenModelDownload))") { Task { await model.downloader.download() } }
            case .downloading(let fraction):
                ProgressView(value: fraction) { Text("Downloading") }.tint(Theme.accent)
            case .ready:
                Label("Ready", systemImage: "checkmark").foregroundStyle(Theme.accentText)
            case .failed(let message):
                Text(message).font(.footnote).foregroundStyle(Theme.secondary)
                Button("Try again") { Task { await model.downloader.download() } }
            }
        }
    }
}
