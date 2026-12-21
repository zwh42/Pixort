import UIKit

extension AppStore {
    @discardableResult func markPerson(_ raw: String?, photo: PhotoItem, bounds: CGRect?, replacing: UUID? = nil) -> Bool {
        guard allowTaskMutation(), let current = photoIndex[photo.id], !isProtected(photo.id),
              current.modifiedAt == photo.modifiedAt, !current.isVideo else { return false }
        var marks = origins.marks(for: photo.id, source: source)
        if let replacing { marks.removeAll { $0.id == replacing } }
        if let raw {
            let name = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(50))
            guard !name.isEmpty else { return false }
            if let bounds { marks.removeAll { $0.modifiedAt == current.modifiedAt && $0.matches(bounds) } }
            marks.removeAll { $0.name == name }
            marks.append(PersonMark(name: name, bounds: bounds, modifiedAt: current.modifiedAt))
        }
        let previous = origins
        updatingSourceTagsOnly = true
        defer { updatingSourceTagsOnly = false }
        origins.setMarks(marks, id: photo.id, source: source)
        guard save() else { origins = previous; return false }
        return true
    }

    func renamePerson(_ edit: PersonRename, to raw: String) -> Bool {
        guard allowTaskMutation() else { return false }
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let previous = origins, saved = session, pins = savedRounds
        var updated = origins
        guard updated.renamePerson(edit, to: name, source: source) else { return false }
        updatingSourceTagsOnly = true
        defer { updatingSourceTagsOnly = false }
        origins = updated
        for i in savedRounds.indices where savedRounds[i].source == source && savedRounds[i].scope.personName == edit.original {
            savedRounds[i].scope.personName = name
        }
        if session?.source == source, session?.scope.personName == edit.original { session?.scope.personName = name }
        guard save() else { origins = previous; session = saved; savedRounds = pins; return false }
        return true
    }

    @discardableResult func forgetPerson(_ name: String?) -> Bool {
        guard allowTaskMutation() else { return false }
        let previous = origins, saved = session, savedPins = savedRounds
        updatingSourceTagsOnly = true
        defer { updatingSourceTagsOnly = false }
        origins.removePerson(name, source: source)
        savedRounds.removeAll { pin in
            pin.source == source && pin.scope.personName != nil && (name == nil || pin.scope.personName == name)
        }
        if name == nil || session?.scope.personName == name { session?.scope.personName = nil }
        guard save() else { origins = previous; session = saved; savedRounds = savedPins; return false }
        return true
    }

    /// User labels do not change session membership, deletion decisions or system photo metadata.
    @discardableResult func tagPhotos(_ ids: Set<String>, adding tag: SourceTag?, removing: Bool = false) -> Bool {
        guard allowTaskMutation() else { return false }
        let valid = ids.intersection(Set(photos.map(\.id)))
        guard !valid.isEmpty else { return false }
        let previous = origins
        updatingSourceTagsOnly = true
        defer { updatingSourceTagsOnly = false }
        for id in valid {
            var tags = photo(id)?.sourceTags ?? []
            if let tag {
                if removing { tags.remove(tag) } else { tags.insert(tag) }
            } else { tags.removeAll() }
            origins.setTags(tags, id: id, source: source)
        }
        guard save() else { origins = previous; return false }
        notice = "来源标签已保存"
        return true
    }

    func readCameraMetadata(in scope: PhotoScope) {
        guard source == .system, !readingMetadata, !loading, !deleting, !persistenceBlocked else { return }
        let filter = scope.metadataScanScope
        let candidates = Task.detached(priority: .utility) { [catalog, groups = usableGroups] in
            guard let items = catalog.activePhotos(includeLocalOriginals: true, checkCancellation: true) else { return [PhotoItem]() }
            let scoped = filter.filtered(items, groups: groups)
            return catalog.origins.pendingCameraReads(in: scoped, source: catalog.source)
        }
        let token = UUID(), sourceToken = sourceGeneration
        metadataGeneration = token
        readingMetadata = true; metadataReadCount = 0; metadataReadTotal = 0
        metadataTask = Task(priority: .utility) { [weak self] in
            let snapshot = await withTaskCancellationHandler {
                await candidates.value
            } onCancel: {
                candidates.cancel()
            }
            guard let self, !Task.isCancelled, self.metadataGeneration == token else { return }
            self.metadataReadTotal = snapshot.count
            for photo in snapshot {
                guard !Task.isCancelled, self.metadataGeneration == token, self.sourceGeneration == sourceToken else { return }
                let result = self.isProtected(photo.id) ? nil : await Self.readAccessibleMetadata(photo.id, library: self.library)
                guard !Task.isCancelled, self.metadataGeneration == token, self.sourceGeneration == sourceToken,
                      self.source == .system else { return }
                if let result { self.cameraResults.append((photo, result)) }
                self.metadataReadCount += 1
                if self.metadataReadCount % 20 == 0 || self.metadataReadCount == snapshot.count,
                   self.publishCameraResults() {
                    let saved = await self.saveAnalysisState()
                    guard self.metadataGeneration == token else { return }
                    if !saved { break }
                }
            }
            self.readingMetadata = false; self.metadataTask = nil
        }
    }

    private nonisolated static func readAccessibleMetadata(_ id: String, library: any PhotoLibraryAccess) async -> CameraMetadata? {
        let result = await library.cameraMetadata(for: id)
        guard !Task.isCancelled, library.canAccess(id) else { return nil }
        return result ?? CameraMetadata(status: .failed)
    }

    /// Commit one catalog revision per checkpoint, including a partial batch on pause.
    private func publishCameraResults() -> Bool {
        guard !cameraResults.isEmpty else { return false }
        var index = origins
        for (photo, result) in cameraResults {
            guard let current = photoIndex[photo.id], current.modifiedAt == photo.modifiedAt, !isProtected(photo.id) else { continue }
            index.record(result, for: photo, source: .system)
        }
        cameraResults.removeAll(keepingCapacity: true)
        origins = index
        return true
    }

    func stopMetadataReading() {
        metadataGeneration = UUID()
        metadataTask?.cancel(); metadataTask = nil
        readingMetadata = false
        if publishCameraResults() { Task { await saveAnalysisState() } }
    }

    func readPlaces(in scope: PhotoScope) {
        guard source == .system, !readingPlaces, !loading, isOnline, allowTaskMutation() else { return }
        var filter = scope
        filter.location = nil; filter.place = nil
        let pending = places.pending(in: items(in: filter))
        guard !pending.isEmpty else { return }
        let token = UUID(), sourceToken = sourceGeneration
        placeGeneration = token
        readingPlaces = true; placesReadCount = 0; placesReadTotal = pending.count; placeStatus = nil
        placeTask = Task { [weak self] in
            guard let self else { return }
            // Checkpoint in small batches off the main actor. Writing the whole index
            // synchronously for every resolved coordinate froze the UI up to 20 times per request.
            var unsaved = 0
            for photo in pending {
                guard !Task.isCancelled, self.placeGeneration == token, self.sourceGeneration == sourceToken else { return }
                guard self.isOnline else { self.placeStatus = "已暂停识别，联网后可继续。"; break }
                guard !self.isProtected(photo.id), self.library.canAccess(photo.id) else { continue }
                do {
                    let place = try await self.placeResolver.resolve(photo)
                    guard !Task.isCancelled, self.placeGeneration == token, self.sourceGeneration == sourceToken,
                          self.source == .system else { return }
                    guard self.library.canAccess(photo.id), let current = self.photoIndex[photo.id],
                          PhotoPlaceIndex.coordinateKey(current) == PhotoPlaceIndex.coordinateKey(photo) else { continue }
                    self.places.record(place, for: photo)
                    self.placesReadCount += 1
                } catch PhotoPlaceResolver.Failure.noPlace {
                    guard !Task.isCancelled, self.placeGeneration == token, self.sourceGeneration == sourceToken else { return }
                    self.places.record(PhotoPlace(names: []), for: photo)
                    self.placesReadCount += 1
                    self.placeStatus = "部分坐标未找到地名，已跳过；一天后可重试。"
                } catch {
                    guard !Task.isCancelled, self.placeGeneration == token else { return }
                    self.placeStatus = "地点服务暂不可用，已保存识别结果，请稍后重试。"
                    break
                }
                unsaved += 1
                if unsaved >= 5 {
                    let saved = await self.saveAnalysisState()
                    guard !Task.isCancelled, self.placeGeneration == token, self.sourceGeneration == sourceToken else { return }
                    guard saved else { self.stopPlaceReading(); return }
                    unsaved = 0
                }
            }
            if unsaved > 0 { _ = await self.saveAnalysisState() }
            guard self.placeGeneration == token else { return }
            self.readingPlaces = false; self.placeTask = nil
        }
    }

    func stopPlaceReading() {
        placeGeneration = UUID()
        placeTask?.cancel(); placeTask = nil
        placeResolver.cancel()
        readingPlaces = false
        scheduleIndexFlush()
    }
}
