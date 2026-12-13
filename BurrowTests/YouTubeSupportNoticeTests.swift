import Testing
@testable import Burrow

@Suite("YouTube Screen Time advice")
struct YouTubeSupportNoticeTests {
    @Test("Every message names every website the player needs")
    func namesEveryWebsite() {
        for message in [
            YouTubeSupportNotice.screenTime,
            YouTubeSupportNotice.unreachable,
            YouTubeSupportNotice.didNotStart,
        ] {
            for website in YouTubeSupportNotice.requiredWebsites {
                #expect(message.contains(website), "\(website) missing from: \(message)")
            }
        }
    }

    @Test("The player's own hosts are on the list")
    func coversThePlayer() {
        // The embed loads its script from youtube.com and plays from
        // youtube-nocookie.com; without either it never appears.
        #expect(YouTubeSupportNotice.requiredWebsites.contains("youtube.com"))
        #expect(YouTubeSupportNotice.requiredWebsites.contains("youtube-nocookie.com"))
    }
}
