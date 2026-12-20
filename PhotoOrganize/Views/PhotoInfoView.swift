import SwiftUI

extension PhotoInfoField {
    static let pickerSymbol = "photo.badge.magnifyingglass"

    var symbol: String {
        switch self {
        case .place: "mappin.and.ellipse"
        case .camera: "camera"
        case .orientation: "rectangle.portrait.rotate"
        case .pixels: "square.grid.3x3"
        case .format: "photo.on.rectangle.angled"
        case .lens: "camera.aperture"
        case .focalLength: "viewfinder"
        case .iso: "sun.max"
        }
    }
}

private struct PhotoInfoQuery: Equatable, Sendable {
    let scope: PhotoScope
    let field: PhotoInfoField
}

private struct PhotoInfoRequest: Equatable {
    let query: PhotoInfoQuery
    let revision: UInt64
}

/// Edit a local copy. Cancelling the sheet leaves every filter untouched.
struct PhotoInfoView: View {
    @Binding private var scope: PhotoScope
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var draft: PhotoScope
    @State private var field: PhotoInfoField = .place
    @State private var showingPlaces = false
    @State private var preview = AsyncDerivedState<PhotoInfoQuery, PhotoInfoSummary>()

    init(scope: Binding<PhotoScope>) {
        _scope = scope
        _draft = State(initialValue: scope.wrappedValue)
    }

