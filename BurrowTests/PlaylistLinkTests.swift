import Foundation
import Testing
@testable import Burrow

@Suite("Playlist links")
struct PlaylistLinkTests {
    private func link(_ string: String) -> PlaylistLink? {
        URL(string: string).flatMap(PlaylistLink.init(url:))
    }

    @Test("A hand-written link reads")
    func handWritten() throws {
        let parsed = try #require(link(
            "burrow://playlist?name=Bedtime&type=music&item=yt:dQw4w9WgXcQ:Twinkle%20Twinkle&item=am:1440833098"
        ))
        #expect(parsed.title == "Bedtime")
        #expect(parsed.category == .music)
        #expect(parsed.items == [
            .init(type: .youtube, identifier: "dQw4w9WgXcQ", title: "Twinkle Twinkle"),
            .init(type: .appleMusic, identifier: "1440833098", title: nil)
        ])
    }

    @Test("A shared link reads back exactly, whatever is in the titles")
    func roundTrip() throws {
        let original = PlaylistLink(
            title: "Rock & Roll = fun + songs?",
            category: .music,
            items: [
                .init(type: .youtube, identifier: "dQw4w9WgXcQ", title: "Part 1: the start & 50% more"),
                .init(type: .appleMusic, identifier: "1440833098", title: "Ünïcødé 🎵")
            ]
        )
        let parsed = try #require(PlaylistLink(url: original.url))
        #expect(parsed == original)
    }

    @Test("Other links are not playlist links")
    func otherLinks() {
        #expect(link("https://playlist?type=music&item=yt:dQw4w9WgXcQ") == nil)
        #expect(link("burrow://settings?type=music&item=yt:dQw4w9WgXcQ") == nil)
        #expect(link("burrow://playlist?item=yt:dQw4w9WgXcQ") == nil)
    }

    @Test("Unreadable items are left out, and a link of only those is refused")
    func badItems() throws {
        let parsed = try #require(link(
            "burrow://playlist?type=music&item=yt:short&item=xx:dQw4w9WgXcQ&item=am:12ab&item=yt:dQw4w9WgXcQ"
        ))
        #expect(parsed.items.map(\.identifier) == ["dQw4w9WgXcQ"])
        #expect(link("burrow://playlist?type=music&item=yt:short") == nil)
    }

    @Test("A video tile does not take Apple Music songs")
    func categoryFilter() throws {
        let parsed = try #require(link(
            "burrow://playlist?type=video&item=am:1440833098&item=yt:dQw4w9WgXcQ"
        ))
        #expect(parsed.items.map(\.type) == [.youtube])
    }

    @Test("A link carries one full playlist at most")
    func cappedLength() throws {
        let items = Array(repeating: "item=yt:dQw4w9WgXcQ", count: PlaylistLink.maximumItems + 10)
        let parsed = try #require(link("burrow://playlist?type=video&" + items.joined(separator: "&")))
        #expect(parsed.items.count == PlaylistLink.maximumItems)
    }

    @Test("Items without a title are named after the playlist")
    func fallbackTitles() throws {
        let parsed = try #require(link("burrow://playlist?name=Car&type=video&item=yt:dQw4w9WgXcQ"))
        #expect(parsed.displayTitle(of: parsed.items[0], at: 0) == "Car 1")
    }

    @Test("A link names its tile's picture")
    func picture() throws {
        let parsed = try #require(link(
            "burrow://playlist?name=nijntje&type=video&icon=hare.fill&color=lavender&item=yt:dQw4w9WgXcQ"
        ))
        #expect(parsed.icon == "hare.fill")
        #expect(parsed.color == "lavender")
        let shared = try #require(PlaylistLink(url: parsed.url))
        #expect(shared == parsed)
    }

    @Test("An icon or colour the app does not offer is ignored")
    func unknownPicture() throws {
        let parsed = try #require(link(
            "burrow://playlist?name=Car&type=video&icon=trash.fill&color=neon&item=yt:dQw4w9WgXcQ"
        ))
        #expect(parsed.icon == nil)
        #expect(parsed.color == nil)
    }

    @Test("A link's image is taken only from YouTube's image servers")
    func officialImage() throws {
        let thumbnail = "https%3A%2F%2Fi.ytimg.com%2Fvi%2FdQw4w9WgXcQ%2Fhq720.jpg"
        let parsed = try #require(link(
            "burrow://playlist?name=Car&type=video&image=\(thumbnail)&item=yt:dQw4w9WgXcQ"
        ))
        #expect(parsed.image?.absoluteString == "https://i.ytimg.com/vi/dQw4w9WgXcQ/hq720.jpg")
        let shared = try #require(PlaylistLink(url: parsed.url))
        #expect(shared == parsed)

        let elsewhere = try #require(link(
            "burrow://playlist?name=Car&type=video&image=https%3A%2F%2Fexample.com%2Fa.jpg&item=yt:dQw4w9WgXcQ"
        ))
        #expect(elsewhere.image == nil)
        let plain = try #require(link(
            "burrow://playlist?name=Car&type=video&image=http%3A%2F%2Fi.ytimg.com%2Fa.jpg&item=yt:dQw4w9WgXcQ"
        ))
        #expect(plain.image == nil)
    }

    // MARK: - Several playlists in one link

    @Test("Several playlists travel in one link and read back exactly")
    func bundleRoundTrip() throws {
        let playlists = [
            PlaylistLink(
                title: "Rock & Roll = fun",
                category: .music,
                items: [.init(type: .youtube, identifier: "dQw4w9WgXcQ", title: "Part 1: 50% & more")],
                icon: "music.note",
                color: "sage",
                image: URL(string: "https://i.ytimg.com/vi/dQw4w9WgXcQ/hq720.jpg")
            ),
            PlaylistLink(
                title: "Car",
                category: .video,
                items: [.init(type: .youtube, identifier: "abcdefghijk", title: nil)]
            )
        ]
        let url = PlaylistLink.url(for: playlists)
        #expect(url.host() == "playlists")
        #expect(PlaylistLink.playlists(from: url) == playlists)
    }

    @Test("The bundle the website writes reads")
    func websiteBundle() throws {
        let url = try #require(URL(string:
            "burrow://playlists?playlist=name%3DBed%2520time%26type%3Dmusic%26item%3Dyt:dQw4w9WgXcQ:Twinkle"
            + "&playlist=name%3DCar%26type%3Dvideo%26item%3Dyt:abcdefghijk"
        ))
        let parsed = try #require(PlaylistLink.playlists(from: url))
        #expect(parsed.map(\.title) == ["Bed time", "Car"])
        #expect(parsed[0].items.first?.title == "Twinkle")
        #expect(parsed[1].category == .video)
    }

    @Test("A playlist in a bundle that cannot be read is left out")
    func bundleBadPlaylist() throws {
        let url = try #require(URL(string:
            "burrow://playlists?playlist=type%3Dmusic%26item%3Dyt:short&playlist=name%3DCar%26type%3Dvideo%26item%3Dyt:abcdefghijk"
        ))
        #expect(PlaylistLink.playlists(from: url)?.map(\.title) == ["Car"])
        let empty = try #require(URL(string: "burrow://playlists?playlist=nonsense"))
        #expect(PlaylistLink.playlists(from: empty) == [])
    }

    @Test("A single link and other links go through the same reader")
    func singleThroughBundleReader() throws {
        let single = try #require(URL(string: "burrow://playlist?name=Car&type=video&item=yt:dQw4w9WgXcQ"))
        #expect(PlaylistLink.playlists(from: single)?.map(\.title) == ["Car"])
        let one = PlaylistLink(title: "Car", category: .video, items: [.init(type: .youtube, identifier: "dQw4w9WgXcQ", title: nil)])
        #expect(PlaylistLink.url(for: [one]) == one.url)
        let otherBurrow = try #require(URL(string: "burrow://settings"))
        #expect(PlaylistLink.playlists(from: otherBurrow) == [])
        let website = try #require(URL(string: "https://example.com"))
        #expect(PlaylistLink.playlists(from: website) == nil)
    }
}
