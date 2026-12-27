import SwiftUI

struct ReviewInformationView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Group {
                    Section {
                        Text(L("标记还没有删除照片。确认本次选择后再处理。"))
                        Text(store.source == .demo ? L("仅处理演示样例，不会改变系统相册。")
                             : L("删除会影响 iCloud 同步图库。通常可在系统“最近删除”中恢复，不代表本机立即释放同等空间。"))
                        if !store.isOnline { Text(L("离线也可确认可辨认的照片；未完成的选择会保留。")) }
                    }.font(.subheadline)
                    if store.source == .demo {
                        Section {
                            Toggle(L("演示一次处理失败"), isOn: Binding(get: { store.simulateFailure }, set: { store.simulateFailure = $0 }))
                                .accessibilityIdentifier("review.simulateFailure")
                        } footer: { Text(L("失败后保留选择，不会自动重试。")) }
                    }
                }.listRowBackground(KachaPalette.glassRow)
            }.kachaList()
                .navigationTitle(L("删除说明")).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("完成")) { dismiss() } } }
        }
    }
}

struct ReviewComparison: View {
    let group: PhotoGroup
    let current: String
    let selected: Set<String>
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var detail: PhotoItem?
    @State private var linked = false

    var body: some View {
        let ids = [current] + group.memberIDs.filter { $0 != current }
        let photos = ids.compactMap { store.isProtected($0) ? nil : store.photo($0) }
        NavigationStack {
            Group {
                if !photos.contains(where: { $0.id == current }) || photos.count < 2 {
                    ContentUnavailableView(L("照片当前无法访问"), systemImage: "photo.badge.exclamationmark")
                } else if linked {
                    LinkedComparison(photos: photos, suggestion: nil, selected: selected)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(photos) { item in
                                comparisonCard(item)
                            }
                        }.padding(12)
                    }
                }
            }
            .background(KachaAmbientBackdrop())
            .navigationTitle(L("组内比较")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if photos.count > 1 {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(linked ? L("列表") : L("联动对比")) { linked.toggle() }
                            .accessibilityIdentifier("review.link")
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button(L("完成")) { dismiss() } }
            }
            .sheet(item: $detail) { PhotoDetailView(photo: $0, protectedPreview: true) }
        }
    }

    private func comparisonCard(_ item: PhotoItem) -> some View {
        let id = item.id
        let marked = selected.contains(id)
        return VStack(alignment: .leading, spacing: 10) {
            Button { detail = item } label: {
                PhotoImage(photo: item, fit: true, printCorners: 14)
                    .frame(height: min(260, max(148, 328 / item.printAspectRatio)))
                    .contentShape(Rectangle())
                    .overlay(alignment: .topLeading) {
                        if id == current {
                            Text(L("当前照片")).font(.caption.weight(.medium)).padding(8)
                                .background(.regularMaterial, in: Capsule()).padding(8)
                        }
                    }
                    .overlay(alignment: .bottomLeading) {
                        if item.isFavorite { PhotoCornerMark(symbol: "heart.fill") }
                    }
            }.buttonStyle(.plain).accessibilityHint(L("查看详情"))
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(marked ? L("已选待删") : store.history.record(id, source: store.source)?.status.title ?? L("未整理"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(marked ? KachaPalette.danger : KachaPalette.accent)
                    Spacer()
                    if let time = item.createdAt {
                        Text(time.formatted(.dateTime.hour().minute().second().locale(AppLanguage.shared.locale)))
                            .font(.footnote).monospacedDigit()
                    }
                }
                MediaFacts(photo: item)
            }
            .foregroundStyle(KachaPalette.secondary)
            .padding(.horizontal, 9).padding(.bottom, 8)
        }.padding(6).kachaCard(cornerRadius: 20)
    }
}
