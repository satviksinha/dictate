import DictationCore
import SwiftUI

struct SettingsView: View {
    let model: AppModel
    @State private var confirmingClear = false

    var body: some View {
        @Bindable var settings = model.settings
        Form {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Settings").font(Theme.display(34)).foregroundStyle(Theme.text)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 4, trailing: 4))
            }

            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Cleanup model").font(Theme.display(20)).foregroundStyle(Theme.text)
                    Text("Both run on this iPhone. If the one you pick isn't ready, the other is used. The keyboard always uses Apple's.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                    HStack(spacing: 8) {
                        modelPill("Qwen3.5 2B", .openModel, preference: $settings.cleanerPreference)
                        modelPill("Apple", .apple, preference: $settings.cleanerPreference)
                    }
                    modelRow
                    if !AppleCleaner.isAvailable {
                        Text("Apple's model is not available on this device right now.")
                            .font(.footnote).foregroundStyle(Theme.secondary)
                    }
                }
                .padding(.vertical, 6)
            }

            Section {
                NavigationLink {
                    DictionaryView(model: model)
                } label: {
                    settingRow("character.book.closed", "Dictionary", value: "\(model.dictionary.entries.count) words")
                }
                Button {
                    model.onboarding.open(at: .keyboardSetup)
                } label: {
                    settingRow("keyboard", "Keyboard", value: model.onboarding.keyboardEnabled ? "On" : "Set up")
                }
                .foregroundStyle(Theme.text)
                NavigationLink {
                    EvalView(model: model)
                } label: {
                    settingRow("chart.bar.xaxis", "Compare models", value: nil)
                }
            } footer: {
                Text("The dictionary fixes names the transcriber gets wrong. Compare models scores each one on your own test cases.")
            }

            Section {
                Toggle("Start recording when the app opens", isOn: $settings.autoStart).tint(Theme.accentText)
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
        .toolbar(.hidden, for: .navigationBar)
        // Room for the tab bar.
        .safeAreaPadding(.bottom, 80)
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

    private func modelPill(_ title: String, _ choice: CleanerPreference, preference: Binding<CleanerPreference>) -> some View {
        let on = preference.wrappedValue == choice
        return Button {
            preference.wrappedValue = choice
        } label: {
            Text(title)
                .font(.subheadline.weight(on ? .semibold : .regular))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(on ? Theme.text : Color.clear, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(on ? Color.clear : Theme.hairline))
                .foregroundStyle(on ? Theme.background : Theme.text)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func settingRow(_ symbol: String, _ title: String, value: String?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(Theme.accentText).frame(width: 22)
            Text(title)
            Spacer()
            if let value { Text(value).foregroundStyle(Theme.secondary) }
        }
    }

    @ViewBuilder private var modelRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch model.downloader.state {
            case .notDownloaded:
                Button("Download Qwen3.5 2B (about \(Settings.defaultOpenModelDownload))") { Task { await model.downloader.download() } }
            case .downloading(let fraction):
                ProgressView(value: fraction) { Text("Downloading") }.tint(Theme.accent)
            case .ready:
                Label("Qwen3.5 2B is on this iPhone", systemImage: "checkmark.circle.fill")
                    .font(.footnote)
                    .foregroundStyle(Theme.accentText)
            case .failed(let message):
                Text(message).font(.footnote).foregroundStyle(Theme.secondary)
                Button("Try again") { Task { await model.downloader.download() } }
            }
        }
    }
}
