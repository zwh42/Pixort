import SwiftUI

/// Compare only members of the current pool. Closing this sheet returns to
/// the same card, with no choices or suggested removals applied.
struct GroupPreviewView: View {
    let group: PhotoGroup
    let currentID: String
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var detail: PhotoItem?

    @State private var suggestion: (id: String, signal: ShotQuality.Signal)?
    @State private var dismissedGroup = false
    @State private var linked = false
    @Environment(\.scenePhase) private var scenePhase

    private var members: [PhotoItem] {
        guard let current = store.sessionGroups.first(where: { $0.id == group.id }),
              current.memberIDs.contains(currentID), let first = store.photo(currentID) else { return [] }
        let allowed = Set(group.memberIDs)
        return [first] + current.memberIDs.filter { $0 != currentID && allowed.contains($0) }.compactMap(store.photo)
    }

    var body: some View {
        let photos = members
        NavigationStack {
            Group {
                if dismissedGroup {
                    ContentUnavailableView {
                        Label(L("已忽略这组照片"), systemImage: "checkmark.circle")
                    } description: {
                        Text(L("照片和整理进度未改变。可在设置中恢复。"))
                    } actions: {
                        Button(L("撤销忽略")) {
                            if store.correctSimilarity(group, restore: true) { dismissedGroup = false }
                        }.accessibilityIdentifier("group.restore")
                    }
                } else if linked && photos.count > 1 {
                    LinkedComparison(photos: photos, suggestion: suggestion)
                } else if photos.count > 1 {
                    ScrollView {
                        LazyVStack(spacing: 20) {
                            ForEach(Array(photos.enumerated()), id: \.element.id) { index, photo in
                                GroupPhotoPanel(
                                    photo: photo, current: photo.id == currentID,
                                    position: L("第 %@ 张 / 共 %@ 张", String(index + 1), String(photos.count)),
                                    signal: suggestion?.id == photo.id ? suggestion?.signal : nil,
                                    showDetail: { detail = photo }
                                )
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.top, 8)
                        .padding(.bottom, 20)
                    }
                    .accessibilityIdentifier("similar.photos")
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        if group.kind == .similar {
                            Button {
                                if store.correctSimilarity(group, restore: false) { dismissedGroup = true }
                            } label: {
                                Label(L("忽略这个分组"), systemImage: "rectangle.on.rectangle.slash")
                                    .font(.footnote.weight(.medium)).foregroundStyle(KachaPalette.secondary)
                                    .frame(minHeight: 44)
                            }
                            .accessibilityIdentifier("group.dismiss")
                            .kachaDock()
                        }
                    }
                } else {
                    ContentUnavailableView(L("照片当前无法访问"), systemImage: "photo.badge.exclamationmark")
                }
            }
            .background(KachaAmbientBackdrop())
            .navigationTitle(L("组内比较")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if photos.count > 1 && !dismissedGroup {
                    ToolbarItem(placement: .primaryAction) {
                        Button(linked ? L("列表") : L("联动对比")) { linked.toggle() }
                            .accessibilityIdentifier("group.link")
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("返回")) { dismiss() }.accessibilityIdentifier("group.close")
                }
            }
        }
        .task(id: QualityQuery(ids: photos.map(\.id), epoch: store.previewEpoch, active: scenePhase == .active), priority: .utility) {
            suggestion = nil
            guard scenePhase == .active, group.kind == .similar, (2...30).contains(photos.count),
                  photos.allSatisfy({ !$0.isVideo && !$0.isScreenshot && $0.demoResource == nil }) else { return }
            var scores: [String: ShotQuality] = [:]
            for photo in photos {
                guard !Task.isCancelled, SortingEnergy.permitsAnalysis,
                      let image = await store.preview(for: photo, size: CGSize(width: 640, height: 640), allowNetwork: false),
                      let score = await store.vision.assess(image) else { return }
                scores[photo.id] = score
            }
            if !Task.isCancelled { suggestion = ShotQuality.recommendation(scores) }
        }
        .sheet(item: $detail) { PhotoDetailView(photo: $0, protectedPreview: true) }
    }
}

