import Foundation

/// Which Shadow?: one picture in colour, and a few shadows, one of which is
/// its own. A shadow keeps only the outline, so the pictures are chosen for
/// outlines that cannot be mistaken for each other: no two round fruits, no
/// two balls.
///
/// The number of shadows grows from three to six as a child plays on. A wrong
/// shadow dims and costs nothing else.
struct ShadowMatchRound: Equatable {
    struct Option: Identifiable, Equatable, Sendable {
        /// Position in the round, which is also its place on screen.
        let id: Int
        let emoji: String
    }

    enum Outcome: Equatable {
        case ignored
        case right
        case wrong
    }

    static let levelsPerTier = 3

    /// How many shadows each tier shows.
    static let optionCounts = [3, 4, 6]

    static var levelCount: Int { optionCounts.count * levelsPerTier }

    /// Pictures whose outlines are all clearly different from each other.
    static let pictures = [
        "🐘", "🦒", "🐢", "🐌", "🦋", "🐟", "🐓", "🐇", "🦕", "🐳", "🦀", "🐙",
        "🚲", "✈️", "🚁", "⛵️", "🚀", "🎸", "☂️", "🔑", "✂️", "🍌", "🍐", "🥕",
        "🍄", "🌵", "🌲", "⭐️", "❤️", "🌙", "🏠", "🎈", "👟", "🎩", "✋"
    ]

    static func optionCount(forLevel level: Int) -> Int {
        let index = max(0, level - 1) / levelsPerTier
        return optionCounts[min(index, optionCounts.count - 1)]
    }

    let level: Int
    let options: [Option]
    let answerID: Int

    private(set) var wrongPicks: Set<Int> = []
    private(set) var isSolved = false

    /// The picture shown in colour: the one the right shadow belongs to.
    var picture: String { options.first { $0.id == answerID }?.emoji ?? "" }

    static func make(level: Int, using generator: inout some RandomNumberGenerator) -> ShadowMatchRound {
        let chosen = pictures.shuffled(using: &generator).prefix(optionCount(forLevel: level))
        let answer = Int.random(in: 0 ..< chosen.count, using: &generator)
        return ShadowMatchRound(level: level, emojis: Array(chosen), answerIndex: answer)
    }

    /// Test seam: a round with the shadows and the answer spelled out.
    init(level: Int, emojis: [String], answerIndex: Int) {
        self.level = level
        self.options = emojis.enumerated().map { Option(id: $0.offset, emoji: $0.element) }
        self.answerID = answerIndex
    }

    func isWrong(_ id: Int) -> Bool { wrongPicks.contains(id) }

    @discardableResult
    mutating func pick(_ id: Int) -> Outcome {
        guard !isSolved,
              options.contains(where: { $0.id == id }),
              !wrongPicks.contains(id) else {
            return .ignored
        }
        guard id == answerID else {
            wrongPicks.insert(id)
            return .wrong
        }
        isSolved = true
        return .right
    }
}
