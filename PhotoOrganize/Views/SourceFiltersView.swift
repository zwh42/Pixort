import SwiftUI
import Photos

struct SourceFiltersView: View {
    @Binding var scope: PhotoScope
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var draft: PhotoScope
    @State private var preview = AsyncDerivedState<PhotoScope, SourceFiltersPreviewSummary>()
    init(scope: Binding<PhotoScope>) { _scope = scope; _draft = State(initialValue: scope.wrappedValue) }

    private func toggle(_ value: String, in values: inout Set<String>?) {
        var selected = values ?? []
        if selected.contains(value) { selected.remove(value) } else { selected.insert(value) }
        values = selected.isEmpty ? nil : selected
    }

    private func favoriteChoice(_ option: FavoriteFilter) -> String {
        guard typeSize.isAccessibilitySize else { return option.title }
        switch option {
        case .any: return L("不限")
        case .only: return L("只看")
        case .exclude: return L("排除")
        }
    }

    var body: some View {
        let isTinyLibrary = store.photos.count <= 80
        let summary: SourceFiltersPreviewSummary? = {
            if isTinyLibrary {
                return store.sourceFiltersPreviewInput().summarize(draft: draft)
            }
            return preview.output
        }()
        let cameras = summary?.cameras ?? [
            SourceCameraOption(id: CameraMetadata.unknownKey, title: L("未找到设备信息")),
            SourceCameraOption(id: CameraMetadata.unreadKey, title: L("设备信息待读取／暂不可用"))
        ]
        let albums = summary?.albums ?? []
        let limited = store.source == .system && store.permission != .authorized
        let indexing = store.source == .system && !store.hasLoadedSystemLibrary && store.loading
        NavigationStack {
            List {
                Group {
                    Section {
                        Picker(L("收藏状态"), selection: Binding(get: { draft.favoriteFilter ?? .any }, set: { draft.favoriteFilter = $0 })) {
                            ForEach(FavoriteFilter.allCases, id: \.self) { option in
                                Text(favoriteChoice(option)).accessibilityLabel(option.title).tag(option)
                            }
                        }.accessibilityIdentifier("filters.favorite")
                        choice(L("未归入相册"),
                               countText: limited || indexing ? "—" : summary.map { String($0.unfiledCount) } ?? "—",
                               selected: draft.unfiledOnly == true) {
                            draft.albumIDs = nil
                            draft.unfiledOnly = draft.unfiledOnly == true ? nil : true
                        }
                        .disabled((limited || indexing) && draft.unfiledOnly != true)
                        .accessibilityIdentifier("filters.unfiled")
                    } footer: {
                        if limited { Text(L("仅能访问部分照片，无法确定哪些照片未归入相册。")) }
                        else if indexing { Text(L("正在读取相册归属…")) }
                        else if draft.unfiledOnly == true { Text(L("只统计普通相册。收藏和系统自动分类不影响归属。")) }
                        else { Text(L("同类可多选，条件之间共同生效。数量只包含当前可访问且未受保护的照片。")) }
                    }
                    Section {
                        choice(L("不限设备"), selected: draft.cameraKeys?.isEmpty != false) { draft.cameraKeys = nil }
                        ForEach(cameras) { camera in
                            choice(camera.title, countText: summary.map { String($0.cameraCounts[camera.id, default: 0]) } ?? "—",
                                   selected: draft.cameraKeys?.contains(camera.id) == true) {
                                toggle(camera.id, in: &draft.cameraKeys)
                            }.accessibilityIdentifier("filters.camera.\(camera.id)")
                        }
                        if store.source == .system {
                            SourceMetadataScanControls(draft: draft)
                        }
                    } header: { Text(L("拍摄设备")) }
                      footer: { Text(store.source == .demo ? L("设备和相册均为演示数据，示意画面不是真实照片。") : L("读取原图中的型号，不下载 iCloud 原图。同型号不代表来自这台手机。")) }
                    Section {
                        choice(L("不限相册"), selected: draft.albumIDs?.isEmpty != false && draft.unfiledOnly != true) {
                            draft.albumIDs = nil
                            draft.unfiledOnly = nil
                        }.accessibilityIdentifier("filters.allAlbums")
                        ForEach(albums) { album in
                            choice(store.source == .demo ? L(album.name) : album.name,
                                   countText: summary.map { String($0.albumCounts[album.id, default: 0]) } ?? "—",
                                   selected: draft.albumIDs?.contains(album.id) == true) {
                                draft.unfiledOnly = nil
                                toggle(album.id, in: &draft.albumIDs)
                            }
                            .accessibilityIdentifier("filters.album.\(album.id)")
                        }
                        if !limited && !indexing && summary != nil && albums.isEmpty { Text(L("当前没有可用相册")).foregroundStyle(KachaPalette.secondary) }
                    } header: { Text(L("所属相册")) }
                      footer: { Text(L("相册名不代表保存来源；同名相册仍是独立相册。")) }
                    Section {
                        choice(L("不限标签"), selected: draft.sourceTags?.isEmpty != false) { draft.sourceTags = nil }
                        ForEach(SourceTag.allCases) { tag in
                            choice(tag.title, countText: summary.map { String($0.tagCounts[tag, default: 0]) } ?? "—",
                                   selected: draft.sourceTags?.contains(tag) == true) {
                                var tags = draft.sourceTags ?? []
                                if tags.contains(tag) { tags.remove(tag) } else { tags.insert(tag) }
                                draft.sourceTags = tags.isEmpty ? nil : tags
                            }.accessibilityIdentifier("filters.tag.\(tag.rawValue)")
                        }
                    } header: { Text(L("来源标签 · 你标记的")) }
                      footer: { Text(L("微信、飞书和本机来源由你标记，不根据文件名或设备型号自动猜测。")) }
                    Button(L("清除设备、相册与来源条件"), role: .destructive) {
                        KachaHaptics.selection()
                        draft.cameraKeys = nil; draft.albumIDs = nil; draft.unfiledOnly = nil; draft.favoriteFilter = nil; draft.sourceTags = nil
                    }
                }.listRowBackground(KachaPalette.glassRow)
            }
            .kachaList()
            .navigationTitle(typeSize.isAccessibilitySize ? L("筛选") : L("设备与来源")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("取消")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("应用")) { KachaHaptics.selection(); scope = draft; dismiss() }.accessibilityIdentifier("filters.apply")
                }
            }
            .safeAreaInset(edge: .bottom) {
                Text(L("符合条件 %@ 项", (isTinyLibrary ? summary : preview.output(matching: draft)).map { String($0.matchingCount) } ?? "—"))
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                    .contentTransition(.numericText())
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .kachaDock()
                    .accessibilityIdentifier("filters.count")
            }
        }
        .task(id: SourceFiltersPreviewRequest(draft: draft, revision: store.scopeRevision), priority: .utility) {
            guard !isTinyLibrary else { return }
            let input = store.sourceFiltersPreviewInput()
            let currentDraft = draft
            await preview.update(query: currentDraft) {
                input.summarize(draft: currentDraft)
            }
        }
        .onDisappear { store.stopMetadataReading() }
        .onChange(of: phase) { _, value in if value != .active { store.stopMetadataReading() } }
    }
    private func choice(_ title: String, countText: String? = nil, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).foregroundStyle(KachaPalette.ink)
                Spacer()
                if let countText { Text(countText).monospacedDigit().foregroundStyle(KachaPalette.secondary) }
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? KachaPalette.accent : KachaPalette.tertiary)
            }.frame(minHeight: 30)
        }.accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct SourceMetadataScanControls: View {
    let draft: PhotoScope
    @Environment(AppStore.self) private var store

    var body: some View {
        if store.readingMetadata {
            ProgressView(value: Double(store.metadataReadCount), total: Double(max(1, store.metadataReadTotal)))
            Button(L("暂停读取 %@/%@", String(store.metadataReadCount), String(store.metadataReadTotal))) { store.stopMetadataReading() }
        } else {
            Button(L("读取本地设备信息")) { store.readCameraMetadata(in: draft) }
                .disabled(store.loading).accessibilityIdentifier("filters.scan")
            Text(L("每次最多读取 200 项，已完成结果会保存；再次点击可继续或重试。"))
                .font(.caption).foregroundStyle(KachaPalette.secondary)
        }
    }
}

