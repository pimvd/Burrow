import Foundation

/// How Many?: a few pictures of one thing, and a handful of numbers to choose
/// from. The pictures and the digits say the same in every language, so the
/// game needs no reading.
///
/// The counts grow with the levels: up to three, then five, then ten. A wrong
/// number dims and costs nothing else.
struct CountingRound: Equatable {
    struct Tier: Equatable, Sendable {
        /// The highest count in this tier.
        let maximum: Int
        /// How many numbers to choose from.
        let optionCount: Int
    }

    enum Outcome: Equatable {
        case ignored
        case right
        case wrong
    }

    static let levelsPerTier = 3

    static let tiers: [Tier] = [
        Tier(maximum: 3, optionCount: 3),
        Tier(maximum: 5, optionCount: 3),
        Tier(maximum: 10, optionCount: 4)
    ]

    static var levelCount: Int { tiers.count * levelsPerTier }

    /// The things to count: each round counts one of them.
    static let pictures = ["🍎", "🐞", "⭐️", "🐟", "🚗", "🎈", "🐥", "🌸", "🍓", "⚽️", "🐢", "🧁"]

    /// Levels are one-based; anything past the last tier keeps using it.
    static func tier(forLevel level: Int) -> Tier {
        let index = max(0, level - 1) / levelsPerTier
        return tiers[min(index, tiers.count - 1)]
    }

    let level: Int
    let picture: String
    let count: Int
    /// The numbers to choose from, smallest first.
    let options: [Int]

    private(set) var wrongPicks: Set<Int> = []
    private(set) var isSolved = false

    static func make(level: Int, using generator: inout some RandomNumberGenerator) -> CountingRound {
        let tier = tier(forLevel: level)
        let count = Int.random(in: 1 ... tier.maximum, using: &generator)
        var options: Set<Int> = [count]
        let others = (1 ... tier.maximum).filter { $0 != count }.shuffled(using: &generator)
        for number in others where options.count < tier.optionCount {
            options.insert(number)
        }
        return CountingRound(
            level: level,
            picture: pictures.randomElement(using: &generator) ?? "🍎",
            count: count,
            options: options.sorted()
        )
    }

    /// Test seam, and the one way in: every round is spelled out here.
    init(level: Int, picture: String, count: Int, options: [Int]) {
        self.level = level
        self.picture = picture
        self.count = count
        self.options = options
    }

    func isWrong(_ number: Int) -> Bool { wrongPicks.contains(number) }

    @discardableResult
    mutating func pick(_ number: Int) -> Outcome {
        guard !isSolved, options.contains(number), !wrongPicks.contains(number) else {
            return .ignored
        }
        guard number == count else {
            wrongPicks.insert(number)
            return .wrong
        }
        isSolved = true
        return .right
    }
}
