import SwiftData
import SwiftUI

/// What a parent sees after opening a playlist link and passing the gate: the
/// playlists the link carries, the profiles they should go to, and one button
/// that turns them into tiles. Nothing is added until that button is pressed.
///
/// A link usually carries one playlist, shown in full. A link from the
/// website's "Add selected" carries several: they are listed, each with a
/// switch, all on, and become one tile each.
///
/// With more than one profile chosen, a tile belongs to the first and is
/// shared with the others, the same as sharing it from a profile's settings:
/// one playlist to keep up to date, seen by every child it was added for.
struct PlaylistLinkImportView: View {
    /// Empty when the link could not be read.
    let links: [PlaylistLink]

    @Environment(\.modelContext) private var modelContext
    @Environment(StoreManager.self) private var store

    @Query(sort: \ChildProfile.sortOrder) private var profiles: [ChildProfile]
    @Query private var tiles: [Tile]

    /// `nil` until the parent changes it: then the first profile is chosen.
    @State private var chosenProfileIDs: Set<UUID>?
    /// The playlists switched on, by position. `nil` until the parent changes
    /// it: then all of them.
    @State private var chosenLinkIndices: Set<Int>?
    /// The playlists that became tiles, by position, once added.
    @State private var addedLinkIndices: Set<Int>?
    @State private var addedForProfileNames: String?
    @State private var limitMessage: String?
    @State private var errorMessage: String?

    /// Each tile's picture, by position: the link's own image once it is
    /// downloaded, until then drawn from the icon and colour the link names.
    @State private var artworks: [Int: Data] = [:]

    private var selectedProfileIDs: Set<UUID> {
        chosenProfileIDs ?? Set(profiles.prefix(1).map(\.id))
    }

    /// The chosen profiles, in the order the parent sees them.
    private var selectedProfiles: [ChildProfile] {
        profiles.filter { selectedProfileIDs.contains($0.id) }
    }

    private var selectedLinkIndices: [Int] {
        links.indices.filter { (chosenLinkIndices ?? Set(links.indices)).contains($0) }
    }

    private var isAdded: Bool { addedLinkIndices != nil }

    /// How many of a link's items fit in one playlist right now. The rest is
    /// left out, and the footer says so.
    private func itemsThatFit(_ link: PlaylistLink) -> Int {
        min(link.items.count, ProGate.Limit.mediaItemsPerTile.maximum(hasFullAccess: store.hasFullAccess))
    }

    var body: some View {
        Group {
            if links.isEmpty {
                ContentUnavailableView {
                    Label(
                        String(localized: "This link cannot be read", comment: "Playlist link unreadable"),
                        systemImage: "link.badge.plus"
                    )
                } description: {
                    Text(
                        "It may have been cut off when it was copied. Ask for the link again.",
                        comment: "Playlist link unreadable description"
                    )
                }
            } else {
                form
            }
        }
        .navigationTitle(
            links.count > 1
                ? Text("Add playlists", comment: "Playlist link import title, several playlists")
                : Text("Add a playlist", comment: "Playlist link import title")
        )
        .task {
            await loadArtwork()
        }
        .navigationBarTitleDisplayMode(.inline)
        .proLimitPrompt($limitMessage)
        .alert(
            Text("Something went wrong", comment: "Generic error alert title"),
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button(role: .cancel) {
                errorMessage = nil
            } label: {
                Text("OK", comment: "Alert dismiss")
            }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var form: some View {
        Form {
            if links.count == 1, let link = links.first {
                details(of: link)
            } else {
                choices
            }
            profilesSection
        }
    }

    // MARK: - One playlist

    @ViewBuilder
    private func details(of link: PlaylistLink) -> some View {
        Section {
            if let artwork = artworks[0], let image = UIImage(data: artwork) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 96, height: 96)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
            }
            LabeledContent {
                Text(link.title)
            } label: {
                Text("Title", comment: "Tile editor section")
            }
            LabeledContent {
                Label(link.category.localizedTitle, systemImage: link.category.symbolName)
            } label: {
                Text("Type", comment: "Tile category row")
            }
        }

        Section {
            let fit = itemsThatFit(link)
            ForEach(Array(link.items.enumerated()), id: \.offset) { index, item in
                Label(link.displayTitle(of: item, at: index), systemImage: item.type.symbolName)
                    .foregroundStyle(index < fit ? .primary : .tertiary)
            }
        } header: {
            Text("Playlist", comment: "Tile editor section")
        } footer: {
            if itemsThatFit(link) < link.items.count {
                Text(ProGate.limitMessage(for: .mediaItemsPerTile, hasFullAccess: store.hasFullAccess))
            }
        }
    }

    // MARK: - Several playlists

