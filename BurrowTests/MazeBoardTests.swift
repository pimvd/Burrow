import Foundation
import Testing
@testable import Burrow

@Suite("Maze board")
struct MazeBoardTests {
    private typealias Cell = MazeBoard.Cell

    /// A two by two maze shaped like a U: down the left, along the bottom, up
    /// the right. The top two cells have a wall between them.
    private func uMaze() -> MazeBoard {
        let topLeft = Cell(column: 0, row: 0), topRight = Cell(column: 1, row: 0)
        let bottomLeft = Cell(column: 0, row: 1), bottomRight = Cell(column: 1, row: 1)
        return MazeBoard(
            level: 1, columns: 2, rows: 2,
            passages: [
                MazeBoard.Passage(topLeft, bottomLeft),
                MazeBoard.Passage(bottomLeft, bottomRight),
                MazeBoard.Passage(bottomRight, topRight)
            ],
            start: topLeft,
            goal: topRight
        )
    }

    @Test("A wall stops the walker, and nothing else happens")
    func wallsBlock() {
        var board = uMaze()
        #expect(board.move(toward: Cell(column: 1, row: 0)) == .ignored)
        #expect(board.position == Cell(column: 0, row: 0))
        #expect(board.visited == [Cell(column: 0, row: 0)])
    }

    @Test("Following the paths reaches the goal")
    func reachesGoal() {
        var board = uMaze()
        #expect(board.move(toward: Cell(column: 0, row: 1)) == .moved)
        #expect(board.move(toward: Cell(column: 1, row: 1)) == .moved)
        #expect(board.move(toward: Cell(column: 1, row: 0)) == .reachedGoal)
        #expect(board.isSolved)
        #expect(board.visited.count == 4)
        #expect(board.move(toward: Cell(column: 1, row: 1)) == .ignored)
    }

    @Test("Diagonal, off-board and standing-still moves are ignored")
    func ignoredMoves() {
        var board = uMaze()
        #expect(board.move(toward: Cell(column: 1, row: 1)) == .ignored)
        #expect(board.move(toward: Cell(column: 0, row: 5)) == .ignored)
        #expect(board.move(toward: Cell(column: 0, row: 0)) == .ignored)
    }

    @Test("A tap further down an open corridor walks the whole way")
    func walksAlongCorridor() {
        let cells = (0 ..< 3).map { Cell(column: $0, row: 0) }
        var board = MazeBoard(
            level: 1, columns: 3, rows: 1,
            passages: [MazeBoard.Passage(cells[0], cells[1]), MazeBoard.Passage(cells[1], cells[2])],
            start: cells[0], goal: cells[2]
        )
        #expect(board.move(toward: cells[2]) == .reachedGoal)
        #expect(board.visited == cells)
    }

    @Test("Every maze is perfect: every cell reachable, exactly one way between any two")
    func generatedMazesArePerfect() {
        var generator = SystemRandomNumberGenerator()
        for level in 1 ... MazeBoard.levelCount {
            for _ in 0 ..< 20 {
                let board = MazeBoard.make(level: level, using: &generator)
                let size = MazeBoard.size(forLevel: level)
                #expect(board.columns == size && board.rows == size)
                // A tree over every cell has one passage fewer than it has cells.
                #expect(board.passages.count == size * size - 1)

                var reached: Set<Cell> = [board.start]
                var queue = [board.start]
                while let cell = queue.popLast() {
                    for direction in MazeBoard.Direction.allCases where board.isOpen(from: cell, direction) {
                        let next = Cell(column: cell.column + direction.step.column, row: cell.row + direction.step.row)
                        if reached.insert(next).inserted { queue.append(next) }
                    }
                }
                #expect(reached.count == size * size)
                #expect(reached.contains(board.goal))
            }
        }
    }

    @Test("Passages are the same whichever way round they are named")
    func passageIsUndirected() {
        let a = Cell(column: 0, row: 0), b = Cell(column: 1, row: 0)
        #expect(MazeBoard.Passage(a, b) == MazeBoard.Passage(b, a))
    }
}
