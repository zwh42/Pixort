import SwiftUI

struct ProtectedPhotosView: View {
    @Environment(AppStore.self) private var store
    @State private var detail: PhotoItem?
    @State private var unlocking: ProtectedPhoto?

    var body: some View {
        List {
            Group {
                Section {
                    Text(L("保护照片不会再出现在清理中，只有在这里才能解除保护。"))
                    Text(L("保护仅在本 App 内生效，不是备份，也不会锁定系统相册。"))
                        .font(.footnote).foregroundStyle(KachaPalette.secondary)
                }
                Section(store.source.title) {
                    if store.protectedPhotos.isEmpty {
                        ContentUnavailableView(L("还没有受保护照片"), systemImage: "shield",
                            description: Text(L("整理时点击“保护照片”，就能将喜欢的照片放在这里。")))
                    }
                    ForEach(store.protectedPhotos) { record in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 14) {
                                if let photo = store.photo(record.photo.id) {
                                    Button { detail = photo } label: {
                                        PhotoImage(photo: photo).frame(width: 76, height: 76)
                                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                            .overlay {
                                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                    .strokeBorder(KachaPalette.hairline, lineWidth: 0.5)
                                            }
                                    }.buttonStyle(.plain).accessibilityLabel(L("查看受保护照片"))
                                        .accessibilityIdentifier("protected.preview.\(photo.id)")
                                } else {
                                    Image(systemName: "photo.badge.exclamationmark")
                                        .frame(width: 76, height: 76)
                                        .background(KachaPalette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                                VStack(alignment: .leading, spacing: 6) {
                                    Label(L("已保护"), systemImage: "checkmark.shield.fill")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(KachaPalette.accent)
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(KachaPalette.accentSoft, in: Capsule(style: .continuous))
                                    Text(L("保护于 %@", LDate(record.protectedAt))).font(.caption).foregroundStyle(KachaPalette.secondary)
                                    if store.photo(record.photo.id) == nil {
                                        Text(L("当前无法访问，保护记录仍保留")).font(.caption).foregroundStyle(KachaPalette.secondary)
                                    }
                                }
                            }
                            Button { unlocking = record } label: {
                                Label(L("解除保护"), systemImage: "shield.slash").font(.subheadline.weight(.medium)).frame(minHeight: 44)
                            }.buttonStyle(.borderless).accessibilityIdentifier("protected.unlock.\(record.photo.id)")
                        }.padding(.vertical, 4)
                    }
                }
            }.listRowBackground(KachaPalette.glassRow)
        }
        .kachaList()
        .navigationTitle(L("受保护照片")).navigationBarTitleDisplayMode(.inline)
        .sheet(item: $detail) { PhotoDetailView(photo: $0, protectedPreview: true) }
        .alert(L("解除这张照片的保护？"), isPresented: Binding(get: { unlocking != nil }, set: { if !$0 { unlocking = nil } }), presenting: unlocking) { record in
            Button(L("解除保护"), role: .destructive) {
                store.unprotectFromCollection(record.photo.id)
                unlocking = nil
            }
            Button(L("取消"), role: .cancel) { unlocking = nil }
        } message: { _ in Text(L("解除后，这张照片会在下次新建整理任务时重新出现。不会恢复以前的待删选择。")) }
        .disabled(store.deleting)
    }
}
