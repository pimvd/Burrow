import Foundation
import Testing
@testable import Burrow

@Suite("How Many? round")
struct CountingRoundTests {
    @Test("The right number solves the round; a wrong one dims and costs nothing")
    func picking() {
        var round = CountingRound(level: 1, picture: "🍎", count: 2, options: [1, 2, 3])
        #expect(round.pick(3) == .wrong)
        #expect(round.isWrong(3))
        #expect(round.pick(3) == .ignored)
        #expect(round.pick(7) == .ignored)
        #expect(round.pick(2) == .right)
        #expect(round.isSolved)
        #expect(round.pick(1) == .ignored)
    }

    @Test("Every level makes a fair round: the count is among the options, all in range")
    func generatedRounds() {
        var generator = SystemRandomNumberGenerator()
        for level in 1 ... CountingRound.levelCount + 2 {
            let tier = CountingRound.tier(forLevel: level)
            for _ in 0 ..< 50 {
                let round = CountingRound.make(level: level, using: &generator)
                #expect(round.options.contains(round.count))
                #expect(round.options.count == tier.optionCount)
                #expect(Set(round.options).count == round.options.count)
                #expect(round.options == round.options.sorted())
                #expect(round.options.allSatisfy { (1 ... tier.maximum).contains($0) })
            }
        }
    }

    @Test("The counts grow with the levels")
    func tiersGrow() {
        #expect(CountingRound.tier(forLevel: 1).maximum == 3)
        #expect(CountingRound.tier(forLevel: CountingRound.levelCount).maximum == 10)
        #expect(CountingRound.tier(forLevel: 0) == CountingRound.tiers[0])
    }
}
