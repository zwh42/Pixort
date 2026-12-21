import SwiftUI
import Photos

enum AppRoute: Hashable { case tools, finishReview, pendingReview, protectedPhotos, history }

struct HomeView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var path: [AppRoute] = []
    @State private var swipeFinished = false
    @State private var deferredRecovery = false
    @State private var showRecovery = false
    @State private var openRecoveredReview = false

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if store.source == .system && (store.permission == .denied || store.permission == .restricted
                    || (store.hasLoadedSystemLibrary && store.photos.isEmpty)) {
                    libraryAccessNotice.padding(20)
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                advancedButton { path.append(.tools) }
                            }
                        }
                } else {
                    SwipeLandingView(isVisible: path.isEmpty, finished: $swipeFinished,
                                     openTools: { path.append(.tools) }, finish: finishSelection)
                        .toolbar(.hidden, for: .navigationBar)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(KachaAmbientBackdrop())
            .navigationTitle(store.source == .demo ? L("演示相册") : L("我的相册"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .navigationDestination(for: AppRoute.self) { route in
                switch route {
                case .tools:
                    ScopeView(initialSession: store.session, onStart: showCards)
                        .modifier(HomeSettingsSheetPresenter())
                case .finishReview: ReviewView(onFinishSwipe: finishSelection)
                case .pendingReview: ReviewView(global: true)
                case .protectedPhotos: ProtectedPhotosView()
                case .history: OrganizeProgressView(onStart: showCards)
                }
            }
        }
        .modifier(PhotoAnalysisAlertPresenter(store: store, isEnabled: !store.showingSettings,
                                              presentsAnalysisConsent: !path.isEmpty))
        .disabled(store.deleting)
        .task {
            await store.start()
            offerRecovery(atEntry: true)
        }
        .sheet(isPresented: $showRecovery, onDismiss: {
            if openRecoveredReview {
                openRecoveredReview = false
                path = [.tools, .pendingReview]
            }
        }) {
            recoverySheet
        }
        .onChange(of: path) { _, newPath in
            if newPath == [.tools], deferredRecovery {
                deferredRecovery = false
                showRecovery = !store.pendingReviews.isEmpty
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && !store.starting {
                Task {
                    if store.hasStarted { await store.refresh() }
                    else { await store.start() }
                    offerRecovery(atEntry: true)
                }
            }
        }
        .onChange(of: store.isOnline) { _, online in
            if online { offerRecovery(atEntry: path.isEmpty || path == [.tools]) }
        }
    }

    private func finishSelection() {
        if !store.swipeReviewIDs.isEmpty {
            if path.last != .finishReview { path.append(.finishReview) }
            return
        }
        guard store.finishSwipeRun() else { return }
        KachaHaptics.success()
        swipeFinished = true
        path.removeAll()
    }

    private func showCards() {
        swipeFinished = false
        path.removeAll()
    }

    @ViewBuilder private var libraryAccessNotice: some View {
        if store.source == .system {
            if store.permission == .denied || store.permission == .restricted {
                permissionCard
            } else if store.hasLoadedSystemLibrary && store.photos.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    KachaIconBadge(symbol: "photo.stack", tone: .warm, size: 56)
                    Text(L("我的相册")).font(.title.weight(.medium))
                    Text(L("当前没有可访问的照片，可在设置中调整照片权限。"))
                        .font(.subheadline).foregroundStyle(KachaPalette.secondary)
                        .accessibilityIdentifier("home.emptyLibrary")
                    Button(L("管理照片访问权限")) { openSettings() }.buttonStyle(KachaButtonStyle(emphasis: .primary))
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
                .kachaCard(cornerRadius: 28)
            }
        }
    }

    private var permissionCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            KachaIconBadge(symbol: "photo.badge.exclamationmark", tone: .warm, size: 56)
            Text(L("允许访问照片，开始整理")).font(.title2.weight(.semibold))
            Text(L("请在系统设置中允许访问全部或部分照片。照片留在本机，删除前由你确认。"))
                .font(.subheadline).foregroundStyle(KachaPalette.secondary)
            Button(L("打开系统设置")) { openSettings() }
                .buttonStyle(KachaButtonStyle(emphasis: .primary))
                .accessibilityIdentifier("home.permissionSettings")
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kachaCard(cornerRadius: 28)
    }

    private var recoverySheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                Text(L("上次还有 %@ 项待复核。部分照片当时未看清，或处理尚未完成。请确认后再决定，不会自动删除。", String(describing: store.pendingReviews.count)))
                    .font(.subheadline)
                    .foregroundStyle(KachaPalette.secondary)
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 88))], spacing: 8) {
                        ForEach(store.pendingReviews) { record in
                            VStack(spacing: 4) {
                                if let photo = store.photo(record.photo.id) {
                                    // An 80 pt cell: the full swipe preview is seven times larger than needed.
                                    PhotoImage(photo: photo, thumbnailSize: 280).frame(height: 80).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                } else {
                                    Image(systemName: "photo").frame(maxWidth: .infinity, minHeight: 80)
                                        .background(KachaPalette.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .accessibilityLabel(L("照片暂时无法加载，选择仍已保存"))
                                }
                                Text(record.reason.title).font(.caption2).foregroundStyle(KachaPalette.secondary).lineLimit(1)
                            }
                        }
                    }
                }
                Button(L("查看并处理")) {
                    openRecoveredReview = true
                    showRecovery = false
                }
                .buttonStyle(KachaButtonStyle(emphasis: .primary))
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("recovery.review")
            }
            .padding(20)
            .background(KachaAmbientBackdrop())
            .navigationTitle(L("继续上次整理")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("稍后")) { showRecovery = false }.accessibilityIdentifier("recovery.later")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func offerRecovery(atEntry: Bool) {
        guard !showRecovery, !store.loading, !store.deleting else { return }
        guard (path.isEmpty || path == [.tools]), store.shouldShowRecovery(atEntry: atEntry) else { return }
        if path == [.tools] { showRecovery = true }
        else { deferredRecovery = true }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }
}

