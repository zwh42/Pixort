import SwiftUI
import PhotosUI
import AVKit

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

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var fullScreen = false

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                let width = max(1, proxy.size.width - 24)
                let extraControls = photo.demoResource == nil || photo.isLive || photo.isVideo
                let room = proxy.size.height - (extraControls ? 204 : 150)
                let height = min(max(210, room), max(190, width / photo.printAspectRatio))
                ScrollView {
                    VStack(spacing: 14) {
                        photoStage
                            .frame(width: min(width, max(116, height * photo.printAspectRatio)), height: height)
                            .clipShape(.rect(cornerRadius: 18))
                            .padding(.horizontal, 12)
                        details.padding(.horizontal, 20)
                    }
                    .frame(minHeight: proxy.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !protectedPreview && !store.isProtected(photo.id) {
                    detailActions
                }
            }
            .accessibilityHidden(fullScreen)
            .fullScreenCover(isPresented: $fullScreen) {
                FullPhotoViewer(photo: photo, allowNetwork: allowNetwork)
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
                            Label(L("查看当天"), systemImage: "calendar")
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
            if photo.demoResource == nil, !store.media.canAccess(photo.id) {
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

    @ViewBuilder private var photoStage: some View {
        if let player { VideoPlayer(player: player) }
        else if let live, loadedLivePhotoID == photo.id { NativeLivePhoto(photo: live) }
        else {
            ZoomablePhotoStage(aspect: photo.printAspectRatio, showsZoomControl: true) {
                PhotoImage(photo: photo, fit: true, allowNetwork: allowNetwork, tracksViewing: !protectedPreview && !fullScreen,
                           printCorners: 18)
            }
            .overlay(alignment: .bottomLeading) {
                Button { fullScreen = true } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 18, weight: .medium)).frame(width: 44, height: 44)
                        .kachaControl(in: Circle())
                }
                .accessibilityLabel(L("查看完整照片")).accessibilityIdentifier("detail.fullScreen").padding(8)
            }
        }
    }

    private var details: some View {
        let current = store.photo(photo.id) ?? photo
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 8))
        return VStack(alignment: .leading, spacing: 8) {
            layout {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(current.createdAt.map { LDate($0, time: true) } ?? L("日期未知"))
                            .font(.headline).foregroundStyle(KachaPalette.ink)
                            .accessibilityAddTraits(.isHeader)
                        if current.isFavorite {
                            Image(systemName: "heart.fill")
                                .foregroundStyle(KachaPalette.danger).accessibilityLabel(L("系统已收藏"))
                        }
                    }
                    if let place = current.place?.names.last?.title {
                        Label(place, systemImage: "mappin").font(.subheadline)
                    } else if current.latitude == nil {
                        Text(L("无位置信息")).font(.subheadline)
                    }
                }
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                if !protectedPreview {
                    SourceTagMenu(photoID: photo.id)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(KachaPalette.accent)
                }
            }
            Divider()
            layout {
                if current.demoResource != nil {
                    Text(L("示例参数")).font(.caption.weight(.medium))
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .foregroundStyle(KachaPalette.accent)
                        .background(KachaPalette.accentSoft, in: .rect(cornerRadius: 5))
                        .fixedSize(horizontal: true, vertical: false)
                }
                MediaFacts(photo: current)
            }
            if let camera = current.camera?.title, !current.isScreenshot {
                Text(camera).font(.footnote)
            }
            if let tags = current.sourceTags, !tags.isEmpty {
                Text(L("你标记的：%@", tags.map(\.title).sorted().joined(separator: "、")))
                    .font(.footnote.weight(.medium)).foregroundStyle(KachaPalette.accent)
            }
            if let status {
                Text(status).font(.footnote.weight(.medium)).foregroundStyle(KachaPalette.ink)
            }
            if current.isLive || current.isVideo || current.demoResource == nil {
                mediaControls
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(KachaPalette.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var mediaControls: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
        return layout {
            if photo.isLive || photo.isVideo {
                Button {
                    if photo.demoResource != nil {
                        status = L("这是实况交互样例。连接系统相册后可播放真实 Live Photo。")
                    } else { loadMedia(allowNetwork: false) }
                } label: {
                    if liveLoading { ProgressView() }
                    else { Label(photo.isLive ? L("播放本地实况") : L("播放本地视频"), systemImage: "play.circle") }
                }.disabled(liveLoading).frame(minHeight: 44)
            }
            if photo.demoResource == nil {
                Button {
                    allowNetwork = true
                    if photo.isLive || photo.isVideo { loadMedia(allowNetwork: true) }
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Label(L("联网加载清晰内容"), systemImage: "icloud.and.arrow.down")
                        Text(L("可能需要从 iCloud 下载")).font(.caption).foregroundStyle(KachaPalette.secondary)
                    }
                    .frame(minHeight: 44)
                }
                .disabled(!store.isOnline || liveLoading)
            }
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(KachaPalette.accent)
    }

    private var detailActions: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            Button {
                if store.protect(photo) { KachaHaptics.success(); dismiss() }
            } label: {
                Label(L("保护照片"), systemImage: "shield").frame(maxWidth: .infinity, minHeight: 26)
            }
            .accessibilityIdentifier("detail.protect")
            Button {
                if showsDayContext {
                    store.decideFromHome(.later, photoID: photo.id, source: store.source, sessionID: store.session?.id)
                    guard store.pendingQueue.record(source: store.source, id: photo.id)?.intent == .later else { return }
                } else {
                    guard store.deferPhoto(photo, reason: photo.isLive || photo.isVideo ? .needsMedia : .needsPreview) else { return }
                }
                KachaHaptics.selection()
                dismiss()
            } label: {
                Label(L("稍后再看"), systemImage: "clock").frame(maxWidth: .infinity, minHeight: 26)
            }
            .accessibilityIdentifier("detail.defer")
        }
        .buttonStyle(KachaButtonStyle())
        .padding(.horizontal, 18).padding(.vertical, 10)
        .kachaDock()
        .disabled(!store.hasPhoto(photo.id))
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
                let result = await store.media.livePhoto(for: requestedPhotoID, allowNetwork: allowNetwork)
                guard !Task.isCancelled, liveRequest == token else { return }
                guard store.media.canAccess(requestedPhotoID) else {
                    status = L("照片当前不在可访问范围内，原选择仍已保存。")
                    return
                }
                live = result
                loadedLivePhotoID = requestedPhotoID
                status = result == nil ? L("动态内容暂不可用。") : L("长按照片播放实况")
            } else {
                let result = await store.media.video(for: requestedPhotoID, allowNetwork: allowNetwork)
                guard !Task.isCancelled, liveRequest == token else { return }
                guard store.media.canAccess(requestedPhotoID) else {
                    status = L("照片当前不在可访问范围内，原选择仍已保存。")
                    return
                }
                player?.pause()
                player = result.map { AVPlayer(playerItem: AVPlayerItem(asset: $0)) }
                status = result == nil ? L("视频暂不可用。") : L("视频已就绪")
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

/// Keep every corner visible. Controls sit outside the image bounds, even
/// when an edge of the image is the point of interest.
private struct FullPhotoViewer: View {
    let photo: PhotoItem
    let allowNetwork: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var zoom = PhotoZoom()

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44).kachaControl(in: Circle())
                }
                .accessibilityLabel(L("关闭全屏")).accessibilityIdentifier("detail.closeFullScreen")
                Spacer()
                Button {
                    zoom.displacement = .zero
                    zoom.scale = zoom.scale > 1.05 ? 1 : 2.4
                } label: {
                    Image(systemName: zoom.scale > 1.05 ? "minus.magnifyingglass" : "plus.magnifyingglass")
                        .frame(width: 44, height: 44).kachaControl(in: Circle())
                }.accessibilityLabel(zoom.scale > 1.05 ? L("还原大小") : L("放大照片"))
                    .accessibilityIdentifier("detail.fullScreenZoom")
            }
            .font(.system(size: 18, weight: .semibold)).padding(.horizontal, 16)
            ZoomablePhotoStage(aspect: photo.printAspectRatio, linkedZoom: zoom) {
                PhotoImage(photo: photo, fit: true, allowNetwork: allowNetwork, thumbnailSize: 2600)
            }
        }
        .padding(.top, 6).padding(.bottom, 12)
        .background(Color.black.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .tint(.white)
        .accessibilityAction(.escape) { dismiss() }
    }
}
