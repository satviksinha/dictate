import DictationCore
import SwiftUI

/// The user's own words, and what the transcriber tends to write instead of them.
struct DictionaryView: View {
    let model: AppModel
    @State private var editing: DictionaryEntry?

    var body: some View {
        List {
            Section {
                ForEach(model.dictionary.entries) { entry in
                    Button {
                        editing = entry
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.term).foregroundStyle(Theme.text)
                            if !entry.heardAs.isEmpty {
                                Text("Heard as: " + entry.heardAs.joined(separator: ", "))
                                    .font(.caption).foregroundStyle(Theme.secondary)
                            }
                        }
                    }
                    .listRowBackground(Theme.surface)
                }
                .onDelete { offsets in
                    let doomed = offsets.map { model.dictionary.entries[$0] }
                    doomed.forEach(model.dictionary.delete)
                }
            } footer: {
                Text("When the transcript contains what a word was heard as, it is replaced with the word. Matching ignores capitals and only replaces whole words.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Dictionary")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editing = DictionaryEntry(term: "")
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Add word")
            }
        }
        .sheet(item: $editing) { entry in
            DictionaryEntryEditor(entry: entry) { model.dictionary.save($0) }
        }
    }
}

private struct DictionaryEntryEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var term: String
    @State private var heardAs: String
    private let id: UUID
    private let onSave: (DictionaryEntry) -> Void

    init(entry: DictionaryEntry, onSave: @escaping (DictionaryEntry) -> Void) {
        id = entry.id
        _term = State(initialValue: entry.term)
        _heardAs = State(initialValue: entry.heardAs.joined(separator: ", "))
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("GitHub", text: $term)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .accessibilityIdentifier("termField")
                } header: {
                    Text("Word")
                } footer: {
                    Text("Written exactly as you want it to appear.")
                }
                Section {
                    TextField("get hub, git hob", text: $heardAs)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .accessibilityIdentifier("heardAsField")
                } header: {
                    Text("Heard as")
                } footer: {
                    Text("What the transcript shows instead, separated by commas. Leave empty to only fix the capitals. A common word here will be replaced everywhere, so \"cash\" would always become your word.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(term.isEmpty ? "New word" : term)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let phrases = heardAs.split(separator: ",")
                            .map { $0.trimmingCharacters(in: .whitespaces) }
                            .filter { !$0.isEmpty }
                        onSave(
                            DictionaryEntry(
                                id: id, term: term.trimmingCharacters(in: .whitespaces), heardAs: phrases))
                        dismiss()
                    }
                    .disabled(term.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
    }
}