private struct SourceFiltersPreviewRequest: Equatable {
    var draft: PhotoScope
    var revision: UInt64
}

struct SourceTagMenu: View {
    let photoID: String
    @Environment(AppStore.self) private var store
    var body: some View {
        Menu {
            ForEach(SourceTag.allCases) { tag in
                let selected = store.photo(photoID)?.sourceTags?.contains(tag) == true
                Button { store.tagPhotos([photoID], adding: tag, removing: selected) } label: {
                    if selected { Label(tag.title, systemImage: "checkmark") } else { Text(tag.title) }
                }
            }
            Button(L("清除来源标签")) { store.tagPhotos([photoID], adding: nil) }
        } label: { Label(L("标记来源"), systemImage: "tag").frame(minHeight: 44) }
            .disabled(store.photo(photoID) == nil || store.deleting)
            .accessibilityIdentifier("detail.sourceTag")
    }
}

struct SourceTaggingView: View {
    let photos: [PhotoItem]
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selected: Set<String> = []
    @State private var proposedTag: SourceTag?
    @State private var confirming = false
    /// Existence and protection only. These photos already passed the scope's
    /// enrichment when the sheet opened; enriching them again for a nil check
    /// cost a library pass.
    private func availablePhotos() -> [PhotoItem] {
        photos.filter { store.hasPhoto($0.id) && !store.isProtected($0.id) }
    }

