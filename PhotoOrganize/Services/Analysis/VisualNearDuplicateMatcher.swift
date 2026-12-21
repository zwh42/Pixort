import Accelerate
import Vision

/// Fast SIMD-prefiltered visual matcher inside a shared-dimension photo bucket.
/// Uses vDSP L2-normalized dot products to reject obviously distinct pairs in
/// microseconds, then always verifies finalists with Apple's official computeDistance.
enum VisualNearDuplicateMatcher {
    struct Matches {
        var gateMatchedIDs: Set<String> = []
        var nearDuplicatePairs: [(String, String)] = []
    }

    static func findMatches(
        items: [PhotoItem],
        features: [String: VNFeaturePrintObservation],
        gateThreshold: Float,
        nearDuplicateThreshold: Float,
        distanceOverride: PhotoAnalyzer.VisualDistanceOverride? = nil
    ) -> Matches {
        var result = Matches()
        let entries: [(id: String, isScreenshot: Bool, observation: VNFeaturePrintObservation)] = items.compactMap { item in
            guard let obs = features[item.id] else { return nil }
            return (item.id, item.isScreenshot, obs)
        }
        guard entries.count >= 2 else { return result }

        // Extract normalized float vectors when Vision provides float32 embeddings.
        let dim = entries[0].observation.elementCount
        let canUseSIMD = distanceOverride == nil && dim > 0 && entries.allSatisfy {
            $0.observation.elementType == .float && $0.observation.elementCount == dim && $0.observation.data.count == dim * MemoryLayout<Float>.size
        }

        if canUseSIMD && entries.count >= 12 {
            var vectors = [[Float]]()
            vectors.reserveCapacity(entries.count)
            for entry in entries {
                var raw = [Float](repeating: 0, count: dim)
                _ = raw.withUnsafeMutableBytes { entry.observation.data.copyBytes(to: $0) }
                var sumSq: Float = 0
                vDSP_svesq(raw, 1, &sumSq, vDSP_Length(dim))
                let norm = sqrt(sumSq)
                if norm > 0 {
                    var invNorm = 1.0 / norm
                    vDSP_vsmul(raw, 1, &invNorm, &raw, 1, vDSP_Length(dim))
                }
                vectors.append(raw)
            }
            // Conservative cosine similarity floor: for Vision Rev2 normalized embeddings,
            // distance <= 0.24 corresponds to very high cosine similarity; 0.72 safely keeps
            // every true candidate while rejecting >98% of unrelated photos.
            let cosineFloor: Float = 0.72
            for i in 0..<(entries.count - 1) {
                if Task.isCancelled { break }
                let left = entries[i]
                let leftVec = vectors[i]
                for j in (i + 1)..<entries.count {
                    let right = entries[j]
                    guard left.isScreenshot == right.isScreenshot else { continue }
                    var dot: Float = 0
                    vDSP_dotpr(leftVec, 1, vectors[j], 1, &dot, vDSP_Length(dim))
                    guard dot >= cosineFloor else { continue }
                    var distance: Float = 0
                    guard (try? left.observation.computeDistance(&distance, to: right.observation)) != nil,
                          distance.isFinite else { continue }
                    if distance <= gateThreshold {
                        result.gateMatchedIDs.insert(left.id)
                        result.gateMatchedIDs.insert(right.id)
                    }
                    if distance <= nearDuplicateThreshold {
                        result.nearDuplicatePairs.append((left.id, right.id))
                    }
                }
            }
            return result
        }

        // Direct Vision distance check for small buckets, non-float embeddings, or deterministic tests.
        for i in 0..<(entries.count - 1) {
            if Task.isCancelled { break }
            let left = entries[i]
            for j in (i + 1)..<entries.count {
                let right = entries[j]
                guard left.isScreenshot == right.isScreenshot else { continue }
                var distance: Float = 0
                if let distanceOverride {
                    guard let d = distanceOverride(left.id, right.id, left.observation, right.observation),
                          d.isFinite else { continue }
                    distance = d
                } else {
                    guard (try? left.observation.computeDistance(&distance, to: right.observation)) != nil,
                          distance.isFinite else { continue }
                }
                if distance <= gateThreshold {
                    result.gateMatchedIDs.insert(left.id)
                    result.gateMatchedIDs.insert(right.id)
                }
                if distance <= nearDuplicateThreshold {
                    result.nearDuplicatePairs.append((left.id, right.id))
                }
            }
        }
        return result
    }
}