private func advancedButton(_ action: @escaping () -> Void) -> some View {
    Button(action: action) {
        HStack(spacing: 5) {
            Image(systemName: "slider.horizontal.3").accessibilityHidden(true)
            Text(L("高级功能"))
        }
        .font(.subheadline.weight(.semibold))
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .contentShape(Capsule())
    }
    .accessibilityIdentifier("home.tools")
}

private struct SwipeLandingView: View {
    let isVisible: Bool
    @Binding var finished: Bool
    let openTools: () -> Void
    let finish: () -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var trayOpen = false
    @State private var quickRequest: SavedRound?
    @State private var launching = false
    @State private var practice = false
    private struct HighlightSelection: Identifiable {
        let id = UUID()
        let ids: [String]
    }
    @State private var highlightSelection: HighlightSelection?
    @State private var pending: Choice?
    @State private var sheet: CardSheet?
    @State private var celebrationToken: UUID?

    private enum CardSheet: Identifiable {
        case detail(PhotoItem), group(PhotoGroup, String), albums(PhotoItem)
        var id: String {
            switch self {
            case .albums(let item): "album-\(item.id)"
            case .detail(let item): "photo-\(item.id)"
            case .group(let group, let current): "group-\(group.id)-\(current)"
            }
        }
    }

    private struct Choice {
        let photoID: String
        let source: LibrarySource
        let sessionID: UUID?
        let decision: PhotoDecision
    }

