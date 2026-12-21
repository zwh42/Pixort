import CryptoKit
import Foundation

/// Produces stable groups from verified digests and candidate clusters.
/// Verified duplicates take precedence over every visual match.
enum PhotoGrouping {
    static func connectedComponents(from pairs: [(String, String)]) -> [[String]] {
        var edges: [String: [String]] = [:]
        var nodes: [String] = []
        var seenNodes = Set<String>()
        for (a, b) in pairs {
            if seenNodes.insert(a).inserted { nodes.append(a) }
            if seenNodes.insert(b).inserted { nodes.append(b) }
            edges[a, default: []].append(b)
            edges[b, default: []].append(a)
        }
        var visited = Set<String>()
        var components: [[String]] = []
        for node in nodes where !visited.contains(node) {
            var stack = [node]
            var group: [String] = []
            visited.insert(node)
            while let current = stack.popLast() {
                group.append(current)
                for next in edges[current] ?? [] where visited.insert(next).inserted {
                    stack.append(next)
                }
            }
            if group.count >= 2 { components.append(group) }
        }
        return components
    }

    static func build(hashes: [String: [String]], clusters: [[String]], itemByID: [String: PhotoItem]) -> [PhotoGroup] {
        var groups: [PhotoGroup] = []
        var exactMembers = Set<String>()
        for (digest, ids) in hashes where ids.count > 1 {
            let unique = Array(Set(ids)).filter { itemByID[$0] != nil }
            guard unique.count > 1 else { continue }
            exactMembers.formUnion(unique)
            groups.append(makeGroup(unique, kind: .duplicate, id: "duplicate-" + digest, items: itemByID))
        }
        // A verified duplicate set appears once, in the exact category. Deduplicate any
        // overlapping cluster keys produced by intra-block + cross-block near-duplicate passes.
        var seenSimilarKeys = Set<String>()
        for cluster in clusters {
            let ids = Array(Set(cluster)).filter { !exactMembers.contains($0) && itemByID[$0] != nil }
            guard ids.count > 1 else { continue }
            let key = SHA256.hash(data: Data(ids.sorted().joined(separator: "\n").utf8)).hexEncoded
            guard seenSimilarKeys.insert(key).inserted else { continue }
            groups.append(makeGroup(ids, kind: .similar, id: "similar-" + key, items: itemByID))
        }
        groups.sort {
            if $0.kind != $1.kind { return $0.kind == .duplicate }
            return $0.id < $1.id
        }
        return groups
    }

    private static func makeGroup(
        _ ids: [String], kind: PhotoGroupKind, id: String, items: [String: PhotoItem]
    ) -> PhotoGroup {
        let members = ids.compactMap { items[$0] }.sorted { lhs, rhs in
            if lhs.isFavorite != rhs.isFavorite { return lhs.isFavorite }
            let leftPixels = Double(lhs.pixelWidth) * Double(lhs.pixelHeight)
            let rightPixels = Double(rhs.pixelWidth) * Double(rhs.pixelHeight)
            if leftPixels != rightPixels { return leftPixels > rightPixels }
            if lhs.createdAt != rhs.createdAt { return (lhs.createdAt ?? .distantFuture) < (rhs.createdAt ?? .distantFuture) }
            return lhs.id < rhs.id
        }
        let suggested = members[0]
        var reason = kind == .duplicate ? "已核对原始文件内容一致。" : "拍摄时间接近，静态画面特征相似。"
        if suggested.isFavorite {
            reason += "建议保留已收藏的照片。"
        } else if members.contains(where: {
            Double($0.pixelWidth) * Double($0.pixelHeight) < Double(suggested.pixelWidth) * Double(suggested.pixelHeight)
        }) {
            reason += "建议保留分辨率较高的一张。"
        } else if kind == .duplicate {
            reason += "默认保留一张，请比较后决定。"
        }
        if kind == .similar, members.contains(where: \.isLive) {
            reason += "实况的动作和声音未参与比较。"
        }
        return PhotoGroup(id: id, kind: kind, memberIDs: members.map(\.id), suggestedKeepID: suggested.id, reason: reason)
    }
}
