import Foundation
import Vision

/// One complete-link pass over a time block. A new block starts with no neighbors.
struct SimilarityClusterer {
    let temporalWindow: TimeInterval
    let visualDistanceOverride: PhotoAnalyzer.VisualDistanceOverride?
    // Revision 2 distances are not interchangeable with revision 1. This is a
    // prototype cutoff, not an Apple-provided accuracy guarantee.
    private let similarityThreshold: Float = 0.32
    private let neighborLimit = 30

    private var recent: [FeatureRecord] = []
    private var clusters: [[String]] = []
    var groups: [[String]] { clusters.filter { $0.count > 1 } }

    init(temporalWindow: TimeInterval, visualDistanceOverride: PhotoAnalyzer.VisualDistanceOverride?) {
        self.temporalWindow = temporalWindow
        self.visualDistanceOverride = visualDistanceOverride
    }

    private struct FeatureRecord {
        var item: PhotoItem
        var feature: VNFeaturePrintObservation
        var fingerprint: BurstFingerprint?
        var clusterIndex: Int
    }

    mutating func append(
        _ item: PhotoItem,
        feature: VNFeaturePrintObservation,
        fingerprint: BurstFingerprint?
    ) {
        guard let date = item.createdAt else { return }
        recent.removeAll { date.timeIntervalSince($0.item.createdAt ?? .distantPast) > temporalWindow }
        var distances: [String: Float] = [:]
        var possibleClusters = Set<Int>()
        for candidate in recent {
            guard candidate.item.isScreenshot == item.isScreenshot,
                  hasComparableAspectRatio(item, candidate.item) else { continue }
            var distance: Float = 0
            if let override = visualDistanceOverride {
                guard let d = override(item.id, candidate.item.id, feature, candidate.feature), d.isFinite else { continue }
                distance = d
            } else {
                do {
                    try feature.computeDistance(&distance, to: candidate.feature)
                } catch { continue }
            }
            let closeBurst = distance > similarityThreshold && fingerprint.map { current in
                candidate.fingerprint.map { current.matches($0, lhs: item, rhs: candidate.item, distance: distance) } ?? false
            } == true
            if distance.isFinite, distance <= similarityThreshold || closeBurst {
                distances[candidate.item.id] = distance
                possibleClusters.insert(candidate.clusterIndex)
            }
        }

        // Complete-link membership: every existing member must directly match this
        // image and still be among the 30 recent candidates. A≈B and B≈C never imply
        // that A≈C. The hard group cap bounds comparisons as well as group size.
        let matchingClusters = possibleClusters.filter { index in
            clusters[index].count < neighborLimit && clusters[index].allSatisfy { distances[$0] != nil }
        }
        let best = matchingClusters.min { lhs, rhs in
            let left = clusters[lhs].compactMap { distances[$0] }.reduce(0, +) / Float(clusters[lhs].count)
            let right = clusters[rhs].compactMap { distances[$0] }.reduce(0, +) / Float(clusters[rhs].count)
            return left == right ? lhs < rhs : left < right
        }
        let index: Int
        if let best {
            index = best
            clusters[index].append(item.id)
        } else {
            index = clusters.count
            clusters.append([item.id])
        }
        recent.append(FeatureRecord(item: item, feature: feature, fingerprint: fingerprint, clusterIndex: index))
        if recent.count > neighborLimit { recent.removeFirst(recent.count - neighborLimit) }
    }

    private func hasComparableAspectRatio(_ lhs: PhotoItem, _ rhs: PhotoItem) -> Bool {
        guard lhs.pixelWidth > 0, lhs.pixelHeight > 0, rhs.pixelWidth > 0, rhs.pixelHeight > 0 else { return false }
        let left = Double(lhs.pixelWidth) / Double(lhs.pixelHeight)
        let right = Double(rhs.pixelWidth) / Double(rhs.pixelHeight)
        return abs(log(left / right)) <= log(1.2)
    }
}