    var body: some View {
        let query = PhotoInfoQuery(scope: draft, field: field)
        let summary = preview.output(matching: query)
        let options = preview.query?.field == field ? preview.output?.options : nil
        let selected = draft.selections(for: field)
        List {
            Section {
                if typeSize.isAccessibilitySize {
                    fieldMenu
                } else {
                    PhotoInfoTabs(field: $field, draft: draft)
                        .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                }
            }
            .listRowBackground(KachaPalette.glassRow)

            Section {
                if store.source == .system && (field.usesOriginal || store.readingMetadata) {
                    PhotoInfoReadControls(draft: draft, summary: summary)
                }
                if let options {
                    if options.isEmpty {
                        Label(L("当前条件下没有照片，试试减少筛选条件。"), systemImage: "photo.badge.exclamationmark")
                            .font(.subheadline).foregroundStyle(KachaPalette.secondary)
                    }
                    ForEach(options) { option in
                        PhotoInfoRow(option: option, field: field, selected: selected.contains(option.id)) {
                            KachaHaptics.selection()
                            draft.toggle(option, for: field)
                        }
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 80)
                }
            } header: {
                HStack {
                    if !typeSize.isAccessibilitySize {
                        Text(field.title).font(.subheadline.weight(.semibold))
                    }
                    if field != .place && !typeSize.isAccessibilitySize {
                        Text(L("可多选")).font(.caption).foregroundStyle(KachaPalette.secondary)
                    }
                    Spacer()
                    if field == .place {
                        Button { showingPlaces = true } label: {
                            Label(L("搜索地点"), systemImage: "magnifyingglass")
                        }
                        .accessibilityIdentifier("info.search")
                    } else if !selected.isEmpty {
                        Button { draft.clear(field) } label: {
                            Label(L("清除此项"), systemImage: "xmark.circle")
                        }
                        .accessibilityIdentifier("info.clearField")
                    }
                }
                .font(.footnote.weight(.medium)).textCase(nil)
                .foregroundStyle(KachaPalette.accent)
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if typeSize.isAccessibilitySize, let summary, !summary.selection.isEmpty {
                        Text(summary.selection)
                    }
                    if field == .place {
                        Text(L("按城市归类，城市不明确时显示已有地名。搜索可查看省份和区县。"))
                    } else if field == .camera {
                        Text(L("按原图记录的型号归类，无法区分同型号的不同设备。"))
                    } else if field == .focalLength {
                        Text(L("仅使用原图记录的 35 mm 等效焦距。"))
                    }
                    if store.source == .demo {
                        Label(L("照片信息为演示数据。"), systemImage: "info.circle")
                    }
                }.font(.caption).foregroundStyle(KachaPalette.secondary)
            }
            .listRowBackground(KachaPalette.glassRow)
            .listRowSeparatorTint(KachaPalette.rule)
        }
        .kachaList()
        .navigationTitle(L("照片信息"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button(L("取消")) { dismiss() } }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    KachaHaptics.selection()
                    draft.clearPhotoInfo()
                } label: {
                    Label(L("清除照片信息筛选"), systemImage: "arrow.counterclockwise")
                }
                .disabled(!draft.hasPhotoInfo)
                .accessibilityIdentifier("info.reset")
            }
        }
        .safeAreaInset(edge: .bottom) { dock(summary) }
        .sheet(isPresented: $showingPlaces) { LocationScopeView(scope: $draft) }
        .task(id: PhotoInfoRequest(query: query, revision: store.scopeRevision), priority: .utility) {
            let input = store.sourceFiltersPreviewInput()
            await preview.update(query: query) {
                input.photoInfoSummary(draft: query.scope, field: query.field)
            }
        }
        .onChange(of: phase) { _, phase in if phase != .active { store.stopMetadataReading() } }
        .onDisappear { store.stopMetadataReading() }
    }

    private var fieldMenu: some View {
        Menu {
            ForEach(PhotoInfoField.allCases) { item in
                Button {
                    KachaHaptics.selection()
                    field = item
                } label: {
                    Label(item.title, systemImage: item.symbol)
                }
                .accessibilityIdentifier("info.field.\(item.id)")
            }
        } label: {
            HStack(spacing: 12) {
                KachaIconBadge(symbol: field.symbol, tone: .indigo)
                Text(field.title).font(.subheadline.weight(.medium)).foregroundStyle(KachaPalette.ink)
                    .lineLimit(1).minimumScaleFactor(0.68)
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 18, weight: .medium))
            }
            .padding(.vertical, 6)
        }
        .accessibilityIdentifier("info.fieldMenu")
    }

    private func dock(_ summary: PhotoInfoSummary?) -> some View {
        let large = typeSize.isAccessibilitySize
        let count = summary.map { String($0.matchingCount) } ?? "—"
        let description = summary?.selection ?? draft.photoInfoSummary()
        return VStack(spacing: 10) {
            HStack(spacing: 8) {
                Text(large ? L("%@ 项照片", count) : L("符合条件 %@ 项", count))
                    .font((large ? Font.caption : .subheadline).weight(.semibold)).monospacedDigit()
                    .accessibilityLabel(L("符合条件 %@ 项", count))
                    .contentTransition(.numericText()).layoutPriority(1)
                    .accessibilityIdentifier("info.count")
                Spacer(minLength: 0)
                if !large && !description.isEmpty {
                    Text(description).font(.caption).foregroundStyle(KachaPalette.secondary)
                        .multilineTextAlignment(.trailing).lineLimit(2)
                        .accessibilityIdentifier("info.selection")
                }
            }
            .padding(.horizontal, 4)
            Button {
                KachaHaptics.selection()
                scope = draft
                dismiss()
            } label: {
                Label(L("应用筛选"), systemImage: "checkmark").frame(maxWidth: .infinity)
            }
            .buttonStyle(KachaButtonStyle(emphasis: .primary))
            .disabled(summary == nil || store.readingMetadata)
            .accessibilityIdentifier("info.apply")
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .kachaDock()
    }
}

private struct PhotoInfoTabs: View {
    @Binding var field: PhotoInfoField
    let draft: PhotoScope
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let large = typeSize >= .xxLarge
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: large ? 2 : 4), spacing: 6) {
            ForEach(PhotoInfoField.allCases) { item in
                let active = field == item
                let filtered = !draft.selections(for: item).isEmpty
                Button {
                    guard !active else { return }
                    KachaHaptics.selection()
                    field = item
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 19, weight: .medium))
                            .symbolRenderingMode(.hierarchical)
                            .frame(height: 22)
                            .foregroundStyle(filtered ? KachaPalette.warm : KachaPalette.indigo)
                        Text(item.title)
                            .font(.caption.weight(active || filtered ? .semibold : .medium))
                            .foregroundStyle(KachaPalette.ink)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 2).padding(.vertical, 8)
                    .frame(maxWidth: .infinity, minHeight: 62)
                    .background(active ? KachaPalette.accentSoft : .clear, in: .rect(cornerRadius: 14))
                    .overlay(alignment: .topTrailing) {
                        if filtered {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(KachaPalette.warm, KachaPalette.warmSoft)
                                .padding(4)
                        }
                    }
                    .contentShape(Rectangle())
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: active)
                }
                .buttonStyle(KachaPressStyle())
                .accessibilityLabel(item.title)
                .accessibilityValue(filtered ? L("已筛选") : "")
                .accessibilityAddTraits(active ? .isSelected : [])
                .accessibilityIdentifier("info.field.\(item.id)")
            }
        }
    }
}

