import SwiftUI

struct HighlightsView: View {
    let ids: [String]
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var chosen = Set<String>()
    @State private var suggestions = Set<String>()
    @State private var showAlbum = false
    @State private var scanning = false
    @State private var paused = false
    @State private var detail: PhotoItem?

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showInfo = false

    init(ids: [String]) {
        self.ids = ids
        // A lone keep is ready to file, without invoking the recommendation engine.
        _chosen = State(initialValue: ids.count == 1 ? Set(ids) : [])
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if ids.isEmpty {
                        ContentUnavailableView(L("还没有保留照片"), systemImage: "photo.stack")
                    } else {
                        selectionTools
                        if paused {
                            Text(L("低电量模式或设备较热，稍后可继续。")).font(.footnote)
                        }
                        let minimum: CGFloat = typeSize.isAccessibilitySize ? 254 : 146
                        let columns = ids.count == 1 ? [GridItem(.flexible())] :
                            [GridItem(.adaptive(minimum: minimum), spacing: 12)]
                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(ids, id: \.self) { id in
                                if let photo = store.photo(id), !store.isProtected(id) {
                                    tile(photo)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(KachaAmbientBackdrop())
            .navigationTitle(L("本轮精选")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if ids.count > 1 {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { showInfo = true } label: { Image(systemName: "info.circle") }
                            .accessibilityLabel(L("推荐依据")).accessibilityIdentifier("highlights.info")
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button(L("完成")) { dismiss() } }
            }
            .alert(L("推荐依据"), isPresented: $showInfo) { Button(L("好")) {} } message: {
                Text(L("只从本轮保留项中挑选。收藏优先，最多在本机评估 24 张预览。"))
            }
            .safeAreaInset(edge: .bottom) {
                Button { showAlbum = true } label: {
                    Label(chosen.isEmpty ? L("加入相册") : L("将 %@ 张照片加入相册", String(chosen.count)),
                          systemImage: "rectangle.stack.badge.plus")
                        .frame(maxWidth: .infinity, minHeight: 26)
                }
                .buttonStyle(KachaButtonStyle(emphasis: .primary)).disabled(chosen.isEmpty)
                .padding(.horizontal, 20).padding(.vertical, 10).kachaDock()
                .accessibilityIdentifier("highlights.file")
            }
            .sheet(isPresented: $showAlbum) {
                if let id = chosen.sorted().first, let first = store.photo(id) {
                    AlbumPickerView(photo: first, additionalIDs: chosen.filter { $0 != id }.sorted())
                }
            }
            .sheet(item: $detail) { PhotoDetailView(photo: $0, protectedPreview: true) }
            .task(id: phase) { if phase == .active && ids.count > 1 { await recommend() } }
            .onChange(of: store.previewEpoch) {
                chosen = chosen.filter { store.hasPhoto($0) && !store.isProtected($0) }
                suggestions = suggestions.filter { store.hasPhoto($0) && !store.isProtected($0) }
            }
        }
    }

    private var selectionTools: some View {
        let available = suggestions.subtracting(chosen)
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) :
            AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Text(L("本轮保留 %@ 张", String(ids.count)))
                .font(.subheadline.weight(.semibold)).foregroundStyle(KachaPalette.ink)
                .accessibilityAddTraits(.isHeader)
            if scanning { ProgressView().controlSize(.small) }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            if !available.isEmpty {
                Button {
                    KachaHaptics.selection()
                    chosen.formUnion(available)
                } label: {
                    Label(L("添加推荐 %@ 张", String(available.count)), systemImage: "star")
                        .frame(minHeight: 44).contentShape(Rectangle())
                }.accessibilityIdentifier("highlights.suggested")
            }
            if ids.count > 1, !chosen.isEmpty {
                Button { chosen.removeAll() } label: {
                    Text(L("取消全选")).frame(minHeight: 44).contentShape(Rectangle())
                }
            }
        }
        .font(.footnote.weight(.medium))
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }

