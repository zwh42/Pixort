import SwiftUI
import Observation

struct ScopeView: View {
    let mode: OrganizeMode
    var onStart: () -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var scope = PhotoScope()
    @State private var sheet: ScopeSheet?
    @State private var replacing = false
    @State private var preset: RoundPreset = .custom
    @State private var preview = ScopePreviewModel()
    @State private var randomSeed = UInt64.random(in: .min ... .max)

    private enum ScopeSheet: String, Identifiable { case dates, location, origins, tagging; var id: String { rawValue } }

    var body: some View {
        let selection = ScopePreviewSelection(scope: scope, preset: preset, seed: randomSeed)
        let summary = preview.selection == selection ? preview.summary : nil
        let eligibleCount = summary?.photoCount ?? 0
        List {
            Group {
                if !typeSize.isAccessibilitySize {
                    Section {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("\(mode.title) · \(store.source.title)")
                                .font(.footnote.weight(.medium)).foregroundStyle(KachaPalette.secondary)
                            Text(L("这次整理什么？"))
                                .font(KachaTypography.heading(size: 24, relativeTo: .title2, fallback: .title2.weight(.bold)))
                        }
                        .padding(.vertical, 2)
                        .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
                        .listRowBackground(Color.clear)
                    }
                }
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        let layout = typeSize.isAccessibilitySize
                            ? AnyLayout(VStackLayout(spacing: 8))
                            : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
                        layout {
                            ForEach(RoundPreset.allCases) { option in
                                Button {
                                    KachaHaptics.selection()
                                    preset = option
                                    if option == .thisMonth { scope = RoundPlanner.monthScope(scope, now: Date()) }
                                    if option == .randomTwenty { randomSeed = UInt64.random(in: .min ... .max) }
                                } label: {
                                    ScopePresetLabel(option: option, selected: preset == option)
                                }.buttonStyle(KachaPressStyle())
                                    .accessibilityIdentifier("scope.preset.\(option.rawValue)")
                                    .accessibilityAddTraits(preset == option ? .isSelected : [])
                            }
                        }
                        Text(presetDescription)
                            .font(.subheadline).foregroundStyle(KachaPalette.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if typeSize.isAccessibilitySize {
                            Text(roundSummary(summary))
                                .font(.caption).foregroundStyle(KachaPalette.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }.padding(.vertical, 6)
                    if let session = store.session {
                        Button { KachaHaptics.selection(); onStart() } label: {
                            KachaPropertyRow(symbol: "arrow.turn.down.right", title: L("继续上次整理"),
                                             value: L("已决定 %@ / %@", String(session.decidedCount), String(session.photoIDs.count)),
                                             badgeTone: .accent)
                        }.accessibilityIdentifier("scope.resume")
                    }
                    NavigationLink {
                        OrganizeProgressView(mode: mode, onStart: onStart)
                    } label: {
                        KachaPropertyRow(symbol: "calendar", title: L("月份进度与历史"), value: L("查看已保存的决定"), showsChevron: false, badgeTone: .accent)
                    }.accessibilityIdentifier("scope.history")
                } header: {
                    if !typeSize.isAccessibilitySize {
                        KachaSectionTitle(title: L("从一小轮开始"))
                    }
                }
                footer: {
                    if preset != .custom {
                        Text(L("快捷预设会跳过已保留、待删和稍后项目。已识别的组会完整加入，可能超过20张；筛选范围外的照片不会加入。"))
                    }
                }
                Section {
                    categoryRow(.all)
                    categoryRow(.duplicates)
                    categoryRow(.similar)
                    categoryRow(.screenshots)
                    DisclosureGroup {
                        ForEach(PhotoCategory.contentCategories) { category in categoryRow(category) }
                        if store.source == .system {
                            ScopeContentAnalysisControls(summary: summary)
                        }
                        Text(L("人物由本机识别，不能读取系统人物姓名。分类可能重叠；未检出人物不代表绝对无人。"))
                            .font(.footnote).foregroundStyle(.secondary)
                    } label: {
                        HStack(spacing: 12) {
                            if !typeSize.isAccessibilitySize {
                                KachaIconBadge(symbol: "sparkles", tone: scope.category.isContent ? .accent : .neutral, size: 30)
                            }
                            Text(L("按照片内容")).font(.body.weight(.medium))
                            Spacer()
                            if scope.category.isContent {
                                Text(scope.category.title).font(.subheadline).foregroundStyle(KachaPalette.accent)
                            }
                        }.frame(minHeight: 44).accessibilityIdentifier("scope.contentTypes")
                    }
                    DisclosureGroup {
                        ForEach(PhotoCategory.mediaCategories) { category in
                            categoryRow(category)
                        }
                    } label: {
                        HStack(spacing: 12) {
                            if !typeSize.isAccessibilitySize {
                                KachaIconBadge(symbol: "square.stack.3d.up", tone: PhotoCategory.mediaCategories.contains(scope.category) ? .accent : .neutral, size: 30)
                            }
                            Text(L("其他照片类型")).font(.body.weight(.medium))
                            Spacer()
                            if PhotoCategory.mediaCategories.contains(scope.category) {
                                Text(scope.category.title).font(.subheadline).foregroundStyle(KachaPalette.accent)
                            }
                        }.frame(minHeight: 44).accessibilityIdentifier("scope.types")
                    }
                } header: { KachaSectionTitle(title: L("整理内容")) }
                if store.source == .system { ScopeAnalysisSection(hasPhotos: (summary?.libraryCount ?? 0) > 0) }
                Section {
                    Button { if preset == .thisMonth { preset = .custom }; sheet = .dates } label: {
                        KachaPropertyRow(symbol: "calendar", title: L("时间"), value: dateLabel,
                                         badgeTone: scope.startDate != nil ? .indigo : .neutral)
                    }.accessibilityIdentifier("scope.dates")
                    Button { sheet = .location } label: {
                        KachaPropertyRow(symbol: "mappin.and.ellipse", title: L("地点"), value: scope.place?.title ?? L("全部地点"),
                                         badgeTone: scope.place != nil ? .warm : .neutral)
                    }.accessibilityIdentifier("scope.location")
                    Button { sheet = .origins } label: {
                        KachaPropertyRow(symbol: "line.3.horizontal.decrease", title: L("设备与来源"), value: scope.filterSummary,
                                         badgeTone: scope.filterSummary != L("不限") ? .accent : .neutral)
                    }.accessibilityIdentifier("scope.origins")
                } header: { KachaSectionTitle(title: L("本次范围")) }
                Section {
                    Button(L("批量标记来源")) { sheet = .tagging }
                        .font(.subheadline.weight(.medium)).disabled(eligibleCount == 0).accessibilityIdentifier("scope.tagging")
                    if scope != PhotoScope() || preset != .custom {
                        Button(L("清除所有筛选"), role: .destructive) {
                            KachaHaptics.selection()
                            scope = PhotoScope(); preset = .custom
                        }
                    }
                }
                Section {
                    Text(L("优先整理已确认有本地原图的照片。分类可能重叠，地点未识别的照片可单独查看。"))
                        .font(.footnote).foregroundStyle(KachaPalette.secondary)
                        .listRowBackground(Color.clear)
                }
            }.listRowBackground(KachaPalette.glassRow)
        }
        .kachaList()
        .navigationTitle(L("选择范围")).navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                (typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 16))) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L("%@ 项照片", summary.map { String($0.photoCount) } ?? "—"))
                            .font(.headline.weight(.semibold)).monospacedDigit()
                            .contentTransition(.numericText())
                            .accessibilityIdentifier("scope.photoCount")
                        if !typeSize.isAccessibilitySize {
                            Text(roundSummary(summary))
                                .font(.caption).foregroundStyle(KachaPalette.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                    Button {
                        KachaHaptics.selection()
                        if store.session != nil { replacing = true }
                        else { begin() }
                    } label: {
                        HStack(spacing: 6) {
                            Text(L("开始整理"))
                            if !typeSize.isAccessibilitySize {
                                Image(systemName: "arrow.right").font(.subheadline.weight(.semibold)).accessibilityHidden(true)
                            }
                        }.frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil)
                    }.buttonStyle(KachaButtonStyle(emphasis: .primary)).layoutPriority(1)
                        .disabled(eligibleCount == 0)
                        .accessibilityIdentifier("scope.start")
                }.padding(.horizontal, 20).padding(.vertical, 12)
            }.background(KachaFloatingBarBackground())
        }
        .task(id: ScopePreviewRequest(selection: selection, revision: store.scopeRevision,
                                    originalRevision: preset == .randomTwenty && store.scopePreviewUsesOriginalPriority
                                        ? store.originalAvailabilityRevision : 0), priority: .utility) {
            await preview.update(input: store.scopePreviewInput(preset: preset), selection: selection)
        }
        .sheet(item: $sheet) { type in
            switch type {
            case .dates: DateScopeView(scope: $scope)
            case .location: LocationScopeView(scope: $scope)
            case .origins: SourceFiltersView(scope: $scope)
            case .tagging: SourceTaggingView(photos: store.items(in: scope))
            }
        }
        .confirmationDialog(L("开始新的整理？"), isPresented: $replacing, titleVisibility: .visible) {
            Button(L("替换上次任务"), role: .destructive) { begin() }
            Button(L("取消"), role: .cancel) {}
        } message: { Text(L("将进入新的整理范围。之前的待删和稍后项目会保留在首页待复核清单，不会删除系统照片。")) }
    }

    private var presetDescription: String {
        switch preset {
        case .custom: L("按时间、地点或内容挑选照片。")
        case .thisMonth: L("接着整理这个月还没决定的照片。")
        case .randomTwenty: L("随机选一小轮，随时可以停下。")
        }
    }

    private func roundSummary(_ summary: ScopePreviewSummary?) -> String {
        preset == .custom ? (scope.filterSummary == L("不限") ? scope.category.title : scope.filterSummary)
            : L("%@ 张未整理，另含组内参照", summary.map { String($0.newCount) } ?? "—")
    }

    private var dateLabel: String {
        guard let start = scope.startDate, let end = scope.endDate else { return L("全部时间") }
        return "\(LDate(start)) — \(LDate(end))"
    }

    private func categoryRow(_ category: PhotoCategory) -> some View {
        let selected = scope.category == category
        return Button {
            KachaHaptics.selection()
            scope.category = category
        } label: {
            HStack(spacing: 12) {
                if !typeSize.isAccessibilitySize {
                    Image(systemName: categoryIcon(category))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(selected ? KachaPalette.onAccent : KachaPalette.secondary)
                        .frame(width: 30, height: 30)
                        .background(selected ? KachaPalette.accent : KachaPalette.surface,
                                    in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .accessibilityHidden(true)
                }
                (typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                 : AnyLayout(HStackLayout(spacing: 12))) {
                    Text(category.title).fontWeight(selected ? .semibold : .regular)
                        .foregroundStyle(KachaPalette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                    ScopeCategoryCount(category: category,
                        count: preview.selection == ScopePreviewSelection(scope: scope, preset: preset, seed: randomSeed)
                            ? preview.summary?.categoryCounts[category] : nil)
                        .font(.footnote.weight(selected ? .medium : .regular)).monospacedDigit()
                        .foregroundStyle(selected ? KachaPalette.accent : KachaPalette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Image(systemName: "checkmark").font(.subheadline.weight(.semibold))
                    .foregroundStyle(KachaPalette.accent)
                    .opacity(selected ? 1 : 0).accessibilityHidden(true)
            }.frame(minHeight: 44).padding(.vertical, 2)
        }.accessibilityIdentifier("category.\(category.rawValue)")
            .accessibilityAddTraits(selected ? .isSelected : [])
            .listRowBackground(selected ? KachaPalette.accentSoft : KachaPalette.glassRow)
    }

    private func categoryIcon(_ category: PhotoCategory) -> String {
        switch category {
        case .duplicates: "square.on.square"
        case .similar: "rectangle.on.rectangle.angled"
        case .all: "photo.on.rectangle"
        case .screenshots: "viewfinder"
        case .nonScreenshots: "photo"
        case .people: "person.crop.rectangle"
        case .noPeople: "person.slash"
        case .pets: "pawprint"
        case .food: "fork.knife"
        case .nature: "mountain.2"
        case .textDocuments: "doc.text"
        case .unclassified: "questionmark.square"
        case .portraits: "person.crop.square"
        case .panoramas: "pano"
        case .live: "livephoto"
        case .videos: "video"
        case .recordings: "record.circle"
        case .bursts: "square.stack"
        }
    }

    private func begin() {
        if store.startSession(mode: mode, scope: scope, preset: preset, seed: randomSeed) { onStart() }
    }
}

private struct ScopeCategoryCount: View {
    let category: PhotoCategory
    let count: Int?
    @Environment(AppStore.self) private var store

    var body: some View {
        if category.isGroup, let status = store.groupAnalysisStatus {
            if let count, count > 0, store.hasUsablePartialGroups {
                Text(L("已发现 %@ 组", String(count)))
            } else {
                Text(L(status))
            }
        } else if let count {
            Text(L(category.isGroup ? "%@ 组" : "%@ 项", String(count)))
        } else {
            Text("—")
        }
    }
}

private struct ScopeContentAnalysisControls: View {
    let summary: ScopePreviewSummary?
    @Environment(AppStore.self) private var store

    var body: some View {
        Text(L("已识别 %@ / %@ 张照片", summary.map { String($0.contentRecognized) } ?? "—", summary.map { String($0.contentTotal) } ?? "—"))
            .font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("scope.contentCoverage")
        if store.classifyingContent {
            ProgressView(value: Double(store.contentProcessedCount), total: Double(max(1, store.contentTotalCount))) {
                Text(L("正在识别内容 %@ / %@", String(store.contentProcessedCount), String(store.contentTotalCount)))
            }.accessibilityIdentifier("scope.contentProgress")
            Button(L("暂停内容识别")) { store.stopContentAnalysis() }.accessibilityIdentifier("scope.pauseContent")
        } else {
            Button(L("识别照片内容")) { store.analyzeContent() }.accessibilityIdentifier("scope.classifyContent")
                .disabled(store.loading || store.deleting)
        }
        Text(L("仅识别本机可用预览。未完成或无法读取的照片保留在待识别分类，可稍后继续。"))
            .font(.footnote).foregroundStyle(.secondary)
    }

}

private struct ScopeAnalysisSection: View {
    let hasPhotos: Bool
    @Environment(AppStore.self) private var store

    var body: some View {
        Section {
            Toggle(L("自动分析照片"), isOn: Binding(
                get: { store.automaticAnalysisEnabled },
                set: { store.setAutomaticAnalysisEnabled($0) }
            ))
            .disabled(store.deleting)
            .accessibilityIdentifier("scope.automaticAnalysis")
            if store.analyzing {
                LibraryAnalysisProgressView(accessibilityPrefix: "scope")
                Button(L("暂停")) { store.stopAnalysis() }
                    .accessibilityIdentifier("scope.pauseAnalysis")
            } else {
                if !store.automaticAnalysisEnabled && !store.hasAnalyzed {
                    Text(L("自动分析已关闭，可手动开始分析。"))
                        .font(.footnote).foregroundStyle(.secondary)
                } else if store.analysisPausedByUser && !store.hasAnalyzed {
                    Text(L("分析已暂停，下次将继续使用已保存的结果。"))
                        .font(.footnote).foregroundStyle(.secondary)
                } else if store.analysisNeedsUpdate {
                    Text(L("照片范围已变化，将自动更新分析。"))
                        .font(.footnote).foregroundStyle(.secondary)
                } else if store.hasAnalyzed {
                    Label(L("分析已完成"), systemImage: "checkmark.circle")
                        .font(.subheadline).accessibilityIdentifier("scope.analysisComplete")
                } else if store.analysisSnapshot != nil {
                    Text(L("分析未完成，将从已保存的进度继续。"))
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text(L("相册读取后会自动分析重复与相似照片。"))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Button(store.analysisSnapshot != nil && !store.hasAnalyzed ? L("继续分析重复与相似照片")
                       : store.analysisNeedsUpdate || store.hasAnalyzed ? L("重新分析重复与相似照片") : L("分析重复与相似照片")) {
                    store.analyze()
                }
                .disabled(store.loading || store.deleting || !hasPhotos)
                .accessibilityIdentifier("scope.analyze")
                if store.unavailableCount > 0 {
                    Text(L("%@ 项尚未完整验证。仍可从其他分类查看。", String(store.unavailableCount)))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        } footer: {
            Text(L("Wi-Fi 下自动下载所需 iCloud 原件，使用流量前会询问你。未下载的资源不作完全重复判断。"))
        }
    }

}

private struct ScopePreviewSelection: Equatable, Sendable {
    var scope: PhotoScope
    var preset: RoundPreset
    var seed: UInt64
}

private struct ScopePreviewRequest: Equatable {
    var selection: ScopePreviewSelection
    var revision: UInt64
    var originalRevision: UInt64
}

/// Owns the asynchronous preview's lifecycle. Only the latest request can publish;
/// equal counts do not invalidate the List when random-round priority changes.
@MainActor @Observable
private final class ScopePreviewModel {
    private(set) var selection: ScopePreviewSelection?
    private(set) var summary: ScopePreviewSummary?

    func update(input: ScopePreviewInput, selection: ScopePreviewSelection) async {
        // Recounts driven by background analysis can yield to UI work. A
        // newly chosen range still gets an interactive-priority preview.
        let priority: TaskPriority = self.selection == selection ? .utility : .userInitiated
        let worker = Task.detached(priority: priority) {
            input.summarize(scope: selection.scope, preset: selection.preset, seed: selection.seed)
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

private struct ScopePresetLabel: View {
    let option: RoundPreset
    let selected: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    private var symbol: String {
        switch option {
        case .custom: "slider.horizontal.3"
        case .thisMonth: "calendar"
        case .randomTwenty: "die.face.5.fill"
        }
    }

    private var accentColor: Color {
        switch option {
        case .custom: KachaPalette.accent
        case .thisMonth: KachaPalette.indigo
        case .randomTwenty: KachaPalette.warm
        }
    }

    private var softColor: Color {
        switch option {
        case .custom: KachaPalette.accentSoft
        case .thisMonth: KachaPalette.indigoSoft
        case .randomTwenty: KachaPalette.warmSoft
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: symbol).font(.title3.weight(.semibold))
                Spacer(minLength: 0)
                selectionMark
            }.accessibilityHidden(true)
            Text(option.title).font(.subheadline.weight(selected ? .bold : .semibold))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(13)
        .frame(maxWidth: .infinity, minHeight: typeSize.isAccessibilitySize ? 56 : 96, alignment: .topLeading)
        .foregroundStyle(selected ? accentColor : KachaPalette.ink)
        .background {
            ZStack {
                shape.fill(.ultraThinMaterial)
                shape.fill(selected ? softColor : Color.white.opacity(0.62))
            }
        }
        .overlay {
            shape.strokeBorder(selected ? accentColor.opacity(0.82) : Color.white.opacity(0.90), lineWidth: selected ? 1.6 : 1.0)
        }
        .contentShape(Rectangle())
    }

    private var selectionMark: some View {
        Group {
            if selected {
                Image(systemName: "checkmark.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(option == .custom ? KachaPalette.onAccent : Color.white, accentColor)
            } else {
                Image(systemName: "circle")
                    .foregroundStyle(KachaPalette.secondary.opacity(0.65))
            }
        }
        .font(.subheadline.weight(.semibold))
    }
}

private struct DateScopeView: View {
    @Binding var scope: PhotoScope
    @Environment(\.dismiss) private var dismiss
    @State private var start = Date()
    @State private var end = Date()
    var body: some View {
        NavigationStack {
            Form {
                DatePicker(L("开始日期"), selection: $start, displayedComponents: .date)
                DatePicker(L("结束日期"), selection: $end, in: start..., displayedComponents: .date)
                Button(L("全部时间")) { scope.startDate = nil; scope.endDate = nil; dismiss() }
                Text(L("包含结束日期当天。日期未知的照片保留在全部时间中。")).font(.footnote).foregroundStyle(.secondary)
            }
            .navigationTitle(L("时间范围")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("取消")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("应用")) { scope.startDate = start; scope.endDate = max(start, end); dismiss() }
                }
            }
            .onAppear { start = scope.startDate ?? Calendar.current.date(byAdding: .month, value: -2, to: Date())!; end = scope.endDate ?? Date() }
            .onChange(of: start) { _, value in if end < value { end = value } }
        }.presentationDetents([.medium, .large])
    }
}
