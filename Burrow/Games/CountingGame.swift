import SwiftUI

/// How Many?: count the pictures, tap the number. A wrong number dims and the
/// child simply tries another.
struct CountingGame: View {
    let profile: ChildProfile

    private static let solvedPause = Duration.milliseconds(1_200)
    private static let boardWidth: CGFloat = 440

    @State private var level = 1
    @State private var round: CountingRound?
    @State private var hasFinishedEveryLevel = false
    @State private var advanceToken = 0

    var body: some View {
        VStack(spacing: 24) {
            GameStatusLine(text: statusText)

            if hasFinishedEveryLevel {
                Text(verbatim: "🎉")
                    .font(.system(size: 96))
                    .accessibilityHidden(true)

                PlayAgainButton(action: startOver)
            } else if let round {
                pictures(of: round)
                numbers(of: round)

                Text("Level \(round.level)", comment: "How far the child has got")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(CalmStyle.transition, value: round)
        .animation(CalmStyle.transition, value: hasFinishedEveryLevel)
        .onAppear {
            if round == nil { makeRound() }
        }
        .task(id: advanceToken) {
            guard round?.isSolved == true else { return }
            try? await Task.sleep(for: Self.solvedPause)
            guard !Task.isCancelled else { return }
            advance()
        }
    }

    /// The pictures, in rows of at most five, so a count can be read off the
    /// way fingers are counted.
    private func pictures(of round: CountingRound) -> some View {
        let rows = stride(from: 0, to: round.count, by: 5).map { min(5, round.count - $0) }
        return VStack(spacing: 12) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, length in
                HStack(spacing: 12) {
                    ForEach(0 ..< length, id: \.self) { _ in
                        Text(round.picture)
                            .font(.system(size: 52))
                    }
                }
            }
        }
        .padding(24)
        .frame(maxWidth: Self.boardWidth, minHeight: 180)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(round.isSolved ? profile.theme.wash : Color(.secondarySystemBackground))
        )
        .padding(.horizontal, 20)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Pictures to count", comment: "How Many?: the pictures"))
    }

    private func numbers(of round: CountingRound) -> some View {
        HStack(spacing: 16) {
            ForEach(round.options, id: \.self) { number in
                let isAnswer = round.isSolved && number == round.count
                let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
                Button {
                    pick(number)
                } label: {
                    Text(verbatim: "\(number)")
                        .font(.system(size: 44, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary)
                        .frame(width: 84, height: 84)
                        .background(shape.fill(isAnswer ? profile.theme.wash : Color(.secondarySystemBackground)))
                        .overlay {
                            shape.strokeBorder(
                                profile.theme.tint.opacity(isAnswer ? 0.7 : 0.15),
                                lineWidth: isAnswer ? 3 : 2
                            )
                        }
                        .opacity(round.isWrong(number) ? 0.3 : 1)
                }
                .buttonStyle(.calm)
                .disabled(round.isSolved || round.isWrong(number))
            }
        }
    }

    private var statusText: Text {
        if hasFinishedEveryLevel {
            return Text("You counted them all!", comment: "Every How Many? level is done")
        }
        if let round, round.isSolved {
            return Text("Yes, \(round.count)!", comment: "How Many?: the child picked the right number")
        }
        return Text("How many do you see?", comment: "How Many? instruction")
    }

    private func pick(_ number: Int) {
        guard var current = round else { return }
        let outcome = current.pick(number)
        round = current
        if outcome == .right { advanceToken += 1 }
    }

    private func advance() {
        guard level < CountingRound.levelCount else {
            hasFinishedEveryLevel = true
            round = nil
            return
        }
        level += 1
        makeRound()
    }

    private func startOver() {
        level = 1
        hasFinishedEveryLevel = false
        makeRound()
    }

    private func makeRound() {
        var generator = SystemRandomNumberGenerator()
        round = CountingRound.make(level: level, using: &generator)
    }
}
