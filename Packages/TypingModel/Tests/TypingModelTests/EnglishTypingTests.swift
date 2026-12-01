import CoreGraphics
import Testing
@testable import TypingModel

/// A QWERTY key pad like Dictate's on a 402-point-wide iPhone: 10 keys of 34.2 by 42 points,
/// 6 between keys, 11 between rows.
func qwerty() -> EnglishTyping.Keys {
    let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
    let width: CGFloat = 34.2, gap: CGFloat = 6, height: CGFloat = 42, rowGap: CGFloat = 11
    var centres: [Character: CGPoint] = [:]
    for (r, row) in rows.enumerated() {
        let total = CGFloat(row.count) * width + CGFloat(row.count - 1) * gap
        let start = (402 - total) / 2
        for (i, letter) in row.enumerated() {
            centres[letter] = CGPoint(x: start + CGFloat(i) * (width + gap) + width / 2, y: 6 + CGFloat(r) * (height + rowGap) + height / 2)
        }
    }
    let spaceY = 6 + 3 * (height + rowGap)
    return .init(
        centres: centres, pitch: CGSize(width: width + gap, height: height + rowGap),
        bottomRowY: centres["m"]!.y, space: CGRect(x: 90, y: spaceY, width: 222, height: height))
}

/// Taps right on the centre of each typed letter.
func taps(_ word: String, _ keys: EnglishTyping.Keys) -> [CGPoint] { word.map { keys.centres[$0]! } }

@Suite struct EnglishTypingTests {
    let typing = EnglishTyping()!
    let keys = qwerty()

    @Test func modelLoads() {
        #expect(typing.isWord("hello"))
        #expect(!typing.isWord("thsi"))
    }

    @Test func swappedLettersAreFixed() {
        let decision = typing.decide(typed: "thsi", taps: taps("thsi", keys), previous: "is", literalIsValid: false, keys: keys)
        #expect(decision?.replacement == "this")
    }

    @Test func aNeighbouringKeyIsFixed() {
        // "hellp" with the last tap on the edge of p nearest o: the finger meant "hello".
        var points = taps("hellp", keys)
        let o = keys.centres["o"]!, p = keys.centres["p"]!
        points[4] = CGPoint(x: o.x + (p.x - o.x) * 0.55, y: p.y)
        let decision = typing.decide(typed: "hellp", taps: points, previous: nil, literalIsValid: false, keys: keys)
        #expect(decision?.replacement == "hello")
        // Dead centre on p reads as an extra letter ("help"), with "hello" still offered.
        let exact = typing.decide(typed: "hellp", taps: taps("hellp", keys), previous: nil, literalIsValid: false, keys: keys)
        #expect(exact?.readings.contains("hello") == true)
    }

    @Test func commonTyposAreFixed() {
        for (typed, meant) in [("teh", "the"), ("becuase", "because"), ("wierd", "weird"), ("recieve", "receive")] {
            let decision = typing.decide(typed: typed, taps: taps(typed, keys), previous: nil, literalIsValid: false, keys: keys)
            #expect(decision?.replacement == meant, "\(typed)")
        }
    }

    @Test func realWordsStay() {
        let decision = typing.decide(typed: "form", taps: taps("form", keys), previous: "the", literalIsValid: true, keys: keys)
        #expect(decision?.replacement == nil)
    }

    /// A path through the letters' centres, with points every few points in between.
    private func path(_ word: String) -> [CGPoint] {
        var points: [CGPoint] = []
        let centres = word.map { keys.centres[$0]! }
        for (a, b) in zip(centres, centres.dropFirst()) {
            for step in 0..<8 {
                let t = CGFloat(step) / 8
                points.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            }
        }
        points.append(centres.last!)
        return points
    }

    @Test func swipesAreRead() {
        for word in ["hello", "keyboard", "thanks", "tomorrow"] {
            #expect(typing.swipe(path: path(word), times: nil, previous: nil, keys: keys).first == word, "\(word)")
        }
        #expect(typing.swipe(path: path("you"), times: nil, previous: "thank", keys: keys).first == "you")
    }

    @Test func aTapIsNotASwipe() {
        let point = keys.centres["a"]!
        #expect(typing.swipe(path: [point, point], times: nil, previous: nil, keys: keys).isEmpty)
    }

    @Test func completionsAndNextWords() {
        #expect(typing.completions(of: "tomor", after: "see you").contains("tomorrow"))
        #expect(!typing.nextWords(after: "thank").isEmpty)
        #expect(typing.nextWords(after: "thank").contains("you"))
    }
}
