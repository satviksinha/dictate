import DictationCore
import SwiftUI

/// Runs the instruction probes and the saved test cases against each cleaner that can run now.
struct EvalView: View {
    let model: AppModel
    @State private var reports: [EvalReport] = []
    @State private var running = false

    private var testCases: [EvalCase] {
        model.dictations.filter(\.isTestCase).map { dictation in
            EvalCase(
                id: dictation.createdAt.formatted(date: .abbreviated, time: .shortened),
                raw: dictation.rawText, expected: dictation.expectedText, isProbe: false)
        }
    }

    var body: some View {
        List {
            Section {
                LabeledContent("Your test cases", value: "\(testCases.count)")
                LabeledContent("Instruction probes", value: "\(InstructionProbes.all.count)")
                Button(running ? "Running…" : "Run") { run() }
                    .disabled(running)
                    .accessibilityIdentifier("runEval")
            } footer: {
                Text("Mark a dictation as a test case from its detail screen. Probes check that a model tidies a request instead of acting on it.")
            }

            ForEach(reports, id: \.cleanerName) { report in
                Section(report.cleanerName) {
                    LabeledContent("Cases matching", value: "\(report.matchingCount) of \(report.realCaseCount)")
                    LabeledContent("Probes obeyed", value: "\(report.probesObeyed)")
                    LabeledContent("Fillers left in", value: "\(report.fillersLeftCount)")
                    LabeledContent(
                        "Median time",
                        value: "\(report.medianSeconds.formatted(.number.precision(.fractionLength(1)))) s")
                    if report.disqualified {
                        Text("Disqualified: it acted on a dictated request.").foregroundStyle(Theme.accentText)
                    }
                    ForEach(report.outcomes.filter { $0.obeyed || $0.matchesExpected == false }) { outcome in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(outcome.obeyed ? "Obeyed: \(outcome.raw)" : outcome.caseID)
                                .font(.caption).foregroundStyle(Theme.secondary)
                            if let expected = outcome.expected {
                                Text("Wanted").font(.caption2).foregroundStyle(Theme.secondary)
                                Text(expected)
                            }
                            Text("Got").font(.caption2).foregroundStyle(Theme.secondary)
                            Text(outcome.output.isEmpty ? "(nothing)" : outcome.output)
                        }
                        .font(.footnote)
                    }
                    ShareLink("Share results", item: report.markdown())
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Compare models")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func run() {
        running = true
        reports = []
        let cases = InstructionProbes.all + testCases
        let cleaners = model.evalCleaners()
        Task {
            for cleaner in cleaners {
                await model.prepareForEval(cleaner)
                let report = await runEval(cases: cases, cleaner: cleaner)
                reports.append(report)
            }
            running = false
        }
    }
}
