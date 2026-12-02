import SwiftUI

/// Which Shadow?: a picture in colour above a few shadows. Tapping the right
/// shadow fills it in with the picture; a wrong one dims and costs nothing.
struct ShadowMatchGame: View {
    let profile: ChildProfile

    private static let solvedPause = Duration.milliseconds(1_200)
    private static let tileMinimumWidth: CGFloat = 96
    private static let tileSpacing: CGFloat = 16
    private static let tileCornerRadius: CGFloat = 24
    private static let boardWidth: CGFloat = 420

    @State private var level = 1
    @State private var round: ShadowMatchRound?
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
            } else if let round {
                Text(round.picture)
                    .font(.system(size: 96))
                    .frame(width: 140, height: 140)
                    .background(Circle().fill(profile.theme.wash))
                    .accessibilityHidden(true)

                LazyVGrid(
                    columns: [
                        GridItem(.adaptive(minimum: Self.tileMinimumWidth), spacing: Self.tileSpacing)
                    ],
                    spacing: Self.tileSpacing
                ) {
                    ForEach(round.options) { option in
                        Button {
                            pick(option.id)
                        } label: {
                            tile(option, in: round)
                        }
                        .buttonStyle(.calm)
                        .disabled(round.isSolved || round.isWrong(option.id))
                        .accessibilityLabel(Text("Shadow \(option.id + 1)", comment: "Which Shadow?: a shadow to choose"))
                    }
                }
                .frame(maxWidth: Self.boardWidth)
                .padding(.horizontal, 20)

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

    private func tile(_ option: ShadowMatchRound.Option, in round: ShadowMatchRound) -> some View {
        let isAnswer = round.isSolved && option.id == round.answerID
        let shape = RoundedRectangle(cornerRadius: Self.tileCornerRadius, style: .continuous)

        return ZStack {
            shape.fill(isAnswer ? profile.theme.wash : Color(.secondarySystemBackground))

            if isAnswer {
                Text(option.emoji)
                    .font(.system(size: 52))
            } else {
                // The picture's own outline, filled with one colour: the
                // emoji is used only as a mask. Works on a light and a dark
                // background alike.
                Color.primary.opacity(0.75)
                    .mask {
                        Text(option.emoji)
                            .font(.system(size: 52))
                    }
                    .frame(width: 72, height: 72)
            }
        }
        .overlay {
            shape.strokeBorder(
                profile.theme.tint.opacity(isAnswer ? 0.7 : 0.15),
                lineWidth: isAnswer ? 3 : 2
            )
        }
        .aspectRatio(1, contentMode: .fit)
        .opacity(round.isWrong(option.id) ? 0.3 : 1)
    }

    private var statusText: Text {
        if hasFinishedEveryLevel {
            return Text("You found every shadow!", comment: "Every Which Shadow? level is done")
        }
        if round?.isSolved == true {
            return Text("That's its shadow!", comment: "Which Shadow?: the child found the right shadow")
        }
        return Text("Which shadow is this one's?", comment: "Which Shadow? instruction")
    }

    private func pick(_ id: Int) {
        guard var current = round else { return }
        let outcome = current.pick(id)
        round = current
        if outcome == .right { advanceToken += 1 }
    }

    private func advance() {
        guard level < ShadowMatchRound.levelCount else {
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
        round = ShadowMatchRound.make(level: level, using: &generator)
    }
}
