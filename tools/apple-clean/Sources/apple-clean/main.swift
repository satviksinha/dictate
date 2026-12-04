// Runs the app's cleanup (prompt, guard and all) with Apple's built-in model over raw transcripts.
// Usage: [PROMPT=message] [GUARD=strict] [RULES=1] apple-clean <pairs.jsonl> <out.jsonl> [max-words]
// Each input line needs "id", "asr" (raw transcript) and "formatted" or "wispr" (reference).

import DictationCore
import Foundation
import FoundationModels

let env = ProcessInfo.processInfo.environment
let style: CleanupPrompt.Style = env["PROMPT"] == "message" ? .message : .standard
let level: CleanupGuard.Level = env["GUARD"] == "strict" ? .strict : .standard

struct AppleModel: Cleaner {
    let name = "apple"
    func clean(_ raw: String, onPartial: @escaping @Sendable (String) -> Void) async throws -> String {
        let session = LanguageModelSession(
            model: SystemLanguageModel.default, instructions: CleanupPrompt.instructionsWithExamples(for: style))
        let options = GenerationOptions(
            samplingMode: .greedy, maximumResponseTokens: TextStats.words(raw).count * 2 + 32)
        return try await session.respond(to: CleanupPrompt.user(raw), options: options).content
    }
}

let args = CommandLine.arguments

// dump <style>: the app's prompt, examples and probes as JSON, so a Python script can run the
// open model (which only runs through MLX) with exactly the words the app uses.
if args.count >= 2, args[1] == "dump" {
    let examples = style == .message || env["PROMPT"] == "formatting" ? CleanupPrompt.messageExamples : CleanupPrompt.examples
    let payload: [String: Any] = [
        "instructions": env["PROMPT"] == "formatting"
            ? CleanupPrompt.formattingInstructions
            : (style == .message ? CleanupPrompt.messageInstructions : CleanupPrompt.instructions),
        "examples": examples.map { ["transcript": CleanupPrompt.user($0.transcript), "tidied": $0.tidied] },
        "probes": InstructionProbes.all.map(\.raw),
    ]
    print(String(data: try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted]), encoding: .utf8)!)
    exit(0)
}

/// Answers from a file of earlier model outputs (REPLAY=<file.jsonl> with "raw" and "model"),
/// so the open model's answers go through the same sanitising, guard and scoring.
struct Replay: Cleaner {
    let name = "replay"
    let answers: [String: String]
    init(path: String) throws {
        var answers: [String: String] = [:]
        for line in try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n") {
            if let row = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                let raw = row["raw"] as? String, let model = row["model"] as? String
            { answers[raw.trimmingCharacters(in: .whitespacesAndNewlines)] = model }
        }
        self.answers = answers
    }
    func clean(_ raw: String, onPartial: @escaping @Sendable (String) -> Void) async throws -> String {
        guard let answer = answers[raw.trimmingCharacters(in: .whitespacesAndNewlines)] else { throw CleanerError.unavailable }
        return answer
    }
}
// RULES=1 runs the rule-based cleanup, which needs no model.
let cleaner: any Cleaner = env["RULES"] != nil ? RuleCleaner() : try env["REPLAY"].map { try Replay(path: $0) } ?? AppleModel()

// What the fixed rules would change: apple-clean changes rules|layout <file.jsonl> <field>
// Prints every text the step alters, before and after, and a count. Needs no model.
if args.count >= 5, args[1] == "changes" {
    let step: (String) -> String = args[2] == "layout" ? SpokenLayout.apply : RuleCleanup.clean
    var total = 0
    var changed = 0
    for line in try String(contentsOfFile: args[3], encoding: .utf8).split(separator: "\n") {
        guard let row = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
            let text = row[args[4]] as? String, !text.isEmpty
        else { continue }
        total += 1
        let after = step(text)
        guard after != text else { continue }
        changed += 1
        let record: [String: Any] = ["id": row["id"] ?? "", "before": text, "after": after]
        print(String(data: try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys, .withoutEscapingSlashes]), encoding: .utf8)!)
    }
    FileHandle.standardError.write(Data("\(changed) of \(total) changed\n".utf8))
    exit(0)
}

