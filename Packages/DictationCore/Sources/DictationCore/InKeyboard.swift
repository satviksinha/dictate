import Foundation

/// How loud a chunk of audio is, for the keyboard's waveform.
public enum Loudness {
    /// 0 to 1 from 16-bit mono samples: -60 dB RMS (a quiet room) is 0 and -25 dB (talking at
    /// arm's length into a web view's unprocessed microphone) is 1.
    public static func level(pcm16 data: Data) -> Float {
        let count = data.count / MemoryLayout<Int16>.size
        guard count > 0 else { return 0 }
        var sum: Float = 0
        data.withUnsafeBytes { raw in
            let samples = raw.bindMemory(to: Int16.self)
            for index in 0..<count {
                let value = Float(samples[index]) / 32768
                sum += value * value
            }
        }
        let decibels = 20 * log10(max((sum / Float(count)).squareRoot(), 0.000_001))
        return min(max((decibels + 60) / 35, 0), 1)
    }
}

/// The transcript while it is still being heard: words the recogniser has settled, plus its
/// current guess at the rest, which it replaces until it settles too.
public struct LiveTranscript: Sendable, Equatable {
    private var confirmed = ""
    private var volatile = ""

    public init() {}

    public var text: String {
        (confirmed + volatile).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Takes one result and returns the whole transcript so far.
    @discardableResult
    public mutating func apply(_ result: String, isFinal: Bool) -> String {
        if isFinal {
            confirmed += result
            volatile = ""
        } else {
            volatile = result
        }
        return text
    }
}
