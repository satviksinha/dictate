// Runs the iPhone app's own MLX cleaner on the Mac: MLXCleaner.swift, GPUGate.swift and
// OpenModel.swift here are links to the files in App/Engines, so this is the code that ships.
// The simulator cannot run MLX, so this is the way to test that code without a phone.
//
// Usage:
//   mlx-clean <qwen|s1Mini> run <out.jsonl> <input.jsonl>...
//       Cleans every "raw" or "asr" of up to 150 words, and the instruction probes, and writes
//       {"raw", "model", "seconds"} per line. Then: REPLAY=<out.jsonl> apple-clean ...
//   mlx-clean <qwen|s1Mini> remove
//       Deletes the model's downloaded files, as Remove in Settings does.
//   mlx-clean slot
//       Loads both models in turn and prints which one is still in memory.
//   mlx-clean switch
//       Qwen3.5 2B is in memory and S1-mini is picked: shows that S1-mini cannot clean until it
//       is loaded, which is why the app loads the picked model before every cleanup.
//
// Build with xcodebuild, not `swift build`, which leaves out MLX's Metal shaders:
//   xcodebuild -scheme mlx-clean -destination 'platform=macOS' -derivedDataPath .build/xcode -skipMacroValidation build
// The models are read from, and downloaded to, ~/.cache/huggingface/hub.

import DictationCore
import Foundation
import HuggingFace

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(2)
}

func note(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}

func folder(of model: OpenModel) -> URL {
    HubCache.default.repoDirectory(repo: Repo.ID(rawValue: model.repoID)!, kind: .model)
}

func load(_ cleaner: MLXCleaner, _ model: OpenModel) async throws {
    let started = Date()
    try await cleaner.load { fraction in
        if fraction < 1 { note("\(model.name): downloading \(Int(fraction * 100))%") }
    }
    note("\(model.name): loaded in \(String(format: "%.1f", Date().timeIntervalSince(started))) s")
}

let arguments = Array(CommandLine.arguments.dropFirst())

if arguments == ["slot"] {
    let qwen = MLXCleaner(.qwen)
    let s1Mini = MLXCleaner(.s1Mini)
    try await load(qwen, .qwen)
    print("after loading Qwen3.5 2B: qwen=\(await qwen.isLoaded) s1Mini=\(await s1Mini.isLoaded)")
    try await load(s1Mini, .s1Mini)
    print("after loading S1-mini:    qwen=\(await qwen.isLoaded) s1Mini=\(await s1Mini.isLoaded)")
    try await load(qwen, .qwen)
    print("after loading Qwen again: qwen=\(await qwen.isLoaded) s1Mini=\(await s1Mini.isLoaded)")
    exit(0)
}

if arguments == ["switch"] {
    let qwen = MLXCleaner(.qwen)
    let s1Mini = MLXCleaner(.s1Mini)
    let said = "so um i need to like send the the report by uh friday no wait make that thursday"
    try await load(qwen, .qwen)
    do {
        let text = try await s1Mini.clean(said) { _ in }
        print("S1-mini before it is loaded: cleaned anyway: \(text)")
    } catch {
        print("S1-mini before it is loaded: \(error) (the app would use another cleaner)")
    }
    try await load(s1Mini, .s1Mini)
    print("S1-mini once loaded: \(try await s1Mini.clean(said) { _ in })")
    print("in memory: qwen=\(await qwen.isLoaded) s1Mini=\(await s1Mini.isLoaded)")
    exit(0)
}

guard arguments.count >= 2, let model = OpenModel(rawValue: arguments[0]) else {
    fail("usage: mlx-clean <qwen|s1Mini> run <out.jsonl> <input.jsonl>... | mlx-clean <qwen|s1Mini> remove | mlx-clean slot | mlx-clean switch")
}
let cleaner = MLXCleaner(model)

switch arguments[1] {
case "remove":
    let path = folder(of: model).path
    print("before: \(FileManager.default.fileExists(atPath: path) ? "on disk" : "not on disk") \(path)")
    try await cleaner.deleteFiles()
    print("after:  \(FileManager.default.fileExists(atPath: path) ? "on disk" : "not on disk")")

case "run":
    guard arguments.count >= 3 else { fail("run needs an output file") }
    var raws = InstructionProbes.all.map(\.raw)
    for path in arguments.dropFirst(3) {
        for line in try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n") {
            guard let row = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                let raw = (row["raw"] ?? row["asr"]) as? String, raw.split(separator: " ").count <= 150
            else { continue }
            raws.append(raw)
        }
    }
    var seen: Set<String> = []
    raws = raws.filter { seen.insert($0).inserted }

    try await load(cleaner, model)
    FileManager.default.createFile(atPath: arguments[2], contents: nil)
    let out = try FileHandle(forWritingTo: URL(fileURLWithPath: arguments[2]))
    var seconds: [Double] = []
    for raw in raws {
        let started = Date()
        let answer = try await cleaner.clean(raw) { _ in }
        seconds.append(Date().timeIntervalSince(started))
        let record: [String: Any] = ["raw": raw, "model": answer, "seconds": (seconds.last! * 100).rounded() / 100]
        out.write(try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys, .withoutEscapingSlashes]))
        out.write(Data("\n".utf8))
    }
    seconds.sort()
    note("\(model.name): \(seconds.count) transcripts, median \(String(format: "%.2f", seconds[seconds.count / 2])) s, max \(String(format: "%.2f", seconds.last ?? 0)) s")

default:
    fail("unknown command \(arguments[1])")
}