    var body: some View {
        let ids = finished ? [] : store.homeSwipeIDs(limit: 4)
        let current = ids.first.flatMap(store.photo)
        let count = store.swipeReviewIDs.count
        let pool = store.session.flatMap { $0.startedFromSwipeHome == true ? nil : $0 }
        VStack(spacing: 12) {
            header(photo: current)
            if let pool, !finished { poolProgress(pool, photo: current) }
            if (!trayOpen || finished || current == nil) && !store.photos.isEmpty { quickTasks }
            if finished {
                ContentUnavailableView {
                    Label(L("本次整理完成"), systemImage: "checkmark.circle")
                } description: {
                    Text(pool == nil ? L("未看的照片仍留在相册中。") : L("已保存进度，随时可以接着看。"))
                } actions: {
                    if !store.finishedKeeps.isEmpty {
                        highlightsButton { store.finishedKeeps }
                    }
                    Button(pool == nil ? L("继续整理") : L("继续滑动")) { finished = false }
                        .buttonStyle(KachaButtonStyle(emphasis: .primary))
                        .accessibilityIdentifier("home.continue")
                }
            } else if let photo = current {
                let id = photo.id
                VStack(spacing: 0) {
                    SwipePhotoCard(photo: photo, next: ids.dropFirst().first.flatMap(store.photo),
                                   decision: pending?.photoID == id ? pending?.decision : nil,
                                   reduceMotion: reduceMotion, protectID: "home.protect",
                                   protect: { isVisible && pending == nil && store.protect(photo) },
                                   onLater: { _ = choose(.later, for: id) },
                                   choose: { choose($0, for: id) },
                                   detail: { sheet = .detail(photo) },
                                   commit: { _ in finishChoice() }) { item in
                        PhotoImage(photo: item, fit: true, tracksViewing: isVisible && !practice && highlightSelection == nil && sheet == nil && item.id == id)
                    }
                    .frame(maxHeight: .infinity)
                    cardFooter(photo)
                }
                .padding(6)
                .kachaCard(cornerRadius: 30)

                if trayOpen, sheet == nil {
                    FilingTray(photo: photo, more: { sheet = .albums(photo) }, close: { trayOpen = false })
                        .disabled(pending != nil)
                }
                SwipeActionBar(isHome: true, pendingCount: count,
                               choose: { _ = choose($0, for: id) }, finish: finish,
                               canDelete: !store.undeletableIDs.contains(id))
                    .disabled(pending != nil)
                    .padding(.vertical, 4)
            } else if store.loading || store.starting || !store.hasStarted {
                ProgressView(L("正在读取相册…")).frame(maxHeight: .infinity)
            } else if let pool {
                completedPool(pool, pendingCount: count)
            } else {
                ContentUnavailableView {
                    Label(L("暂时没有新的照片可翻"), systemImage: "photo.on.rectangle")
                } actions: {
                    if count > 0 {
                        Button(L("查看待删清单"), action: finish)
                            .buttonStyle(KachaButtonStyle(emphasis: .primary))
                            .accessibilityIdentifier("home.done")
                    } else {
                        Button(L("高级功能"), action: openTools)
                            .buttonStyle(KachaButtonStyle())
                    }
                }
            }
        }
        .padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 10)
        .foregroundStyle(KachaPalette.ink)
        .disabled(store.filing || launching)
        .overlay { if launching { ProgressView().padding().background(.regularMaterial, in: Circle()) } }
        .sheet(isPresented: $practice) { SortingPracticeView() }
        .sheet(item: $highlightSelection) { HighlightsView(ids: $0.ids) }
        .confirmationDialog(L("开始新的整理？"), isPresented: Binding(get: { quickRequest != nil },
            set: { if !$0 { quickRequest = nil } }), titleVisibility: .visible, presenting: quickRequest) { request in
            Button(L("开始新一组")) { launch(request) }
            Button(L("取消"), role: .cancel) {}
        } message: { _ in Text(L("未看的照片仍留在相册中。之前的待删和稍后记录会单独保留。")) }
        .onChange(of: ids.first) { previous, next in
            pending = nil
            celebrationToken = nil
            if previous != nil, next == nil, isVisible, !finished, let pool, pool.firstUndecidedID == nil {
                KachaHaptics.celebrate()
                if !reduceMotion { celebrationToken = UUID() }
            }
        }
        .onChange(of: store.source) { _, _ in finished = false; trayOpen = false; highlightSelection = nil }
        .preheatSwipePreviews(isVisible ? Array(ids.dropFirst()) : [])
        .onDisappear { finishChoice() }
        .sheet(item: $sheet) { destination in
            switch destination {
            case .albums(let photo):
                let source = store.source, sessionID = store.session?.id
                AlbumPickerView(photo: photo, onFiled: { _ in
                    store.decideFromHome(.keep, photoID: photo.id, source: source, sessionID: sessionID)
                })
            case .detail(let photo): PhotoDetailView(photo: photo, showsDayContext: true)
            case .group(let group, let id): GroupPreviewView(group: group, currentID: id)
            }
        }
    }

    private func launch(_ task: SavedRound) {
        guard !launching, pending == nil else { return }
        launching = true
        Task {
            defer { launching = false }
            if await store.startRound(task) {
                trayOpen = false
                finished = false
            }
        }
    }

    private func request(_ task: SavedRound) {
        if store.session?.firstUndecidedID != nil || !store.swipeReviewIDs.isEmpty { quickRequest = task }
        else { launch(task) }
    }

    private var quickTasks: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 16) {
                ForEach(store.savedRounds.filter { $0.source == store.source }) { task in
                    Button { request(task) } label: { Label(task.title, systemImage: "pin.fill") }
                        .contextMenu { Button(L("取消固定")) { store.toggleSavedRound(task) } }
                        .accessibilityIdentifier("home.pinned.\(task.id)")
                }
                Button {
                    request(SavedRound(source: store.source, title: L("历年今天"), scope: PhotoScope(), preset: .custom, anniversary: true))
                } label: { Label(L("历年今天"), systemImage: "clock.arrow.circlepath") }
                    .accessibilityIdentifier("home.anniversary")
                Menu {
                    ForEach(RoundPlanner.sizes, id: \.self) { size in
                        Button(L("%@ 张", String(size))) {
                            request(SavedRound(source: store.source, title: "", scope: PhotoScope(), preset: .randomTwenty, size: size))
                        }.accessibilityIdentifier("quick.\(size)")
                    }
                } label: { Label(L("随机一组"), systemImage: "shuffle") }
                    .accessibilityIdentifier("home.quick")
                Button { practice = true } label: { Label(L("用样片练习"), systemImage: "hand.draw") }
                    .accessibilityIdentifier("home.practice")
            }.font(.footnote.weight(.medium)).foregroundStyle(KachaPalette.accent).frame(minHeight: 38)
        }.scrollIndicators(.hidden).disabled(pending != nil)
    }

    private func highlightsButton(_ getIDs: @escaping () -> [String]) -> some View {
        Button {
            highlightSelection = HighlightSelection(ids: getIDs())
        } label: { Label(L("本轮精选"), systemImage: "sparkles") }
            .buttonStyle(KachaButtonStyle()).accessibilityIdentifier("home.highlights")
    }

    private func header(photo: PhotoItem?) -> some View {
        let canUndo = !finished && store.session?.undoHistory.isEmpty == false
        let dateBelowControls = typeSize >= .xxLarge
        return VStack(spacing: 6) {
            HStack(spacing: 4) {
                Button {
                    KachaHaptics.undo()
                    store.undo()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .foregroundStyle(canUndo ? KachaPalette.ink : KachaPalette.tertiary)
                        .kachaControl(in: Circle(), interactive: canUndo)
                }
                .opacity(finished ? 0 : 1)
                .accessibilityHidden(finished)
                .disabled(!canUndo || pending != nil)
                .accessibilityLabel(L("撤销上次决定"))
                .accessibilityIdentifier("home.undoLast")
                .frame(maxWidth: .infinity, alignment: .leading)
                if let photo, !dateBelowControls { captureDate(photo) }
                advancedButton(openTools)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .kachaControl(in: Capsule())
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .disabled(pending != nil)
            }
            .buttonStyle(KachaPressStyle())
            if let photo, dateBelowControls { captureDate(photo) }
        }
    }

    private func captureDate(_ photo: PhotoItem) -> some View {
        VStack(spacing: 2) {
            Text(photo.createdAt.map { LDate($0) } ?? L("日期未知"))
                .font(.headline).monospacedDigit()
                .accessibilityIdentifier("home.captureDate")
            if let date = photo.createdAt, !typeSize.isAccessibilitySize {
                Text(date.formatted(.dateTime.weekday(.wide).hour().minute().locale(AppLanguage.shared.locale)))
                    .font(.caption).monospacedDigit().foregroundStyle(KachaPalette.secondary)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.78)
        .multilineTextAlignment(.center)
    }

    private func poolProgress(_ session: OrganizeSession, photo: PhotoItem?) -> some View {
        let progress = session.swipeProgress
        return VStack(spacing: 6) {
            HStack(spacing: 8) {
                Label(poolTitle(session, photo: photo), systemImage: "line.3.horizontal.decrease")
                    .lineLimit(1).foregroundStyle(KachaPalette.secondary)
                    .accessibilityIdentifier("home.pool")
                Spacer(minLength: 0)
                Text(L("已看 %@ / %@", String(progress.seen), String(progress.total)))
                    .monospacedDigit().contentTransition(.numericText())
                    .layoutPriority(1).accessibilityIdentifier("workspace.progress")
            }
            .font(.footnote.weight(.medium))
            KachaProgressBar(value: Double(progress.seen), total: Double(max(1, progress.total)), height: 3)
                .accessibilityLabel(L("本轮进度"))
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, 6)
    }

    private func poolTitle(_ session: OrganizeSession, photo: PhotoItem?) -> String {
        if session.anniversaryDate != nil {
            guard let date = photo?.createdAt else { return L("历年今天") }
            return L("历年今天") + " · " + String(Calendar.current.component(.year, from: date))
        }
        if session.isFeatured == true { return L("相册精选") }
        let scope = session.scope
        var parts: [String] = []
        if scope.category != .all { parts.append(scope.category.title) }
        if let person = scope.personName { parts.append(person) }
        if scope.hasPhotoInfo { parts.append(scope.photoInfoSummary(example: photo)) }
        var other = scope
        other.cameraKeys = nil
        if other.filterSummary != L("不限") { parts.append(other.filterSummary) }
        if let preset = session.roundPreset, preset != .custom { parts.append(preset.title) }
        if session.roundPreset != .thisMonth, let start = scope.startDate, let end = scope.endDate {
            parts.append("\(LDate(start)) – \(LDate(end))")
        }
        return parts.isEmpty ? scope.category.title : parts.joined(separator: " · ")
    }

    private func cardFooter(_ photo: PhotoItem) -> some View {
        let city = photo.place?.names.first { $0.level == .city }?.title
        let symbol = photo.isScreenshot ? "viewfinder" : (photo.isLive ? "livephoto" : (photo.isVideo ? "film" : "photo"))
        let group = store.sessionGroup(containing: photo.id)
        return HStack(spacing: 10) {
            if !typeSize.isAccessibilitySize {
                ViewThatFits(in: .horizontal) {
                    if group == nil, let city {
                        HStack { Label(photo.subtitle, systemImage: symbol); Label(city, systemImage: "mappin.and.ellipse") }
                    }
                    Label(photo.subtitle, systemImage: symbol)
                    Image(systemName: symbol).accessibilityLabel(photo.subtitle)
                }
            }
            Spacer(minLength: 0)
            if let group {
                Button {
                    KachaHaptics.selection()
                    sheet = .group(group, photo.id)
                } label: {
                    ViewThatFits(in: .horizontal) {
                        Label(L("查看同组 %@ 张", String(group.memberIDs.count)), systemImage: "square.on.square")
                        Label(String(group.memberIDs.count), systemImage: "square.on.square")
                        Image(systemName: "square.on.square")
                    }.foregroundStyle(KachaPalette.accent).frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(L("查看同组 %@ 张", String(group.memberIDs.count)))
                .layoutPriority(1).accessibilityIdentifier("workspace.compare")
            } else if !typeSize.isAccessibilitySize && photo.pixelWidth > 0 && photo.pixelHeight > 0 {
                Text(verbatim: "\(photo.pixelWidth) × \(photo.pixelHeight)").monospacedDigit()
            }
            Button { trayOpen = true; sheet = .albums(photo) } label: {
                ViewThatFits(in: .horizontal) {
                    Label(L("加入相册"), systemImage: "rectangle.stack.badge.plus")
                    Image(systemName: "rectangle.stack.badge.plus")
                }.font(.caption.weight(.semibold)).frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }.accessibilityLabel(L("加入相册")).layoutPriority(1).accessibilityIdentifier("workspace.albums")
            Button { _ = choose(.later, for: photo.id) } label: {
                Label(L("稍后再看"), systemImage: "clock")
                    .labelStyle(.iconOnly).font(.body).frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("swipe.later")
        }
        .buttonStyle(KachaPressStyle())
        .disabled(pending != nil)
        .lineLimit(1).font(.caption.weight(.medium)).foregroundStyle(KachaPalette.secondary)
        .padding(.leading, 12).padding(.top, 3)
    }

    private func completedPool(_ session: OrganizeSession, pendingCount: Int) -> some View {
        let inaccessible = session.firstUndecidedID != nil
        let kept = session.swipeKeepCount
        return ScrollView {
            VStack(spacing: 16) {
                Image(systemName: inaccessible ? "photo.badge.exclamationmark" : "checkmark.circle")
                    .font(.system(size: 48, weight: .light)).foregroundStyle(KachaPalette.accent)
                    .accessibilityHidden(true)
                Text(inaccessible ? L("有些照片暂时无法访问") : L("这组看完了"))
                    .font(.title.weight(.medium))
                if trayOpen, store.lastFiling != nil {
                    FilingTray(photo: nil, more: {}, close: { trayOpen = false })
                }
                if kept > 0 { Text(L("你留下了 %@ 张照片。", String(kept))) }
                if pendingCount > 0 {
                    Text(L("%@ 张已加入待删清单，等你确认。", String(pendingCount)))
                }
                Button(action: finish) {
                    Text(pendingCount > 0 ? L("查看待删清单") : L("完成本次整理")).frame(maxWidth: .infinity)
                }
                .buttonStyle(KachaButtonStyle(emphasis: .primary))
                .accessibilityIdentifier("workspace.finish")
                if kept > 0 { highlightsButton { store.keptIDs(session) } }
                if session.roundPreset == .randomTwenty {
                    Button(L("再看 %@ 张", String(session.roundSize ?? 20))) {
                        request(SavedRound(source: store.source, title: "", scope: session.scope, preset: .randomTwenty, size: session.roundSize ?? 20))
                    }.buttonStyle(KachaButtonStyle()).accessibilityIdentifier("workspace.another")
                }
                Button(L("重新筛选"), action: openTools)
                    .buttonStyle(KachaButtonStyle())
                    .accessibilityIdentifier("workspace.changePool")
            }
            .multilineTextAlignment(.center).padding(.horizontal, 20).padding(.vertical, 48)
        }
        .accessibilityIdentifier("workspace.complete")
        .overlay {
            if let celebrationToken { KachaConfettiView().id(celebrationToken) }
        }
    }

    private func choose(_ decision: PhotoDecision, for id: String) -> Bool {
        guard isVisible, pending == nil, sheet == nil else { return false }
        if decision == .delete && store.undeletableIDs.contains(id) {
            store.notice = "系统暂不允许删除"
            return false
        }
        switch decision {
        case .keep: KachaHaptics.keep()
        case .delete: KachaHaptics.delete()
        case .later: KachaHaptics.selection()
        }
        pending = Choice(photoID: id, source: store.source, sessionID: store.session?.id, decision: decision)
        return true
    }

    private func finishChoice() {
        guard let choice = pending else { return }
        pending = nil
        store.decideFromHome(choice.decision, photoID: choice.photoID,
                             source: choice.source, sessionID: choice.sessionID)
    }
}

private struct HomeDashboardRow<Status: View>: View {
    let title: String
    let symbol: String
    var iconTint: Color = KachaPalette.secondary
    @ViewBuilder var status: () -> Status
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 10))
        layout {
            Label {
                Text(title).foregroundStyle(KachaPalette.ink)
            } icon: {
                Image(systemName: symbol).foregroundStyle(iconTint)
            }
            .font(.footnote.weight(.medium))
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) { status() }
                .font(.footnote.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(KachaPalette.secondary)
        }
        .padding(.vertical, 10)
        .frame(minHeight: 40)
        .contentShape(Rectangle())
    }
}

