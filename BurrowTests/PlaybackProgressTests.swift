import Foundation
import Testing
@testable import Burrow

@Suite("Video progress")
struct PlaybackProgressTests {
    private let english = Locale(identifier: "en_US")

    @Test("A video without a known length has no progress")
    func needsALength() {
        #expect(PlaybackProgress(elapsed: 0, duration: 0) == nil)
        #expect(PlaybackProgress(elapsed: 0, duration: .nan) == nil)
        #expect(PlaybackProgress(elapsed: 0, duration: .infinity) == nil)
        #expect(PlaybackProgress(elapsed: .nan, duration: 60) == nil)
    }

    @Test("The position stays within the video")
    func clampsThePosition() throws {
        #expect(try #require(PlaybackProgress(elapsed: 15, duration: 60)).fraction == 0.25)
        #expect(try #require(PlaybackProgress(elapsed: -1, duration: 60)).fraction == 0)
        #expect(try #require(PlaybackProgress(elapsed: 61, duration: 60)).fraction == 1)
    }

    @Test("Times read as minutes and seconds, rounded down")
    func formatsShortVideos() throws {
        let progress = try #require(PlaybackProgress(elapsed: 65.9, duration: 754))
        #expect(progress.elapsedText(locale: english) == "1:05")
        #expect(progress.durationText(locale: english) == "12:34")
    }

    @Test("A video of an hour or more shows hours in both times")
    func formatsLongVideos() throws {
        let progress = try #require(PlaybackProgress(elapsed: 65, duration: 3785))
        #expect(progress.elapsedText(locale: english) == "0:01:05")
        #expect(progress.durationText(locale: english) == "1:03:05")
    }
}
