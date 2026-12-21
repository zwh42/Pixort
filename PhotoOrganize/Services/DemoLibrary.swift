import Foundation

#if DEBUG
/// Exercises the cellular consent UI without fetching any iCloud data.
struct CellularAnalysisUIFixture: PhotoAnalyzing {
    func analyze(_ items: [PhotoItem], progress: @escaping @Sendable (Int, Int) -> Void) async -> AnalysisResult {
        await analyze(items, access: PhotoAnalysisAccess(), progress: progress)
    }

    func analyze(_ items: [PhotoItem], access: PhotoAnalysisAccess,
                 progress: @escaping @Sendable (Int, Int) -> Void) async -> AnalysisResult {
        let allowed = await access.requestDownload()
        guard !Task.isCancelled else { return AnalysisResult(groups: [], analyzedCount: 0, unavailableCount: 0) }
        progress(items.count, items.count)
        return AnalysisResult(groups: [], analyzedCount: items.count, unavailableCount: allowed ? 0 : items.count,
                              cloudUnavailableCount: allowed ? 0 : items.count)
    }
}
#endif

enum DemoLibrary {
    static let photos: [PhotoItem] = {
        // The sample dates are fixed: a Buddhist, Japanese or Islamic system
        // calendar must not move them to another era.
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = .current
        let base = gregorian.date(from: DateComponents(year: 2026, month: 8, day: 15, hour: 10))!
        func item(_ number: Int, _ resource: String, day: Int = 0, live: Bool = false,
                  screenshot: Bool = false, favorite: Bool = false, cloud: Bool = false,
                  unknown: Bool = false, shanghai: Bool = false) -> PhotoItem {
            PhotoItem(id: "demo-\(number)", createdAt: base.addingTimeInterval(Double(day * 86400 + number * 12)),
                      latitude: unknown ? nil : (shanghai ? 31.2304 : 30.2431),
                      longitude: unknown ? nil : (shanghai ? 121.4737 : 120.1500),
                      pixelWidth: 2400, pixelHeight: 1600, isScreenshot: screenshot, isLive: live,
                      isFavorite: favorite, demoResource: resource, isCloudPlaceholder: cloud)
        }
        var items = [
            item(1, "artwork-sunrise", favorite: true), item(2, "artwork-sunrise"),
            item(3, "artwork-city", day: -2, favorite: true), item(4, "artwork-city", day: -2),
            item(5, "artwork-city", day: -2, live: true),
            item(6, "artwork-mountain", day: -5), item(7, "artwork-mountain", day: -5, cloud: true),
            item(8, "artwork-coffee", day: -8, shanghai: true),
            item(9, "artwork-coffee", day: -8, unknown: true),
            item(10, "demo-receipt", day: -10, screenshot: true, unknown: true),
            item(11, "demo-ticket", day: -10, screenshot: true, unknown: true),
            item(12, "artwork-mountain", day: -15, live: true, shanghai: true)
        ]
        // Explicit synthetic content and metadata for demonstrating filters, not
        // recognition results or photo EXIF. Production always uses Vision/PhotoKit.
        for i in items.indices {
            let id = items[i].id
            let people = ["demo-3", "demo-4", "demo-5"].contains(id)
            let tags: Set<PhotoContentTag> = ["demo-8", "demo-9"].contains(id) ? [.food]
                : (["demo-10", "demo-11"].contains(id) ? [.text] : (people ? [] : [.nature]))
            items[i].contentClassification = PhotoContentClassification(hasPeople: people, tags: tags)
            items[i].isPortrait = id == "demo-3"
            items[i].isPanorama = id == "demo-6"
        }
        // Explicit synthetic metadata for demonstrating filters, not photo EXIF.
        for i in items.indices {
            if items[i].latitude != nil {
                let shanghai = items[i].longitude == 121.4737
                items[i].place = PhotoPlace(names: [
                    PlaceName(level: .country, name: "中国", englishName: "China"),
                    PlaceName(level: .city, name: shanghai ? "上海" : "杭州", englishName: shanghai ? "Shanghai" : "Hangzhou"),
                    PlaceName(level: .district, name: shanghai ? "黄浦区" : "西湖区", englishName: shanghai ? "Huangpu" : "Xihu")
                ])
            }
            switch i {
            case 0...4:
                items[i].pixelWidth = 5712
                items[i].pixelHeight = 4284
                items[i].camera = CameraMetadata(status: .identified, make: "Apple", model: "iPhone 17 Pro",
                    details: CameraDetails(format: "HEIC", lens: "iPhone 17 Pro 6.765mm f/1.78",
                                           focalLength35mm: i < 2 ? 24 : 48, iso: i < 2 ? 80 : 250))
            case 5...7:
                items[i].pixelWidth = 7008
                items[i].pixelHeight = 4672
                items[i].camera = CameraMetadata(status: .identified, make: "Sony", model: "ILCE-7M4",
                    details: CameraDetails(format: "JPEG", lens: "FE 24-70mm F2.8 GM",
                                           focalLength35mm: i < 7 ? 35 : 70, iso: i < 7 ? 100 : 1600))
            case 8:
                items[i].pixelWidth = 3024
                items[i].pixelHeight = 4032
                items[i].camera = CameraMetadata(status: .identified, make: "Apple", model: "iPhone 13",
                    details: CameraDetails(format: "HEIC", lens: "iPhone 13 5.1mm f/1.6", focalLength35mm: 26, iso: 400))
            case 9...10:
                items[i].pixelWidth = 1179
                items[i].pixelHeight = 2556
                items[i].camera = CameraMetadata(status: .noMetadata, details: CameraDetails(format: "PNG"))
            default: break
            }
            items[i].albums = items[i].isScreenshot ? [] : [PhotoAlbum(id: i < 8 ? "demo-travel" : "demo-saved", name: i < 8 ? "旅行样例" : "保存样例")]
        }
        items[2].burstID = "demo-burst"
        items[3].burstID = "demo-burst"
        return items.sorted { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) }
    }()

    static let groups = [
        PhotoGroup(id: "demo-duplicate-1", kind: .duplicate, memberIDs: ["demo-1", "demo-2"], suggestedKeepID: "demo-1", reason: "已收藏 · 演示分组"),
        PhotoGroup(id: "demo-similar-1", kind: .similar, memberIDs: ["demo-3", "demo-4", "demo-5"], suggestedKeepID: "demo-3", reason: "已收藏 · 演示分组"),
        PhotoGroup(id: "demo-similar-2", kind: .similar, memberIDs: ["demo-6", "demo-7"], suggestedKeepID: "demo-6", reason: "预览可用 · 演示分组")
    ]
}
