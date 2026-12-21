import Foundation

enum LibrarySource: String, Codable, Sendable {
    case demo, system
    var title: String { self == .demo ? L("演示图库") : L("系统相册") }
}

enum OrganizeMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case swipe, batch
    var id: String { rawValue }
    var title: String { self == .swipe ? L("滑动整理") : L("批量整理") }
    var shortTitle: String { self == .swipe ? L("滑动") : L("批量") }
}

enum PhotoCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case duplicates, similar, all, screenshots, nonScreenshots, people, noPeople, pets, food, nature, textDocuments, unclassified
    case portraits, panoramas, live, videos, recordings, bursts
    var id: String { rawValue }
    var title: String {
        switch self {
        case .duplicates: L("重复照片")
        case .similar: L("相似照片")
        case .all: L("全部照片")
        case .screenshots: L("截图")
        case .nonScreenshots: L("非截图照片")
        case .people: L("有人物")
        case .noPeople: L("未检出人物")
        case .pets: L("猫狗宠物")
        case .food: L("美食")
        case .nature: L("自然风景")
        case .textDocuments: L("文字资料")
        case .unclassified: L("待识别照片")
        case .portraits: L("人像模式")
        case .panoramas: L("全景照片")
        case .live: L("实况照片")
        case .videos: L("视频")
        case .recordings: L("屏幕录制")
        case .bursts: L("连拍")
        }
    }
    var isGroup: Bool { self == .duplicates || self == .similar }
    static let contentCategories: [PhotoCategory] = [.people, .noPeople, .pets, .food, .nature, .textDocuments, .unclassified]
    static let mediaCategories: [PhotoCategory] = [.nonScreenshots, .portraits, .panoramas, .live, .videos, .recordings, .bursts]
    var isContent: Bool { Self.contentCategories.contains(self) }
}

struct PhotoItem: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var createdAt: Date?
    var latitude: Double?
    var longitude: Double?
    var pixelWidth: Int = 0
    var pixelHeight: Int = 0
    var isScreenshot = false
    var isLive = false
    var isVideo = false
    var isScreenRecording = false
    var burstID: String?
    var isFavorite = false
    var demoResource: String?
    var isCloudPlaceholder = false
    var modifiedAt: Date?
    var camera: CameraMetadata?
    var albums: [PhotoAlbum]?
    var sourceTags: Set<SourceTag>?
    var place: PhotoPlace?
    var isOriginalAvailableLocally: Bool? = nil
    var contentClassification: PhotoContentClassification? = nil
    // Optional for migration: old snapshots did not retain these PhotoKit flags.
    var isPortrait: Bool? = nil
    var isPanorama: Bool? = nil
    var personNames: Set<String>?

    var subtitle: String {
        if isScreenshot { return L("截图") }
        if isScreenRecording { return L("录屏") }
        if isLive { return "LIVE" }
        if isVideo { return L("视频") }
        return L("照片")
    }

    /// Retain identity, dates and media flags while stripping rebuildable index
    /// payloads before persisting inside long-lived history records.
    var compactForHistory: PhotoItem {
        PhotoItem(
            id: id,
            createdAt: createdAt,
            latitude: latitude,
            longitude: longitude,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            isScreenshot: isScreenshot,
            isLive: isLive,
            isVideo: isVideo,
            isScreenRecording: isScreenRecording,
            burstID: burstID,
            isFavorite: isFavorite,
            demoResource: demoResource,
            isCloudPlaceholder: isCloudPlaceholder,
            modifiedAt: modifiedAt,
            isPortrait: isPortrait,
            isPanorama: isPanorama
        )
    }
}

enum PhotoGroupKind: String, Codable, Sendable { case duplicate, similar }

struct PhotoGroup: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var kind: PhotoGroupKind
    var memberIDs: [String]
    var suggestedKeepID: String
    var reason: String

    func restricted(to allowed: Set<String>) -> PhotoGroup? {
        var group = self
        group.memberIDs = memberIDs.filter(allowed.contains)
        return group.memberIDs.count >= 2 ? group : nil
    }
}

struct AnalysisResult: Sendable {
    var groups: [PhotoGroup]
    var analyzedCount: Int
    var unavailableCount: Int
    var cloudUnavailableCount: Int = 0
}
