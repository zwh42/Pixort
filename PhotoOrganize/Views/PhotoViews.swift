import SwiftUI
import PhotosUI
import AVKit

struct PhotoImage: View {
    let photo: PhotoItem
    var fit = false
    var allowNetwork = false
    var thumbnailSize: CGFloat? = nil
    @Environment(AppStore.self) private var store
    @State private var image: UIImage?
    @State private var loading = true
    @State private var loadedPhotoID: String?
    @State private var activeRequest: UUID?

    private var previewSize: CGFloat { thumbnailSize ?? (fit ? 1400 : 420) }
    private var requestKey: String { "\(photo.id)-\(allowNetwork)-\(previewSize)-\(store.previewEpoch)" }

    var body: some View {
        GeometryReader { geometry in
            Group {
                if photo.demoResource == nil && store.photo(photo.id) == nil {
                    Text(L("照片当前无法访问")).font(.caption).foregroundStyle(.secondary)
                } else if photo.demoResource?.hasPrefix("demo-") == true {
                    DemoScreenshot(ticket: photo.demoResource == "demo-ticket")
                } else if let resource = photo.demoResource {
                    DemoArtwork(resource: resource)
                } else if let image, loadedPhotoID == photo.id {
                    Image(uiImage: image).resizable()
                        .aspectRatio(contentMode: fit ? .fit : .fill)
                } else {
                    VStack(spacing: 8) {
                        if loading || loadedPhotoID != photo.id { ProgressView() }
                        else { Image(systemName: "photo").font(.title2) }
                        if !loading, loadedPhotoID == photo.id {
                            Text(L("预览暂不可用")).font(.caption).foregroundStyle(.secondary)
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(.secondarySystemBackground))
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .task(id: requestKey) {
            let token = UUID()
            let requestedPhotoID = photo.id
            activeRequest = token
            loading = true
            if loadedPhotoID != requestedPhotoID { image = nil; loadedPhotoID = nil }
            guard photo.demoResource == nil else { loading = false; return }
            let loadedImage = await store.preview(for: photo,
                size: CGSize(width: previewSize, height: previewSize), allowNetwork: allowNetwork)
            guard !Task.isCancelled, activeRequest == token else { return }
            image = loadedImage
            loadedPhotoID = requestedPhotoID
            loading = false
        }
        .accessibilityLabel(photo.isLive ? L("实况照片") : photo.subtitle)
    }
}

/// Original, app-drawn sample artwork. Demo data never includes third-party photos.
private struct DemoArtwork: View {
    let resource: String

    private var palette: (Color, Color, Color, String) {
        switch resource {
        case "artwork-city":
            return (Color(red: 0.78, green: 0.90, blue: 0.88), Color(red: 0.24, green: 0.48, blue: 0.48), Color(red: 0.95, green: 0.69, blue: 0.41), "building.2.fill")
        case "artwork-mountain":
            return (Color(red: 0.73, green: 0.82, blue: 0.88), Color(red: 0.24, green: 0.39, blue: 0.55), Color(red: 0.96, green: 0.86, blue: 0.68), "mountain.2.fill")
        case "artwork-coffee":
            return (Color(red: 0.91, green: 0.82, blue: 0.68), Color(red: 0.48, green: 0.36, blue: 0.30), Color(red: 0.98, green: 0.93, blue: 0.81), "cup.and.saucer.fill")
        default:
            return (Color(red: 0.93, green: 0.78, blue: 0.68), Color(red: 0.65, green: 0.36, blue: 0.35), Color(red: 0.99, green: 0.89, blue: 0.62), "sun.horizon.fill")
        }
    }

    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            ZStack {
                LinearGradient(colors: [palette.0, palette.1], startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle()
                    .fill(palette.2.opacity(0.78))
                    .frame(width: side * 0.76, height: side * 0.76)
                    .offset(x: side * 0.27, y: -side * 0.29)
                Circle()
                    .stroke(.white.opacity(0.28), lineWidth: max(1, side * 0.006))
                    .frame(width: side * 0.95, height: side * 0.95)
                    .offset(x: side * 0.27, y: -side * 0.29)
                Image(systemName: palette.3)
                    .font(.system(size: side * 0.43, weight: .ultraLight))
                    .foregroundStyle(.white.opacity(0.88))
                    .shadow(color: .black.opacity(0.08), radius: side * 0.04, y: side * 0.03)
                if side >= 80 {
                    HStack {
                        Text("PIXORT")
                            .font(.system(size: max(8, side * 0.042), weight: .semibold))
                            .tracking(side * 0.007)
                        Spacer()
                        Circle().frame(width: max(3, side * 0.018))
                    }
                    .foregroundStyle(.white.opacity(0.77))
                    .padding(side * 0.08)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
    }
}

private struct DemoScreenshot: View {
    let ticket: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(ticket ? L("旅行计划") : L("购物清单")).font(.title2.bold())
            Divider()
            ForEach(ticket ? [L("周五出发"), L("杭州 · 西湖"), L("记得带相机"), L("周日返程")] : [L("咖啡豆"), L("面包"), L("牛奶"), L("苹果")], id: \.self) { line in
                Label(line, systemImage: ticket ? "circle" : "square").font(.body)
            }
            Spacer()
            Text(L("演示截图")).font(.caption).foregroundStyle(.secondary)
        }.padding(22).frame(maxWidth: .infinity, alignment: .leading).background(.white).environment(\.colorScheme, .light)
    }
}

struct PhotoTile: View {
    let photo: PhotoItem
    var decision: PhotoDecision?
    var action: () -> Void
    var detail: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        ZStack(alignment: .bottomTrailing) {
            Button(action: action) {
                PhotoImage(photo: photo)
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(shape)
                    .overlay {
                        if decision == .delete {
                            shape.strokeBorder(KachaPalette.dangerFill, lineWidth: 2.5)
                        } else if decision == .keep {
                            shape.strokeBorder(KachaPalette.accent.opacity(0.6), lineWidth: 1.5)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        Group {
                            if decision == .delete {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.title3)
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, KachaPalette.dangerFill)
                            } else if decision == .keep {
                                Image(systemName: "checkmark.shield.fill")
                                    .font(.title3)
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(KachaPalette.onAccent, KachaPalette.accent)
                            } else {
                                Circle()
                                    .strokeBorder(.white.opacity(0.9), lineWidth: 1.5)
                                    .background(Circle().fill(.black.opacity(0.24)))
                                    .frame(width: 22, height: 22)
                            }
                        }
                        .shadow(color: .black.opacity(0.22), radius: 3, y: 1)
                        .padding(6)
                    }
                    .overlay(alignment: .bottomLeading) {
                        if photo.isLive || photo.isFavorite {
                            HStack(spacing: 4) {
                                if photo.isLive { Text("LIVE").font(.caption2.weight(.bold)) }
                                if photo.isFavorite { Image(systemName: "heart.fill").font(.caption2) }
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(.black.opacity(0.55), in: Capsule(style: .continuous))
                            .padding(6)
                        }
                    }
                    .scaleEffect(!reduceMotion && decision == .delete ? 0.94 : 1)
                    .animation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.2), value: decision)
                    // Clipped image content must not intercept controls above
                    // or beside the tile, including the bulk keep action.
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(photo.subtitle)，\(decision == .delete ? L("已选待删") : decision == .keep ? L("已保留") : L("未选择"))")
            .accessibilityAddTraits(decision == .delete ? .isSelected : [])
            .accessibilityIdentifier("photo.\(photo.id)")

            Button(action: detail) {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(.black.opacity(0.54), in: Circle())
                    .frame(width: 44, height: 44, alignment: .bottomTrailing)
                    .padding(5)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("查看照片详情"))
        }
    }
}

/// Similar-group grid tile with unambiguous ✕-to-delete semantics:
/// photos marked with a red ✕ will be deleted on one-tap cleanup; unmarked photos
/// stay bright and are kept (with a green "推荐" tag on the suggested photo).
struct SimilarPhotoTile: View {
    let photo: PhotoItem
    let isMarkedDelete: Bool
    let isRecommended: Bool
    var action: () -> Void
    var detail: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        ZStack(alignment: .bottomTrailing) {
            Button(action: action) {
                PhotoImage(photo: photo)
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        if isMarkedDelete {
                            Color.black.opacity(0.28)
                        }
                    }
                    .clipShape(shape)
                    .overlay {
                        if isMarkedDelete {
                            shape.strokeBorder(KachaPalette.dangerFill, lineWidth: 2.5)
                        } else if isRecommended {
                            shape.strokeBorder(KachaPalette.accent.opacity(0.75), lineWidth: 2)
                        }
                    }
                    .overlay(alignment: .topLeading) {
                        if isRecommended {
                            HStack(spacing: 3) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 9, weight: .bold))
                                Text(L("推荐"))
                                    .font(.caption2.weight(.bold))
                            }
                            .foregroundStyle(.white.opacity(isMarkedDelete ? 0.85 : 1))
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(
                                (isMarkedDelete ? Color.black.opacity(0.50) : KachaPalette.accent),
                                in: Capsule(style: .continuous)
                            )
                            .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
                            .padding(6)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        Group {
                            if isMarkedDelete {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.title3.weight(.semibold))
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, KachaPalette.dangerFill)
                            } else {
                                Circle()
                                    .strokeBorder(.white.opacity(0.92), lineWidth: 1.5)
                                    .background(Circle().fill(.black.opacity(0.24)))
                                    .frame(width: 22, height: 22)
                            }
                        }
                        .shadow(color: .black.opacity(0.22), radius: 3, y: 1)
                        .padding(6)
                    }
                    .overlay(alignment: .bottomLeading) {
                        if photo.isLive || photo.isFavorite {
                            HStack(spacing: 4) {
                                if photo.isLive { Text("LIVE").font(.caption2.weight(.bold)) }
                                if photo.isFavorite { Image(systemName: "heart.fill").font(.caption2) }
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(.black.opacity(0.55), in: Capsule(style: .continuous))
                            .padding(6)
                        }
                    }
                    .scaleEffect(!reduceMotion && isMarkedDelete ? 0.95 : 1)
                    .animation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.2), value: isMarkedDelete)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(photo.subtitle)，\(isRecommended ? "\(L("推荐"))，" : "")\(isMarkedDelete ? L("已标 ✕ 待删") : L("保留"))")
            .accessibilityAddTraits(isMarkedDelete ? .isSelected : [])
            .accessibilityIdentifier("photo.\(photo.id)")

            Button(action: detail) {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(.black.opacity(0.54), in: Circle())
                    .frame(width: 44, height: 44, alignment: .bottomTrailing)
                    .padding(5)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("查看照片详情"))
        }
    }
}

