import Foundation

public enum TranscriptEvent: Sendable, Equatable {
    /// The whole transcript so far, including the unconfirmed tail.
    case partial(String)
    /// The whole transcript. The last event before the stream finishes.
    case final(String)
}

/// Turns speech into text. The live form also writes the audio to disk as it records.
public protocol Transcriber: Sendable {
    /// Starts recording from the microphone, writing audio to `url`.
    func start(writingAudioTo url: URL) async throws -> AsyncThrowingStream<TranscriptEvent, Error>
    /// Ends recording. The stream then yields `.final` and finishes.
    func stop() async
    /// Transcribes a saved recording.
    func transcribe(fileAt url: URL) async throws -> String
}

/// Why a recording could not start. Anything else is reported as a generic failure.
public enum TranscriberError: Error, Sendable, Equatable {
    case microphoneDenied
    /// The on-device speech model is not installed and could not be fetched.
    case speechModelUnavailable
    /// This iPhone's hardware cannot run the on-device speech model (iPhone 11 and SE 2).
    case speechUnsupported
    /// The microphone gave no usable audio, for example during a call.
    case microphoneUnavailable

    public var message: String {
        switch self {
        case .microphoneDenied: "Dictate needs the microphone. Turn it on in Settings."
        case .speechModelUnavailable:
            "The speech model isn't on this iPhone yet. Connect to the internet once and try again."
        case .speechUnsupported:
            "This iPhone can't run Apple's on-device speech model, so Dictate can't transcribe on it."
        case .microphoneUnavailable: "The microphone is busy. Try again in a moment."
        }
    }
}
