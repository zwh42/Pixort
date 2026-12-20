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

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(L("只从本轮保留项中挑选。收藏优先，最多在本机评估 24 张预览。"))
                        .font(.footnote).foregroundStyle(KachaPalette.secondary)
                    if paused {
                        Text(L("低电量模式或设备较热，稍后可继续。")).font(.footnote)
                    }
                    HStack {
                        if scanning { ProgressView().controlSize(.small) }
                        Button(L("选择推荐 %@ 张", String(suggestions.count))) { chosen = suggestions }
                            .disabled(suggestions.isEmpty).accessibilityIdentifier("highlights.suggested")
                        Spacer()
                        Button(L("取消全选")) { chosen.removeAll() }.disabled(chosen.isEmpty)
                    }.font(.subheadline)
                    LazyVGrid(columns: [.init(.adaptive(minimum: 142), spacing: 10)], spacing: 12) {
                        ForEach(ids, id: \.self) { id in
                            if let photo = store.photo(id), !store.isProtected(id) {
                                VStack(spacing: 3) {
                                    Button {
                                        if !chosen.insert(id).inserted { chosen.remove(id) }
                                    } label: {
                                        PhotoImage(photo: photo, thumbnailSize: 420)
                                            .frame(height: 144).clipShape(.rect(cornerRadius: 16))
                                            .overlay(alignment: .topTrailing) {
                                                Image(systemName: chosen.contains(id) ? "checkmark.circle.fill" : "circle")
                                                    .font(.title2).symbolRenderingMode(.palette)
                                                    .foregroundStyle(.white, KachaPalette.accent)
                                                    .padding(5).background(.black.opacity(0.4), in: Circle()).padding(6)
                                            }
                                    }.buttonStyle(.plain)
                                    .accessibilityLabel(photo.createdAt.map { LDate($0, time: true) } ?? photo.subtitle)
                                    .accessibilityAddTraits(chosen.contains(id) ? .isSelected : [])
                                    .accessibilityIdentifier("highlights.select.\(id)")
                                    Button { detail = photo } label: {
                                        Label(photo.isFavorite ? L("已收藏") : suggestions.contains(id) ? L("画面美感推荐") : L("查看详情"),
                                              systemImage: photo.isFavorite ? "heart.fill" : suggestions.contains(id) ? "sparkles" : "magnifyingglass")
                                            .font(.caption).frame(minHeight: 36)
                                    }
                                }
                            }
                        }
                    }
                }.padding()
            }
            .navigationTitle(L("本轮精选")).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(L("完成")) { dismiss() } }
            .safeAreaInset(edge: .bottom) {
                Button(L("加入相册 · %@ 张", String(chosen.count))) { showAlbum = true }
                    .buttonStyle(KachaButtonStyle(emphasis: .primary)).disabled(chosen.isEmpty)
                    .padding().accessibilityIdentifier("highlights.file")
            }
            .sheet(isPresented: $showAlbum) {
                if let id = chosen.sorted().first, let first = store.photo(id) {
                    AlbumPickerView(photo: first, additionalIDs: chosen.filter { $0 != id }.sorted())
                }
            }
            .sheet(item: $detail) { PhotoDetailView(photo: $0, protectedPreview: true) }
            .task(id: phase) { if phase == .active { await recommend() } }
            .onChange(of: store.previewEpoch) {
                chosen = chosen.filter { store.hasPhoto($0) && !store.isProtected($0) }
            }
        }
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

/// This exercise never calls AppStore mutations or PhotoKit.
struct SortingPracticeView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var step = 0
    private let samples = [DemoLibrary.photos[0], DemoLibrary.photos[9], DemoLibrary.photos[5]]

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text(L("只使用样片，不会改变你的照片或整理记录。"))
                    .font(.footnote).foregroundStyle(KachaPalette.secondary)
                if step < samples.count {
                    Text("\(step + 1) / 3").font(.headline.monospacedDigit())
                    Text([L("把这张样片加入旅行相册"), L("向左滑动，标记待删"), L("撤销刚才的待删标记")][step])
                        .font(.title3.bold()).multilineTextAlignment(.center)
                    PhotoImage(photo: samples[step], fit: true)
                        .clipShape(.rect(cornerRadius: 22)).id(step)
                        .overlay(alignment: .bottom) {
                            if step == 2 {
                                HStack {
                                    PhotoImage(photo: samples[1]).frame(width: 44, height: 44)
                                    Text(L("待删清单 1 项"))
                                }.padding(8).background(.regularMaterial, in: Capsule())
                            }
                        }
                        .gesture(DragGesture(minimumDistance: 30).onEnded { value in
                            if step == 1 && value.translation.width < -50 { advance() }
                        })
                    Button(action: advance) {
                        Label([L("加入旅行相册"), L("标为待删"), L("撤销上次决定")][step],
                              systemImage: ["rectangle.stack.badge.plus", "trash", "arrow.uturn.backward"][step])
                    }.buttonStyle(KachaButtonStyle(emphasis: .primary)).accessibilityIdentifier("practice.next")
                } else {
                    ContentUnavailableView(L("练习完成"), systemImage: "checkmark.circle",
                        description: Text(L("待删标记已撤销。只有复核并通过系统确认后才会删除。")))
                    Button(L("完成")) { dismiss() }.buttonStyle(KachaButtonStyle(emphasis: .primary))
                        .accessibilityIdentifier("practice.done")
                }
            }.padding().navigationTitle(L("用样片练习")).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(L("跳过")) { dismiss() } }
        }
    }

    private func advance() {
        guard step < samples.count else { return }
        KachaHaptics.selection()
        step += 1
    }
}
