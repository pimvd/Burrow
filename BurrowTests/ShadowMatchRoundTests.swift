import Foundation
import Testing
@testable import Burrow

@Suite("Which Shadow? round")
struct ShadowMatchRoundTests {
    @Test("The right shadow solves the round; a wrong one dims and costs nothing")
    func picking() {
        var round = ShadowMatchRound(level: 1, emojis: ["🐘", "🚲", "🌵"], answerIndex: 1)
        #expect(round.picture == "🚲")
        #expect(round.pick(0) == .wrong)
        #expect(round.isWrong(0))
        #expect(round.pick(0) == .ignored)
        #expect(round.pick(9) == .ignored)
        #expect(round.pick(1) == .right)
        #expect(round.isSolved)
        #expect(round.pick(2) == .ignored)
    }

    @Test("Every level shows distinct shadows, one of them the picture's own")
    func generatedRounds() {
        var generator = SystemRandomNumberGenerator()
        for level in 1 ... ShadowMatchRound.levelCount + 2 {
            for _ in 0 ..< 50 {
                let round = ShadowMatchRound.make(level: level, using: &generator)
                let emojis = round.options.map(\.emoji)
                #expect(emojis.count == ShadowMatchRound.optionCount(forLevel: level))
                #expect(Set(emojis).count == emojis.count)
                #expect(emojis.contains(round.picture))
            }
        }
    }

    @Test("The pictures are all different")
    func picturesAreUnique() {
        #expect(Set(ShadowMatchRound.pictures).count == ShadowMatchRound.pictures.count)
        #expect(ShadowMatchRound.pictures.count >= ShadowMatchRound.optionCounts.max() ?? 0)
    }
}
