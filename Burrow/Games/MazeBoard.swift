import Foundation

/// Maze: lead a little animal through a maze to its treat, by tracing the way
/// with a finger or tapping where it should go.
///
/// Every maze is "perfect": exactly one way between any two cells, so there
/// is always a way to the goal and never a loop to get lost in. The mazes grow
/// from three by three to six by six as a child plays on. Bumping into a wall
/// does nothing at all.
struct MazeBoard: Equatable {
    struct Cell: Hashable, Sendable {
        let column: Int
        let row: Int
    }

    enum Direction: CaseIterable, Sendable {
        case up, down, left, right

        var step: (column: Int, row: Int) {
            switch self {
            case .up: return (0, -1)
            case .down: return (0, 1)
            case .left: return (-1, 0)
            case .right: return (1, 0)
            }
        }
    }

    enum Outcome: Equatable {
        /// Off the board, not reachable in a straight open line, or already solved.
        case ignored
        case moved
        case reachedGoal
    }

    /// The side of the maze for each level, one-based.
    static let sizes = [3, 4, 4, 5, 5, 6]

    static var levelCount: Int { sizes.count }

    /// Who walks the maze and what they are after, one pair per level.
    static let characters: [(walker: String, goal: String)] = [
        ("🐭", "🧀"), ("🐰", "🥕"), ("🐶", "🦴"), ("🐝", "🌻"), ("🐻", "🍯"), ("🐵", "🍌")
    ]

    static func size(forLevel level: Int) -> Int {
        sizes[min(max(0, level - 1), sizes.count - 1)]
    }

    let level: Int
    let columns: Int
    let rows: Int
    /// The open passages, each stored once with the smaller cell first.
    let passages: Set<Passage>
    let start: Cell
    let goal: Cell

    private(set) var position: Cell
    /// Every cell the walker has been on, for the trail behind it.
    private(set) var visited: [Cell]
    private(set) var isSolved = false

    var walker: String { Self.characters[(level - 1) % Self.characters.count].walker }
    var goalPicture: String { Self.characters[(level - 1) % Self.characters.count].goal }

    struct Passage: Hashable, Sendable {
        let from: Cell
        let to: Cell

        init(_ a: Cell, _ b: Cell) {
            if (a.row, a.column) < (b.row, b.column) {
                from = a
                to = b
            } else {
                from = b
                to = a
            }
        }
    }

    /// Carves a new maze with a depth-first walk: from the start, keep going
    /// to a neighbour not yet visited, and step back when there is none.
    static func make(level: Int, using generator: inout some RandomNumberGenerator) -> MazeBoard {
        let size = size(forLevel: level)
        let start = Cell(column: 0, row: 0)
        var visited: Set<Cell> = [start]
        var stack = [start]
        var passages: Set<Passage> = []

        while let current = stack.last {
            let next = Direction.allCases
                .map { Cell(column: current.column + $0.step.column, row: current.row + $0.step.row) }
                .filter { (0 ..< size).contains($0.column) && (0 ..< size).contains($0.row) && !visited.contains($0) }
                .randomElement(using: &generator)
            if let next {
                passages.insert(Passage(current, next))
                visited.insert(next)
                stack.append(next)
            } else {
                stack.removeLast()
            }
        }

        return MazeBoard(
            level: level,
            columns: size,
            rows: size,
            passages: passages,
            start: start,
            goal: Cell(column: size - 1, row: size - 1)
        )
    }

    /// Test seam, and the one way in.
    init(level: Int, columns: Int, rows: Int, passages: Set<Passage>, start: Cell, goal: Cell) {
        self.level = level
        self.columns = columns
        self.rows = rows
        self.passages = passages
        self.start = start
        self.goal = goal
        self.position = start
        self.visited = [start]
    }

    func contains(_ cell: Cell) -> Bool {
        (0 ..< columns).contains(cell.column) && (0 ..< rows).contains(cell.row)
    }

    func isOpen(from cell: Cell, _ direction: Direction) -> Bool {
        let next = Cell(column: cell.column + direction.step.column, row: cell.row + direction.step.row)
        return contains(next) && passages.contains(Passage(cell, next))
    }

    /// Goes towards a cell the child touched. A cell next door, or further
    /// along the same row or column, is reached if nothing is in the way; the
    /// walker then passes every cell in between. Anything else is ignored, so
    /// a finger dragged through a wall simply leaves the walker where it was.
    @discardableResult
    mutating func move(toward target: Cell) -> Outcome {
        guard !isSolved, contains(target), target != position else { return .ignored }
        guard target.column == position.column || target.row == position.row else { return .ignored }

        let direction: Direction
        if target.column > position.column {
            direction = .right
        } else if target.column < position.column {
            direction = .left
        } else if target.row > position.row {
            direction = .down
        } else {
            direction = .up
        }

        var path: [Cell] = []
        var cell = position
        while cell != target {
            guard isOpen(from: cell, direction) else { return .ignored }
            cell = Cell(column: cell.column + direction.step.column, row: cell.row + direction.step.row)
            path.append(cell)
        }

        for step in path {
            position = step
            visited.append(step)
            if step == goal {
                isSolved = true
                return .reachedGoal
            }
        }
        return .moved
    }
}