    private func tile(_ photo: PhotoItem) -> some View {
        let id = photo.id
        let picked = chosen.contains(id)
        let single = ids.count == 1
        let height: CGFloat = single ? min(388, max(124, 336 / photo.printAspectRatio))
            : (typeSize.isAccessibilitySize ? 212 : 154)
        return VStack(spacing: 0) {
            Button {
                KachaHaptics.selection()
                if !chosen.insert(id).inserted { chosen.remove(id) }
            } label: {
                PhotoImage(photo: photo, fit: single, thumbnailSize: single ? 1080 : 560,
                           printCorners: single ? 14 : 0)
                    .frame(maxWidth: single ? height * photo.printAspectRatio : .infinity)
                    .frame(height: height)
                    .clipShape(.rect(cornerRadius: 14))
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                            .font(.title2).symbolRenderingMode(.palette)
                            .foregroundStyle(picked ? KachaPalette.onAccent : Color.white, KachaPalette.actionFill)
                            .padding(5).background(.black.opacity(0.45), in: Circle()).padding(6)
                            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    }
                    .overlay(alignment: .bottomLeading) {
                        if photo.isFavorite { PhotoCornerMark(symbol: "heart.fill") }
                        else if suggestions.contains(id) { PhotoCornerMark(symbol: "star.fill") }
                    }
                    .printSelection(picked, radius: 14)
            }.buttonStyle(.plain)
            .accessibilityLabel([photo.createdAt.map { LDate($0, time: true) } ?? photo.subtitle,
                                 photo.isFavorite ? L("已收藏") : suggestions.contains(id) ? L("推荐照片") : nil]
                .compactMap { $0 }.joined(separator: ", "))
            .accessibilityAddTraits(picked ? .isSelected : [])
            .accessibilityIdentifier("highlights.select.\(id)")
            Button { detail = photo } label: {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                    Text(photo.createdAt.map { LDate($0) } ?? L("查看详情"))
                }
                .font(.caption.weight(.medium)).foregroundStyle(KachaPalette.secondary)
                .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }.accessibilityLabel(L("查看详情"))
        }
        .padding([.horizontal, .top], 6)
        .background(KachaPalette.glassRow, in: .rect(cornerRadius: 20))
    }

    private func recommend() async {
        let epoch = store.previewEpoch
        let sampleIDs = Self.sample(ids)
        let items = sampleIDs.compactMap(store.photo).filter { !store.isProtected($0.id) }
        let favorites = store.favoriteIDs(in: ids)
        suggestions = favorites
        guard store.source == .system else { return }
        scanning = true
        paused = false
        defer { scanning = false }
        var scores = [(String, Float)]()
        let scorer = HighlightScorer.shared
        for item in items where !item.isFavorite && !item.isVideo && !item.isScreenshot {
            guard !Task.isCancelled, store.previewEpoch == epoch, phase == .active else { return }
            guard SortingEnergy.permitsAnalysis else { paused = true; break }
            let key = HighlightScorer.Key(id: item.id, modified: item.modifiedAt, epoch: epoch)
            var score = await scorer.cached(key)
            if score == nil, let image = await store.preview(for: item, size: CGSize(width: 420, height: 420), allowNetwork: false) {
                score = await scorer.score(image, key: key)
            }
            if let score, !score.utility { scores.append((item.id, score.value)) }
        }
        guard !Task.isCancelled, store.previewEpoch == epoch else { return }
        let limit = min(6, (scores.count + 2) / 3)
        var picks = Set<String>()
        var covered = Set<String>()
        for (id, _) in scores.sorted(by: { $0.1 > $1.1 }) {
            if picks.count == limit { break }
            if let group = store.sessionGroup(containing: id) {
                guard !group.memberIDs.contains(where: favorites.contains), covered.insert(group.id).inserted else { continue }
            }
            picks.insert(id)
        }
        suggestions = favorites.union(picks)
    }

    static func sample(_ ids: [String]) -> [String] {
        guard ids.count > 24 else { return ids }
        return (0..<24).map { ids[$0 * (ids.count - 1) / 23] }
    }
}

