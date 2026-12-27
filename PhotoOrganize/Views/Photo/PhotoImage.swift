import SwiftUI

private struct SwipePreheat: ViewModifier {
    @Environment(AppStore.self) private var store
    let ids: [String]
    private struct Window: Equatable {
        let ids: [String]
        let revision: UUID
    }

    func body(content: Content) -> some View {
        content
            .task(id: Window(ids: ids, revision: store.previewEpoch)) {
                guard !Task.isCancelled else { return }
                store.preheatPreviews(for: ids, size: PhotoImage.swipePreviewSize)
            }
            .onDisappear { store.preheatPreviews(for: [], size: PhotoImage.swipePreviewSize) }
    }
}

extension View {
    func preheatSwipePreviews(_ ids: [String]) -> some View {
        modifier(SwipePreheat(ids: ids))
    }
}

struct PhotoImage: View {
    static let swipePreviewSize = CGSize(width: 1400, height: 1400)

    private struct PreviewRequest: Equatable {
        let id: String
        let size: CGSize
        let allowNetwork: Bool
        let epoch: UUID
    }

    let photo: PhotoItem
    var fit = false
    var allowNetwork = false
    var thumbnailSize: CGFloat? = nil
    var tracksViewing = false
    var printCorners: CGFloat = 0
    var onPreview: ((String, Bool) -> Void)? = nil
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppStore.self) private var store
    @State private var image: UIImage?
    @State private var loading = true
    @State private var loadedPhotoID: String?
    @State private var activeRequest: UUID?

    private var previewSize: CGSize {
        if fit, thumbnailSize == nil { return Self.swipePreviewSize }
        let side = thumbnailSize ?? 420
        return CGSize(width: side, height: side)
    }

    var body: some View {
        let request = PreviewRequest(id: photo.id, size: previewSize, allowNetwork: allowNetwork, epoch: store.previewEpoch)
        GeometryReader { geometry in
            Group {
                if photo.demoResource == nil && !store.hasPhoto(photo.id) {
                    Text(L("照片当前无法访问")).font(.caption).foregroundStyle(.secondary)
                } else if photo.demoResource?.hasPrefix("demo-") == true {
                    DemoScreenshot(ticket: photo.demoResource == "demo-ticket", fit: fit, cornerRadius: printCorners)
                } else if let resource = photo.demoResource {
                    Image(resource).resizable().aspectRatio(contentMode: fit ? .fit : .fill)
                        .clipShape(.rect(cornerRadius: printCorners))
                } else if let image, loadedPhotoID == photo.id {
                    Image(uiImage: image).resizable().aspectRatio(contentMode: fit ? .fit : .fill)
                        .clipShape(.rect(cornerRadius: printCorners))
                } else {
                    VStack(spacing: 8) {
                        if loading || loadedPhotoID != photo.id { ProgressView() }
                        else { Image(systemName: "photo").font(.title2).foregroundStyle(KachaPalette.tertiary) }
                        if !loading, loadedPhotoID == photo.id {
                            Text(L("预览暂不可用")).font(.caption).foregroundStyle(KachaPalette.secondary)
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(KachaPalette.surface)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .task(id: request) {
            guard photo.demoResource == nil else {
                onPreview?(photo.id, !photo.isCloudPlaceholder)
                return
            }
            let token = UUID()
            let requestedPhotoID = photo.id
            activeRequest = token
            loading = true
            if loadedPhotoID != requestedPhotoID { image = nil; loadedPhotoID = nil }
            let loadedImage = await store.preview(for: photo, size: request.size, allowNetwork: request.allowNetwork)
            guard !Task.isCancelled, activeRequest == token else { return }
            image = loadedImage
            loadedPhotoID = requestedPhotoID
            loading = false
            onPreview?(requestedPhotoID, loadedImage != nil)
        }
        .background {
            if tracksViewing, scenePhase == .active,
               (photo.demoResource != nil && !photo.isCloudPlaceholder) || (image != nil && loadedPhotoID == photo.id) {
                Color.clear.task(id: photo.id) {
                    do { try await Task.sleep(for: .seconds(2)) } catch { return }
                    store.recordViewedPhoto(photo.id)
                }
            }
        }
        .accessibilityLabel(photo.isLive ? L("实况照片") : photo.subtitle)
    }
}
