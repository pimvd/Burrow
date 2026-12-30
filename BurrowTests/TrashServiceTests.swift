import Foundation
import SwiftData
import Testing
@testable import Burrow

@MainActor
@Suite("Trash")
struct TrashServiceTests {
    @Test("Only a draft left alone for a day is purged")
    func purgesOldDraftsOnly() throws {
        let container = ModelContainerFactory.makeContainer(inMemory: true)
        let context = container.mainContext
        let now = Date()
        let fresh = Tile(title: "", category: .music, ownerProfileID: UUID(), lastModified: now)
        let old = Tile(title: "", category: .music, ownerProfileID: UUID(), lastModified: now.addingTimeInterval(-90_000))
        let named = Tile(title: "Songs", category: .music, ownerProfileID: UUID(), lastModified: now.addingTimeInterval(-90_000))
        let expected = Set([fresh.id, named.id])
        [fresh, old, named].forEach(context.insert)
        try context.save()

        TrashService.purgeAbandonedDrafts(in: context, now: now)

        #expect(Set(try context.fetch(FetchDescriptor<Tile>()).map(\.id)) == expected)
    }

    @Test("A tile is stranded only when no profile owns or sees it")
    func stranded() {
        let owner = ChildProfile(name: "Noor")
        let other = ChildProfile(name: "Sam")
        let tile = Tile(title: "Songs", category: .music, ownerProfileID: owner.id)
        #expect(!TrashService.isStranded(tile, profiles: [owner, other]))
        #expect(TrashService.isStranded(tile, profiles: [other]))
        other.setSharedTile(tile.id, visible: true)
        #expect(!TrashService.isStranded(tile, profiles: [other]))
    }

    @Test("Restoring a tile of a deleted profile makes it visible to its new one")
    func restoreToNewOwner() {
        let profile = ChildProfile(name: "Sam")
        let tile = Tile(title: "Songs", category: .music, ownerProfileID: UUID())
        tile.moveToTrash()
        TrashService.restore(tile, newOwner: profile)
        #expect(profile.canSee(tile: tile))
    }
}
