import SwiftData
import SwiftUI

/// Deleted tiles, recoverable for 14 days. After that they are removed for good
/// together with their statistics and their media files.
struct TrashView: View {
    @Environment(\.modelContext) private var modelContext

    @Query(sort: \Tile.trashedAt, order: .reverse) private var allTiles: [Tile]

    @Query(sort: \ChildProfile.sortOrder) private var profiles: [ChildProfile]

    @State private var isConfirmingEmpty = false

    private var trashedTiles: [Tile] {
        allTiles.filter(\.isTrashed)
    }

    /// The trash, plus tiles that were restored after their profile was deleted
    /// and have been in no list since. They never expire, and emptying the trash
    /// leaves them alone.
    private var listedTiles: [Tile] {
        trashedTiles + allTiles.filter { !$0.isTrashed && TrashService.isStranded($0, profiles: profiles) }
    }

    var body: some View {
        List {
            ForEach(listedTiles) { tile in
                HStack(spacing: 12) {
                    TileImageView(
                        tileID: tile.id,
                        imageData: tile.imageData,
                        category: tile.category,
                        tint: .accentColor
                    )
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .saturation(0.2)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(tile.title)
                            .font(.headline)

                        Group {
                            if tile.isTrashed {
                                Text(
                                    "\(TrashService.daysRemaining(for: tile)) days left",
                                    comment: "Trash retention countdown"
                                )
                            } else {
                                Text("Its profile was deleted", comment: "Tile without a profile, listed in the trash")
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 0)

                    restoreControl(for: tile)
                        .buttonStyle(.bordered)
                }
                .padding(.vertical, 2)
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        deleteForGood(tile)
                    } label: {
                        Label(
                            String(localized: "Delete now", comment: "Permanently delete a tile"),
                            systemImage: "trash"
                        )
                    }
                }
            }
        }
        .navigationTitle(Text("Trash", comment: "Trash title"))
        .toolbar {
            if !trashedTiles.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .destructive) {
                        isConfirmingEmpty = true
                    } label: {
                        Text("Empty", comment: "Empty the trash")
                    }
                }
            }
        }
        .overlay {
            if listedTiles.isEmpty {
                ContentUnavailableView {
                    Label(
                        String(localized: "The trash is empty", comment: "Empty trash"),
                        systemImage: "trash"
                    )
                } description: {
                    Text(
                        "Deleted tiles stay here for 14 days, together with their statistics.",
                        comment: "Empty trash description"
                    )
                }
            }
        }
        .confirmationDialog(
            Text("Empty the trash?", comment: "Empty trash confirmation"),
            isPresented: $isConfirmingEmpty,
            titleVisibility: .visible
        ) {
            Button(role: .destructive) {
                emptyTrash()
            } label: {
                Text("Delete everything", comment: "Confirm emptying the trash")
            }
            Button(role: .cancel) {
                isConfirmingEmpty = false
            } label: {
                Text("Cancel", comment: "Cancel emptying the trash")
            }
        } message: {
            Text(
                "The tiles, their files and their statistics are removed for good.",
                comment: "Empty trash explanation"
            )
        }
        .task {
            TrashService.purgeExpiredTiles(in: modelContext)
        }
    }

    /// A tile whose profile is gone needs a new one, or it would come back
    /// somewhere nobody can see it.
    @ViewBuilder
    private func restoreControl(for tile: Tile) -> some View {
        if profiles.contains(where: { $0.id == tile.ownerProfileID }) {
            Button {
                restore(tile)
            } label: {
                Text("Restore", comment: "Restore a tile from the trash")
            }
        } else {
            Menu {
                ForEach(profiles) { profile in
                    Button {
                        restore(tile, newOwner: profile)
                    } label: {
                        Text(verbatim: profile.name)
                    }
                }
            } label: {
                Text("Restore", comment: "Restore a tile from the trash")
            }
            .disabled(profiles.isEmpty)
        }
    }

    private func restore(_ tile: Tile, newOwner: ChildProfile? = nil) {
        TrashService.restore(tile, newOwner: newOwner)
        ModelSaver.save(modelContext, describing: "restoring a tile")
    }

    private func deleteForGood(_ tile: Tile) {
        TrashService.permanentlyDelete(tile, in: modelContext)
        ModelSaver.save(modelContext, describing: "deleting a tile for good")
    }

    private func emptyTrash() {
        for tile in trashedTiles {
            TrashService.permanentlyDelete(tile, in: modelContext)
        }
        ModelSaver.save(modelContext, describing: "emptying the trash")
        isConfirmingEmpty = false
    }
}
