import Foundation
import Testing
@testable import Burrow

@Suite("YouTube player navigation")
struct YouTubePlayerNavigationTests {
    private let watchPage = URL(string: "https://www.youtube.com/watch?v=LZIsNmr1xSI")
    private let embed = URL(string: "https://www.youtube-nocookie.com/embed/LZIsNmr1xSI")

    @Test("The player's own page and the empty page load")
    func ownPage() {
        for string in [YouTubePlayerNavigation.origin, "https://localhost/", "about:blank"] {
            #expect(
                YouTubePlayerNavigation.isAllowed(URL(string: string), target: .mainFrame, isLink: false),
                "\(string)"
            )
        }
    }

    @Test("The page cannot move anywhere else")
    func elsewhere() {
        for string in [
            "https://www.youtube.com/watch?v=LZIsNmr1xSI", "https://example.com/",
            "https://localhost.example.com/", "youtube://watch?v=LZIsNmr1xSI"
        ] {
            #expect(
                !YouTubePlayerNavigation.isAllowed(URL(string: string), target: .mainFrame, isLink: false),
                "\(string)"
            )
        }
        #expect(!YouTubePlayerNavigation.isAllowed(nil, target: .mainFrame, isLink: false))
    }

    @Test("The embed loads in its frame, but no link in it opens")
    func embedFrame() {
        #expect(YouTubePlayerNavigation.isAllowed(embed, target: .subframe, isLink: false))
        #expect(!YouTubePlayerNavigation.isAllowed(watchPage, target: .subframe, isLink: true))
    }

    @Test("New windows never open")
    func newWindow() {
        #expect(!YouTubePlayerNavigation.isAllowed(watchPage, target: .newWindow, isLink: true))
        #expect(!YouTubePlayerNavigation.isAllowed(watchPage, target: .newWindow, isLink: false))
    }
}
