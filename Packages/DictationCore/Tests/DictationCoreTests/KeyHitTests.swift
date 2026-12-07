import CoreGraphics
import Testing

@testable import DictationCore

@Suite struct KeyHitTests {
    /// The letters face on a phone 402 points wide: a row of ten letters and the bottom row of
    /// 123, emoji, space and return.
    private let letters = (0..<10).map { CGRect(x: 3 + Double($0) * 40.2, y: 6, width: 34.2, height: 42) }
    private let bottom = [
        CGRect(x: 3, y: 165, width: 44.88, height: 42),
        CGRect(x: 53.88, y: 165, width: 44.88, height: 42),
        CGRect(x: 104.76, y: 165, width: 202.74, height: 42),
        CGRect(x: 313.5, y: 165, width: 85.5, height: 42),
    ]
    private var rows: [[CGRect]] { [letters, bottom] }

    @Test func aTapOnTheRightEndOfTheSpaceBarIsSpace() {
        // Nearer to the middle of return than to the middle of space, but on the space bar.
        let hit = KeyHit.key(at: CGPoint(x: 300, y: 186), in: rows)
        #expect(hit?.row == 1)
        #expect(hit?.key == 2)
    }

    @Test func aTapOnTheLeftEndOfTheSpaceBarIsSpace() {
        // Nearer to the middle of the emoji key than to the middle of space.
        #expect(KeyHit.key(at: CGPoint(x: 110, y: 186), in: rows)?.key == 2)
    }

    @Test func aTapInAGapGoesToTheKeyWhoseEdgeIsNearer() {
        // The gap between space and return runs from 307.5 to 313.5.
        #expect(KeyHit.key(at: CGPoint(x: 309, y: 186), in: rows)?.key == 2)
        #expect(KeyHit.key(at: CGPoint(x: 312, y: 186), in: rows)?.key == 3)
    }

    @Test func aTapPastTheEndOfARowGoesToItsLastKey() {
        #expect(KeyHit.key(at: CGPoint(x: 0, y: 186), in: rows)?.key == 0)
        #expect(KeyHit.key(at: CGPoint(x: 401, y: 186), in: rows)?.key == 3)
    }

    @Test func aTapOnALetterIsThatLetter() {
        #expect(KeyHit.key(at: CGPoint(x: 100, y: 20), in: rows)?.row == 0)
        #expect(KeyHit.key(at: CGPoint(x: 100, y: 20), in: rows)?.key == 2)
    }

    @Test func aTapBetweenRowsGoesToTheNearerRow() {
        // The first row ends at 48 and the bottom row starts at 165.
        #expect(KeyHit.key(at: CGPoint(x: 100, y: 60), in: rows)?.row == 0)
        #expect(KeyHit.key(at: CGPoint(x: 100, y: 150), in: rows)?.row == 1)
    }

    @Test func noKeysIsNoHit() {
        #expect(KeyHit.key(at: CGPoint(x: 10, y: 10), in: []) == nil)
        #expect(KeyHit.key(at: CGPoint(x: 10, y: 10), in: [[]]) == nil)
    }
}
