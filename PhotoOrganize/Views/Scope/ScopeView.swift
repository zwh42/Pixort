import SwiftUI

/// The visible scope is a draft. Only the bottom action installs a new swipe queue.
struct ScopeView: View {
    let onStart: () -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var scope: PhotoScope
    @State private var sheet: ScopeSheet?
    @State private var replacing = false
    @State private var switchingLibrary = false
    @State private var targetCount: Int
    @State private var naming = false
    @State private var name = ""
    // Captured when the sheet is requested. Reading the whole scope here on
    // every evaluation re-enriched the library while the sheet was open.
    @State private var taggingPhotos: [PhotoItem] = []
    @State private var starting = false
    @State private var preset: RoundPreset
    @State private var preview = AsyncDerivedState<ScopePreviewSelection, ScopePreviewSummary>()
    @State private var randomSeed = UInt64.random(in: .min ... .max)
    @State private var previousDates: (Date?, Date?) = (nil, nil)

    private enum ScopeSheet: String, Identifiable { case dates, info, location, origins, tagging, people, practice; var id: String { rawValue } }

    init(initialSession: OrganizeSession? = nil, onStart: @escaping () -> Void) {
        self.onStart = onStart
        let draft = initialSession?.scope ?? PhotoScope()
        let selectedPreset = initialSession?.roundPreset ?? .custom
        // A saved round keeps its original dates. A new "this month" draft
        // must show the same month that the planner will actually use.
        _scope = State(initialValue: selectedPreset == .thisMonth ? RoundPlanner.monthScope(draft, now: Date()) : draft)
        _preset = State(initialValue: selectedPreset)
        _targetCount = State(initialValue: initialSession?.roundSize ?? 20)
    }

    private var remaining: Int {
        guard let progress = store.session?.swipeProgress else { return 0 }
        return progress.total - progress.seen
    }

    private var canContinue: Bool {
        guard let session = store.session, session.startedFromSwipeHome != true, session.isFeatured != true,
              session.anniversaryDate == nil, (preset != .randomTwenty || targetCount == (session.roundSize ?? 20)),
              session.scope == scope, (session.roundPreset ?? .custom) == preset else { return false }
        return remaining > 0 && !store.homeSwipeIDs(limit: 1).isEmpty
    }

    private var hasFilters: Bool { scope != PhotoScope() || preset != .custom }

