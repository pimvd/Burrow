import Foundation

/// How far the current video is, and how long it lasts in all.
///
/// Only exists once the length is known: a video that is still loading has no
/// progress to show, rather than a length of zero.
struct PlaybackProgress: Equatable, Sendable {
    let elapsed: TimeInterval
    let duration: TimeInterval

    /// `nil` when the player has no usable length or position yet.
    init?(elapsed: TimeInterval, duration: TimeInterval) {
        guard elapsed.isFinite, duration.isFinite, duration > 0 else { return nil }
        self.duration = duration
        self.elapsed = min(max(0, elapsed), duration)
    }

    /// Runs from 0 at the start to 1 at the end.
    var fraction: Double { elapsed / duration }

    func elapsedText(locale: Locale = .current) -> String { text(for: elapsed, locale: locale) }
    func durationText(locale: Locale = .current) -> String { text(for: duration, locale: locale) }

    /// "3:05", or "1:03:05" once the video lasts an hour or more. Both times
    /// follow the video's length, so they always read alike.
    private func text(for seconds: TimeInterval, locale: Locale) -> String {
        let pattern: Duration.TimeFormatStyle.Pattern = duration >= 3600 ? .hourMinuteSecond : .minuteSecond
        // Whole seconds only, so the clock never runs ahead of the video.
        return Duration.seconds(Int(seconds))
            .formatted(.time(pattern: pattern).locale(locale))
    }
}
