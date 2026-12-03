import SwiftUI
import Observation

struct LocationScopeView: View {
    @Binding var scope: PhotoScope
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var draft: PhotoPlaceScope
    @State private var preview = LocationScopePreviewModel()

    init(scope: Binding<PhotoScope>) {
        _scope = scope
        _draft = State(initialValue: scope.wrappedValue.place ?? PhotoPlaceScope())
    }
    private var hasFilter: Bool { draft.unknownOnly || draft.selectedID != nil || !draft.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var resultScope: PhotoScope {
        var result = scope
        result.location = nil; result.place = hasFilter ? draft : nil
        return result
    }
    private var baseScope: PhotoScope {
        var result = scope
        result.location = nil; result.place = nil
        return result
    }

    var body: some View {
        let selection = LocationPreviewSelection(baseScope: baseScope, draft: draft, hasFilter: hasFilter)
        let isTinyLibrary = store.photos.count <= 80
        let summary: LocationScopePreviewSummary? = {
            if isTinyLibrary {
                return store.locationPreviewInput().summarize(baseScope: baseScope, draft: draft, hasFilter: hasFilter)
            }
            return preview.summary
        }()
        let suggestions = summary?.suggestions ?? []
        NavigationStack {
            List {
                Group {
                    Section {
                        HStack(spacing: 10) {
                            Image(systemName: "magnifyingglass").foregroundStyle(KachaPalette.secondary).accessibilityHidden(true)
                            TextField(L("省、市、区县或拼音"), text: Binding(get: { draft.query }, set: {
                                draft.query = String($0.prefix(120)); draft.selectedID = nil; draft.selectedName = nil; draft.unknownOnly = false
                            }))
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .accessibilityLabel(L("搜索地点")).accessibilityIdentifier("location.search")
                        }.padding(12).background(KachaPalette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .listRowSeparator(.hidden)
                        Text(L("支持中文、英文、拼音、部分名称和近似拼写。"))
                            .font(.caption).foregroundStyle(KachaPalette.secondary)
                        choice(L("全部地点"), count: summary?.candidateCount, selected: !hasFilter) { draft = PhotoPlaceScope() }
                            .accessibilityIdentifier("location.any")
                        choice(L("地点未识别"), count: summary.map { $0.candidateCount - $0.identifiedCount }, selected: draft.unknownOnly) {
                            draft = PhotoPlaceScope(unknownOnly: true)
                        }.accessibilityIdentifier("location.unknown")
                        if hasFilter && !draft.unknownOnly {
                            Toggle(L("同时包含地点未识别的照片"), isOn: $draft.includesUnknown)
                        }
                    } footer: {
                        Text(L("地点未识别包括没有坐标、尚未识别或识别失败的照片。"))
                    }

                    Section {
                        ForEach(suggestions) { suggestion in
                            Button {
                                let includeUnknown = draft.includesUnknown
                                draft = suggestion.filter; draft.includesUnknown = includeUnknown
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(suggestion.name.title).foregroundStyle(.primary)
                                        if !suggestion.context.isEmpty {
                                            Text(suggestion.context).font(.caption).foregroundStyle(KachaPalette.secondary)
                                        }
                                    }
                                    Spacer()
                                    Text(L("约 %@ 张", String(suggestion.count))).font(.footnote).monospacedDigit().foregroundStyle(KachaPalette.secondary)
                                    if draft.selectedID == suggestion.id { Image(systemName: "checkmark").foregroundStyle(.primary) }
                                }.frame(minHeight: 48)
                            }
                            .accessibilityIdentifier("location.suggestion.\(suggestion.id)")
                            .accessibilityAddTraits(draft.selectedID == suggestion.id ? .isSelected : [])
                        }
                        if summary != nil && suggestions.isEmpty {
                            Text(draft.query.isEmpty ? L("识别照片地点后，常用地点会出现在这里。") : L("没有匹配的已识别地点，请尝试其他名称或继续识别。"))
                                .foregroundStyle(KachaPalette.secondary)
                        }
                    } header: { Text(draft.query.isEmpty ? L("常用地点") : L("匹配地点")) }
                      footer: { Text(L("按照片数量排序；仅统计当前范围内已识别且未受保护的照片，地点之间可能重叠。")) }

                    Section {
                        Label {
                            Text(L("已识别 %@ / %@ 项照片",
                                   summary.map { String($0.identifiedCount) } ?? "—",
                                   summary.map { String($0.candidateCount) } ?? "—"))
                                .accessibilityIdentifier("location.coverage")
                        } icon: {
                            Image(systemName: "checkmark.circle").accessibilityHidden(true)
                        }.font(.subheadline).monospacedDigit()
                        if store.source == .system {
                            LocationOnlineScanControls(baseScope: baseScope, hasPending: summary?.hasPendingPlaces ?? false)
                        } else {
                            Text(L("这里的地点是演示数据，不代表样例照片的真实拍摄地点。")).font(.footnote).foregroundStyle(KachaPalette.secondary)
                        }
                        DisclosureGroup(L("地点识别说明")) {
                            VStack(alignment: .leading, spacing: 12) {
                                if let database = OfflinePlaceLookup.shared {
                                    Text(L("已内置中国离线地名库：%@ 个省级、%@ 个市级区域", String(database.regions.count), String(database.cityCount)))
                                        .accessibilityIdentifier("location.offlineDatabase")
                                    Text(L("有坐标的照片会自动离线识别。边界不确定时保留省级结果；省级也无法确定时显示未识别。"))
                                    Text(L("边界数据年份 %@；边界简化和后续区划变更可能影响识别。", String(database.year)))
                                } else { Text(L("离线地名库暂不可用，仍可使用已有缓存或联网识别。")) }
                                Text(L("部分照片可能仅识别到城市，区县信息取决于地点服务。"))
                                Text(L("每次最多识别 20 个不同坐标，可暂停、继续；相同坐标共用结果。"))
                            }.font(.footnote).foregroundStyle(KachaPalette.secondary).padding(.vertical, 8)
                        }.font(.subheadline).accessibilityIdentifier("location.explanation")
                    } footer: {
                        Text(L("离线识别不发送坐标。仅点击“联网补充地名”时将照片坐标发送给 Apple，不发送照片，也不获取设备实时位置。"))
                    }
                }.listRowBackground(KachaPalette.glassRow)
            }
            .kachaList()
            .navigationTitle(L("地点")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("取消")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("应用")) { KachaHaptics.selection(); scope = resultScope; dismiss() }.accessibilityIdentifier("location.apply")
                }
            }
            .safeAreaInset(edge: .bottom) {
                Text(L("符合条件 %@ 项", summary.map { String($0.matchingCount) } ?? "—"))
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                    .contentTransition(.numericText())
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(KachaFloatingBarBackground())
                    .accessibilityIdentifier("location.count")
            }
        }
        .task(id: LocationPreviewRequest(selection: selection, revision: store.scopeRevision), priority: .utility) {
            guard !isTinyLibrary else { return }
            await preview.update(input: store.locationPreviewInput(), selection: selection)
        }
        .onDisappear { store.stopPlaceReading() }
        .onChange(of: phase) { _, value in if value != .active { store.stopPlaceReading() } }
        .onChange(of: store.isOnline) { _, value in if !value { store.stopPlaceReading() } }
    }

    private func choice(_ title: String, count: Int?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).foregroundStyle(.primary)
                Spacer()
                Text(count.map(String.init) ?? "—").foregroundStyle(KachaPalette.secondary)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle").foregroundStyle(.primary)
            }.frame(minHeight: 44)
        }.accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct LocationOnlineScanControls: View {
    let baseScope: PhotoScope
    let hasPending: Bool
    @Environment(AppStore.self) private var store

    var body: some View {
        if store.readingPlaces {
            ProgressView(value: Double(store.placesReadCount), total: Double(max(1, store.placesReadTotal)))
            Button(L("暂停识别 %@/%@", String(store.placesReadCount), String(store.placesReadTotal))) { store.stopPlaceReading() }
        } else {
            Button(L("联网补充地名")) { store.readPlaces(in: baseScope) }
                .disabled(store.loading || store.deleting || !store.isOnline || !hasPending)
                .accessibilityIdentifier("location.scan")
        }
        if let status = store.placeStatus { Text(LT(status)).font(.footnote).foregroundStyle(KachaPalette.secondary) }
        if !store.isOnline { Text(L("离线省市识别可用，联网后可补充更多地名。")).font(.footnote) }
    }
}

private struct LocationPreviewSelection: Equatable, Sendable {
    var baseScope: PhotoScope
    var draft: PhotoPlaceScope
    var hasFilter: Bool
}

private struct LocationPreviewRequest: Equatable {
    var selection: LocationPreviewSelection
    var revision: UInt64
}

@MainActor @Observable
private final class LocationScopePreviewModel {
    private(set) var selection: LocationPreviewSelection?
    private(set) var summary: LocationScopePreviewSummary?

    func update(input: LocationScopePreviewInput, selection: LocationPreviewSelection) async {
        let priority: TaskPriority = self.selection == selection ? .utility : .userInitiated
        let worker = Task.detached(priority: priority) {
            input.summarize(baseScope: selection.baseScope, draft: selection.draft, hasFilter: selection.hasFilter)
        }
        let result = await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
        guard !Task.isCancelled, let result else { return }
        if self.selection != selection { self.selection = selection }
        if summary != result { summary = result }
    }
}
