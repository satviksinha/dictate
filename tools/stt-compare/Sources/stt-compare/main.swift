// Runs Apple's on-device transcribers over a folder of WAV files and writes one JSON line per file.
// Usage: stt-compare <audio-folder> <output.jsonl> [limit]
// Engines, chosen with STT_ENGINES (comma-separated, default "speech,dictation"):
//   "speech"    = SpeechTranscriber over the whole file
//   "dictation" = DictationTranscriber with punctuation
//   "live"      = SpeechTranscriber fed 85 ms buffers in real time, set up exactly as the app's live recording
//   "livefast"  = the same buffers with no waiting between them
//   "keyboard"  = the live buffers with fast results on, set up exactly as the keyboard's own recording
// STT_JOBS files run at once (default 1).

import AVFoundation
import Foundation
import Speech

let locale = Locale(identifier: "en-US")
// Words the transcriber should listen for, from STT_VOCAB (comma-separated). Empty means no hints.
let vocabulary = (ProcessInfo.processInfo.environment["STT_VOCAB"] ?? "")
    .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }

func install(_ modules: [any SpeechModule]) async throws {
    if let request = try await AssetInventory.assetInstallationRequest(supporting: modules) {
        FileHandle.standardError.write(Data("installing speech assets…\n".utf8))
        try await request.downloadAndInstall()
    }
}

func run(_ module: any SpeechModule, file: AVAudioFile, collect: @escaping @Sendable () async throws -> String) async throws -> String {
    let analyzer = SpeechAnalyzer(modules: [module])
    if !vocabulary.isEmpty {
        let context = AnalysisContext()
        context.contextualStrings[.general] = vocabulary
        try await analyzer.setContext(context)
    }
    let collecting = Task { try await collect() }
    if let last = try await analyzer.analyzeSequence(from: file) {
        try await analyzer.finalizeAndFinish(through: last)
    } else {
        await analyzer.cancelAndFinishNow()
    }
    return try await collecting.value
}

func speech(_ url: URL) async throws -> String {
    let transcriber = SpeechTranscriber(locale: locale, preset: .transcription)
    try await install([transcriber])
    return try await run(transcriber, file: try AVAudioFile(forReading: url)) {
        var text = ""
        for try await result in transcriber.results where result.isFinal { text += String(result.text.characters) }
        return text
    }
}

func dictation(_ url: URL) async throws -> String {
    let transcriber = DictationTranscriber(locale: locale, preset: .longDictation)
    try await install([transcriber])
    return try await run(transcriber, file: try AVAudioFile(forReading: url)) {
        var text = ""
        for try await result in transcriber.results where result.isFinal { text += String(result.text.characters) }
        return text
    }
}


struct LiveError: Error {}

/// Feeds the file to the transcriber the way the app's microphone tap does: small buffers,
/// converted to the analyzer's format, with volatile results on.
func live(_ url: URL, paced: Bool, fast: Bool = false) async throws -> String {
    let transcriber = SpeechTranscriber(
        locale: locale, transcriptionOptions: [],
        reportingOptions: fast ? [.volatileResults, .fastResults] : [.volatileResults], attributeOptions: [])
    try await install([transcriber])
    guard let target = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else { throw LiveError() }
    let file = try AVAudioFile(forReading: url)
    let source = file.processingFormat
    let converter = source == target ? nil : AVAudioConverter(from: source, to: target)
    converter?.primeMethod = .none

    let analyzer = SpeechAnalyzer(modules: [transcriber])
    let (inputs, continuation) = AsyncStream<AnalyzerInput>.makeStream()
    try await analyzer.start(inputSequence: inputs)
    let collecting = Task {
        var confirmed = ""
        var volatile = ""
        for try await result in transcriber.results {
            let text = String(result.text.characters)
            if result.isFinal { confirmed += text; volatile = "" } else { volatile = text }
        }
        return confirmed + volatile
    }

    // 4096 frames at 48 kHz is what the app's tap delivers: about 85 ms.
    let seconds = 4096.0 / 48000.0
    let frames = AVAudioFrameCount(source.sampleRate * seconds)
    while file.framePosition < file.length {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: frames) else { throw LiveError() }
        try file.read(into: buffer, frameCount: frames)
        if buffer.frameLength == 0 { break }
        var out = buffer
        if let converter {
            let capacity = AVAudioFrameCount((Double(buffer.frameLength) * target.sampleRate / source.sampleRate).rounded(.up)) + 32
            guard let converted = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { throw LiveError() }
            var fed = false
            var error: NSError?
            converter.convert(to: converted, error: &error) { _, status in
                if fed { status.pointee = .noDataNow; return nil }
                fed = true
                status.pointee = .haveData
                return buffer
            }
            if let error { throw error }
            out = converted
        }
        if out.frameLength > 0 { continuation.yield(AnalyzerInput(buffer: out)) }
        if paced { try await Task.sleep(for: .seconds(seconds)) }
    }
    continuation.finish()
    try await analyzer.finalizeAndFinishThroughEndOfInput()
    return try await collecting.value
}

let args = CommandLine.arguments
guard args.count >= 3 else {
    print("usage: stt-compare <audio-folder> <output.jsonl> [limit]")
    exit(2)
}
let folder = URL(fileURLWithPath: args[1])
let limit = args.count > 3 ? Int(args[3]) ?? .max : .max
let files = Array(try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
    .filter { $0.pathExtension == "wav" }
    .sorted { $0.lastPathComponent < $1.lastPathComponent }
    .prefix(limit))

let env = ProcessInfo.processInfo.environment
let all: [String: @Sendable (URL) async throws -> String] = [
    "speech": speech, "dictation": dictation,
    "live": { try await live($0, paced: true) }, "livefast": { try await live($0, paced: false) },
    "keyboard": { try await live($0, paced: true, fast: true) },
]
let engines = (env["STT_ENGINES"] ?? "speech,dictation").split(separator: ",").map(String.init).filter { all[$0] != nil }
let jobs = max(1, Int(env["STT_JOBS"] ?? "1") ?? 1)

FileManager.default.createFile(atPath: args[2], contents: nil)
let out = try FileHandle(forWritingTo: URL(fileURLWithPath: args[2]))

@Sendable func transcribe(_ url: URL) async -> Data {
    let clock = ContinuousClock()
    var row: [String: Any] = ["id": url.deletingPathExtension().lastPathComponent]
    for name in engines {
        let started = clock.now
        do {
            row[name] = try await all[name]!(url).trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            row[name + "Error"] = "\(error)"
        }
        let elapsed = clock.now - started
        row[name + "Seconds"] = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
    }
    return (try? JSONSerialization.data(withJSONObject: row, options: [.sortedKeys])) ?? Data()
}

var done = 0
await withTaskGroup(of: Data.self) { group in
    var next = 0
    func add() { if next < files.count { let url = files[next]; next += 1; group.addTask { await transcribe(url) } } }
    for _ in 0..<jobs { add() }
    for await line in group {
        out.write(line)
        out.write(Data("\n".utf8))
        done += 1
        FileHandle.standardError.write(Data("\(done)/\(files.count)\n".utf8))
        add()
    }
}
