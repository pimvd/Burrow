import Observation
import SwiftUI
import WebKit

/// One video the parent picked in the YouTube browser.
struct YouTubePick: Identifiable, Hashable {
    enum Status: Hashable {
        /// Asking YouTube whether it may play inside Burrow.
        case checking
        case playable
    }

    /// The video ID.
    let id: String
    var title: String
    var status: Status
}

/// YouTube's own mobile site inside the parent area, with a bar underneath
/// that adds whatever video or playlist is open to a selection. The parent
/// searches with YouTube's search; Burrow only reads the address of the page,
/// so there is no API key and no daily limit.
///
/// It lives behind the parental gate like everything else in the parent area,
/// and it cannot leave YouTube: links to any other site do nothing.
struct YouTubeBrowserView: View {
    /// How many more items the tile takes.
    let remainingSlots: Int
    /// Called with the playable picks when the parent taps Add.
    let onAdd: ([YouTubePick]) -> Void

    @State private var model = YouTubeBrowserModel()
    @State private var searchTerm = ""
    @State private var picks: [YouTubePick] = []
    @State private var isShowingSelection = false
    @State private var isReadingPlaylist = false
    /// A short note in the bar: why something was not added.
    @State private var notice: String?

    private var freeSlots: Int { max(0, remainingSlots - picks.count) }

    var body: some View {
        VStack(spacing: 0) {
            YouTubeBrowserWebView(model: model)
                .overlay(alignment: .topTrailing) {
                    if model.isLoading {
                        ProgressView()
                            .padding(12)
                    }
                }
            bar
        }
        .navigationTitle(Text("Search YouTube", comment: "YouTube browser title"))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(
            text: $searchTerm,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: Text("Search YouTube", comment: "YouTube browser search field")
        )
        .onSubmit(of: .search) {
            if let url = YouTubeBrowsing.searchURL(for: searchTerm) {
                model.load(url)
            }
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    onAdd(picks.filter { $0.status == .playable })
                } label: {
                    Text("Add (\(picks.count))", comment: "YouTube browser: add the selected videos")
                }
                .disabled(picks.isEmpty || picks.contains { $0.status == .checking })
            }
        }
        .sheet(isPresented: $isShowingSelection) {
            NavigationStack {
                selectionList
            }
            .presentationDetents([.medium, .large])
        }
        .onChange(of: model.page) { _, _ in
            notice = nil
        }
    }

    // MARK: - The bar

    private var bar: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch model.page {
            case .video(let id, let playlistID):
                videoActions(id: id, playlistID: playlistID)
            case .playlist(let id):
                playlistActions(id: id)
            case .other:
                Text(
                    "Open a video or a playlist to add it.",
                    comment: "YouTube browser hint"
                )
                .font(.callout)
                .foregroundStyle(.secondary)
            }

            if let notice {
                Label(notice, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }

            HStack {
                Button {
                    isShowingSelection = true
                } label: {
                    Label(
                        String(localized: "Selected: \(picks.count)", comment: "YouTube browser: selection button"),
                        systemImage: "checklist"
                    )
                }
                .disabled(picks.isEmpty)
                Spacer()
                Text(
                    "Room for \(freeSlots) more",
                    comment: "YouTube browser: how many more videos the tile takes"
                )
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.bar)
    }

    @ViewBuilder
    private func videoActions(id: String, playlistID: String?) -> some View {
        let isPicked = picks.contains { $0.id == id }
        HStack(spacing: 12) {
            Text(model.pageTitle ?? "")
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
            Spacer(minLength: 0)
            Button {
                if isPicked {
                    picks.removeAll { $0.id == id }
                } else {
                    pick([(id, model.pageTitle)])
                }
            } label: {
                Label(
                    isPicked
                        ? String(localized: "Selected", comment: "YouTube browser: this video is in the selection")
                        : String(localized: "Select", comment: "YouTube browser: add this video to the selection"),
                    systemImage: isPicked ? "checkmark.circle.fill" : "plus.circle"
                )
            }
            .buttonStyle(.borderedProminent)
            .disabled(!isPicked && freeSlots == 0)
        }
        if let playlistID {
            Button {
                model.load(YouTubeBrowsing.playlistURL(for: playlistID))
            } label: {
                Label(
                    String(localized: "Show the whole playlist", comment: "YouTube browser: open the playlist this video is part of"),
                    systemImage: "list.bullet"
                )
            }
            .font(.callout)
        }
    }

    @ViewBuilder
    private func playlistActions(id: String) -> some View {
        HStack(spacing: 12) {
            Text(model.pageTitle ?? "")
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
            Spacer(minLength: 0)
            Button {
                Task { await pickPlaylist(id) }
            } label: {
                if isReadingPlaylist {
                    ProgressView()
                } else {
                    Label(
                        String(localized: "Select all", comment: "YouTube browser: add every video of this playlist"),
                        systemImage: "plus.circle"
                    )
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(isReadingPlaylist || freeSlots == 0)
        }
    }

    // MARK: - The selection

    private var selectionList: some View {
        List {
            ForEach(picks) { pick in
                HStack(spacing: 12) {
                    AsyncImage(url: URL(string: "https://i.ytimg.com/vi/\(pick.id)/mqdefault.jpg")) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Color(.secondarySystemBackground)
                    }
                    .frame(width: 64, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .accessibilityHidden(true)

                    Text(pick.title)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    if pick.status == .checking {
                        ProgressView()
                    }
                }
            }
            .onDelete { offsets in
                picks.remove(atOffsets: offsets)
            }
            .onMove { source, destination in
                picks.move(fromOffsets: source, toOffset: destination)
            }
        }
        .navigationTitle(Text("Selected: \(picks.count)", comment: "YouTube browser: selection button"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                EditButton()
            }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    isShowingSelection = false
                } label: {
                    Text("Done", comment: "Dismiss the selection list")
                }
            }
        }
    }

    // MARK: - Picking

    /// Adds videos to the selection, as many as the tile has room for, and
    /// asks YouTube about each: its proper title, and whether its owner lets
    /// other apps play it. The ones that may not be played are taken out again.
    private func pick(_ videos: [(id: String, title: String?)]) {
        let new = videos
            .filter { video in !picks.contains { $0.id == video.id } }
            .prefix(freeSlots)
        let fallback = String(localized: "YouTube video", comment: "Title of a picked video whose title is unknown")
        picks += new.map { YouTubePick(id: $0.id, title: $0.title ?? fallback, status: .checking) }

        let ids = new.map(\.id)
        Task {
            var refused = 0
            await withTaskGroup(of: (String, YouTubeOEmbed.Answer).self) { group in
                for id in ids {
                    group.addTask { (id, await YouTubeOEmbed.check(id)) }
                }
                for await (id, answer) in group {
                    guard let index = picks.firstIndex(where: { $0.id == id }) else { continue }
                    switch answer {
                    case .playable(let title):
                        if let title { picks[index].title = title }
                        picks[index].status = .playable
                    case .unknown:
                        picks[index].status = .playable
                    case .notEmbeddable, .unavailable:
                        picks.remove(at: index)
                        refused += 1
                    }
                }
            }
            if refused > 0 {
                notice = String(
                    localized: "\(refused) could not be added: YouTube does not let other apps play them.",
                    comment: "YouTube browser: videos left out because they may not be embedded"
                )
            }
        }
    }

    private func pickPlaylist(_ id: String) async {
        isReadingPlaylist = true
        defer { isReadingPlaylist = false }
        let videos = await model.playlistVideos(id)
        if videos.isEmpty {
            notice = String(
                localized: "No videos found on this page yet. Scroll through the playlist and try again.",
                comment: "YouTube browser: playlist could not be read"
            )
            return
        }
        let room = freeSlots
        pick(videos)
        if videos.count > room {
            notice = String(
                localized: "The tile has room for \(room) more; the rest of the playlist was left out.",
                comment: "YouTube browser: playlist larger than the room left"
            )
        }
    }
}