private struct PhotoInfoRow: View {
    let option: PhotoInfoOption
    let field: PhotoInfoField
    let selected: Bool
    let action: () -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if !typeSize.isAccessibilitySize {
                    if let id = option.coverID, let photo = store.photo(id) {
                        PhotoImage(photo: photo, thumbnailSize: 144)
                            .frame(width: 46, height: 46)
                            .clipShape(.rect(cornerRadius: 11))
                            .accessibilityHidden(true)
                    } else {
                        KachaIconBadge(symbol: field.symbol, size: 46)
                    }
                }
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    : AnyLayout(HStackLayout(spacing: 10))
                layout {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(option.title)
                            .font(.subheadline.weight(selected ? .semibold : .medium))
                            .foregroundStyle(KachaPalette.ink)
                        if !option.context.isEmpty {
                            Text(option.context).font(.caption).foregroundStyle(KachaPalette.secondary)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                    Text(L("%@ 项", String(option.count))).monospacedDigit()
                        .font(.footnote.weight(.medium)).foregroundStyle(KachaPalette.secondary)
                        .fixedSize()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? KachaPalette.indigo : KachaPalette.tertiary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 46).contentShape(Rectangle())
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("info.option.\(field.id).\(option.id)")
    }
}

private struct PhotoInfoReadControls: View {
    let draft: PhotoScope
    let summary: PhotoInfoSummary?
    @Environment(AppStore.self) private var store

    var body: some View {
        if store.readingMetadata {
            VStack(alignment: .leading, spacing: 10) {
                ProgressView(value: Double(store.metadataReadCount), total: Double(max(1, store.metadataReadTotal)))
                Button { store.stopMetadataReading() } label: {
                    Label(L("暂停读取 %@/%@", String(store.metadataReadCount), String(store.metadataReadTotal)),
                          systemImage: "pause.circle")
                }.accessibilityIdentifier("info.pause")
            }.padding(.vertical, 6)
        } else if let summary, summary.stillCount > 0 {
            let complete = summary.readCount == summary.stillCount
            VStack(alignment: .leading, spacing: 6) {
                if !complete {
                    Button { store.readCameraMetadata(in: draft) } label: {
                        Label(L("读取本地照片信息"), systemImage: "doc.text.magnifyingglass")
                            .font(.subheadline.weight(.semibold))
                    }
                    .disabled(store.loading || store.deleting)
                    .accessibilityIdentifier("info.scan")
                }
                Label(L("已读取 %@ / %@ 张照片", String(summary.readCount), String(summary.stillCount)),
                      systemImage: complete ? "checkmark.circle" : "photo.stack")
                    .font(.caption).monospacedDigit().foregroundStyle(KachaPalette.secondary)
                if !complete {
                    Text(L("每次最多读取 200 张，不下载 iCloud 原图。可继续读取或重试。"))
                        .font(.caption).foregroundStyle(KachaPalette.secondary)
                }
            }.padding(.vertical, 4)
        }
    }
}

#if DEBUG
#Preview("Photo info") {
    NavigationStack { PhotoInfoView(scope: .constant(PhotoScope())) }
        .environment({
            let store = AppStore(snapshotURL: FileManager.default.temporaryDirectory.appendingPathComponent("info-preview.json"),
                                 startServices: false, preloadedSnapshot: .absent)
            store.source = .demo
            store.loadDemo()
            return store
        }())
}

#Preview("Selected fields") {
    PhotoInfoTabs(field: .constant(.camera), draft: PhotoScope(cameraKeys: [CameraMetadata.unknownKey],
                                                              place: PhotoPlaceScope(unknownOnly: true)))
        .padding().kachaCard().padding()
}
#endif
