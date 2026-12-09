import DictationCore
import SwiftUI

/// A screen that opens from Settings.
enum SettingsPage: Hashable {
    case dictionary
    #if DEBUG
        case compareModels
    #endif
}

struct SettingsPageView: View {
    let model: AppModel
    let page: SettingsPage

    var body: some View {
        switch page {
        case .dictionary: DictionaryView(model: model)
        #if DEBUG
            case .compareModels: EvalView(model: model)
        #endif
        }
    }
}

struct SettingsView: View {
    let model: AppModel
    /// The page that is open, however the screen is showing it.
    @Binding var selection: SettingsPage?
    /// On two pages, the page showing on the right. Nil on one page, where a page is pushed.
    var highlighted: SettingsPage?
    @State private var confirmingClear = false
    @State private var confirmingRemoveModel = false
    /// The model the removal question is about.
    @State private var modelToRemove = OpenModel.qwen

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
                    Text(
                        AppleCleaner.isAvailable
                            ? "All three run on this iPhone. \(Self.openModelsSummary) If your pick isn't ready, another is used. The keyboard always uses Apple's."
                            : "\(Self.openModelsSummary) Without either, plain rules take out ums, repeats and slips."
                    )
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        ForEach(OpenModel.allCases) { open in
                            modelPill(open.name, open.preference, preference: $settings.cleanerPreference)
                        }
                        modelPill("Apple", .apple, preference: $settings.cleanerPreference)
                    }
                    // Only the chosen model's row: its download, its progress, or Remove.
                    if let chosen = OpenModel.allCases.first(where: { $0.preference == settings.cleanerPreference }) {
                        modelRow(chosen)
                    }
                    if !AppleCleaner.isAvailable {
                        Text("Apple's model needs Apple Intelligence, which is off or not supported on this iPhone. The keyboard uses the plain rules instead.")
                            .font(.footnote).foregroundStyle(Theme.secondary)
                    }
                }
                .padding(.vertical, 6)
            }

            Section {
                pageLink(.dictionary) {
                    settingRow("character.book.closed", "Dictionary", value: wordCount)
                }
                Button {
                    model.onboarding.open(at: .keyboardSetup)
                } label: {
                    settingRow("keyboard", "Keyboard", value: model.onboarding.keyboardEnabled ? "On" : "Set up")
                }
                .foregroundStyle(Theme.text)
            } footer: {
                Text("The dictionary fixes names the transcriber gets wrong.")
            }

            #if DEBUG
                // Tools for choosing models and prompts. Debug builds only: not in TestFlight or
                // the App Store.
                Section {
                    pageLink(.compareModels) {
                        settingRow("chart.bar.xaxis", "Compare models", value: nil)
                    }
                } header: {
                    Text("Developer")
                } footer: {
                    Text("Scores each model on your test cases. Only in debug builds.")
                }
            #endif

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
        .navigationDestination(for: SettingsPage.self) { SettingsPageView(model: model, page: $0) }
        // Room for the tab bar.
        .safeAreaPadding(.bottom, 80)
        .confirmationDialog(
            "Delete every dictation and recording?", isPresented: $confirmingClear,
            titleVisibility: .visible
        ) {
            Button("Delete everything", role: .destructive) { model.clearHistory() }
        }
        .confirmationDialog(
            "Remove \(modelToRemove.name) from this iPhone?", isPresented: $confirmingRemoveModel,
            titleVisibility: .visible
        ) {
            Button("Remove model", role: .destructive) {
                Task { await model.downloader(modelToRemove).remove() }
            }
        } message: {
            Text("This frees about \(modelToRemove.downloadSize). You can download it again at any time.")
        }
    }

    /// How the two downloadable models differ, from 119 real dictations (see the README).
    private static let openModelsSummary =
        "\(OpenModel.qwen.name) keeps closest to your words. \(OpenModel.s1Mini.credit) is smaller and quicker, and changes your wording more often."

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

    /// A row that opens a page: pushed on one page, shown on the right-hand page on two, where
    /// the row of the page that is showing is tinted.
    @ViewBuilder private func pageLink(_ page: SettingsPage, @ViewBuilder label: () -> some View) -> some View {
        if let highlighted {
            Button {
                selection = page
            } label: {
                label()
            }
            .foregroundStyle(Theme.text)
            .listRowBackground(page == highlighted ? Theme.accent.opacity(0.14) : nil)
            .accessibilityAddTraits(page == highlighted ? .isSelected : [])
        } else {
            NavigationLink(value: page) { label() }
        }
    }

    private var wordCount: String {
        let count = model.dictionary.entries.count
        return count == 1 ? "1 word" : "\(count) words"
    }

    private func settingRow(_ symbol: String, _ title: String, value: String?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(Theme.accentText).frame(width: 22)
            Text(title)
            Spacer()
            if let value { Text(value).foregroundStyle(Theme.secondary) }
        }
    }

    /// One downloadable model: the offer to get it, its progress, or that it is here with Remove.
    @ViewBuilder private func modelRow(_ open: OpenModel) -> some View {
        let downloader = model.downloader(open)
        VStack(alignment: .leading, spacing: 6) {
            switch downloader.state {
            case .notDownloaded:
                Button("Download \(open.name) (about \(open.downloadSize))") { Task { await downloader.download() } }
                    .buttonStyle(.borderless)
            case .downloading(let fraction):
                ProgressView(value: fraction) { Text("Downloading \(open.name) \(Int(fraction * 100))%") }
                    .tint(Theme.accent)
                Text("Keep Dictate open until it finishes. If you leave, it carries on when you come back.")
                    .font(.footnote).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            case .ready:
                HStack {
                    Label("\(open.name) is on this iPhone", systemImage: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(Theme.accentText)
                    Spacer()
                    Button("Remove") {
                        modelToRemove = open
                        confirmingRemoveModel = true
                    }
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Remove \(open.name)")
                }
                if downloader.removeFailed {
                    Text("Couldn't remove \(open.name). Try again.")
                        .font(.footnote).foregroundStyle(Theme.secondary)
                }
            case .failed(let message):
                Text(message).font(.footnote).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Try again") { Task { await downloader.download() } }
                    .buttonStyle(.borderless)
            }
        }
        // Borderless buttons throughout: a tap anywhere on a form row presses a plain button in it.
    }
}
