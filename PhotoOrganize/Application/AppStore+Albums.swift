import Photos

extension AppStore {
    func togglePin(_ album: PhotoAlbum) {
        guard allowTaskMutation() else { return }
        let previous = albumShortcuts
        albumShortcuts.toggle(album.id, source: source)
        if !save() { albumShortcuts = previous }
    }

    /// One pass over the selected metadata, never the whole library or PhotoKit.
    func filingCounts(for ids: [String]) async -> [String: Int]? {
        guard source == .demo || permission == .authorized else { return nil }
        let index = photoIndex
        let task = Task.detached(priority: .userInitiated) { () -> [String: Int]? in
            var counts = [String: Int]()
            for id in Set(ids) {
                guard !Task.isCancelled, let albums = index[id]?.albums else { return nil }
                for album in albums { counts[album.id, default: 0] += 1 }
            }
            return counts
        }
        return await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }

    func filingDestinations() async -> [PhotoAlbum] {
        if source == .demo {
            return (albumShortcuts.demoAlbums ?? []) + Array(Set(DemoLibrary.photos.flatMap { $0.albums ?? [] })).sorted { $0.id < $1.id }
        }
        return await library.writableAlbums()
    }

    func addToAlbum(_ album: PhotoAlbum, photoID: String) async throws {
        _ = try await filePhotos([photoID], target: album)
    }

    @discardableResult
    func filePhotos(_ requested: [String], target: PhotoAlbum?, name: String = "") async throws -> AlbumReceipt {
        let ids = Array(Set(requested)).sorted()
        let title = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))
        guard allowTaskMutation(), !filing, !ids.isEmpty, target != nil || !title.isEmpty,
              ids.allSatisfy({ hasPhoto($0) && !isProtected($0) && session?.deletedIDs.contains($0) != true }) else {
            throw PhotoLibraryServiceError.inaccessibleAssets(ids.count)
        }
        let token = sourceGeneration
        filing = true
        defer { filing = false }
        let receipt: AlbumReceipt
        if source == .system {
            receipt = try await library.file(ids, in: target, newName: title)
        } else {
            let album = target ?? PhotoAlbum(id: "demo-" + UUID().uuidString, name: title)
            let newIDs = ids.filter { id in photoIndex[id]?.albums?.contains { $0.id == album.id } != true }
            receipt = AlbumReceipt(album: album, ids: newIDs, source: source)
        }
        guard source == receipt.source, token == sourceGeneration else { throw PhotoLibraryServiceError.cancelled }
        let previous = albumShortcuts
        if target == nil, source == .demo { albumShortcuts.created(receipt.album) }
        for id in receipt.ids { albumShortcuts.used(receipt.album, photoID: id, source: source) }
        if !save() {
            albumShortcuts = previous
            if source == .demo { throw PhotoLibraryServiceError.failed(nil) }
        }
        if source == .demo {
            let changed = Set(receipt.ids)
            photos = photos.map { item in
                var item = item
                if changed.contains(item.id) { item.albums = (item.albums ?? []) + [receipt.album] }
                return item
            }
        } else { scheduleLibraryRefresh() }
        if !receipt.ids.isEmpty { lastFiling = receipt }
        return receipt
    }

    func undoAlbum(_ receipt: AlbumReceipt) async throws {
        guard allowTaskMutation(), !filing, lastFiling?.id == receipt.id, source == receipt.source,
              receipt.ids.allSatisfy({ hasPhoto($0) && !isProtected($0) }) else { throw PhotoLibraryServiceError.failed(nil) }
        filing = true
        defer { filing = false }
        if source == .system {
            try await library.undoFiling(receipt)
            scheduleLibraryRefresh()
        } else {
            let previous = albumShortcuts
            albumShortcuts.removeDemoMembership(receipt)
            guard save() else { albumShortcuts = previous; throw PhotoLibraryServiceError.failed(nil) }
            let changed = Set(receipt.ids)
            photos = photos.map { item in
                var item = item
                if changed.contains(item.id) { item.albums?.removeAll { $0.id == receipt.album.id } }
                return item
            }
        }
        lastFiling = nil
    }
}