    var body: some View {
        // One pass per evaluation: every tap on a photo re-renders the grid.
        let available = availablePhotos()
        let allowed = selected.intersection(available.map(\.id))
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(L("这里只修改来源标签，不选择删除，也不改动照片。"))
                        .font(.footnote).foregroundStyle(KachaPalette.secondary)
                    (typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                     : AnyLayout(HStackLayout(spacing: 10))) {
                        Button { selected = Set(available.map(\.id)) } label: {
                            Text(L("选择当前范围")).frame(minHeight: 44)
                        }.disabled(available.isEmpty)
                        if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                        Button { selected = [] } label: {
                            Text(L("清空选择")).frame(minHeight: 44)
                        }.disabled(allowed.isEmpty)
                    }.font(.callout.weight(.medium))
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 126 : 90), spacing: 12)], spacing: 12) {
                        ForEach(available) { photo in
                            Button {
                                if selected.contains(photo.id) { selected.remove(photo.id) } else { selected.insert(photo.id) }
                            } label: {
                                PhotoImage(photo: photo, thumbnailSize: 384)
                                    .aspectRatio(1, contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(alignment: .bottomTrailing) {
                                        if selected.contains(photo.id) { PhotoCornerMark(symbol: "checkmark") }
                                    }
                                    .printSelection(selected.contains(photo.id), radius: 10)
                            }.buttonStyle(.plain)
                                .accessibilityLabel(L("选择照片 %@", photo.createdAt.map { LDate($0) } ?? photo.subtitle))
                                .accessibilityIdentifier("tagging.photo.\(photo.id)")
                                .accessibilityAddTraits(selected.contains(photo.id) ? .isSelected : [])
                        }
                    }
                    if available.isEmpty { Text(L("当前范围没有照片")) }
                }.padding()
            }
            .background(KachaAmbientBackdrop())
            .navigationTitle(L("批量标记来源")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("完成")) { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                Menu {
                    ForEach(SourceTag.allCases) { tag in
                        Button(tag.title) { proposedTag = tag; confirming = true }
                    }
                    Button(L("清除来源标签")) { proposedTag = nil; confirming = true }
                } label: {
                    Label(L("标记已选 %@ 项", String(allowed.count)), systemImage: "tag")
                        .font(.headline).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .foregroundStyle(allowed.isEmpty ? KachaPalette.secondary : KachaPalette.onAccent)
                        .background(allowed.isEmpty ? KachaPalette.surface : KachaPalette.accent, in: RoundedRectangle(cornerRadius: 18))
                }
                    .disabled(allowed.isEmpty).padding(.horizontal, 16).padding(.vertical, 10).kachaDock()
                    .accessibilityIdentifier("tagging.apply")
            }
            .alert(L("更新 %@ 项来源标签？", String(allowed.count)), isPresented: $confirming) {
                Button(L("取消"), role: .cancel) {}
                Button(L("确认")) { if store.tagPhotos(allowed, adding: proposedTag) { dismiss() } }
            } message: { Text(proposedTag.map { L("添加标签：%@。已有标签会保留。", $0.title) } ?? L("清除这些照片在 Pixort 中的所有来源标签。")) }
        }
    }
}
