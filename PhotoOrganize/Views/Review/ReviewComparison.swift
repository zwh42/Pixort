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

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 16) {
                    ForEach([current] + group.memberIDs.filter { $0 != current }, id: \.self) { id in
                        if let item = store.photo(id), !store.isProtected(id) {
                            Button { detail = item } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        if id == current { Text(L("当前照片")).bold() }
                                        Spacer()
                                        Text(selected.contains(id) ? L("已选待删") :
                                            store.history.record(id, source: store.source)?.status.title ?? L("未整理"))
                                            .foregroundStyle(selected.contains(id) ? KachaPalette.danger : KachaPalette.secondary)
                                    }
                                    PhotoImage(photo: item, fit: true).frame(height: 230)
                                    MediaFacts(photo: item)
                                }.padding().kachaCard(cornerRadius: 20)
                            }.buttonStyle(.plain)
                        }
                    }
                }.padding()
            }
            .navigationTitle(L("查看同组照片")).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(L("完成")) { dismiss() } }
            .sheet(item: $detail) { PhotoDetailView(photo: $0, protectedPreview: true) }
        }
    }
}