struct HomeLibraryStatus: View {
    @Environment(AppStore.self) private var store
    @State private var showActivity = false

    private var reading: Bool {
        store.source == .system && (store.loading || store.starting)
            && (store.permission == .authorized || store.permission == .limited)
    }

    private var status: String {
        if store.source == .demo || store.hasLoadedSystemLibrary || !store.photos.isEmpty {
            return L("%@ 项照片", store.photos.count.formatted(.number.locale(AppLanguage.shared.locale)))
        }
        if store.permission == .denied || store.permission == .restricted { return L("需要授权") }
        return showActivity && reading ? L("读取中") : "—"
    }

    var body: some View {
        HomeDashboardRow(title: store.source.title, symbol: "photo.on.rectangle") {
            Text(status).accessibilityIdentifier("home.libraryStatus")
            if showActivity && reading {
                ProgressView()
                    .controlSize(.mini)
                    .tint(KachaPalette.accent)
                    .frame(width: 14, height: 14)
                    .accessibilityLabel(L("正在读取相册…"))
                    .accessibilityIdentifier("home.loading")
            }
        }
        .task(id: reading) {
            guard reading else { showActivity = false; return }
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            showActivity = true
        }
    }
}

struct HomeGroupStatus: View {
    @Environment(AppStore.self) private var store

