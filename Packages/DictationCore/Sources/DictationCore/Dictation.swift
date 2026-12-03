import Foundation

/// One saved dictation: what was heard, what it was tidied into, and how that went.
public struct Dictation: Codable, Identifiable, Sendable, Equatable {
    public enum CleanupStatus: String, Codable, Sendable {
        case cleaned, partlyCleaned, uncleaned, pending
    }

    public let id: UUID
    public var createdAt: Date
    public var durationSeconds: Double
    public var rawText: String
    /// nil while cleanup is pending, or when no cleanup was accepted.
    public var cleanedText: String?
    public var cleanupStatus: CleanupStatus
    /// "mlx:<model id>", "apple" or "rules".
    public var cleanerName: String?
    /// Stop to full cleaned text.
    public var cleanupSeconds: Double?
    /// What the speaker wanted; set when they edit the result.
    public var expectedText: String?
    public var isTestCase: Bool
    public var hasAudio: Bool
    /// What the model produced when its cleanup was not used, kept so it can be inspected.
    public var rejectedCleanup: String?
    public var rejectionReason: GuardVerdict.Reason?

    public init(
        id: UUID = UUID(), createdAt: Date, durationSeconds: Double, rawText: String,
        cleanedText: String? = nil, cleanupStatus: CleanupStatus, cleanerName: String? = nil,
        cleanupSeconds: Double? = nil, expectedText: String? = nil, isTestCase: Bool = false,
        hasAudio: Bool, rejectedCleanup: String? = nil, rejectionReason: GuardVerdict.Reason? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.durationSeconds = durationSeconds
        self.rawText = rawText
        self.cleanedText = cleanedText
        self.cleanupStatus = cleanupStatus
        self.cleanerName = cleanerName
        self.cleanupSeconds = cleanupSeconds
        self.expectedText = expectedText
        self.isTestCase = isTestCase
        self.hasAudio = hasAudio
        self.rejectedCleanup = rejectedCleanup
        self.rejectionReason = rejectionReason
    }

    public var bestText: String { cleanedText ?? rawText }
}
