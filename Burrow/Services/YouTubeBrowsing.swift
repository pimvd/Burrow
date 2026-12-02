import Foundation

/// What the parent is looking at in the YouTube browser, read from the page's
/// address alone. Burrow never searches YouTube itself: the parent uses
/// YouTube's own mobile site, and Burrow only notices which video or playlist
/// is open, so there is no API key, no quota and no server involved.
enum YouTubePage: Equatable, Sendable {
    /// A single video. `playlistID` is set when it is being played as part of
    /// a playlist.
    case video(id: String, playlistID: String?)
    /// A playlist's own page, listing its videos.
    case playlist(id: String)
    /// Anything else: the home page, search results, a channel.
    case other

    init(url: URL?) {
        guard let url,
              YouTubeBrowsing.isYouTube(url),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            self = .other
            return
        }
        let query = components.queryItems ?? []
        let playlistID = query.first(where: { $0.name == "list" })?.value
            .flatMap { YouTubeBrowsing.isValidPlaylistID($0) ? $0 : nil }
        let path = components.path.lowercased()

        if path == "/watch", let id = query.first(where: { $0.name == "v" })?.value,
           YouTubeLink.isValidIdentifier(id) {
            self = .video(id: id, playlistID: playlistID)
        } else if path.hasPrefix("/shorts/"), let id = YouTubeLink.videoID(from: url.absoluteString) {
            self = .video(id: id, playlistID: nil)
        } else if path == "/playlist", let playlistID {
            self = .playlist(id: playlistID)
        } else {
            self = .other
        }
    }
}

enum YouTubeBrowsing {
    /// Where the browser starts.
    static let home = URL(string: "https://m.youtube.com/")!

    /// YouTube's own search results for a term.
    static func searchURL(for term: String) -> URL? {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        // Escaped by hand: `URLComponents` would leave a `&` or `+` in the
        // term as it is, and YouTube would read the term as ending there.
        guard let term = trimmed.addingPercentEncoding(withAllowedCharacters: unescaped) else { return nil }
        return URL(string: "https://m.youtube.com/results?search_query=\(term)")
    }

    private static let unescaped = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    static func playlistURL(for id: String) -> URL {
        var components = URLComponents(string: "https://m.youtube.com/playlist")!
        components.queryItems = [URLQueryItem(name: "list", value: id)]
        return components.url!
    }

    static func isYouTube(_ url: URL) -> Bool {
        guard url.scheme == "https", let host = url.host()?.lowercased() else { return false }
        return host == "youtube.com" || host.hasSuffix(".youtube.com")
    }

    /// The pages the browser may open. YouTube itself, and the Google pages
    /// YouTube sends people through: consent (for European visitors first of
    /// all), signing in, and the check for unusual traffic.
    /// Everything else, such as an advertiser's site or the App Store, stays
    /// closed: this is a place to find videos, not a way out of the app.
    static func mayOpen(_ url: URL) -> Bool {
        if url.scheme == "about" { return true }
        guard url.scheme == "https", let host = url.host()?.lowercased() else { return false }
        if isYouTube(url) { return true }
        // Google's "unusual traffic" check, which YouTube sometimes asks for
        // before it shows a page.
        if host == "www.google.com" && url.path().hasPrefix("/sorry") { return true }
        return ["consent.google.com", "accounts.google.com"].contains(host)
            || host.hasPrefix("consent.google.")
    }

    /// Playlist IDs are longer than video IDs, from the same alphabet. The
    /// "mixes" YouTube makes up on the fly (`RD…`) change every time and have
    /// no page of their own, so they do not count.
    static func isValidPlaylistID(_ candidate: String) -> Bool {
        guard (12...64).contains(candidate.count), !candidate.hasPrefix("RD") else { return false }
        return candidate.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }

    /// A page title without YouTube's " - YouTube" suffix.
    static func cleanTitle(_ title: String?) -> String? {
        guard var title = title?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        for suffix in [" - YouTube", " – YouTube"] where title.hasSuffix(suffix) {
            title = String(title.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces)
        }
        guard !title.isEmpty, title != "YouTube" else { return nil }
        return String(title.prefix(100))
    }

    /// Reads the videos of the playlist page that is open. Only links that
    /// carry this playlist's ID count, so the suggestions YouTube shows around
    /// a playlist stay out. Returns a JSON array of `[id, title]` pairs.
    static func playlistScript(for playlistID: String) -> String {
        """
        (function () {
          var order = [], best = {};
          document.querySelectorAll('a[href*="watch?v="]').forEach(function (a) {
            var url;
            try { url = new URL(a.href, location.href); } catch (e) { return; }
            if (url.searchParams.get('list') !== \(javaScriptString(playlistID))) { return; }
            var id = url.searchParams.get('v');
            if (!id) { return; }
            if (!(id in best)) { order.push(id); best[id] = ''; }
            // Several links point at each video: its picture, its duration,
            // "Play all". The longest text that is not a duration is its title.
            var heading = a.querySelector('h3, h4, [class*="headline"], [class*="title"]');
            [a.getAttribute('title'), heading && heading.textContent, a.textContent].forEach(function (text) {
              text = (text || '').replace(/\\s+/g, ' ').trim();
              if (/^[0-9:.]+$/.test(text)) { return; }
              if (text.length > best[id].length) { best[id] = text; }
            });
          });
          return JSON.stringify(order.map(function (id) { return [id, best[id]]; }));
        })();
        """
    }

    /// Reads what `playlistScript` returned. Anything that is not a valid
    /// video ID is left out.
    static func playlistVideos(fromScriptResult result: Any?) -> [(id: String, title: String?)] {
        guard let json = (result as? String)?.data(using: .utf8),
              let pairs = try? JSONSerialization.jsonObject(with: json) as? [[String]] else {
            return []
        }
        return pairs.compactMap { pair in
            guard let id = pair.first, YouTubeLink.isValidIdentifier(id) else { return nil }
            let title = pair.count > 1 ? pair[1].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            // An accessibility label often reads "<title> 3 minutes, 12 seconds";
            // that is still a fine title for the parent to tidy up.
            return (id, title.isEmpty ? nil : String(title.prefix(100)))
        }
    }

    private static func javaScriptString(_ value: String) -> String {
        let data = try? JSONSerialization.data(withJSONObject: [value])
        let array = data.flatMap { String(data: $0, encoding: .utf8) } ?? "[\"\"]"
        return "\(array)[0]"
    }
}

/// Asks YouTube's public oEmbed endpoint about a video: its title, and whether
/// it may be played inside another app, which is the only way Burrow plays it.
/// The endpoint needs no key and has no quota.
enum YouTubeOEmbed {
    enum Answer: Equatable, Sendable {
        case playable(title: String?)
        /// The owner does not allow the video to be embedded.
        case notEmbeddable
        /// Removed, private, or never existed.
        case unavailable
        /// No answer (offline, a time-out): Burrow lets the parent add it.
        case unknown
    }

    static func check(_ videoID: String) async -> Answer {
        var components = URLComponents(string: "https://www.youtube.com/oembed")!
        components.queryItems = [
            URLQueryItem(name: "url", value: "https://www.youtube.com/watch?v=\(videoID)"),
            URLQueryItem(name: "format", value: "json")
        ]
        let request = URLRequest(url: components.url!, timeoutInterval: 10)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode else {
            return .unknown
        }
        switch status {
        case 200:
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            let title = (object?["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return .playable(title: title.flatMap { $0.isEmpty ? nil : String($0.prefix(100)) })
        case 401, 403:
            return .notEmbeddable
        case 400, 404:
            return .unavailable
        default:
            return .unknown
        }
    }
}
