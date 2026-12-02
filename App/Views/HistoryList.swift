import DictationCore
import SwiftUI

/// Past dictations, newest first.
struct HistoryList: View {
    let model: AppModel

    var body: some View {
        if model.dictations.isEmpty {
            Text("Your dictations will appear here.")
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                Section("Earlier") {
                    ForEach(model.dictations) { dictation in
                        NavigationLink(value: dictation.id) {
                            HistoryRow(dictation: dictation)
                        }
                        .listRowBackground(Theme.surface)
                    }
                    .onDelete { offsets in
                        for index in offsets { model.delete(model.dictations[index]) }
                    }
                }
            }
            .scrollContentBackground(.hidden)
        }
    }
}

private struct HistoryRow: View {
    let dictation: Dictation

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(dictation.bestText.isEmpty ? "No text. Open to retry from the recording." : dictation.bestText)
                .lineLimit(1)
                .foregroundStyle(Theme.text)
            HStack(spacing: 8) {
                Text(dictation.createdAt, format: .dateTime.weekday(.abbreviated).hour().minute())
                if let flag = dictation.cleanupStatus.flag { Text(flag) }
                if dictation.isTestCase { Text("Test case").foregroundStyle(Theme.accentText) }
            }
            .font(.caption)
            .foregroundStyle(Theme.secondary)
        }
    }
}