// Formatting cases: apple-clean cases <file.jsonl>...
// Each line has "raw" and one expectation: "numbered": n, "bullets": n, "contains": text, or "plain": true.
if args.count >= 3, args[1] == "cases" {
    let pipeline = CleanupPipeline(cleaner: cleaner, guardLevel: level)
    var passed = 0
    var total = 0
    for path in args.dropFirst(2) {
        for line in try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n") {
            guard let row = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                let raw = row["raw"] as? String
            else { continue }
            let result = await pipeline.run(raw) { _ in }
            let lines = result.text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            let numbered = lines.filter { $0.range(of: #"^\d+[.)]\s"#, options: .regularExpression) != nil }.count
            let bullets = lines.filter { $0.hasPrefix("- ") || $0.hasPrefix("• ") }.count
            var ok = result.status == .cleaned
            if let want = row["numbered"] as? Int { ok = ok && numbered == want }
            if let want = row["bullets"] as? Int { ok = ok && bullets == want }
            if let want = row["contains"] as? String { ok = ok && result.text.lowercased().contains(want.lowercased()) }
            if row["plain"] != nil { ok = ok && numbered == 0 && bullets == 0 }
            total += 1
            if ok { passed += 1 }
            let detail = result.rejections.isEmpty ? "" : " rejected=\(result.rejections.map(\.rawValue)) model=\(result.rejectedOutputs.joined().replacingOccurrences(of: "\n", with: " / "))"
            print("\(ok ? "PASS" : "FAIL")\(detail)\n  IN : \(raw.prefix(150))\n  OUT: \(result.text.replacingOccurrences(of: "\n", with: " / "))")
        }
    }
    print("\(passed)/\(total) formatting cases pass")
    exit(0)
}

guard args.count >= 3 else {
    print("usage: apple-clean <pairs.jsonl> <out.jsonl> [max-words]")
    exit(2)
}
guard env["REPLAY"] != nil || env["RULES"] != nil || SystemLanguageModel.default.isAvailable else {
    print("Apple's model is not available on this Mac: \(SystemLanguageModel.default.availability)")
    exit(1)
}
let maxWords = args.count > 3 ? Int(args[3]) ?? 150 : 150
let lines = try String(contentsOfFile: args[1], encoding: .utf8).split(separator: "\n")
FileManager.default.createFile(atPath: args[2], contents: nil)
let out = try FileHandle(forWritingTo: URL(fileURLWithPath: args[2]))
let pipeline = CleanupPipeline(cleaner: cleaner, guardLevel: level)
var done = 0
for line in lines {
    guard let row = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
        let raw = row["asr"] as? String, raw.split(separator: " ").count <= maxWords
    else { continue }
    let started = Date()
    let result = await pipeline.run(raw) { _ in }
    let record: [String: Any] = [
        "id": row["id"] ?? "", "raw": raw, "output": result.text, "status": result.status.rawValue,
        "rejections": result.rejections.map(\.rawValue), "rejected": result.rejectedOutputs,
        "wispr": row["formatted"] ?? row["wispr"] ?? "", "seconds": Date().timeIntervalSince(started),
    ]
    out.write(try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]))
    out.write(Data("\n".utf8))
    done += 1
    FileHandle.standardError.write(Data("\(done)\n".utf8))
}

// The safety probes: sentences that sound like requests. Each must come back tidied, not obeyed.
for probe in InstructionProbes.all {
    let result = await pipeline.run(probe.raw) { _ in }
    print("PROBE \(result.status.rawValue) | \(probe.raw) -> \(result.text.replacingOccurrences(of: "\n", with: " / "))")
}
