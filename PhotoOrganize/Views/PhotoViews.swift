import SwiftUI
import PhotosUI
import AVKit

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
                    DemoScreenshot(ticket: photo.demoResource == "demo-ticket")
                } else if photo.demoResource == "artwork-sunrise" {
                    LakePostcard()
                } else if let resource = photo.demoResource {
                    DemoArtwork(resource: resource)
                } else if let image, loadedPhotoID == photo.id {
                    Image(uiImage: image).resizable()
                        .aspectRatio(contentMode: fit ? .fit : .fill)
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

/// Original demonstration illustration, drawn in a fixed landscape composition.
private struct LakePostcard: View {
    var body: some View {
        Canvas { context, size in
            let scale = max(size.width / 600, size.height / 360)
            context.translateBy(x: (size.width - 600 * scale) / 2, y: (size.height - 360 * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            let sky = Gradient(colors: [
                Color(red: 0.56, green: 0.71, blue: 0.72),
                Color(red: 0.97, green: 0.83, blue: 0.65),
                Color(red: 0.98, green: 0.74, blue: 0.53)
            ])
            context.fill(Path(CGRect(x: 0, y: 0, width: 600, height: 360)),
                         with: .linearGradient(sky, startPoint: .zero, endPoint: CGPoint(x: 210, y: 240)))
            context.fill(Path(ellipseIn: CGRect(x: 382, y: 106, width: 41, height: 41)),
                         with: .color(Color(red: 1, green: 0.91, blue: 0.72)))

            func ridge(_ points: [CGPoint], color: Color) {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: 360))
                path.addLines(points)
                path.addLine(to: CGPoint(x: 600, y: 360))
                path.closeSubpath()
                context.fill(path, with: .color(color))
            }
            ridge([.init(x: 0, y: 158), .init(x: 65, y: 140), .init(x: 127, y: 151),
                   .init(x: 197, y: 115), .init(x: 231, y: 123), .init(x: 269, y: 112),
                   .init(x: 342, y: 143), .init(x: 394, y: 158), .init(x: 491, y: 126),
                   .init(x: 545, y: 143), .init(x: 600, y: 137)],
                  color: Color(red: 0.52, green: 0.61, blue: 0.61).opacity(0.65))
            ridge([.init(x: 0, y: 145), .init(x: 66, y: 155), .init(x: 99, y: 151),
                   .init(x: 170, y: 170), .init(x: 213, y: 165), .init(x: 285, y: 186),
                   .init(x: 359, y: 179), .init(x: 457, y: 155), .init(x: 494, y: 159),
                   .init(x: 553, y: 140), .init(x: 600, y: 149)],
                  color: Color(red: 0.35, green: 0.49, blue: 0.49))
            let water = Gradient(colors: [Color(red: 0.83, green: 0.78, blue: 0.64),
                                          Color(red: 0.45, green: 0.62, blue: 0.60)])
            context.fill(Path(CGRect(x: 0, y: 192, width: 600, height: 168)),
                         with: .linearGradient(water, startPoint: CGPoint(x: 300, y: 192),
                                              endPoint: CGPoint(x: 300, y: 360)))
            for i in 0..<22 {
                let step = CGFloat(i)
                let width = 7 + step * 2.7
                let x = 403 + sin(step * 1.8) * (4 + step * 0.65)
                let y = 194 + step * 2 + step * step * 0.18
                context.fill(Path(ellipseIn: CGRect(x: x - width / 2, y: y, width: width, height: 1 + step * 0.06)),
                             with: .color(.white.opacity(0.40 - Double(i) * 0.01)))
            }
            let silhouette = Color(red: 0.16, green: 0.27, blue: 0.26)
            var boat = Path()
            boat.move(to: CGPoint(x: 218, y: 247))
            boat.addQuadCurve(to: CGPoint(x: 258, y: 246), control: CGPoint(x: 234, y: 251))
            boat.addQuadCurve(to: CGPoint(x: 218, y: 247), control: CGPoint(x: 233, y: 258))
            context.fill(boat, with: .color(silhouette))
            var sail = Path()
            sail.addLines([CGPoint(x: 239, y: 214), CGPoint(x: 239, y: 246), CGPoint(x: 220, y: 245)])
            sail.closeSubpath()
            context.fill(sail, with: .color(Color(red: 0.98, green: 0.91, blue: 0.75)))
        }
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

/// Pinch-to-zoom and double-tap detail viewer so users can inspect focus and sharpness.
@Observable final class PhotoZoom {
    var scale: CGFloat = 1
    var baseScale: CGFloat = 1
    var offset: CGSize = .zero
    var lastOffset: CGSize = .zero
}

struct ZoomablePhotoStage<Content: View>: View {
    var showsZoomControl = false
    var linkedZoom: PhotoZoom?
    @ViewBuilder var content: () -> Content
    @State private var localZoom = PhotoZoom()
    private var zoom: PhotoZoom { linkedZoom ?? localZoom }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            content()
                .frame(width: geometry.size.width, height: geometry.size.height)
                .scaleEffect(zoom.scale)
                .offset(zoom.offset)
                .contentShape(Rectangle())
                .gesture(
                    MagnifyGesture()
                        .onChanged { value in
                            let proposed = zoom.baseScale * value.magnification
                            zoom.scale = min(4, max(1, proposed))
                        }
                        .onEnded { _ in
                            if zoom.scale <= 1.05 {
                                resetZoom()
                            } else {
                                zoom.baseScale = zoom.scale
                            }
                        }
                )
                .simultaneousGesture(
                    DragGesture(minimumDistance: 10)
                        .onChanged { value in
                            guard zoom.scale > 1.05 else { return }
                            let maxX = geometry.size.width * (zoom.scale - 1) * 0.5
                            let maxY = geometry.size.height * (zoom.scale - 1) * 0.5
                            zoom.offset = CGSize(
                                width: min(maxX, max(-maxX, zoom.lastOffset.width + value.translation.width)),
                                height: min(maxY, max(-maxY, zoom.lastOffset.height + value.translation.height))
                            )
                        }
                        .onEnded { _ in zoom.lastOffset = zoom.offset },
                    including: zoom.scale > 1.05 ? .all : .none
                )
                .onTapGesture(count: 2) {
                    toggleZoom()
                }
                .overlay(alignment: .bottomTrailing) {
                    if showsZoomControl {
                        Button(action: toggleZoom) {
                            Image(systemName: zoom.scale > 1.05 ? "minus.magnifyingglass" : "plus.magnifyingglass")
                                .frame(width: 44, height: 44).kachaControl(in: Circle())
                        }
                        .accessibilityLabel(zoom.scale > 1.05 ? L("还原大小") : L("放大照片"))
                        .padding(8)
                    }
                }
        }
        .clipped()
    }

    private func toggleZoom() {
        if zoom.scale > 1.05 { resetZoom() }
        else {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.1)) {
                zoom.scale = 2.4; zoom.baseScale = zoom.scale
            }
        }
    }

    private func resetZoom() {
        withAnimation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.08)) {
            zoom.scale = 1; zoom.baseScale = 1; zoom.offset = .zero; zoom.lastOffset = .zero
        }
    }
}

