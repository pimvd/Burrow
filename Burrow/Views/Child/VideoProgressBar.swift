import SwiftUI

/// How far the video is and how long it lasts: a bar a child can read without
/// numbers, and the times beside it for whoever can.
///
/// It only shows; it cannot be dragged, so a stray finger never jumps through
/// the video. It reads the progress itself, so the twice-a-second updates
/// redraw this bar and not the whole player.
struct VideoProgressBar: View {
    let tint: Color

    @Environment(MediaPlaybackService.self) private var playback

    private static let barHeight: CGFloat = 8

    var body: some View {
        let progress = playback.progress

        HStack(spacing: 12) {
            Text(verbatim: progress?.elapsedText() ?? "0:00")

            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.25))
                    Capsule()
                        .fill(tint)
                        .frame(width: geometry.size.width * (progress?.fraction ?? 0))
                }
            }
            .frame(height: Self.barHeight)

            Text(verbatim: progress?.durationText() ?? "0:00")
        }
        .font(.callout.weight(.medium).monospacedDigit())
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        // Landscape puts this on top of the picture, so it brings its own
        // background.
        .background(.thinMaterial, in: Capsule())
        .frame(maxWidth: 520)
        .padding(.horizontal, 20)
        // Keeps its space while a video loads, so the buttons below stay put.
        .opacity(progress == nil ? 0 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Video progress", comment: "Accessibility label of the bar showing how far a video is"))
        .accessibilityValue(Text(verbatim: progress.map { "\($0.elapsedText()) / \($0.durationText())" } ?? ""))
        .accessibilityHidden(progress == nil)
        .task(id: playback.playToken) {
            while !Task.isCancelled {
                playback.refreshLocalVideoProgress()
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }
}