// MARK: - The web view

/// Keeps track of the page the browser shows.
@MainActor
@Observable
final class YouTubeBrowserModel {
    private(set) var page: YouTubePage = .other
    private(set) var pageTitle: String?
    private(set) var isLoading = false

    @ObservationIgnored fileprivate weak var webView: WKWebView?

    /// The browser keeps its own cookies, apart from the child's player
    /// (which keeps none at all), so a consent choice or a sign-in on YouTube
    /// never reaches what the child sees.
    fileprivate static let dataStoreID = UUID(uuidString: "6C1F7A52-2E64-4B8E-9C2B-0B5D4E1A7F31")!

    func load(_ url: URL) {
        webView?.load(URLRequest(url: url))
    }

    fileprivate func update(from webView: WKWebView) {
        let newPage = YouTubePage(url: webView.url)
        if newPage != page { page = newPage }
        pageTitle = YouTubeBrowsing.cleanTitle(webView.title)
        isLoading = webView.isLoading
    }

    func playlistVideos(_ id: String) async -> [(id: String, title: String?)] {
        guard let webView else { return [] }
        let result = try? await webView.evaluateJavaScript(YouTubeBrowsing.playlistScript(for: id))
        return YouTubeBrowsing.playlistVideos(fromScriptResult: result)
    }
}

private struct YouTubeBrowserWebView: UIViewRepresentable {
    let model: YouTubeBrowserModel

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = WKWebsiteDataStore(forIdentifier: YouTubeBrowserModel.dataStoreID)
        configuration.allowsInlineMediaPlayback = true
        // Nothing starts playing, or making noise, on its own.
        configuration.mediaTypesRequiringUserActionForPlayback = .all

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        context.coordinator.observe(webView)
        model.webView = webView
        webView.load(URLRequest(url: YouTubeBrowsing.home))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        coordinator.observations = []
        webView.stopLoading()
        // An empty page stops whatever was playing.
        webView.loadHTMLString("", baseURL: nil)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let model: YouTubeBrowserModel
        var observations: [NSKeyValueObservation] = []

        init(model: YouTubeBrowserModel) {
            self.model = model
        }

        /// YouTube is a single-page site: moving to a video changes the
        /// address without a new navigation, so the address itself is watched.
        func observe(_ webView: WKWebView) {
            let changed: (WKWebView) -> Void = { [weak self] webView in
                Task { @MainActor in self?.model.update(from: webView) }
            }
            observations = [
                webView.observe(\.url, options: [.initial, .new]) { webView, _ in changed(webView) },
                webView.observe(\.title, options: [.new]) { webView, _ in changed(webView) },
                webView.observe(\.isLoading, options: [.new]) { webView, _ in changed(webView) }
            ]
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction
        ) async -> WKNavigationActionPolicy {
            // Frames inside a YouTube page (its player, its consent dialog)
            // are YouTube's business; only where the page itself goes is
            // checked.
            guard navigationAction.targetFrame?.isMainFrame ?? true,
                  let url = navigationAction.request.url else {
                return .allow
            }
            return YouTubeBrowsing.mayOpen(url) ? .allow : .cancel
        }

        /// A link that wants a new window opens in this one, if it may open at all.
        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if let url = navigationAction.request.url, YouTubeBrowsing.mayOpen(url) {
                webView.load(navigationAction.request)
            }
            return nil
        }
    }
}