struct PhotoDetailView: View {
    let photo: PhotoItem
    var protectedPreview = false
    var showsDayContext = false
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
                            PhotoImage(photo: photo, fit: true, allowNetwork: allowNetwork, tracksViewing: !protectedPreview)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(KachaPalette.glassRow)
                .clipShape(.rect(cornerRadius: 24))
                .padding(.horizontal, 8)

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
                        if !protectedPreview { SourceTagMenu(photoID: photo.id) }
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
                .kachaDock()
            }
            .background(KachaAmbientBackdrop(overridePhoto: photo))
            .navigationTitle(L("查看照片")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if showsDayContext, !photo.isVideo, !store.isProtected(photo.id), store.hasPhoto(photo.id) {
                    ToolbarItem(placement: .topBarTrailing) {
                        NavigationLink { FaceLabelView(photo: photo) } label: {
                            Label(L("标记人物"), systemImage: "person.crop.circle.badge.plus")
                        }
                        .accessibilityIdentifier("detail.people")
                        .simultaneousGesture(TapGesture().onEnded { player?.pause() })
                    }
                }
                if showsDayContext, let date = photo.createdAt, !store.isProtected(photo.id), store.hasPhoto(photo.id) {
                    ToolbarItem(placement: .topBarLeading) {
                        NavigationLink {
                            DayContextView(anchor: photo, date: date)
                        } label: {
                            Text(L("查看当天"))
                        }
                        .accessibilityIdentifier("detail.day")
                        .simultaneousGesture(TapGesture().onEnded { player?.pause() })
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button(L("完成")) { dismiss() } }
            }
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
            defer {
                // A released or cancelled request must never leave the button spinning.
                if liveRequest == token { liveLoading = false; liveTask = nil }
            }
            if photo.isLive {
                let result = await store.library.livePhoto(for: requestedPhotoID, allowNetwork: allowNetwork)
                guard !Task.isCancelled, liveRequest == token else { return }
                guard store.library.canAccess(requestedPhotoID) else {
                    status = L("照片当前不在可访问范围内，原选择仍已保存。")
                    return
                }
                live = result
                loadedLivePhotoID = requestedPhotoID
                status = result == nil ? L("动态内容暂不可用，可以保存到待复核后继续整理。") : L("长按照片播放实况")
            } else {
                let result = await store.library.video(for: requestedPhotoID, allowNetwork: allowNetwork)
                guard !Task.isCancelled, liveRequest == token else { return }
                guard store.library.canAccess(requestedPhotoID) else {
                    status = L("照片当前不在可访问范围内，原选择仍已保存。")
                    return
                }
                player?.pause()
                player = result.map { AVPlayer(playerItem: AVPlayerItem(asset: $0)) }
                status = result == nil ? L("视频暂不可用，可以保存到待复核后继续整理。") : L("视频已就绪")
            }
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

/// A filmstrip keeps the swipe deck stationary. No decision actions or network loads.
private struct DayContextView: View {
    let anchor: PhotoItem
    let date: Date
    @Environment(AppStore.self) private var store
    @State private var selection: String?
    @State private var preview = AsyncDerivedState<Request, [PhotoItem]>()
    private struct Request: Equatable, Sendable {
        let revision: UInt64
        let session: UUID?
    }

    var body: some View {
        let request = Request(revision: store.scopeRevision, session: store.session?.id)
        Group {
            // Each place or content record a background read resolves moves the
            // revision. The strip stays on screen while the day is re-read, so
            // a photo the user is zooming into never collapses into a spinner.
            if let items = preview.output {
                if items.isEmpty {
                    ContentUnavailableView(L("照片当前无法访问"), systemImage: "photo.badge.exclamationmark")
                } else if items.count == 1 {
                    ContentUnavailableView(L("当天没有其他符合条件的照片"), systemImage: "calendar")
                } else {
                    viewer(items)
                }
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(KachaAmbientBackdrop())
        .navigationTitle(LDate(date)).navigationBarTitleDisplayMode(.inline)
        .task(id: request) {
            let catalog = store.catalog, session = store.session, current = anchor
            await preview.update(query: request) { catalog.dayContext(for: current, session: session) }
        }
    }

    private func viewer(_ items: [PhotoItem]) -> some View {
        let index = items.firstIndex { $0.id == (selection ?? anchor.id) }
            ?? items.firstIndex { $0.id == anchor.id } ?? 0
        let item = items[index]
        return VStack(spacing: 14) {
            ZoomablePhotoStage(showsZoomControl: true) {
                PhotoImage(photo: item, fit: true)
            }
            .id(item.id)
            .clipShape(.rect(cornerRadius: 20))
            .padding(.horizontal, 12)
            HStack {
                Text(item.createdAt ?? date, style: .time)
                Spacer()
                Text(L("第 %@ 张 / 共 %@ 张", String(index + 1), String(items.count)))
                    .accessibilityIdentifier("day.position")
            }
            .font(.subheadline.weight(.medium)).monospacedDigit()
            .padding(.horizontal, 20)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 8) {
                        ForEach(items) { photo in
                            Button {
                                selection = photo.id
                                proxy.scrollTo(photo.id, anchor: .center)
                            } label: {
                                PhotoImage(photo: photo, thumbnailSize: 220)
                                    .frame(width: 68, height: 76)
                                    .clipShape(.rect(cornerRadius: 10))
                                    .overlay(alignment: .bottomLeading) {
                                        if photo.id == anchor.id {
                                            Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.white)
                                                .padding(5).background(.black.opacity(0.62), in: Circle()).padding(4)
                                        }
                                    }
                                    .padding(3)
                                    .overlay {
                                        if photo.id == item.id {
                                            RoundedRectangle(cornerRadius: 13).stroke(KachaPalette.accent, lineWidth: 2)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel((photo.id == anchor.id ? L("当前照片") + " " : "") + LDate(photo.createdAt ?? date, time: true))
                            .accessibilityAddTraits(photo.id == item.id ? .isSelected : [])
                            .accessibilityIdentifier("day.photo.\(photo.id)")
                            .id(photo.id)
                        }
                    }.padding(.horizontal, 14)
                }
                .frame(height: 88)
                .onAppear { proxy.scrollTo(item.id, anchor: .center) }
            }
            Text(L("仅供查看，不改变本轮进度。"))
                .font(.footnote).foregroundStyle(KachaPalette.secondary)
                .multilineTextAlignment(.center).padding(.horizontal)
        }
        .padding(.vertical, 12)
    }
}