/// Pinch-to-zoom and double-tap detail viewer so users can inspect focus and sharpness.
private struct ZoomablePhotoStage<Content: View>: View {
    @ViewBuilder var content: () -> Content
    @State private var scale: CGFloat = 1
    @State private var baseScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            content()
                .frame(width: geometry.size.width, height: geometry.size.height)
                .scaleEffect(scale)
                .offset(offset)
                .contentShape(Rectangle())
                .gesture(
                    MagnifyGesture()
                        .onChanged { value in
                            let proposed = baseScale * value.magnification
                            scale = min(4, max(1, proposed))
                        }
                        .onEnded { _ in
                            if scale <= 1.05 {
                                resetZoom()
                            } else {
                                baseScale = scale
                            }
                        }
                )
                .simultaneousGesture(
                    DragGesture(minimumDistance: 10)
                        .onChanged { value in
                            guard scale > 1.05 else { return }
                            let maxX = geometry.size.width * (scale - 1) * 0.5
                            let maxY = geometry.size.height * (scale - 1) * 0.5
                            offset = CGSize(
                                width: min(maxX, max(-maxX, lastOffset.width + value.translation.width)),
                                height: min(maxY, max(-maxY, lastOffset.height + value.translation.height))
                            )
                        }
                        .onEnded { _ in lastOffset = offset },
                    including: scale > 1.05 ? .all : .none
                )
                .onTapGesture(count: 2) {
                    if scale > 1.05 {
                        resetZoom()
                    } else {
                        withAnimation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.1)) {
                            scale = 2.4
                            baseScale = 2.4
                        }
                    }
                }
        }
        .clipped()
    }

    private func resetZoom() {
        withAnimation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.08)) {
            scale = 1; baseScale = 1; offset = .zero; lastOffset = .zero
        }
    }
}

