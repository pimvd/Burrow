import Foundation
import Testing
@testable import Burrow

@Suite("YouTube browser")
struct YouTubeBrowsingTests {
    private func page(_ string: String) -> YouTubePage {
        YouTubePage(url: URL(string: string))
    }

    @Test("A watch page is a video, with its playlist when it has one")
    func video() {
        #expect(page("https://m.youtube.com/watch?v=LZIsNmr1xSI") == .video(id: "LZIsNmr1xSI", playlistID: nil))
        #expect(
            page("https://m.youtube.com/watch?v=LZIsNmr1xSI&list=PLseoveytyjAsCkhzTxoyXLGgW4Gt1YGIH&ra=m")
                == .video(id: "LZIsNmr1xSI", playlistID: "PLseoveytyjAsCkhzTxoyXLGgW4Gt1YGIH")
        )
        #expect(page("https://m.youtube.com/shorts/LZIsNmr1xSI") == .video(id: "LZIsNmr1xSI", playlistID: nil))
    }

    @Test("A playlist page is a playlist; a mix is not")
    func playlist() {
        #expect(
            page("https://m.youtube.com/playlist?list=PLseoveytyjAsCkhzTxoyXLGgW4Gt1YGIH&ra=m")
                == .playlist(id: "PLseoveytyjAsCkhzTxoyXLGgW4Gt1YGIH")
        )
        #expect(page("https://m.youtube.com/watch?v=LZIsNmr1xSI&list=RDLZIsNmr1xSI") == .video(id: "LZIsNmr1xSI", playlistID: nil))
        #expect(page("https://m.youtube.com/playlist?list=RDLZIsNmr1xSI") == .other)
    }

    @Test("Search results, other sites and broken addresses are nothing to add")
    func other() {
        #expect(page("https://m.youtube.com/results?search_query=bumba") == .other)
        #expect(page("https://m.youtube.com/watch?v=short") == .other)
        #expect(page("https://example.com/watch?v=LZIsNmr1xSI") == .other)
        #expect(page("http://m.youtube.com/watch?v=LZIsNmr1xSI") == .other)
        #expect(YouTubePage(url: nil) == .other)
    }

    @Test("The browser stays on YouTube")
    func mayOpen() {
        let allowed = [
            "https://m.youtube.com/", "https://www.youtube.com/watch?v=LZIsNmr1xSI",
            "https://consent.youtube.com/m?continue=x", "https://consent.google.nl/",
            "https://accounts.google.com/ServiceLogin", "https://www.google.com/sorry/index?continue=x",
            "about:blank"
        ]
        let refused = [
            "https://example.com/", "https://apps.apple.com/app/id1", "youtube://watch?v=LZIsNmr1xSI",
            "http://m.youtube.com/", "https://www.google.com/search?q=x", "https://youtube.com.example.com/"
        ]
        for string in allowed {
            #expect(YouTubeBrowsing.mayOpen(URL(string: string)!), "\(string)")
        }
        for string in refused {
            #expect(!YouTubeBrowsing.mayOpen(URL(string: string)!), "\(string)")
        }
    }

    @Test("A search goes to YouTube's own results")
    func search() {
        #expect(YouTubeBrowsing.searchURL(for: "  bumba & co ")?.absoluteString
            == "https://m.youtube.com/results?search_query=bumba%20%26%20co")
        #expect(YouTubeBrowsing.searchURL(for: "K3 + Nijntje")?.absoluteString
            == "https://m.youtube.com/results?search_query=K3%20%2B%20Nijntje")
        #expect(YouTubeBrowsing.searchURL(for: "   ") == nil)
    }

    @Test("Page titles lose YouTube's suffix")
    func titles() {
        #expect(YouTubeBrowsing.cleanTitle("De toverstok - Bumba | Aflevering - YouTube") == "De toverstok - Bumba | Aflevering")
        #expect(YouTubeBrowsing.cleanTitle("YouTube") == nil)
        #expect(YouTubeBrowsing.cleanTitle(nil) == nil)
    }

    @Test("What the playlist script returns is read, and nonsense left out")
    func playlistResult() {
        let videos = YouTubeBrowsing.playlistVideos(
            fromScriptResult: #"[["LZIsNmr1xSI","De toverstok"],["bad","x"],["HYVVwSKjPN0",""]]"#
        )
        #expect(videos.map { $0.id } == ["LZIsNmr1xSI", "HYVVwSKjPN0"])
        #expect(videos.map { $0.title } == ["De toverstok", nil])
        #expect(YouTubeBrowsing.playlistVideos(fromScriptResult: nil).isEmpty)
        #expect(YouTubeBrowsing.playlistVideos(fromScriptResult: "not json").isEmpty)
    }

    @Test("The playlist script names the playlist safely")
    func playlistScript() {
        let script = YouTubeBrowsing.playlistScript(for: "PLseoveytyjAsCkhzTxoyXLGgW4Gt1YGIH")
        #expect(script.contains(#"["PLseoveytyjAsCkhzTxoyXLGgW4Gt1YGIH"][0]"#))
    }
}
