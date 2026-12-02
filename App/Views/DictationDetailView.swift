import DictationCore
import SwiftUI

/// One dictation: both versions, and the tools that turn it into a test case.
struct DictationDetailView: View {
    let model: AppModel
    let id: UUID
    @State private var expected = ""
    @State private var retrying = false
    @State private var copied = false

    private var dictation: Dictation? { model.dictations.first { $0.id == id } }

    var body: some View {
        if let dictation {
            Form {
                Section("Cleaned") {
                    Text(dictation.cleanedText ?? "Not cleaned yet.")
                        .foregroundStyle(dictation.cleanedText == nil ? Theme.secondary : Theme.text)
                        .textSelection(.enabled)
                }
                Section("Original") {
                    Text(dictation.rawText.isEmpty ? "No text was saved." : dictation.rawText)
                        .foregroundStyle(Theme.secondary)
                        .textSelection(.enabled)
                }
                if let attempt = dictation.rejectedCleanup {
                    Section {
                        Text(attempt.isEmpty ? "(nothing)" : attempt)
                            .foregroundStyle(Theme.secondary)
                            .textSelection(.enabled)
                    } header: {
                        Text("Model's attempt, not used")
                    } footer: {
                        Text(Self.explain(dictation.rejectionReason))
                    }
                }
                Section {
                    Button(copied ? "Copied" : "Copy") {
                        model.copy(dictation.bestText)
                        copied = true
                    }
                    .disabled(dictation.bestText.isEmpty)
                    Button(retrying ? "Working…" : "Retry cleanup") {
                        retrying = true
                        Task {
                            _ = await model.retry(dictation)
                            retrying = false
                        }
                    }
                    .disabled(retrying || (dictation.rawText.isEmpty && !dictation.hasAudio))
                } footer: {
                    Text(details(dictation))
                }
                Section {
                    TextEditor(text: $expected)
                        .frame(minHeight: 120)
                        .accessibilityIdentifier("expectedEditor")
                    Button("Save what I wanted") {
                        var updated = dictation
                        updated.expectedText = expected
                        model.save(updated)
                    }
                    .disabled(expected == (dictation.expectedText ?? ""))
                    Toggle(
                        "Use as test case",
                        isOn: Binding(
                            get: { dictation.isTestCase },
                            set: { isOn in
                                var updated = dictation
                                updated.isTestCase = isOn
                                if isOn, (updated.expectedText ?? "").isEmpty {
                                    updated.expectedText = expected.isEmpty ? dictation.bestText : expected
                                    expected = updated.expectedText ?? ""
                                }
                                model.save(updated)
                            })
                    )
                    .tint(Theme.accentText)
                } header: {
                    Text("What you wanted")
                } footer: {
                    Text("Edit the text to what you meant to send. Test cases are used to compare models, and keep their recording past 7 days.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(dictation.createdAt.formatted(date: .abbreviated, time: .shortened))
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { expected = dictation.expectedText ?? dictation.bestText }
        } else {
            ContentUnavailableView("This dictation was deleted", systemImage: "trash")
        }
    }

    private static func explain(_ reason: GuardVerdict.Reason?) -> String {
        switch reason {
        case .empty: "The model returned nothing, so the original was kept."
        case .tooLong: "It was longer than what you said, so the original was kept."
        case .addedContent: "It contained words you didn't say, so the original was kept."
        case .lostContent: "It dropped words you said, so the original was kept."
        case nil: "The original was kept."
        }
    }

    private func details(_ dictation: Dictation) -> String {
        var parts: [String] = []
        if let name = dictation.cleanerName { parts.append("Cleaned by \(name)") }
        if let seconds = dictation.cleanupSeconds {
            parts.append("in \(seconds.formatted(.number.precision(.fractionLength(1)))) s")
        }
        parts.append(dictation.hasAudio ? "Recording kept" : "Recording deleted")
        return parts.joined(separator: " · ")
    }
}
