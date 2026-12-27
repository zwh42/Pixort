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
    // The snapshot and presentation must arrive together. Capturing separate
    // state in the sheet closure could present the previous (often empty) scope.
    private struct TaggingSelection: Identifiable {
        let id = UUID()
        let photos: [PhotoItem]
    }
    @State private var tagging: TaggingSelection?
    @State private var starting = false
    @State private var preset: RoundPreset
    @State private var preview = AsyncDerivedState<ScopePreviewSelection, ScopePreviewSummary>()
    @State private var randomSeed = UInt64.random(in: .min ... .max)
    @State private var previousDates: (Date?, Date?) = (nil, nil)

    private enum ScopeSheet: String, Identifiable { case dates, info, location, origins, people, practice; var id: String { rawValue } }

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

    private let rowInsets = EdgeInsets(top: 5, leading: 18, bottom: 5, trailing: 18)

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
                if store.hasLimitedPhotoAccess {
                    Section {
                        LimitedPhotoSelectionButton {
                            KachaPropertyRow(symbol: "hand.raised", title: L("仅限所选照片"),
                                             value: store.loading ? L("读取中") : L("调整选择"))
                        }.listRowInsets(rowInsets)
                    }
                }
                savedSelections
                categories(summary)
                    .listRowInsets(rowInsets)
                filters(summary)
                    .listRowInsets(rowInsets)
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
        .navigationTitle(L("筛选与工具")).navigationBarTitleDisplayMode(.inline)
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
            }
        }
        .sheet(item: $tagging) { SourceTaggingView(photos: $0.photos) }
        .alert(L("开始新的整理？"), isPresented: $replacing) {
            Button(L("开始新一组")) { begin() }
            Button(L("取消"), role: .cancel) {}
        } message: { Text(L("未看的照片仍留在相册中。之前的待删和稍后记录会单独保留。")) }
        .alert(L("切换照片来源"), isPresented: $switchingLibrary) {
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
                                         value: L("还有 %@ 张没看", String(remaining)))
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
        let info = summary?.photoInfo ?? scope.photoInfoSummary(includingPlace: false)
        return Section {
            Button { sheet = .info } label: {
                KachaPropertyRow(symbol: PhotoInfoField.pickerSymbol, title: L("组合筛选"), value: info)
            }.accessibilityIdentifier("scope.info")
            Button { sheet = .location } label: {
                KachaPropertyRow(symbol: "mappin.and.ellipse", title: L("地点"), value: scope.place?.title)
            }.accessibilityIdentifier("scope.location")
            Button { sheet = .origins } label: {
                KachaPropertyRow(symbol: "camera", title: L("设备与来源"), value: scope.sourceSummary)
            }.accessibilityIdentifier("scope.origins")
            Button { sheet = .people } label: {
                KachaPropertyRow(symbol: "person.crop.square", title: L("已标记人物"), value: scope.personName)
            }.accessibilityIdentifier("scope.people")
            Button { sheet = .dates } label: {
                KachaPropertyRow(symbol: "calendar", title: L("时间"), value: dateLabel)
            }.accessibilityIdentifier("scope.dates")
        } header: { KachaSectionTitle(title: L("选择整理范围")) }
    }

    @ViewBuilder private func categories(_ summary: ScopePreviewSummary?) -> some View {
        Section {
            if typeSize.isAccessibilitySize {
                ForEach([PhotoCategory.all, .screenshots, .similar, .duplicates]) { category in
                    categoryRow(category, summary: summary)
                }
            } else {
                Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                    GridRow {
                        cover(.all, summary: summary)
                        cover(.screenshots, summary: summary)
                    }
                    GridRow {
                        cover(.similar, summary: summary)
                        cover(.duplicates, summary: summary)
                    }
                }
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 10, trailing: 0))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
        } header: {
            HStack {
                KachaSectionTitle(title: L("内容与类型"))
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
        Section {
            DisclosureGroup {
                ForEach(PhotoCategory.contentCategories) { category in categoryRow(category, summary: summary) }
                if store.source == .system {
                    ScopeContentAnalysisControls(summary: summary)
                }
                Text(L("人物由本机识别，不能读取系统人物姓名。分类可能重叠；未检出人物不代表绝对无人。"))
                    .font(.footnote).foregroundStyle(KachaPalette.secondary)
            } label: {
                KachaPropertyRow(symbol: "photo.on.rectangle.angled", title: L("按照片内容"),
                                 value: scope.category.isContent ? scope.category.title : nil, showsChevron: false)
                    .accessibilityIdentifier("scope.contentTypes")
            }
            DisclosureGroup {
                ForEach(PhotoCategory.mediaCategories) { category in
                    categoryRow(category, summary: summary)
                }
            } label: {
                KachaPropertyRow(symbol: "square.stack.3d.up", title: L("其他照片类型"),
                                 value: PhotoCategory.mediaCategories.contains(scope.category) ? scope.category.title : nil,
                                 showsChevron: false)
                    .accessibilityIdentifier("scope.types")
            }
        }
    }

    private func cover(_ category: PhotoCategory, summary: ScopePreviewSummary?) -> some View {
        let isSelected = scope.category == category
        let ids = summary?.covers[category] ?? []
        let items = ids.filter { !store.isProtected($0) }.compactMap(store.photo)
        let shape = RoundedRectangle(cornerRadius: 23, style: .continuous)
        return Button {
            KachaHaptics.selection()
            scope.category = category
        } label: {
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .top, spacing: 6) {
                    CategoryPrints(items: items, symbol: categoryIcon(category))
                        .frame(height: 52)
                        .accessibilityHidden(true)
                    Spacer(minLength: 0)
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isSelected ? KachaPalette.accent : KachaPalette.rule)
                        .font(.system(size: 20, weight: .medium))
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(store.scopeTitle(category))
                        .font(.subheadline.weight(.semibold)).foregroundStyle(KachaPalette.ink)
                    ScopeCategoryCount(category: category, count: summary?.categoryCounts[category])
                        .font(.footnote.monospacedDigit()).foregroundStyle(KachaPalette.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(isSelected ? KachaPalette.accentSoft : KachaPalette.glassRow, in: shape)
            .overlay { shape.strokeBorder(isSelected ? KachaPalette.accent : KachaPalette.hairline, lineWidth: isSelected ? 1.5 : 0.5) }
            .contentShape(shape)
        }
        .buttonStyle(KachaPressStyle())
        .accessibilityIdentifier("category.\(category.rawValue)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var presets: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: typeSize.isAccessibilitySize ? 1 : 2)
                LazyVGrid(columns: columns, spacing: 8) {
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
            } else {
                Menu {
                    Picker(L("浏览顺序"), selection: $scope.dateOrder) {
                        Text(L("本机优先")).tag(PhotoDateOrder?.none)
                        ForEach(PhotoDateOrder.allCases, id: \.self) { order in
                            Text(order.title).tag(PhotoDateOrder?.some(order))
                        }
                    }
                } label: {
                    let layout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                        : AnyLayout(HStackLayout(spacing: 8))
                    layout {
                        Label(L("浏览顺序"), systemImage: "arrow.up.arrow.down")
                            .foregroundStyle(KachaPalette.ink)
                        if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                        HStack(spacing: 5) {
                            Text(scope.dateOrder?.title ?? L("本机优先"))
                            Image(systemName: "chevron.up.chevron.down").font(.caption)
                        }
                        .foregroundStyle(KachaPalette.accent)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .listRowInsets(rowInsets)
                .accessibilityLabel(L("浏览顺序"))
                .accessibilityValue(scope.dateOrder?.title ?? L("本机优先"))
                .accessibilityIdentifier("scope.order")
            }
            Button {
                name = preset == .custom ? store.scopeTitle(scope.category) : "\(store.scopeTitle(scope.category)) \(preset.title)"
                if preset != .randomTwenty, let order = scope.dateOrder { name += " · " + order.title }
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
            if preset == .randomTwenty {
                Text(L("跳过已处理项目，成组照片可能超出目标张数。只整理筛选范围内的照片。"))
            } else if preset != .custom {
                Text(L("跳过已有决定的照片。同组中保留的照片仍可用来对比。"))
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
                HStack {
                    Label(L("受保护照片"), systemImage: "shield")
                    Spacer()
                    Text(String(store.protection.ids(for: store.source).count)).foregroundStyle(KachaPalette.secondary)
                }
            }.accessibilityIdentifier("home.protected")
            Button { tagging = TaggingSelection(photos: store.items(in: scope)) } label: {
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
                if count == 0 {
                    Text(store.hasLimitedPhotoAccess && store.photos.isEmpty
                         ? L("点「调整选择」，选几张照片开始。")
                         : L("没有可滑动的照片，请调整筛选条件。"))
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
                Text(resume ? L("继续滑动") : L("开始整理"))
                    .frame(maxWidth: large ? .infinity : nil)
            }
            .buttonStyle(KachaButtonStyle(emphasis: .primary)).layoutPriority(1)
            .disabled((count ?? 0) == 0 || (store.hasLimitedPhotoAccess && store.loading))
            .accessibilityIdentifier("scope.start")
        }
        .padding(.horizontal, 18).padding(.vertical, 10)
        .kachaDock()
    }

    private var dateLabel: String? {
        guard let start = scope.startDate, let end = scope.endDate else { return nil }
        return "\(LDate(start)) — \(LDate(end))"
    }

    private func categoryRow(_ category: PhotoCategory, summary: ScopePreviewSummary?) -> some View {
        let selected = scope.category == category
        return Button {
            KachaHaptics.selection()
            scope.category = category
        } label: {
            HStack(spacing: 12) {
                KachaRowIcon(symbol: categoryIcon(category))
                (typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                 : AnyLayout(HStackLayout(spacing: 10))) {
                    Text(store.scopeTitle(category))
                        .font(.body)
                        .foregroundStyle(KachaPalette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                    ScopeCategoryCount(category: category, count: summary?.categoryCounts[category])
                        .font(.subheadline).monospacedDigit()
                        .foregroundStyle(selected ? KachaPalette.accent : KachaPalette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Image(systemName: "checkmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(KachaPalette.accent)
                    .opacity(selected ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityIdentifier("category.\(category.rawValue)")
        .accessibilityAddTraits(selected ? .isSelected : [])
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
        HStack(spacing: 4) {
            Image(systemName: "checkmark")
                .font(.caption.weight(.bold)).opacity(selected ? 1 : 0)
                .accessibilityHidden(true)
            Text(option.title)
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(selected ? KachaPalette.accent : KachaPalette.ink)
        .padding(.horizontal, 4).padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(selected ? KachaPalette.accentSoft : Color.clear, in: .rect(cornerRadius: 12))
        .contentShape(Rectangle())
    }
}

/// A photo from the active scope is always more informative than a stock
/// thumbnail. When no matches exist fall back to the category's own symbol.
private struct CategoryPrints: View {
    let items: [PhotoItem]
    let symbol: String

    var body: some View {
        if items.isEmpty {
            Image(systemName: symbol)
                .font(.title2.weight(.medium))
                .foregroundStyle(KachaPalette.tertiary)
                .frame(width: 54, height: 48)
                .background(KachaPalette.surface, in: .rect(cornerRadius: 11))
        } else {
            ZStack(alignment: .leading) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, photo in
                    PhotoImage(photo: photo, thumbnailSize: 200)
                        .frame(width: 51, height: 46)
                        .clipShape(.rect(cornerRadius: 7))
                        .padding(2)
                        .background(.white, in: .rect(cornerRadius: 9))
                        .shadow(color: .black.opacity(0.14), radius: 2, y: 1)
                        .rotationEffect(.degrees(Double(index) * 6 - 4))
                        .offset(x: CGFloat(index * 17), y: CGFloat(index))
                        .zIndex(-Double(index))
                }
            }
            .frame(width: CGFloat(items.count - 1) * 17 + 55, alignment: .leading)
        }
    }
}