/// A safe rehearsal of filing, swiping and undo. No PhotoKit access and no
/// calls to AppStore mutations, even before photo access has been requested.
struct SortingPracticeView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var step = 0
    @State private var swipe: PhotoDecision?
    @State private var showTip = false
    private let samples = [DemoLibrary.photos[0], DemoLibrary.photos[2], DemoLibrary.photos[6]]

    private var title: String {
        switch step {
        case 0: L("把这张样片加入旅行相册")
        case 1: L("向左滑动，标记待删")
        default: L("撤销刚才的待删标记")
        }
    }

    private var help: String {
        switch step {
        case 0: L("可以在加入相册时选择「归档后保留并前进」。")
        case 1: showTip ? L("向左滑，或者点下方的待删按钮。") : L("标记后仍可复核，照片还在相册里。")
        default: L("点撤销，上一张照片就会回到你面前。")
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if step < samples.count {
                    GeometryReader { proxy in
                        ScrollView {
                            VStack(spacing: 16) {
                                HStack(spacing: 12) {
                                    KachaProgressBar(value: Double(step + 1), total: 3, height: 4)
                                        .accessibilityHidden(true)
                                    Text("\(step + 1) / 3").font(.footnote.monospacedDigit().weight(.semibold))
                                        .foregroundStyle(KachaPalette.secondary)
                                }
                                VStack(spacing: 8) {
                                    Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                                    Text(help).font(.subheadline).foregroundStyle(KachaPalette.secondary)
                                }
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                                practicePhoto(samples[step])
                                    .frame(height: max(150, min(400, proxy.size.height * (typeSize.isAccessibilitySize ? 0.32 : 0.52))))
                                Spacer(minLength: 0)
                                VStack(spacing: 12) {
                                    Button(action: advance) {
                                        Label([L("加入旅行相册"), L("标为待删"), L("撤销上次决定")][step],
                                              systemImage: ["rectangle.stack.badge.plus", "trash", "arrow.uturn.backward"][step])
                                            .frame(maxWidth: .infinity, minHeight: 28)
                                    }
                                    .buttonStyle(KachaButtonStyle(emphasis: step == 1 ? .caution : .primary))
                                    .disabled(swipe != nil)
                                    .accessibilityIdentifier("practice.next")
                                    Text(L("只使用样片，不会改变你的照片或整理记录。"))
                                        .font(.caption).foregroundStyle(KachaPalette.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .multilineTextAlignment(.center)
                                }
                            }
                            .padding(.horizontal, 22).padding(.vertical, 14)
                            .frame(minHeight: proxy.size.height)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                    }
                } else {
                    RoundSummary(items: [samples[1], samples[0], samples[2]], title: L("练习完成")) {
                        Text(L("待删标记已撤销。只有复核并通过系统确认后才会删除。"))
                    } actions: {
                        EmptyView()
                    } primary: {
                        Button { dismiss() } label: { Text(L("完成")).frame(maxWidth: .infinity) }
                            .buttonStyle(KachaButtonStyle(emphasis: .primary))
                            .accessibilityIdentifier("practice.done")
                    }.padding(.horizontal, 10)
                }
            }
            .foregroundStyle(KachaPalette.ink)
            .background(KachaPalette.canvas)
            .navigationTitle(L("用样片练习")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if step < samples.count {
                    Button(L("跳过")) { dismiss() }.accessibilityIdentifier("practice.close")
                }
            }
        }
    }

    private func practicePhoto(_ item: PhotoItem) -> some View {
        GeometryReader { proxy in
            let height = min(proxy.size.height - 14, (proxy.size.width - 14) / item.printAspectRatio)
            let width = height * item.printAspectRatio
            Group {
                if step == 1 {
                    SwipePhotoCard(photo: item, next: nil, decision: swipe, reduceMotion: reduceMotion, canKeep: false, choose: { decision in
                        guard decision == .delete else { showTip = true; return false }
                        startSwipe()
                        return true
                    }, detail: { showTip = true }, commit: { _ in
                        swipe = nil
                        step = 2
                    }) { photo in PhotoImage(photo: photo, fit: true) }
                } else {
                    PhotoImage(photo: item, fit: true).clipShape(.rect(cornerRadius: 20))
                }
            }
            .frame(width: width, height: height)
            .padding(7)
            .background(KachaPalette.elevated, in: .rect(cornerRadius: 27))
            .shadow(color: KachaPalette.shadow, radius: 14, y: 6)
            .overlay(alignment: .bottom) {
                if step == 2 {
                    HStack(spacing: 8) {
                        PhotoImage(photo: samples[1], thumbnailSize: 132)
                            .frame(width: 38, height: 38).clipShape(.circle)
                        Text(L("待删清单 1 项")).font(.footnote.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .padding(6).padding(.trailing, 10)
                    .background(.regularMaterial, in: Capsule()).padding(14)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }

    private func startSwipe() {
        KachaHaptics.delete()
        swipe = .delete
    }

    private func advance() {
        guard step < samples.count, swipe == nil else { return }
        switch step {
        case 0: KachaHaptics.selection(); step = 1
        case 1: startSwipe()
        default: KachaHaptics.undo(); step = samples.count
        }
    }
}