private struct QualityQuery: Equatable {
    var ids: [String]
    var epoch: UUID
    var active: Bool
}

private struct GroupPhotoPanel: View {
    let photo: PhotoItem
    let current: Bool
    let position: String
    let signal: ShotQuality.Signal?
    let showDetail: () -> Void

    @Environment(AppStore.self) private var store
    @State private var previewUnavailable = false
    @State private var allowNetwork = false

    private var imageRatio: CGFloat {
        min(4, max(0.6, photo.printAspectRatio))
    }

    var body: some View {
        VStack(spacing: 0) {
            ZoomablePhotoStage(aspect: photo.printAspectRatio, showsZoomControl: true) {
                PhotoImage(photo: photo, fit: true, allowNetwork: allowNetwork) { id, success in
                    if id == photo.id { previewUnavailable = !success }
                }
                .accessibilityIdentifier("similar.image.\(photo.id)")
            }
            .aspectRatio(imageRatio, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .background(KachaPalette.elevated)
            .clipShape(.rect(cornerRadius: 20))
            .padding([.horizontal, .top], 6)
            .overlay(alignment: .topLeading) {
                if current {
                    Text(L("当前照片"))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(KachaPalette.ink)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(.regularMaterial, in: Capsule())
                        .padding(12)
                        .allowsHitTesting(false)
                        .accessibilityIdentifier("group.current")
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                metadata
                if let signal {
                    Label(signal == .face ? L("人脸拍摄质量较高") : L("细节较清晰"),
                          systemImage: signal == .face ? "face.dashed" : "magnifyingglass").font(.subheadline).foregroundStyle(KachaPalette.accent)
                }
                if previewUnavailable { previewStatus }
                if photo.isLive {
                    Text(L("实况的动作和声音未参与比较。"))
                        .font(.caption)
                        .foregroundStyle(KachaPalette.secondary)
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 14)
        }
        .kachaCard(cornerRadius: 26)
    }

    private var metadata: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(position)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(KachaPalette.ink)
                    .accessibilityAddTraits(.isHeader)
                MediaFacts(photo: photo).foregroundStyle(KachaPalette.secondary)
            }
            .monospacedDigit()
            Spacer()
            if photo.isFavorite {
                Image(systemName: "heart.fill").foregroundStyle(KachaPalette.danger)
                    .accessibilityLabel(L("已收藏"))
            }
            Button(action: showDetail) {
                Image(systemName: photo.isLive ? "livephoto" : "info.circle")
                    .font(.title3)
                    .foregroundStyle(KachaPalette.secondary)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(photo.isLive || photo.isVideo ? L("查看动态内容") : L("查看详情"))
        }
        .padding(.top, 6)
    }

    private var previewStatus: some View {
        HStack(spacing: 8) {
            Label(L("预览暂不可用"), systemImage: "icloud")
                .font(.caption)
                .foregroundStyle(KachaPalette.secondary)
            if store.isOnline && photo.demoResource == nil && !allowNetwork {
                Spacer()
                Button(L("联网加载清晰内容")) { allowNetwork = true }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(KachaPalette.accent)
                    .frame(minHeight: 44)
            }
        }
    }
}

struct LinkedComparison: View {
    let photos: [PhotoItem]
    let suggestion: (id: String, signal: ShotQuality.Signal)?
    var selected: Set<String>? = nil
    @State private var zoom = PhotoZoom()
    @State private var alternateID: String?
    @State private var labelsVisible = true
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let first = photos[0]
        let other = photos.first { $0.id == alternateID && $0.id != first.id } ?? photos[1]
        VStack(spacing: 10) {
            pane(first, title: L("当前照片"))
            pane(other, title: L("对比照片"))
            if photos.count > 2 {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 10) {
                        ForEach(photos.dropFirst()) { photo in
                            Button { alternateID = photo.id } label: {
                                PhotoImage(photo: photo, thumbnailSize: 180)
                                    .frame(width: 58, height: 62).clipShape(.rect(cornerRadius: 9))
                                    .overlay(alignment: .bottomLeading) {
                                        if photo.isFavorite { PhotoCornerMark(symbol: "heart.fill") }
                                    }
                                    .printSelection(photo.id == other.id, radius: 9).padding(3)
                            }
                            .accessibilityLabel(L("对比照片") + " " + String((photos.firstIndex(of: photo) ?? 0) + 1))
                            .accessibilityAddTraits(photo.id == other.id ? .isSelected : [])
                            .accessibilityIdentifier("linked.\(photo.id)")
                        }
                    }.padding(.horizontal, 2)
                }.defaultScrollAnchor(.center, for: .alignment).frame(height: 72)
            }
            HStack(spacing: 10) {
                if !typeSize.isAccessibilitySize {
                    Text(L("双击或捏合任一照片，同时缩放两张。"))
                        .font(.footnote).foregroundStyle(KachaPalette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                Button { labelsVisible.toggle() } label: {
                    Label(labelsVisible ? L("隐藏标注") : L("显示标注"), systemImage: labelsVisible ? "eye.slash" : "eye")
                        .font(.footnote.weight(.medium)).frame(minHeight: 44)
                }
                .fixedSize(horizontal: true, vertical: false)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .accessibilityIdentifier("linked.labels")
            }.padding(.horizontal, 6)
        }.padding(.horizontal, 12).padding(.bottom, 12)
    }