    private var fraction: Double? {
        guard store.analyzing, !store.analysisRestoringCache, store.analysisTotalCount > 0 else { return nil }
        return photoAnalysisProgressFraction(analyzedCount: store.analyzedCount,
            totalCount: store.analysisTotalCount, localCheckCount: store.analysisLocalCheckCount)
    }

    var body: some View {
        let complete = !store.analyzing && store.hasAnalyzed
        let fraction = self.fraction
        HomeDashboardRow(title: L("重复与相似分组"), symbol: "square.on.square",
                         iconTint: complete && store.usableGroupCount > 0 ? KachaPalette.accent : KachaPalette.secondary) {
            Text(status(fraction: fraction, complete: complete))
                .foregroundStyle(complete && store.usableGroupCount > 0 ? KachaPalette.accent : KachaPalette.secondary)
                .accessibilityIdentifier(complete && store.source == .system ? "home.analysisComplete" : "home.groupStatus")
            ZStack {
                if let fraction {
                    KachaProgressRing(fraction: fraction, tint: KachaPalette.accent,
                                      track: KachaPalette.surface, lineWidth: 2)
                } else if store.analyzing {
                    ProgressView().controlSize(.mini).tint(KachaPalette.accent)
                } else if complete {
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(KachaPalette.accent)
                }
            }
            .frame(width: 14, height: 14)
            .accessibilityHidden(true)
        }
    }

    private func status(fraction: Double?, complete: Bool) -> String {
        if let fraction {
            let percentage = fraction.formatted(.percent.precision(.fractionLength(0)).locale(AppLanguage.shared.locale))
            return L("更新中 %@", percentage)
        }
        if store.analyzing { return L("更新中") }
        if complete { return L("%@ 组", store.usableGroupCount.formatted(.number.locale(AppLanguage.shared.locale))) }
        if store.photos.isEmpty { return "—" }
        return store.groupAnalysisStatus.map { L($0) } ?? "—"
    }
}

/// Keeps the Settings sheet presentation isolated from HomeView's scopeRevision/analysis
/// re-renders so child pickers (such as PHPickerViewController) are never disturbed.
private struct HomeSettingsSheetPresenter: ViewModifier {
    @Environment(AppStore.self) private var store

    func body(content: Content) -> some View {
        content.sheet(isPresented: Binding(get: { store.showingSettings }, set: { store.showingSettings = $0 })) {
            SettingsView()
        }
    }
}
