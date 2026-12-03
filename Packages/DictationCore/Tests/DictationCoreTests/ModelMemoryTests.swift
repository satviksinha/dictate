import Testing
@testable import DictationCore

@Suite struct ModelMemoryTests {
    private let gigabyte: UInt64 = 1 << 30

    @Test func aFourGigabytePhoneReadsThePromptInSmallSteps() {
        // iOS reports a little under the nominal size.
        #expect(ModelMemory.prefillStep(physicalMemory: 3_900_000_000) == 128)
        #expect(ModelMemory.prefillStep(physicalMemory: 4 * gigabyte) == 128)
    }

    @Test func phonesWithSixGigabytesOrMoreKeepTheDefaultStep() {
        #expect(ModelMemory.prefillStep(physicalMemory: 5_600_000_000) == nil)
        #expect(ModelMemory.prefillStep(physicalMemory: 6 * gigabyte) == nil)
        #expect(ModelMemory.prefillStep(physicalMemory: 8 * gigabyte) == nil)
    }
}