    private func pane(_ item: PhotoItem, title: String) -> some View {
        ZoomablePhotoStage(aspect: item.printAspectRatio, showsZoomControl: labelsVisible, linkedZoom: zoom) {
            PhotoImage(photo: item, fit: true, thumbnailSize: zoom.scale > 1.05 ? 2200 : 1400,
                       printCorners: labelsVisible ? 14 : 0).id(item.id)
        }
        .background(KachaPalette.hairline.opacity(labelsVisible ? 0.42 : 0))
        .overlay(alignment: .topLeading) {
            if labelsVisible {
                let recommended = suggestion?.id == item.id
                let flagged = selected?.contains(item.id) == true
                Text(flagged ? L("已选待删") : recommended ? (suggestion?.signal == .face ? L("人脸拍摄质量较高") : L("细节较清晰")) : title)
                    .font(.caption.bold()).padding(8)
                    .foregroundStyle(flagged ? KachaPalette.danger : KachaPalette.ink)
                    .background(.regularMaterial, in: Capsule()).padding(8)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if labelsVisible && !typeSize.isAccessibilitySize {
                MediaFacts(photo: item).padding(7).background(.regularMaterial, in: Capsule()).padding(8)
                    .padding(.trailing, 51).allowsHitTesting(false)
            }
        }
        .clipShape(.rect(cornerRadius: labelsVisible ? 16 : 0))
    }
}

struct MediaFacts: View {
    let photo: PhotoItem
    @Environment(AppStore.self) private var store
    @State private var formats: String?

    var body: some View {
        let kind = formats ?? photo.camera?.details?.format ?? L("格式待确认")
        let dimensions = photo.pixelWidth > 0 ? "\(photo.pixelWidth) × \(photo.pixelHeight)" : nil
        HStack(spacing: 8) {
            Text(photo.isLive ? L("实况照片") : photo.subtitle)
            Text(kind)
            if let dimensions { Text(verbatim: dimensions).monospacedDigit() }
        }
        .font(.caption).fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityIdentifier("media.facts.\(photo.id)")
        .task(id: photo.id) {
            formats = nil
            guard store.source == .system else { return }
            let value = await store.media.resourceFormats(photo.id)
            if !Task.isCancelled { formats = value }
        }
    }
}
