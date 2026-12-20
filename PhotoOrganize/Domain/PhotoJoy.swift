import Foundation

/// Pure on-device memory discovery, honest storage estimates, and cheerful progress metrics
/// that turn photo cleanup into a nostalgic, rewarding ritual without extra disk I/O.
enum PhotoStorageEstimator {
    /// Conservative on-device estimate derived purely from public asset dimensions and media flags.
    /// Always displayed as an approximate figure ("约 …" / "~…") because actual HEIC/JPEG/H.265
    /// compression ratios vary by scene complexity.
    static func estimatedBytes(for photo: PhotoItem) -> Int64 {
        if photo.isVideo {
            // Typical 1080p/4K mobile clip average (~18 MB for normal video, ~12 MB for screen recording).
            return photo.isScreenRecording ? 12_000_000 : 18_000_000
        }
        let pixels = Int64(max(0, photo.pixelWidth)) * Int64(max(0, photo.pixelHeight))
        let baseImageBytes: Int64
        if pixels <= 0 {
            baseImageBytes = photo.isScreenshot ? 650_000 : 2_200_000
        } else if photo.isScreenshot {
            // PNG/HEIC screenshots are typically ~0.18 bytes/pixel, floored at 180 KB.
            baseImageBytes = max(180_000, Int64(Double(pixels) * 0.18))
        } else {
            // Modern HEIC/JPEG photos average ~0.24 bytes/pixel (~2.9 MB for 12 MP).
            baseImageBytes = max(250_000, Int64(Double(pixels) * 0.24))
        }
        // Live Photos pair a ~1.5-second MOV (~2.4 MB) alongside the still image.
        return baseImageBytes + (photo.isLive ? 2_400_000 : 0)
    }

    static func estimatedBytes<S: Sequence>(for photos: S) -> Int64 where S.Element == PhotoItem {
        photos.reduce(into: Int64(0)) { $0 += estimatedBytes(for: $1) }
    }

    private static let mbFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useMB]
        formatter.countStyle = .file
        formatter.includesUnit = true
        formatter.isAdaptive = true
        return formatter
    }()

    private static let gbFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useGB]
        formatter.countStyle = .file
        formatter.includesUnit = true
        formatter.isAdaptive = true
        return formatter
    }()

    private static let formatterLock = NSLock()

    static func formatted(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "0 MB" }
        formatterLock.lock()
        defer { formatterLock.unlock() }
        return (bytes >= 1_000_000_000 ? gbFormatter : mbFormatter).string(fromByteCount: bytes)
    }
}

struct MemoryThrowback: Equatable, Sendable {
    var isExactDay: Bool
    var yearsAgo: Int
    var title: String {
        isExactDay ? L("%@ 年前的今天", String(yearsAgo)) : L("%@ 年前的这几天", String(yearsAgo))
    }
    var photos: [PhotoItem]
    var scope: PhotoScope
}

struct OrganizeOverviewStats: Equatable, Sendable {
    var totalPhotos: Int
    var decidedCount: Int
    var deletedCount: Int
    var completedMonths: Int
    var totalMonths: Int
    var estimatedFreedBytes: Int64

    var fraction: Double {
        guard totalPhotos > 0 else { return 0 }
        return min(1, max(0, Double(decidedCount) / Double(totalPhotos)))
    }
}

enum PhotoJoyInsights {
    /// Finds a nostalgic "On This Day" (or same calendar week in a prior year) bundle
    /// so users can start a joyful throwback cleanup right from Home.
    static func throwback(in photos: [PhotoItem], handled: Set<String>, now: Date = Date(),
                          calendar: Calendar = .current) -> MemoryThrowback? {
        let today = calendar.dateComponents([.year, .month, .day], from: now)
        guard let currentYear = today.year, let currentMonth = today.month, let currentDay = today.day else {
            return nil
        }
        // Prefer exact same month+day from prior years, then fall back to ±3 days window.
        var exactByYear: [Int: [PhotoItem]] = [:]
        var nearbyByYear: [Int: [PhotoItem]] = [:]

        for photo in photos {
            guard !handled.contains(photo.id), let date = photo.createdAt else { continue }
            let comps = calendar.dateComponents([.year, .month, .day], from: date)
            guard let year = comps.year, let month = comps.month, let day = comps.day, year < currentYear else { continue }
            if month == currentMonth && day == currentDay {
                exactByYear[year, default: []].append(photo)
            } else if month == currentMonth && abs(day - currentDay) <= 3 {
                nearbyByYear[year, default: []].append(photo)
            }
        }

        let chosenYear: Int?
        let chosenPhotos: [PhotoItem]
        let isExactDay: Bool
        if let best = exactByYear.max(by: { $0.value.count == $1.value.count ? $0.key < $1.key : $0.value.count < $1.value.count }) {
            chosenYear = best.key
            chosenPhotos = best.value
            isExactDay = true
        } else if let best = nearbyByYear.max(by: { $0.value.count == $1.value.count ? $0.key < $1.key : $0.value.count < $1.value.count }),
                  best.value.count >= 2 {
            chosenYear = best.key
            chosenPhotos = best.value
            isExactDay = false
        } else {
            return nil
        }

        guard let year = chosenYear, !chosenPhotos.isEmpty else { return nil }
        let sorted = chosenPhotos.sorted { ($0.createdAt ?? .distantPast) < ($1.createdAt ?? .distantPast) }
        guard let start = sorted.first?.createdAt, let end = sorted.last?.createdAt else { return nil }
        let yearsAgo = max(1, currentYear - year)
        var scope = PhotoScope()
        scope.startDate = calendar.startOfDay(for: start)
        scope.endDate = calendar.startOfDay(for: end)
        return MemoryThrowback(isExactDay: isExactDay, yearsAgo: yearsAgo, photos: sorted, scope: scope)
    }

    static func overview(months: [MonthProgress], history: OrganizeHistory, source: LibrarySource) -> OrganizeOverviewStats {
        let total = months.reduce(0) { $0 + $1.total }
        let decided = months.reduce(0) { $0 + $1.decided }
        let deleted = months.reduce(0) { $0 + $1.deleted }
        let completedMonths = months.filter { $0.total > 0 && $0.unreviewed == 0 }.count
        let deletedItems = history.items(for: source).filter { $0.status == .deleted }.map(\.photo)
        let freedBytes = PhotoStorageEstimator.estimatedBytes(for: deletedItems)
        return OrganizeOverviewStats(
            totalPhotos: total,
            decidedCount: decided,
            deletedCount: deleted,
            completedMonths: completedMonths,
            totalMonths: months.count,
            estimatedFreedBytes: freedBytes
        )
    }
}