struct PhotoDetailView: View {
    let photo: PhotoItem
    var protectedPreview = false
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var allowNetwork = false
    @State private var live: PHLivePhoto?
    @State private var liveLoading = false
    @State private var status: String?
    @State private var liveTask: Task<Void, Never>?
    @State private var liveRequest: UUID?
    @State private var loadedLivePhotoID: String?
    @State private var player: AVPlayer?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Group {
                    if let player { VideoPlayer(player: player) }
                    else if let live, loadedLivePhotoID == photo.id { NativeLivePhoto(photo: live) }
                    else {
                        ZoomablePhotoStage {
                            PhotoImage(photo: photo, fit: true, allowNetwork: allowNetwork)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(KachaPalette.canvas)

                VStack(spacing: 12) {
                    VStack(spacing: 4) {
                        if let date = photo.createdAt {
                            Text(LDate(date, time: true)).font(.subheadline.weight(.semibold))
                        }
                        HStack(spacing: 8) {
                            Text(photo.subtitle)
                            if photo.pixelWidth > 0 && photo.pixelHeight > 0 {
                                Text("· \(photo.pixelWidth)×\(photo.pixelHeight)").monospacedDigit()
                            }
                            if photo.isFavorite { Label(L("已收藏"), systemImage: "heart.fill").foregroundStyle(KachaPalette.danger) }
                            if photo.latitude == nil { Text(L("无位置信息")) }
                        }.font(.caption).foregroundStyle(KachaPalette.secondary)
                        Text(store.photo(photo.id)?.camera?.title ?? L("设备信息待读取"))
                            .font(.caption).foregroundStyle(KachaPalette.secondary)
                        if let tags = store.photo(photo.id)?.sourceTags, !tags.isEmpty {
                            Text(L("你标记的：%@", tags.map(\.title).sorted().joined(separator: "、")))
                                .font(.caption.weight(.medium)).foregroundStyle(KachaPalette.accent)
                                .padding(.horizontal, 10).padding(.vertical, 3)
                                .background(KachaPalette.accentSoft, in: Capsule(style: .continuous))
                        }
                    }

                    if let status {
                        Text(status).font(.footnote).foregroundStyle(KachaPalette.secondary).multilineTextAlignment(.center)
                    }

                    HStack(spacing: 12) {
                        SourceTagMenu(photoID: photo.id)
                        if photo.isLive || photo.isVideo {
                            Button {
                                if photo.demoResource != nil {
                                    status = L("这是实况交互样例。连接系统相册后可播放真实 Live Photo。")
                                } else {
                                    loadMedia(allowNetwork: false)
                                }
                            } label: {
                                if liveLoading { ProgressView() }
                                else { Label(photo.isLive ? L("播放本地实况") : L("播放本地视频"), systemImage: "play.circle") }
                            }.disabled(liveLoading).frame(minHeight: 44)
                        }
                    }.font(.subheadline)

                    if photo.demoResource == nil {
                        VStack(spacing: 3) {
                            Button(L("联网加载清晰内容")) {
                                allowNetwork = true
                                if photo.isLive || photo.isVideo { loadMedia(allowNetwork: true) }
                            }.font(.subheadline.weight(.medium)).frame(minHeight: 40).disabled(!store.isOnline)
                            Text(L("可能需要从 iCloud 下载")).font(.caption2).foregroundStyle(KachaPalette.secondary)
                        }
                    }

                    if !protectedPreview && !store.isProtected(photo.id) {
                        HStack(spacing: 10) {
                            Button {
                                if store.protect(photo) { KachaHaptics.success(); dismiss() }
                            } label: {
                                Label(L("保护照片"), systemImage: "lock.fill").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(KachaButtonStyle())
                            .accessibilityIdentifier("detail.protect")

                            Button {
                                KachaHaptics.selection()
                                store.deferPhoto(photo, reason: photo.isLive || photo.isVideo ? .needsMedia : .needsPreview)
                                status = L("已保存到独立待复核清单，新任务不会覆盖。")
                            } label: {
                                Text(L("保存到待复核，稍后再看")).frame(maxWidth: .infinity)
                            }
                            .buttonStyle(KachaButtonStyle())
                            .accessibilityIdentifier("detail.defer")
                        }
                    }
                }
                .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 16)
                .frame(maxWidth: .infinity)
                .background(KachaFloatingBarBackground())
            }
            .navigationTitle(L("查看照片")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("完成")) { dismiss() } } }
        }
        .onDisappear { cancelLivePhotoRequest(); player?.pause() }
        .onChange(of: store.previewEpoch) { _, _ in
            if photo.demoResource == nil, !store.library.canAccess(photo.id) {
                cancelLivePhotoRequest(); player?.pause(); player = nil; live = nil
                status = L("照片当前不在可访问范围内，原选择仍已保存。")
            }
        }
        .onChange(of: photo.id) { _, _ in
            cancelLivePhotoRequest()
            allowNetwork = false
            live = nil
            loadedLivePhotoID = nil
            status = nil
            player?.pause(); player = nil
        }
    }

    private func loadMedia(allowNetwork: Bool) {
        cancelLivePhotoRequest()
        let token = UUID()
        let requestedPhotoID = photo.id
        liveRequest = token
        liveLoading = true
        status = nil
        liveTask = Task { @MainActor in
            if photo.isLive {
                let result = await store.library.livePhoto(for: requestedPhotoID, allowNetwork: allowNetwork)
                guard !Task.isCancelled, liveRequest == token, store.library.canAccess(requestedPhotoID) else { return }
                live = result
                loadedLivePhotoID = requestedPhotoID
                status = result == nil ? L("动态内容暂不可用，可以保存到待复核后继续整理。") : L("长按照片播放实况")
            } else {
                let result = await store.library.video(for: requestedPhotoID, allowNetwork: allowNetwork)
                guard !Task.isCancelled, liveRequest == token, store.library.canAccess(requestedPhotoID) else { return }
                player?.pause()
                player = result.map { AVPlayer(playerItem: AVPlayerItem(asset: $0)) }
                status = result == nil ? L("视频暂不可用，可以保存到待复核后继续整理。") : L("视频已就绪")
            }
            liveLoading = false
            liveTask = nil
        }
    }

    private func cancelLivePhotoRequest() {
        liveRequest = nil
        liveTask?.cancel()
        liveTask = nil
        liveLoading = false
    }
}

private struct NativeLivePhoto: UIViewRepresentable {
    let photo: PHLivePhoto
    func makeUIView(context: Context) -> PHLivePhotoView {
        let view = PHLivePhotoView()
        view.contentMode = .scaleAspectFit
        return view
    }
    func updateUIView(_ uiView: PHLivePhotoView, context: Context) {
        if uiView.livePhoto !== photo { uiView.livePhoto = photo; uiView.startPlayback(with: .hint) }
    }
    static func dismantleUIView(_ uiView: PHLivePhotoView, coordinator: ()) {
        uiView.stopPlayback()
        uiView.livePhoto = nil
    }
}
