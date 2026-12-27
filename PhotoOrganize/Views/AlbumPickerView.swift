import SwiftUI

struct AlbumPickerView: View {
    let photo: PhotoItem
    var additionalIDs: [String] = []
    var onFiled: ((AlbumReceipt) -> Void)?
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var albums: [PhotoAlbum]?
    @State private var search = ""
    @State private var name = ""
    @State private var creating = false
    @State private var failed = false
    @State private var added: AlbumReceipt?
    @State private var existing: [String: Int]?
    @State private var confirmed = Set<String>()
    @AppStorage("advanceOnFiling") private var advance = false

    var body: some View {
        NavigationStack {
            Group {
                if let albums {
                    let filtered = search.isEmpty ? albums : albums.filter { $0.name.localizedCaseInsensitiveContains(search) }
                    let sections = store.albumShortcuts.sections(filtered, source: store.source)
                    List {
                        Group {
                            Section {
                                Button { name = search; creating = true } label: {
                                    Label(L("新建并加入"), systemImage: "plus.rectangle.on.rectangle")
                                        .font(.body.weight(.medium))
                                        .frame(minHeight: 44)
                                }.accessibilityIdentifier("album.create")
                                if onFiled != nil {
                                    Toggle(L("归档后保留并前进"), isOn: $advance)
                                        .accessibilityIdentifier("album.advance")
                                }
                            }
                            rows(sections.pins, title: L("置顶"))
                            rows(sections.history, title: L("最近使用"))
                            rows(sections.rest, title: L("相册"))
                        }
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 12))
                        .listRowBackground(KachaPalette.elevated)
                        .listRowSeparatorTint(KachaPalette.rule)
                    }
                    .listStyle(.insetGrouped)
                    .listSectionSpacing(14)
                    .contentMargins(.top, 12, for: .scrollContent)
                    .contentMargins(.bottom, 46, for: .scrollContent)
                    .scrollContentBackground(.hidden)
                    .background(KachaPalette.canvas)
                    .disabled(store.filing)
                    .searchable(text: $search, prompt: L("搜索相册"))
                } else { ProgressView() }
            }
            .navigationTitle(L("加入相册")).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(L("完成")) { dismiss() }.disabled(store.filing).accessibilityIdentifier("album.done") }
            .safeAreaInset(edge: .bottom) {
                if store.filing { ProgressView().padding() }
                else if let added {
                    let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout())
                    layout {
                        Text(receiptText(added)).lineLimit(3).truncationMode(.middle)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityIdentifier("album.success")
                        if store.lastFiling?.id == added.id {
                            Button(L("撤销归档")) {
                                Task {
                                    do {
                                        try await store.undoAlbum(added)
                                        confirmed.remove(added.album.id)
                                        existing?[added.album.id] = additionalIDs.count + 1 - added.ids.count
                                        self.added = nil
                                    } catch { failed = true }
                                }
                            }.fixedSize(horizontal: true, vertical: false).frame(minHeight: 44).accessibilityIdentifier("album.undo")
                        }
                    }.font(.subheadline.bold()).foregroundStyle(KachaPalette.accent)
                        .padding(.horizontal).padding(.vertical, 6)
                        .background(.background).overlay(alignment: .top) { Divider() }
                }
            }
            .alert(L("新建相册"), isPresented: $creating) {
                TextField(L("相册名称"), text: $name).accessibilityIdentifier("album.name")
                Button(L("取消"), role: .cancel) {}
                Button(L("新建并加入")) { file(nil) }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .alert(L("相册操作未完成，请检查访问权限后重试。"), isPresented: $failed) { Button(L("好")) {} }
            .task {
                if !additionalIDs.isEmpty {
                    existing = await store.filingCounts(for: [photo.id] + additionalIDs)
                }
                guard !Task.isCancelled else { return }
                albums = await store.filingDestinations()
            }
        }
        .interactiveDismissDisabled(store.filing)
        .presentationBackground(KachaPalette.canvas)
        .presentationDetents(additionalIDs.isEmpty && !typeSize.isAccessibilitySize ? [.fraction(0.74), .large] : [.large])
    }

    private func receiptText(_ receipt: AlbumReceipt) -> String {
        if receipt.ids.isEmpty { return L("已全部在「%@」中", receipt.album.name) }
        if additionalIDs.isEmpty { return L("已加入「%@」", receipt.album.name) }
        return L("「%@」新增 %@ 项，另有 %@ 项已在相册中", receipt.album.name, String(receipt.ids.count),
                 String(additionalIDs.count + 1 - receipt.ids.count))
    }

    private func file(_ album: PhotoAlbum?) {
        let ids = [photo.id] + additionalIDs
        let source = store.source, title = name
        Task {
            guard source == store.source else { return }
            do {
                let receipt = try await store.filePhotos(ids, target: album, name: title)
                if album == nil { albums?.insert(receipt.album, at: 0); search = "" }
                confirmed.insert(receipt.album.id)
                added = receipt
                KachaHaptics.success()
                if let onFiled, advance, !receipt.ids.isEmpty {
                    onFiled(receipt)
                    dismiss()
                }
            } catch { failed = true }
        }
    }

    @ViewBuilder private func rows(_ values: [PhotoAlbum], title: String) -> some View {
        if !values.isEmpty {
            Section(title) {
                ForEach(values) { album in
                    let pinned = store.albumShortcuts.isPinned(album.id, source: store.source)
                    let count = existing?[album.id, default: 0]
                    let member = confirmed.contains(album.id) || count == additionalIDs.count + 1 ||
                        (additionalIDs.isEmpty && photo.albums?.contains(where: { $0.id == album.id }) == true)
                    HStack {
                        Button { file(album) } label: {
                            HStack {
                                Label {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(album.name)
                                        if !additionalIDs.isEmpty {
                                            if member { Text(L("已全部加入")).font(.caption).foregroundStyle(.secondary) }
                                            else if let count {
                                                Text(L("已有 %@ 项，将新增 %@ 项", String(count), String(additionalIDs.count + 1 - count)))
                                                    .font(.caption).foregroundStyle(.secondary)
                                            }
                                        }
                                    }
                                } icon: { Image(systemName: member ? "checkmark.circle.fill" : "rectangle.stack") }
                                Spacer()
                            }.frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .disabled(member)
                        .accessibilityIdentifier("album.add.\(album.id)")
                        Button { store.togglePin(album) } label: {
                            Image(systemName: pinned ? "pin.fill" : "pin").frame(width: 44, height: 44)
                        }
                        .accessibilityLabel(pinned ? L("取消置顶") : L("置顶"))
                        .accessibilityIdentifier("album.pin.\(album.id)")
                    }.buttonStyle(.borderless)
                }
            }
        }
    }
}

