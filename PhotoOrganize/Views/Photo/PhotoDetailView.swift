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
                                Text(verbatim: "\(photo.pixelWidth) × \(photo.pixelHeight)").monospacedDigit()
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
                status = result == nil ? L("动态内容暂不可用，可以保存到待复核后继续整理。") : L("长按照片播放实况")
            } else {
                let result = await store.media.video(for: requestedPhotoID, allowNetwork: allowNetwork)
                guard !Task.isCancelled, liveRequest == token else { return }
                guard store.media.canAccess(requestedPhotoID) else {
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