    var body: some View {
        let selection = ScopePreviewSelection(scope: scope, preset: preset, seed: randomSeed, targetCount: targetCount)
        let summary = preview.output(matching: selection)
        List {
            Group {
                savedSelections
                filters(summary)
                categories(summary)
                presets
                if !hasFilters && remaining == 0 && store.swipeReviewIDs.isEmpty {
                    featuredPool
                }
                libraryLinks(summary)
                if store.source == .system {
                    ScopeAnalysisSection(hasPhotos: (summary?.libraryCount ?? 0) > 0)
                    Section {
                        HomeLibraryStatus()
                        HomeGroupStatus()
                    }
                } else {
                    Section {
                        Button(L("连接系统相册")) {
                            if store.session != nil { switchingLibrary = true }
                            else { Task { await store.connectSystemLibrary() } }
                        }.accessibilityIdentifier("home.connect")
                    } footer: {
                        Text(L("演示画面，不会改变你的系统相册。"))
                    }
                }
            }
            .listRowBackground(KachaPalette.glassRow)
            .listRowSeparatorTint(KachaPalette.rule)
        }
        .kachaList()
        .navigationTitle(L("高级功能")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    KachaHaptics.selection()
                    store.showingSettings = true
                } label: {
                    Label(L("设置"), systemImage: "gearshape")
                }
                .accessibilityIdentifier("home.settings")
            }
        }
        .safeAreaInset(edge: .bottom) { dock(summary) }
        .disabled(starting)
        .overlay { if starting { ProgressView().padding().background(.regularMaterial, in: Circle()) } }
        .alert(L("固定到首页"), isPresented: $naming) {
            TextField(L("任务名称"), text: $name)
            Button(L("取消"), role: .cancel) {}
            Button(L("保存")) {
                _ = store.toggleSavedRound(SavedRound(source: store.source,
                    title: String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(36)),
                    scope: scope, preset: preset, size: targetCount))
            }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .onChange(of: store.libraryDay) { _, day in
            if preset == .thisMonth { scope = RoundPlanner.monthScope(scope, now: day) }
        }
        .task(id: ScopePreviewRequest(selection: selection, revision: store.scopeRevision,
                                      originalRevision: preset == .randomTwenty && store.scopePreviewUsesOriginalPriority
                                          ? store.originalAvailabilityRevision : 0), priority: .utility) {
            let input = store.scopePreviewInput(preset: preset)
            await preview.update(query: selection) {
                input.summarize(scope: selection.scope, preset: selection.preset, seed: selection.seed, targetCount: selection.targetCount)
            }
        }
        .sheet(item: $sheet) { type in
            switch type {
            case .people: PeopleFilterView(selection: $scope.personName)
            case .dates:
                DateScopeView(scope: Binding(get: { scope }, set: { value in
                    scope = value
                    if preset == .thisMonth { preset = .custom }
                }))
            case .practice: SortingPracticeView()
            case .info: NavigationStack { PhotoInfoView(scope: $scope) }
            case .location: LocationScopeView(scope: $scope)
            case .origins: SourceFiltersView(scope: $scope)
            case .tagging: SourceTaggingView(photos: taggingPhotos)
            }
        }
        .confirmationDialog(L("开始新的整理？"), isPresented: $replacing, titleVisibility: .visible) {
            Button(L("开始新一组")) { begin() }
            Button(L("取消"), role: .cancel) {}
        } message: { Text(L("未看的照片仍留在相册中。之前的待删和稍后记录会单独保留。")) }
        .confirmationDialog(L("切换照片来源"), isPresented: $switchingLibrary, titleVisibility: .visible) {
            Button(L("替换当前任务"), role: .destructive) { Task { await store.connectSystemLibrary() } }
            Button(L("取消"), role: .cancel) {}
        } message: { Text(L("当前这组演示照片将关闭。系统相册的待删和稍后记录会保留。")) }
    }

    @ViewBuilder private var savedSelections: some View {
        let pending = store.pendingReviews.count
        if remaining > 0 || pending > 0 {
            Section {
                if remaining > 0 {
                    Button(action: onStart) {
                        KachaPropertyRow(symbol: "arrow.turn.down.right", title: L("接着看"),
                                         value: L("还有 %@ 张没看", String(remaining)), badgeTone: .accent)
                    }.accessibilityIdentifier("home.resume")
                }
                if pending > 0 {
                    NavigationLink(value: AppRoute.pendingReview) {
                        KachaPropertyRow(symbol: "tray", title: L("待删与稍后"), value: L("%@ 项", String(pending)),
                                         showsChevron: false)
                    }.accessibilityIdentifier("home.pending")
                }
            }
        }
    }

    private func filters(_ summary: ScopePreviewSummary?) -> some View {
        let info = summary?.photoInfo ?? scope.photoInfoSummary()
        return Section {
            Button { sheet = .info } label: {
                KachaPropertyRow(symbol: PhotoInfoField.pickerSymbol, title: L("照片信息"), value: "",
                                 subtitle: info.isEmpty ? L("地点、设备、镜头、格式等") : info,
                                 badgeTone: info.isEmpty ? .neutral : .warm)
            }.accessibilityIdentifier("scope.info")
            Button { sheet = .location } label: {
                KachaPropertyRow(symbol: "mappin.and.ellipse", title: L("地点"), value: scope.place?.title ?? L("全部地点"),
                                 badgeTone: scope.place != nil ? .accent : .neutral)
            }.accessibilityIdentifier("scope.location")
            Button { sheet = .origins } label: {
                KachaPropertyRow(symbol: "camera", title: L("设备与来源"), value: scope.filterSummary,
                                 badgeTone: scope.filterSummary != L("不限") ? .accent : .neutral)
            }.accessibilityIdentifier("scope.origins")
            Button { sheet = .people } label: {
                KachaPropertyRow(symbol: "person.crop.square", title: L("已标记人物"),
                                 value: scope.personName ?? L("不限"), badgeTone: scope.personName == nil ? .neutral : .accent)
            }.accessibilityIdentifier("scope.people")
            Button { sheet = .dates } label: {
                KachaPropertyRow(symbol: "calendar", title: L("时间"), value: dateLabel,
                                 badgeTone: scope.startDate != nil ? .accent : .neutral)
            }.accessibilityIdentifier("scope.dates")
        } header: {
            HStack {
                KachaSectionTitle(title: L("选择整理范围"), font: .headline)
                Spacer()
                if hasFilters {
                    Button(L("清除所有筛选")) {
                        KachaHaptics.selection()
                        scope = PhotoScope()
                        preset = .custom
                    }
                    .font(.footnote.weight(.medium)).textCase(nil)
                    .foregroundStyle(KachaPalette.accent)
                    .accessibilityIdentifier("scope.clear")
                }
            }
        }
    }

    private func categories(_ summary: ScopePreviewSummary?) -> some View {
        Section {
            categoryRow(.all, summary: summary)
            DisclosureGroup {
                ForEach(PhotoCategory.contentCategories) { category in categoryRow(category, summary: summary) }
                if store.source == .system {
                    ScopeContentAnalysisControls(summary: summary)
                }
                Text(L("人物由本机识别，不能读取系统人物姓名。分类可能重叠；未检出人物不代表绝对无人。"))
                    .font(.footnote).foregroundStyle(KachaPalette.secondary)
            } label: {
                HStack(spacing: 12) {
                    if !typeSize.isAccessibilitySize {
                        KachaIconBadge(symbol: "sparkles", tone: scope.category.isContent ? .accent : .neutral, size: 28)
                    }
                    Text(L("按照片内容")).font(.subheadline.weight(.medium))
                    Spacer()
                    if scope.category.isContent {
                        Text(scope.category.title).font(.footnote.weight(.medium)).foregroundStyle(KachaPalette.accent)
                    }
                }.frame(minHeight: 42).accessibilityIdentifier("scope.contentTypes")
            }
            categoryRow(.screenshots, summary: summary)
            categoryRow(.similar, summary: summary)
            categoryRow(.duplicates, summary: summary)
            DisclosureGroup {
                ForEach(PhotoCategory.mediaCategories) { category in
                    categoryRow(category, summary: summary)
                }
            } label: {
                HStack(spacing: 12) {
                    if !typeSize.isAccessibilitySize {
                        KachaIconBadge(symbol: "square.stack.3d.up", tone: PhotoCategory.mediaCategories.contains(scope.category) ? .accent : .neutral, size: 28)
                    }
                    Text(L("其他照片类型")).font(.subheadline.weight(.medium))
                    Spacer()
                    if PhotoCategory.mediaCategories.contains(scope.category) {
                        Text(scope.category.title).font(.footnote.weight(.medium)).foregroundStyle(KachaPalette.accent)
                    }
                }.frame(minHeight: 42).accessibilityIdentifier("scope.types")
            }
        } header: { KachaSectionTitle(title: L("内容与类型")) }
    }

    private var presets: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 8))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
                layout {
                    ForEach(RoundPreset.allCases) { option in
                        Button {
                            KachaHaptics.selection()
                            setPreset(option)
                            if option == .randomTwenty { randomSeed = UInt64.random(in: .min ... .max) }
                        } label: {
                            ScopePresetLabel(option: option, selected: preset == option)
                        }
                        .buttonStyle(KachaPressStyle())
                        .accessibilityIdentifier("scope.preset.\(option.rawValue)")
                        .accessibilityAddTraits(preset == option ? .isSelected : [])
                    }
                }
            }
            .padding(.vertical, 2)
            if preset == .randomTwenty {
                Picker(L("每组张数"), selection: $targetCount) {
                    ForEach(RoundPlanner.sizes, id: \.self) { size in
                        Text(L("%@ 张", String(size))).tag(size)
                    }
                }.pickerStyle(.segmented).accessibilityIdentifier("scope.batch")
            }
            Button {
                name = scope.category.title + (preset == .custom ? "" : " · " + preset.title)
                naming = true
            } label: {
                Label(L("固定到首页"), systemImage: "pin")
            }.accessibilityIdentifier("scope.pin")
            ForEach(store.savedRounds.filter { $0.source == store.source }) { saved in
                HStack {
                    Text(verbatim: saved.title)
                    Spacer()
                    Button(L("取消固定")) { store.toggleSavedRound(saved) }.buttonStyle(.borderless)
                }
            }
        } header: { KachaSectionTitle(title: L("本次范围")) } footer: {
            if preset != .custom {
                Text(L("跳过已处理项目，成组照片可能超出目标张数。只整理筛选范围内的照片。"))
            }
        }
    }

    private func setPreset(_ option: RoundPreset) {
        if option == .thisMonth && preset != .thisMonth {
            previousDates = (scope.startDate, scope.endDate)
            scope = RoundPlanner.monthScope(scope, now: Date())
        } else if option != .thisMonth && preset == .thisMonth {
            (scope.startDate, scope.endDate) = previousDates
        }
        preset = option
    }

    @ViewBuilder private var featuredPool: some View {
        let metrics = store.homeMetrics
        let photos = metrics.featuredPhotos
        if let cover = photos.first {
            Section {
                Button {
                    if store.startFeaturedSession(photos) { onStart() }
                } label: {
                    HStack(spacing: 12) {
                        PhotoImage(photo: cover, thumbnailSize: 144)
                            .frame(width: 52, height: 52).clipShape(.rect(cornerRadius: 10))
                            .accessibilityHidden(true)
                        Text(metrics.throwback?.title ?? L("相册精选")).font(.subheadline.weight(.medium))
                        Spacer()
                        Text(L("翻看 %@ 张", String(photos.count))).font(.footnote.weight(.semibold))
                            .foregroundStyle(KachaPalette.accent)
                    }
                }
                .accessibilityIdentifier(metrics.throwback == nil ? "home.discovery" : "home.throwback")
            } header: { KachaSectionTitle(title: L("直接查看精选")) }
        }
    }

    private func libraryLinks(_ summary: ScopePreviewSummary?) -> some View {
        Section {
            NavigationLink(value: AppRoute.history) {
                Label(L("按月份回顾"), systemImage: "calendar")
            }.accessibilityIdentifier("home.history")
            Button { sheet = .practice } label: {
                Label(L("用样片练习"), systemImage: "hand.draw")
            }.accessibilityIdentifier("scope.practice")
            NavigationLink(value: AppRoute.protectedPhotos) {
                Label(L("受保护照片"), systemImage: "heart.fill")
                Spacer()
                Text(String(store.protection.ids(for: store.source).count)).foregroundStyle(KachaPalette.secondary)
            }.accessibilityIdentifier("home.protected")
            Button { taggingPhotos = store.items(in: scope); sheet = .tagging } label: {
                Label(L("批量标记来源"), systemImage: "tag")
            }.disabled((summary?.photoCount ?? 0) == 0).accessibilityIdentifier("scope.tagging")
        } header: { KachaSectionTitle(title: L("我的整理记录")) }
    }

    private func dock(_ summary: ScopePreviewSummary?) -> some View {
        let resume = canContinue
        let count = resume ? remaining : summary?.swipeCount
        let large = typeSize.isAccessibilitySize
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            VStack(alignment: .leading, spacing: 3) {
                Text(L("%@ 项照片", count.map(String.init) ?? "—"))
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                    .contentTransition(.numericText()).accessibilityIdentifier("scope.photoCount")
                if !large || count == 0 {
                    Text(count == 0 ? L("没有可滑动的照片，请调整筛选条件。") : L("左滑待删，右滑保留"))
                        .font(.caption).foregroundStyle(KachaPalette.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            if !large { Spacer(minLength: 0) }
            Button {
                KachaHaptics.selection()
                if resume { onStart() }
                else if remaining > 0 || !store.swipeReviewIDs.isEmpty { replacing = true }
                else { begin() }
            } label: {
                HStack(spacing: 6) {
                    Text(resume ? L("继续滑动") : L("开始清理"))
                    if !large {
                        Image(systemName: "arrow.right").font(.caption.weight(.bold)).accessibilityHidden(true)
                    }
                }.frame(maxWidth: large ? .infinity : nil)
            }
            .buttonStyle(KachaButtonStyle(emphasis: .primary)).layoutPriority(1)
            .disabled((count ?? 0) == 0)
            .accessibilityIdentifier("scope.start")
        }
        .padding(.horizontal, 18).padding(.vertical, 10)
        .kachaDock()
    }

    private var dateLabel: String {
        guard let start = scope.startDate, let end = scope.endDate else { return L("全部时间") }
        return "\(LDate(start)) — \(LDate(end))"
    }

    private func categoryRow(_ category: PhotoCategory, summary: ScopePreviewSummary?) -> some View {
        let selected = scope.category == category
        return Button {
            KachaHaptics.selection()
            scope.category = category
        } label: {
            HStack(spacing: 12) {
                if !typeSize.isAccessibilitySize {
                    Image(systemName: categoryIcon(category))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(selected ? KachaPalette.onAccent : KachaPalette.secondary)
                        .frame(width: 28, height: 28)
                        .background(selected ? KachaPalette.accent : KachaPalette.surface,
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .accessibilityHidden(true)
                }
                (typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                 : AnyLayout(HStackLayout(spacing: 10))) {
                    Text(category.title)
                        .font(.subheadline.weight(selected ? .semibold : .regular))
                        .foregroundStyle(KachaPalette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                    ScopeCategoryCount(category: category, count: summary?.categoryCounts[category])
                        .font(.footnote.weight(selected ? .semibold : .regular)).monospacedDigit()
                        .foregroundStyle(selected ? KachaPalette.accent : KachaPalette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Image(systemName: "checkmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(KachaPalette.accent)
                    .opacity(selected ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 42).padding(.vertical, 1)
        }
        .accessibilityIdentifier("category.\(category.rawValue)")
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
        guard !starting else { return }
        starting = true
        let round = SavedRound(source: store.source, title: "", scope: scope, preset: preset, size: targetCount)
        Task {
            defer { starting = false }
            if await store.startRound(round, seed: randomSeed) { onStart() }
        }
    }
}

private struct ScopePreviewSelection: Equatable, Sendable {
    var scope: PhotoScope
    var preset: RoundPreset
    var seed: UInt64
    var targetCount: Int
}

private struct ScopePreviewRequest: Equatable {
    var selection: ScopePreviewSelection
    var revision: UInt64
    var originalRevision: UInt64
}

private struct ScopePresetLabel: View {
    let option: RoundPreset
    let selected: Bool

    var body: some View {
        HStack(spacing: 5) {
            if selected { Image(systemName: "checkmark").accessibilityHidden(true) }
            Text(option.title)
        }
        .font(.subheadline.weight(selected ? .semibold : .regular))
        .foregroundStyle(selected ? KachaPalette.warm : KachaPalette.ink)
        .padding(.horizontal, 4).padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(selected ? KachaPalette.warmSoft : KachaPalette.surface, in: Capsule())
    }
}