struct FilingTray: View {
    let photo: PhotoItem?
    let more: () -> Void
    let close: () -> Void
    @Environment(AppStore.self) private var store
    @AppStorage("advanceOnFiling") private var advance = false
    @State private var targets = [PhotoAlbum]()
    @State private var failed = false
    @State private var confirmed = Set<String>()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if let receipt = store.lastFiling {
                    if let id = receipt.ids.first, let item = store.photo(id) {
                        PhotoImage(photo: item, thumbnailSize: 84).frame(width: 28, height: 28).clipShape(.rect(cornerRadius: 5))
                    }
                    Text(L("已加入「%@」", receipt.album.name)).lineLimit(1)
                    Button(L("撤销归档")) {
                        Task {
                            do {
                                try await store.undoAlbum(receipt)
                                if let photo, receipt.ids.contains(photo.id) { confirmed.remove(receipt.album.id) }
                            } catch { failed = true }
                        }
                    }.accessibilityIdentifier("tray.undo")
                } else { Text(L("快捷归档")).fontWeight(.semibold) }
                Spacer(minLength: 2)
                if store.filing { ProgressView().controlSize(.small) }
                Menu {
                    Toggle(L("归档后保留并前进"), isOn: $advance)
                    Button(L("收起相册栏"), action: close)
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Circle())
                }.accessibilityLabel(L("归档选项"))
            }.font(.subheadline)
            if let photo {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(targets) { album in
                            let member = confirmed.contains(album.id) || photo.albums?.contains { $0.id == album.id } == true
                            Button { file(photo, in: album) } label: {
                                Label(album.name, systemImage: member ? "checkmark.circle.fill" : "rectangle.stack")
                                    .lineLimit(1).frame(maxWidth: 148).padding(.horizontal, 12).frame(minHeight: 44)
                                    .background(KachaPalette.elevated, in: Capsule())
                            }.disabled(member).accessibilityIdentifier("tray.add.\(album.id)")
                        }
                        Button(action: more) { Label(L("更多相册"), systemImage: "rectangle.stack.badge.plus").frame(minHeight: 44) }
                            .accessibilityIdentifier("tray.more")
                    }.font(.subheadline.weight(.medium))
                }.scrollIndicators(.hidden)
            }
        }
        .foregroundStyle(KachaPalette.accent).padding(.horizontal, 6)
        .disabled(store.filing)
        .task(id: store.source) {
            let albums = await store.filingDestinations()
            guard !Task.isCancelled else { return }
            let parts = store.albumShortcuts.sections(albums, source: store.source)
            // Keep positions stable while filing, even when recents change.
            targets = Array((parts.pins + parts.history + parts.rest).prefix(6))
        }
        .onChange(of: photo?.id) { confirmed.removeAll() }
        .alert(L("相册操作未完成，请检查访问权限后重试。"), isPresented: $failed) { Button(L("好")) {} }
    }

    private func file(_ photo: PhotoItem, in album: PhotoAlbum) {
        let sessionID = store.session?.id, source = store.source, shouldAdvance = advance
        Task {
            guard source == store.source, store.homeSwipeIDs(limit: 1).first == photo.id else { return }
            do {
                let receipt = try await store.filePhotos([photo.id], target: album)
                confirmed.insert(album.id)
                KachaHaptics.success()
                if shouldAdvance, !receipt.ids.isEmpty {
                    store.decideFromHome(.keep, photoID: photo.id, source: source, sessionID: sessionID)
                }
            } catch { failed = true }
        }
    }
}