    private var choices: some View {
        Section {
            ForEach(Array(links.enumerated()), id: \.offset) { index, link in
                if let addedLinkIndices {
                    HStack {
                        summary(of: link, at: index)
                        Spacer()
                        if addedLinkIndices.contains(index) {
                            Image(systemName: "checkmark.circle")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .opacity(addedLinkIndices.contains(index) ? 1 : 0.5)
                } else {
                    Toggle(isOn: Binding(
                        get: { selectedLinkIndices.contains(index) },
                        set: { isOn in
                            var indices = Set(selectedLinkIndices)
                            if isOn { indices.insert(index) } else { indices.remove(index) }
                            chosenLinkIndices = indices
                        }
                    )) {
                        summary(of: link, at: index)
                    }
                }
            }
        } header: {
            Text("Playlists", comment: "Playlist link import section, several playlists")
        } footer: {
            if selectedLinkIndices.contains(where: { itemsThatFit(links[$0]) < links[$0].items.count }) {
                Text(ProGate.limitMessage(for: .mediaItemsPerTile, hasFullAccess: store.hasFullAccess))
            }
        }
    }

    private func summary(of link: PlaylistLink, at index: Int) -> some View {
        HStack(spacing: 12) {
            Group {
                if let artwork = artworks[index], let image = UIImage(data: artwork) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Color.secondary.opacity(0.2)
                }
            }
            .frame(width: 44, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(link.title)
                Label {
                    Text(verbatim: "\(link.category.localizedTitle) · \(link.items.count)")
                } icon: {
                    Image(systemName: link.category.symbolName)
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Profiles

    private var profilesSection: some View {
        Group {
            if profiles.isEmpty {
                Section {
                    Text(
                        "Create a profile first, then you can add tiles for it.",
                        comment: "Empty tile list description"
                    )
                    .foregroundStyle(.secondary)
                }
            } else {
                Section {
                    if profiles.count > 1 {
                        ForEach(profiles) { profile in
                            Toggle(isOn: Binding(
                                get: { selectedProfileIDs.contains(profile.id) },
                                set: { isOn in
                                    var ids = selectedProfileIDs
                                    if isOn { ids.insert(profile.id) } else { ids.remove(profile.id) }
                                    chosenProfileIDs = ids
                                }
                            )) {
                                Text(profile.name)
                            }
                            .disabled(isAdded)
                        }
                    }

                    if let addedForProfileNames {
                        Label {
                            Text("Added for \(addedForProfileNames).", comment: "Playlist link added")
                        } icon: {
                            Image(systemName: "checkmark.circle")
                        }
                        .foregroundStyle(.secondary)
                    } else {
                        Button {
                            add()
                        } label: {
                            Label(
                                links.count > 1
                                    ? String(localized: "Add tiles", comment: "Playlist link import button, several playlists")
                                    : String(localized: "Add tile", comment: "Playlist link import button"),
                                systemImage: "plus.circle"
                            )
                        }
                        .disabled(selectedProfiles.isEmpty || selectedLinkIndices.isEmpty)
                    }
                } header: {
                    if profiles.count > 1 {
                        Text("Profiles", comment: "Profile list title")
                    }
                } footer: {
                    if selectedLinkIndices.contains(where: { links[$0].items.contains { $0.type == .youtube } }) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(YouTubeSupportNotice.full)
                            Text(YouTubeSupportNotice.screenTime)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Actions

    /// Draws every tile's fallback picture at once, then downloads the links'
    /// own images side by side, each replacing its fallback as it arrives.
    private func loadArtwork() async {
        for (index, link) in links.enumerated() where artworks[index] == nil {
            artworks[index] = TileArtwork.render(linkIcon: link.icon, color: link.color)
        }
        await withTaskGroup(of: (Int, Data?).self) { group in
            for (index, link) in links.enumerated() {
                guard let image = link.image else { continue }
                group.addTask { (index, await TileArtwork.download(image)) }
            }
            for await (index, data) in group {
                if let data { artworks[index] = data }
            }
        }
    }

    private func add() {
        let chosen = selectedProfiles
        guard let owner = chosen.first else { return }
        let chosenLinks = selectedLinkIndices
        guard !chosenLinks.isEmpty else { return }

        let ownedTiles = tiles.filter { $0.ownerProfileID == owner.id && !$0.isTrashed }
        let room = ProGate.remaining(
            .tilesPerProfile,
            currentCount: ownedTiles.count,
            hasFullAccess: store.hasFullAccess
        ) ?? chosenLinks.count
        guard room > 0 else {
            limitMessage = ProGate.limitMessage(for: .tilesPerProfile, hasFullAccess: store.hasFullAccess)
            return
        }

        let adding = Array(chosenLinks.prefix(room))
        var sortOrder = (ownedTiles.map(\.sortOrder).max() ?? -1) + 1
        for index in adding {
            let link = links[index]
            let tile = Tile(
                title: link.title,
                imageData: artworks[index] ?? TileArtwork.render(linkIcon: link.icon, color: link.color) ?? Data(),
                category: link.category,
                ownerProfileID: owner.id
            )
            tile.sortOrder = sortOrder
            sortOrder += 1
            modelContext.insert(tile)

            for (position, entry) in link.items.prefix(itemsThatFit(link)).enumerated() {
                let item = MediaItem(
                    type: entry.type,
                    title: link.displayTitle(of: entry, at: position),
                    youtubeVideoID: entry.type == .youtube ? entry.identifier : nil,
                    appleMusicItemID: entry.type == .appleMusic ? entry.identifier : nil
                )
                modelContext.insert(item)
                tile.append(item)
            }

            // The other children see the same tile, shared with them.
            for profile in chosen.dropFirst() {
                profile.setSharedTile(tile.id, visible: true)
            }
        }

        if let error = ModelSaver.save(modelContext, describing: "adding tiles from a link") {
            errorMessage = error.localizedDescription
            return
        }
        addedLinkIndices = Set(adding)
        addedForProfileNames = chosen.map(\.name).formatted(.list(type: .and))

        // The free version ran out of tiles part way: the ones that fit are
        // in, the list shows which, and the parent is told why the rest is not.
        if adding.count < chosenLinks.count {
            limitMessage = ProGate.limitMessage(for: .tilesPerProfile, hasFullAccess: store.hasFullAccess)
        }
    }
}
