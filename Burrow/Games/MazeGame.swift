import SwiftUI

/// Maze: trace the way from the animal to its treat with a finger, or tap
/// along the paths. A finger that crosses a wall leaves the animal where it
/// is, and nothing else happens.
struct MazeGame: View {
    let profile: ChildProfile

    private static let solvedPause = Duration.milliseconds(1_400)
    private static let boardMaximum: CGFloat = 520

    @State private var level = 1
    @State private var board: MazeBoard?
    @State private var hasFinishedEveryLevel = false
    @State private var advanceToken = 0

    var body: some View {
        VStack(spacing: 20) {
            GameStatusLine(text: statusText)

            if hasFinishedEveryLevel {
                Text(verbatim: "🎉")
                    .font(.system(size: 96))
                    .accessibilityHidden(true)

                PlayAgainButton(action: startOver)
            } else if let board {
                GeometryReader { proxy in
                    let side = min(proxy.size.width, proxy.size.height, Self.boardMaximum)
                    maze(board, side: side)
                        .frame(width: side, height: side)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(.horizontal, 20)

                Text("Level \(board.level)", comment: "How far the child has got")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(CalmStyle.transition, value: hasFinishedEveryLevel)
        .onAppear {
            if board == nil { makeBoard() }
        }
        .task(id: advanceToken) {
            guard board?.isSolved == true else { return }
            try? await Task.sleep(for: Self.solvedPause)
            guard !Task.isCancelled else { return }
            advance()
        }
    }

    private func maze(_ board: MazeBoard, side: CGFloat) -> some View {
        let cell = side / CGFloat(board.columns)
        let tint = profile.theme.tint

        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(.secondarySystemBackground))

            // The trail behind the walker.
            Path { path in
                guard let first = board.visited.first else { return }
                path.move(to: center(of: first, cell: cell))
                for step in board.visited.dropFirst() {
                    path.addLine(to: center(of: step, cell: cell))
                }
            }
            .stroke(tint.opacity(0.35), style: StrokeStyle(lineWidth: cell * 0.3, lineCap: .round, lineJoin: .round))

            // The walls: every side of every cell without a passage through it.
            Path { path in
                for row in 0 ..< board.rows {
                    for column in 0 ..< board.columns {
                        let here = MazeBoard.Cell(column: column, row: row)
                        let x = CGFloat(column) * cell
                        let y = CGFloat(row) * cell
                        if !board.isOpen(from: here, .up) {
                            path.move(to: CGPoint(x: x, y: y))
                            path.addLine(to: CGPoint(x: x + cell, y: y))
                        }
                        if !board.isOpen(from: here, .left) {
                            path.move(to: CGPoint(x: x, y: y))
                            path.addLine(to: CGPoint(x: x, y: y + cell))
                        }
                        if column == board.columns - 1 {
                            path.move(to: CGPoint(x: x + cell, y: y))
                            path.addLine(to: CGPoint(x: x + cell, y: y + cell))
                        }
                        if row == board.rows - 1 {
                            path.move(to: CGPoint(x: x, y: y + cell))
                            path.addLine(to: CGPoint(x: x + cell, y: y + cell))
                        }
                    }
                }
            }
            .stroke(tint, style: StrokeStyle(lineWidth: max(4, cell * 0.08), lineCap: .round))

            Text(board.goalPicture)
                .font(.system(size: cell * 0.55))
                .position(center(of: board.goal, cell: cell))
                .opacity(board.isSolved ? 0 : 1)

            Text(board.walker)
                .font(.system(size: cell * 0.6))
                .position(center(of: board.position, cell: cell))
                .animation(CalmStyle.transition, value: board.position)
        }
        .contentShape(Rectangle())
        // One gesture for tapping and tracing: wherever the finger is, the
        // walker goes there if the way is open.
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in move(toward: value.location, cell: cell) }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Maze", comment: "Game name"))
    }

    private func center(of cell: MazeBoard.Cell, cell size: CGFloat) -> CGPoint {
        CGPoint(x: (CGFloat(cell.column) + 0.5) * size, y: (CGFloat(cell.row) + 0.5) * size)
    }

    private var statusText: Text {
        if hasFinishedEveryLevel {
            return Text("You found every way!", comment: "Every Maze level is done")
        }
        if board?.isSolved == true {
            return Text("You made it!", comment: "Maze: the walker reached its goal")
        }
        return Text("Show the way with your finger.", comment: "Maze instruction")
    }

    private func move(toward point: CGPoint, cell: CGFloat) {
        guard var current = board, cell > 0 else { return }
        let target = MazeBoard.Cell(column: Int(point.x / cell), row: Int(point.y / cell))
        guard point.x >= 0, point.y >= 0, current.contains(target) else { return }
        let outcome = current.move(toward: target)
        guard outcome != .ignored else { return }
        board = current
        if outcome == .reachedGoal { advanceToken += 1 }
    }

    private func advance() {
        guard level < MazeBoard.levelCount else {
            hasFinishedEveryLevel = true
            board = nil
            return
        }
        level += 1
        makeBoard()
    }

    private func startOver() {
        level = 1
        hasFinishedEveryLevel = false
        makeBoard()
    }

    private func makeBoard() {
        var generator = SystemRandomNumberGenerator()
        board = MazeBoard.make(level: level, using: &generator)
    }
}
