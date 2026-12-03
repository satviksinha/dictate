import Foundation

/// How the open cleanup model is run so that it fits in the phone's memory.
public enum ModelMemory {
    /// How many prompt tokens the model reads at a time, or nil for the runtime's own default.
    ///
    /// The runtime's default step of 512 took Qwen3.5 2B to a peak of 1.96 GB when measured on a
    /// Mac, and iOS allows an app about 2.1 GB on an iPhone with 4 GB. A step of 128 peaked at
    /// 1.37 GB. Phones with 6 GB or more have the room, so they keep the default.
    public static func prefillStep(physicalMemory: UInt64) -> Int? {
        physicalMemory < 5 * (1 << 30) ? 128 : nil
    }
}
