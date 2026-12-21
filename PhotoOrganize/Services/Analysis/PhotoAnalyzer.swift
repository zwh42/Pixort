import CryptoKit
import Foundation
import Vision

/// An intentionally conservative, on-device prototype. Downloads follow the supplied policy.
/// Exact matches verify one unedited, non-Live original photo resource. Similarity
/// compares still previews (preferring locally cached thumbnails when originals live in
/// iCloud), and uses visual pre-filtering so distinct same-resolution iCloud photos never
/// trigger multi-gigabyte original downloads.
final class PhotoAnalyzer: PhotoAnalyzing, @unchecked Sendable {
    typealias VisualDistanceOverride = @Sendable (String, String, VNFeaturePrintObservation, VNFeaturePrintObservation) -> Float?

    private let cache: PhotoAnalysisCache
    private let resources: (any PhotoAnalysisResources)?
    private let visualDistanceOverride: VisualDistanceOverride?

    init(cacheURL: URL? = nil, resources: (any PhotoAnalysisResources)? = nil,
         visualDistanceOverride: VisualDistanceOverride? = nil) {
        self.cache = PhotoAnalysisCache(directory: cacheURL ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PhotoOrganize/analysis-assets-v1"))
        self.resources = resources
        self.visualDistanceOverride = visualDistanceOverride
    }

    /// Conservative visual gate for exact-duplicate cloud downloads. Two byte-identical
    /// originals have a near-zero feature print distance even from thumbnails; assets with
    /// no same-dimension peer within this distance cannot be exact duplicates.
    private let exactDuplicateVisualGate: Float = 0.24
    /// Cross-block near-identical visual threshold when originals are cloud-only and
    /// unverified (e.g. offline or cellular declined): still surfaces obvious duplicates
    /// saved on different days as a similar group from local thumbnails alone.
    private let crossBlockNearDuplicateThreshold: Float = 0.14
    private let temporalWindow: TimeInterval = 2 * 60 * 60
    private let batchTargetSize = 120
    private let compactThreshold = 600
    private var concurrentExtractionLimit: Int {
        if !SortingEnergy.permitsAnalysis { return 1 }
        return ProcessInfo.processInfo.thermalState == .fair ? 2 : 4
    }

    private struct PixelDimensions: Hashable {
        let width: Int
        let height: Int
    }

    private struct TimeBlock {
        var items: [PhotoItem]
        var signature: String
    }

    /// Progress is delivered from a background executor; UI callers must hop to MainActor.
    /// analyzedCount counts processed items, including incomplete checks. unavailableCount
    /// counts items for which either check was unsupported/unavailable (including Live
    /// exact matching), rather than claiming those items are all stored in iCloud.
    /// Cancellation stops PhotoKit requests and returns the already completed items.
    func analyze(
        _ items: [PhotoItem],
        progress: @escaping @Sendable (Int, Int) -> Void
    ) async -> AnalysisResult {
        await analyze(items, access: PhotoAnalysisAccess(), progress: progress)
    }

    func analyze(_ items: [PhotoItem], access: PhotoAnalysisAccess,
                 progress: @escaping @Sendable (Int, Int) -> Void) async -> AnalysisResult {
        let worker = Task.detached(priority: .utility) { [self] in
            await run(items, access: access, progress: progress)
        }
        return await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    private func run(
        _ input: [PhotoItem],
        access: PhotoAnalysisAccess,
        progress: @escaping @Sendable (Int, Int) -> Void
    ) async -> AnalysisResult {
        var seen = Set<String>()
        let items = input.filter { seen.insert($0.id).inserted }.sorted {
            if $0.createdAt == $1.createdAt { return $0.id < $1.id }
            return ($0.createdAt ?? .distantFuture) < ($1.createdAt ?? .distantFuture)
        }
        progress(0, items.count)
        guard !Task.isCancelled, !items.isEmpty else {
            return AnalysisResult(groups: [], analyzedCount: 0, unavailableCount: 0)
        }

        let resources = self.resources ?? PhotoKitAnalysisResources(items: items)
        let itemByID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        let assetSignatures = PhotoAnalysisRecord.signatures(for: items)

        // Bulk-load compact index plus any standalone mid-batch per-asset checkpoints.
        let loaded = cache.loadState(for: items, signatures: assetSignatures)
        guard !Task.isCancelled else {
            return AnalysisResult(groups: [], analyzedCount: 0, unavailableCount: 0)
        }
        var records = loaded.records
        let blockCaches = loaded.blocks
        var restoredCount = 0
        for item in items {
            if let record = records[item.id] {
                if record.digest != nil || record.feature != nil
                    || record.skippedUniqueDimensions == true
                    || record.skippedCloudVisualPrefilter == true {
                    restoredCount += 1
                }
                if let local = record.localOriginal, local.isRecent {
                    access.cachedOriginalAvailability(item.id, local)
                }
            }
        }
        access.cacheRestored(restoredCount)

        // Exact-duplicate pre-filter: two byte-identical original images must have identical
        // pixel dimensions. Assets with unique (width, height) skip full-file hashing safely
        // and are automatically hashed later if another photo of the same size enters the library.
        var dimensionBuckets: [PixelDimensions: [PhotoItem]] = [:]
        dimensionBuckets.reserveCapacity(items.count / 2)
        for item in items where !item.isVideo && !item.isLive && item.pixelWidth > 0 && item.pixelHeight > 0 {
            dimensionBuckets[PixelDimensions(width: item.pixelWidth, height: item.pixelHeight), default: []].append(item)
        }
        func hasUniqueDimensions(_ item: PhotoItem) -> Bool {
            guard !item.isVideo, !item.isLive, item.pixelWidth > 0, item.pixelHeight > 0 else { return false }
            return dimensionBuckets[PixelDimensions(width: item.pixelWidth, height: item.pixelHeight)]?.count == 1
        }
        func needsLocalOriginalProbe(_ record: PhotoAnalysisRecord, for item: PhotoItem) -> Bool {
            if hasUniqueDimensions(item) { return false }
            if record.skippedUniqueDimensions == true && record.digest == nil { return true }
            if record.skippedCloudVisualPrefilter == true && record.digest == nil { return false }
            if !record.originalChecked { return true }
            if record.originalNeedsNetwork && access.retryCloudAssets { return true }
            return false
        }
        func needsFeatureCheck(_ record: PhotoAnalysisRecord) -> Bool {
            if !record.featureChecked { return true }
            if record.featureNeedsNetwork && access.retryCloudAssets { return true }
            return false
        }

        // Partition into temporally independent (<= 2h) blocks ordered newest-first,
        // keeping items inside each block strictly ascending so similarity clustering is
        // mathematically identical to a full chronological scan.
        let blocks = partitionBlocksNewestFirst(items, signatures: assetSignatures)
        var hashes: [String: [String]] = [:]
        var allClusters: [[String]] = []
        var processed = 0
        var unavailable = 0
        var cloudUnavailable = 0
        // Backfill legacy fingerprints only for plausible short bursts, locally.
        // Preserve all previously archived Vision features and original digests.
        var burstIDs = Set<String>()
        for (a,b) in zip(items, items.dropFirst()) {
            if let t = a.createdAt, let u = b.createdAt, u.timeIntervalSince(t) <= 6,
               !a.isVideo, !b.isVideo, !a.isScreenshot, !b.isScreenshot {
                burstIDs.insert(a.id); burstIDs.insert(b.id)
            }
        }
        var activeBlocks = loaded.preservedRecords.isEmpty ? [String: PhotoSimilarityBlockCache]() : blockCaches
        var stateDirty = !loaded.perAssetIDs.isEmpty
        var dirtySinceCompact = loaded.perAssetIDs.count

        // Track buckets that gained new/changed items so previously visual-prefiltered
        // iCloud assets in those buckets get re-evaluated against new arrivals.
        var changedDimensions = Set<PixelDimensions>()
        var cachedBlocks: [TimeBlock] = []
        var pendingBlocks: [TimeBlock] = []
        for block in blocks {
            let canReuseBlock: Bool = {
                guard let cached = blockCaches[block.signature], cached.signature == block.signature else { return false }
                for item in block.items {
                    if loaded.perAssetIDs.contains(item.id) { return false }
                    guard let record = records[item.id] else { return false }
                    if needsLocalOriginalProbe(record, for: item) || needsFeatureCheck(record) { return false }
                    if burstIDs.contains(item.id), record.feature != nil, record.fingerprintChecked != true,
                       resources is LocalFingerprintLoading { return false }
                }
                return true
            }()
            if canReuseBlock {
                cachedBlocks.append(block)
            } else {
                pendingBlocks.append(block)
                for item in block.items where !item.isVideo && !item.isLive && item.pixelWidth > 0 && item.pixelHeight > 0 {
                    changedDimensions.insert(PixelDimensions(width: item.pixelWidth, height: item.pixelHeight))
                }
            }
        }

        // 1. Instant resume: apply already-completed blocks directly from the compact index
        // without touching PhotoKit or unarchiving Vision features.
        var cloudOriginalCandidates = Set<String>()

        for block in cachedBlocks {
            if let cached = blockCaches[block.signature] {
                allClusters.append(contentsOf: cached.clusters)
                activeBlocks[block.signature] = cached
            }
            for item in block.items {
                var record = records[item.id] ?? PhotoAnalysisRecord(item: item)
                if hasUniqueDimensions(item) && record.digest == nil &&
                    (record.skippedUniqueDimensions != true || !record.originalChecked || record.originalNeedsNetwork) {
                    record.skippedUniqueDimensions = true
                    record.skippedCloudVisualPrefilter = false
                    record.originalChecked = true
                    record.originalNeedsNetwork = false
                    records[item.id] = record
                    stateDirty = true
                    dirtySinceCompact += 1
                }
                if let digest = record.digest { hashes[digest, default: []].append(item.id) }
                if !hasUniqueDimensions(item) && record.digest == nil && (record.originalNeedsNetwork || record.skippedCloudVisualPrefilter == true) {
                    let dim = PixelDimensions(width: item.pixelWidth, height: item.pixelHeight)
                    if record.originalNeedsNetwork || changedDimensions.contains(dim) {
                        cloudOriginalCandidates.insert(item.id)
                    }
                }
                processed += 1
            }
        }

        if processed > 0 {
            progress(processed, items.count)
            let resumedGroups = PhotoGrouping.build(hashes: hashes, clusters: allClusters, itemByID: itemByID)
            if !resumedGroups.isEmpty { access.partialGroups(resumedGroups) }
        }

        // Compute how many assets still need local original probes across pending blocks.
        var totalPendingOriginalChecks = 0
        for block in pendingBlocks {
            for item in block.items {
                let record = records[item.id] ?? PhotoAnalysisRecord(item: item)
                if needsLocalOriginalProbe(record, for: item) { totalPendingOriginalChecks += 1 }
            }
        }
        var localCheckedCount = items.count - totalPendingOriginalChecks
        let hadPendingOriginalChecks = totalPendingOriginalChecks > 0
        if hadPendingOriginalChecks { access.localCheckProgress(localCheckedCount) }

        // 2. Group pending blocks into progressive batches (newest first) without splitting any 2h block.
        let batches = groupIntoBatches(pendingBlocks, targetSize: batchTargetSize)
        var pendingPruneIDs = Array(loaded.perAssetIDs)

        for batch in batches {
            if Task.isCancelled { break }
            var batchCheckpointIDs: [String] = []
            let batchItems = batch.flatMap(\.items)

            // Sub-phase A: Local original probes (skips unique dimensions & cached records).
            // Never triggers iCloud downloads here; cloud-only originals are gated visually in Sub-phase C.
            var probeTargets: [PhotoItem] = []
            for item in batchItems {
                if Task.isCancelled { break }
                var record = records[item.id] ?? PhotoAnalysisRecord(item: item)
                if hasUniqueDimensions(item) {
                    if record.digest == nil &&
                        (record.skippedUniqueDimensions != true || !record.originalChecked || record.originalNeedsNetwork) {
                        record.skippedUniqueDimensions = true
                        record.skippedCloudVisualPrefilter = false
                        record.originalChecked = true
                        record.originalNeedsNetwork = false
                        records[item.id] = record
                        stateDirty = true
                        dirtySinceCompact += 1
                    }
                    continue
                }
                if needsLocalOriginalProbe(record, for: item) {
                    probeTargets.append(item)
                }
            }

            // A time block can contain an entire event. Bound uncheckpointed work
            // independently of the block length, without cutting similarity edges.
            let pageSize = 24
            for start in stride(from: 0, to: probeTargets.count, by: pageSize) {
                if Task.isCancelled { break }
                let page = Array(probeTargets[start...].prefix(pageSize))
                let probes = page.count >= 6 ? await fetchLocalOriginalsConcurrently(
                    page, resources: resources, access: access, limit: concurrentExtractionLimit
                ) : [:]
                for item in page {
                    if Task.isCancelled { break }
                    let local: PhotoDigestResult
                    if let ready = probes[item.id] { local = ready }
                    else { local = await resources.original(for: item, allowNetwork: false, access: access) }
                    if Task.isCancelled { break }
                    var record = records[item.id] ?? PhotoAnalysisRecord(item: item)
                    applyLocalOriginalResult(local, to: &record, item: item, access: access)
                    records[item.id] = record
                    if record.originalNeedsNetwork { cloudOriginalCandidates.insert(item.id) }
                    stateDirty = true
                    dirtySinceCompact += 1
                    cache.save(record, for: item)
                    batchCheckpointIDs.append(item.id)
                    localCheckedCount += 1
                    access.localCheckProgress(localCheckedCount)
                }
            }

            if Task.isCancelled { break }
            if hadPendingOriginalChecks && localCheckedCount >= items.count {
                access.localCheckProgress(nil)
            }

            // Sub-phase B: Local-thumbnail-first Vision feature extraction (concurrent for real batches)
            // followed by deterministic per-block clustering.
            var prefetchedFeatures: [String: PhotoFeatureResult] = [:]
            for block in batch {
                if Task.isCancelled { break }
                var clusterer = SimilarityClusterer(temporalWindow: temporalWindow, visualDistanceOverride: visualDistanceOverride)
                var blockCompleted = true

                for (offset, item) in block.items.enumerated() {
                    if Task.isCancelled { blockCompleted = false; break }
                    if offset.isMultiple(of: pageSize) {
                        prefetchedFeatures.removeAll(keepingCapacity: true)
                        let page = block.items[offset...].prefix(pageSize).filter { candidate in
                            guard let cached = records[candidate.id] else { return true }
                            return needsFeatureCheck(cached)
                        }
                        if page.count >= 6 {
                            prefetchedFeatures = await fetchLocalFeaturesConcurrently(
                                Array(page), resources: resources, access: access, limit: concurrentExtractionLimit)
                        }
                    }
                    if Task.isCancelled { blockCompleted = false; break }
                    var record = records[item.id] ?? PhotoAnalysisRecord(item: item)
                    var feature: VNFeaturePrintObservation?
                    if let data = record.feature {
                        feature = try? NSKeyedUnarchiver.unarchivedObject(ofClass: VNFeaturePrintObservation.self, from: data)
                        if feature == nil {
                            record.feature = nil
                            record.featureChecked = false
                        } else if record.fingerprintChecked != true, burstIDs.contains(item.id),
                                  let loader = resources as? LocalFingerprintLoading {
                            record.fingerprint = await loader.localFingerprint(for: item, access: access)
                            if Task.isCancelled { blockCompleted = false; break }
                            record.fingerprintChecked = true
                            records[item.id] = record
                            cache.save(record, for: item)
                            batchCheckpointIDs.append(item.id)
                            stateDirty = true
                            dirtySinceCompact += 1
                        }
                    }
                    if needsFeatureCheck(record) {
                        var result: PhotoFeatureResult
                        if let prefetched = prefetchedFeatures[item.id] {
                            result = prefetched
                        } else {
                            result = await resources.feature(for: item, allowNetwork: false, access: access)
                        }
                        if Task.isCancelled { blockCompleted = false; break }
                        if result.feature == nil, result.needsNetwork, access.retryCloudAssets,
                           await access.requestDownload(), !Task.isCancelled {
                            let downloaded = await resources.feature(for: item, allowNetwork: true, access: access)
                            if downloaded.feature != nil { result = downloaded }
                        }
                        if Task.isCancelled { blockCompleted = false; break }
                        record.fingerprint = result.fingerprint
                        record.fingerprintChecked = true
                        feature = result.feature
                        record.feature = feature.flatMap { try? NSKeyedArchiver.archivedData(withRootObject: $0, requiringSecureCoding: true) }
                        record.featureChecked = record.feature != nil || result.needsNetwork || item.isVideo || item.createdAt == nil
                        record.featureNeedsNetwork = result.needsNetwork && feature == nil
                        if record.featureNeedsNetwork { record.cloudCheckedAt = Date() }
                        records[item.id] = record
                        stateDirty = true
                        dirtySinceCompact += 1
                        cache.save(record, for: item)
                        batchCheckpointIDs.append(item.id)
                    }
                    if let digest = record.digest { hashes[digest, default: []].append(item.id) }
                    if let feature {
                        clusterer.append(item, feature: feature, fingerprint: record.fingerprint)
                    }
                    if !hasUniqueDimensions(item) && record.digest == nil && record.originalNeedsNetwork {
                        cloudOriginalCandidates.insert(item.id)
                    }
                    processed += 1
                    progress(processed, items.count)
                }

                let meaningful = clusterer.groups
                allClusters.append(contentsOf: meaningful)
                if blockCompleted {
                    activeBlocks[block.signature] = PhotoSimilarityBlockCache(
                        signature: block.signature,
                        clusters: meaningful,
                        unavailableCount: 0,
                        cloudUnavailableCount: 0
                    )
                    stateDirty = true
                }
            }

            // Publish progressive groups immediately after each batch, while compacting
            // the full index only periodically to avoid O(N^2) disk write amplification.
            pendingPruneIDs.append(contentsOf: batchCheckpointIDs)
            if stateDirty && dirtySinceCompact >= compactThreshold {
                cache.saveState(records: records, preservedRecords: loaded.preservedRecords,
                                blocks: activeBlocks, prunePerAssetIDs: pendingPruneIDs)
                pendingPruneIDs.removeAll(keepingCapacity: true)
                stateDirty = false
                dirtySinceCompact = 0
            }
            if !Task.isCancelled {
                let currentGroups = PhotoGrouping.build(hashes: hashes, clusters: allClusters, itemByID: itemByID)
                if !currentGroups.isEmpty { access.partialGroups(currentGroups) }
            }
        }

        if hadPendingOriginalChecks { access.localCheckProgress(nil) }

        // Sub-phase C: Visually gated iCloud original verification across same-dimension buckets.
        // Only downloads iCloud originals that visually match another same-dimension asset.
        if !Task.isCancelled && !cloudOriginalCandidates.isEmpty {
            var crossBlockNearClusters: [[String]] = []
            let resolvedCandidates = await resolveCloudOriginalCandidates(
                candidates: cloudOriginalCandidates,
                dimensionBuckets: dimensionBuckets,
                records: &records,
                resources: resources,
                access: access,
                hashes: &hashes,
                crossBlockNearClusters: &crossBlockNearClusters,
                pendingPruneIDs: &pendingPruneIDs
            )
            if resolvedCandidates { stateDirty = true }
            if !crossBlockNearClusters.isEmpty {
                allClusters.append(contentsOf: crossBlockNearClusters)
            }
        }

        // Compute exact final coverage counts from the resolved records.
        unavailable = 0
        cloudUnavailable = 0
        for item in items {
            guard let record = records[item.id] else { continue }
            let exactVerified = record.digest != nil
                || record.skippedUniqueDimensions == true
                || record.skippedCloudVisualPrefilter == true
            if !exactVerified || record.feature == nil { unavailable += 1 }
            if (record.originalNeedsNetwork && record.skippedCloudVisualPrefilter != true)
                || record.featureNeedsNetwork {
                cloudUnavailable += 1
            }
        }

        if stateDirty {
            cache.saveState(records: records, preservedRecords: loaded.preservedRecords,
                            blocks: activeBlocks, prunePerAssetIDs: pendingPruneIDs)
        }

        let groups = PhotoGrouping.build(hashes: hashes, clusters: allClusters, itemByID: itemByID)
        return AnalysisResult(groups: groups, analyzedCount: processed, unavailableCount: unavailable,
                              cloudUnavailableCount: cloudUnavailable)
    }

    private func applyLocalOriginalResult(
        _ local: PhotoDigestResult,
        to record: inout PhotoAnalysisRecord,
        item: PhotoItem,
        access: PhotoAnalysisAccess
    ) {
        record.digest = local.digest
        record.skippedUniqueDimensions = false
        record.skippedCloudVisualPrefilter = false
        record.originalChecked = local.digest != nil || local.needsNetwork || !local.supported
        record.originalNeedsNetwork = local.needsNetwork
        record.cloudCheckedAt = local.needsNetwork ? Date() : nil
        if local.digest != nil || local.needsNetwork {
            let available = local.digest != nil
            record.localOriginal = LocalOriginalRecord(modifiedAt: item.modifiedAt, available: available)
            access.originalAvailability(item.id, available)
        }
    }

    private func fetchLocalOriginalsConcurrently(
        _ targets: [PhotoItem],
        resources: any PhotoAnalysisResources,
        access: PhotoAnalysisAccess,
        limit: Int
    ) async -> [String: PhotoDigestResult] {
        await mapConcurrently(targets, limit: limit) { item in
            await resources.original(for: item, allowNetwork: false, access: access)
        }
    }

    private func fetchLocalFeaturesConcurrently(
        _ targets: [PhotoItem],
        resources: any PhotoAnalysisResources,
        access: PhotoAnalysisAccess,
        limit: Int
    ) async -> [String: PhotoFeatureResult] {
        await mapConcurrently(targets, limit: limit) { item in
            await resources.feature(for: item, allowNetwork: false, access: access)
        }
    }

    /// Bounded sliding-window worker pool used by both original hashing and Vision extraction.
    private func mapConcurrently<Value: Sendable>(
        _ targets: [PhotoItem],
        limit: Int,
        transform: @escaping @Sendable (PhotoItem) async -> Value
    ) async -> [String: Value] {
        var results: [String: Value] = [:]
        results.reserveCapacity(targets.count)
        await withTaskGroup(of: (String, Value)?.self) { group in
            var nextIndex = 0
            let initial = min(max(1, limit), targets.count)
            func enqueueNext() {
                guard nextIndex < targets.count, !Task.isCancelled else { return }
                let item = targets[nextIndex]
                nextIndex += 1
                group.addTask(priority: .utility) {
                    guard !Task.isCancelled else { return nil }
                    let value = await transform(item)
                    return Task.isCancelled ? nil : (item.id, value)
                }
            }
            for _ in 0..<initial { enqueueNext() }
            while let completed = await group.next() {
                if let (id, value) = completed { results[id] = value }
                enqueueNext()
            }
        }
        return results
    }

    /// Evaluates iCloud-only assets inside shared-dimension buckets using local thumbnail Vision
    /// features (accelerated with vDSP). Distinct photos skip network downloads completely; only
    /// visually matching pairs request an original download for exact SHA256 verification.
    private func resolveCloudOriginalCandidates(
        candidates: Set<String>,
        dimensionBuckets: [PixelDimensions: [PhotoItem]],
        records: inout [String: PhotoAnalysisRecord],
        resources: any PhotoAnalysisResources,
        access: PhotoAnalysisAccess,
        hashes: inout [String: [String]],
        crossBlockNearClusters: inout [[String]],
        pendingPruneIDs: inout [String]
    ) async -> Bool {
        var mutated = false

        func feature(for id: String) -> VNFeaturePrintObservation? {
            guard let data = records[id]?.feature,
                  let decoded = try? NSKeyedUnarchiver.unarchivedObject(ofClass: VNFeaturePrintObservation.self, from: data) else {
                return nil
            }
            return decoded
        }

        // Group candidate IDs by pixel dimensions.
        var bucketsToCheck: [PixelDimensions: [PhotoItem]] = [:]
        for (dim, bucketItems) in dimensionBuckets where bucketItems.count >= 2 {
            if bucketItems.contains(where: { candidates.contains($0.id) }) {
                bucketsToCheck[dim] = bucketItems
            }
        }

        for (_, bucketItems) in bucketsToCheck {
            if Task.isCancelled { break }
            let bucketFeatures: [String: VNFeaturePrintObservation] = bucketItems.reduce(into: [:]) { acc, item in
                if let obs = feature(for: item.id) { acc[item.id] = obs }
            }
            let hasMissingFeatures = bucketFeatures.count < bucketItems.count
            let visualMatches = VisualNearDuplicateMatcher.findMatches(
                items: bucketItems,
                features: bucketFeatures,
                gateThreshold: exactDuplicateVisualGate,
                nearDuplicateThreshold: crossBlockNearDuplicateThreshold,
                distanceOverride: visualDistanceOverride
            )

            // Collect near-duplicate pairs that remain unverified by SHA256 (e.g. offline/declined)
            // so cross-day exact copies still surface in Similar from local thumbnails alone.
            var unverifiedNearPairs: [(String, String)] = []

            for item in bucketItems where candidates.contains(item.id) {
                if Task.isCancelled { break }
                var record = records[item.id] ?? PhotoAnalysisRecord(item: item)
                guard record.digest == nil else { continue }

                let hasVisualPeer = visualMatches.gateMatchedIDs.contains(item.id)
                    || (hasMissingFeatures && bucketFeatures[item.id] == nil)
                    || (hasMissingFeatures && bucketItems.contains { $0.id != item.id && bucketFeatures[$0.id] == nil })

                if !hasVisualPeer {
                    // Local thumbnail proved this photo is visually distinct from every other
                    // same-dimension photo in the library: skip multi-MB iCloud download safely.
                    if record.skippedCloudVisualPrefilter != true || record.originalNeedsNetwork {
                        record.skippedCloudVisualPrefilter = true
                        record.originalNeedsNetwork = false
                        record.originalChecked = true
                        records[item.id] = record
                        cache.save(record, for: item)
                        pendingPruneIDs.append(item.id)
                        mutated = true
                    }
                    continue
                }

                // Visually plausible exact duplicate: clear any stale prefilter skip.
                if record.skippedCloudVisualPrefilter == true {
                    record.skippedCloudVisualPrefilter = false
                    record.originalNeedsNetwork = true
                    records[item.id] = record
                    mutated = true
                }

                if access.retryCloudAssets, await access.requestDownload(), !Task.isCancelled {
                    let result = await resources.original(for: item, allowNetwork: true, access: access)
                    if Task.isCancelled { break }
                    if let digest = result.digest {
                        record.digest = digest
                        record.skippedUniqueDimensions = false
                        record.skippedCloudVisualPrefilter = false
                        record.originalNeedsNetwork = false
                        record.originalChecked = true
                        record.cloudCheckedAt = nil
                        record.localOriginal = LocalOriginalRecord(modifiedAt: item.modifiedAt, available: true)
                        access.originalAvailability(item.id, true)
                        hashes[digest, default: []].append(item.id)
                        records[item.id] = record
                        cache.save(record, for: item)
                        pendingPruneIDs.append(item.id)
                        mutated = true
                    }
                }
            }

            // Surface cross-block near-duplicate pairs whose originals couldn't be verified yet.
            for (lhs, rhs) in visualMatches.nearDuplicatePairs {
                let lhsHasDigest = records[lhs]?.digest != nil
                let rhsHasDigest = records[rhs]?.digest != nil
                if !(lhsHasDigest && rhsHasDigest) {
                    unverifiedNearPairs.append((lhs, rhs))
                }
            }
            if !unverifiedNearPairs.isEmpty {
                crossBlockNearClusters.append(contentsOf: PhotoGrouping.connectedComponents(from: unverifiedNearPairs))
            }
        }
        return mutated
    }

    private func partitionBlocksNewestFirst(_ sortedAscending: [PhotoItem], signatures: [String: String]) -> [TimeBlock] {
        var datedBlocks: [[PhotoItem]] = []
        var undated: [PhotoItem] = []
        var current: [PhotoItem] = []
        var lastDate: Date?

        for item in sortedAscending {
            guard let date = item.createdAt else {
                undated.append(item)
                continue
            }
            if let prev = lastDate, date.timeIntervalSince(prev) > temporalWindow, !current.isEmpty {
                datedBlocks.append(current)
                current = [item]
            } else {
                current.append(item)
            }
            lastDate = date
        }
        if !current.isEmpty { datedBlocks.append(current) }

        // Newest dated blocks first (preserving ascending order inside each block),
        // followed by undated chunks so recent photos surface groups within seconds.
        var result: [TimeBlock] = []
        result.reserveCapacity(datedBlocks.count + max(1, undated.count / batchTargetSize))
        for blockItems in datedBlocks.reversed() {
            result.append(TimeBlock(items: blockItems, signature: blockSignature(for: blockItems, signatures: signatures)))
        }
        if !undated.isEmpty {
            var start = 0
            while start < undated.count {
                let end = min(undated.count, start + batchTargetSize)
                let slice = Array(undated[start..<end])
                result.append(TimeBlock(items: slice, signature: blockSignature(for: slice, signatures: signatures)))
                start = end
            }
        }
        return result
    }

    private func groupIntoBatches(_ blocks: [TimeBlock], targetSize: Int) -> [[TimeBlock]] {
        var batches: [[TimeBlock]] = []
        var current: [TimeBlock] = []
        var count = 0
        for block in blocks {
            current.append(block)
            count += block.items.count
            if count >= targetSize {
                batches.append(current)
                current = []
                count = 0
            }
        }
        if !current.isEmpty { batches.append(current) }
        return batches
    }

    private func blockSignature(for items: [PhotoItem], signatures: [String: String]) -> String {
        var hasher = SHA256()
        hasher.update(data: Data("sim-block-v2\n".utf8))
        for item in items {
            hasher.update(data: Data((signatures[item.id] ?? PhotoAnalysisRecord.signature(for: item)).utf8))
            hasher.update(data: Data([0x0A]))
        }
        return hasher.finalize().hexEncoded
    }
}
