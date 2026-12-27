import SwiftUI
import Photos

struct SwipeLandingView: View {
    let isVisible: Bool
    @Binding var finished: Bool
    let openTools: () -> Void
    let navigate: (AppRoute) -> Void
    let finish: () -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .headline) private var captionReserve: CGFloat = 61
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
        case detail(PhotoItem), preview(PhotoItem), day(PhotoItem, Date), group(PhotoGroup, String), albums(PhotoItem)
        var id: String {
            switch self {
            case .albums(let item): "album-\(item.id)"
            case .day(let item, _): "day-\(item.id)"
            case .detail(let item): "photo-\(item.id)"
            case .preview(let item): "preview-\(item.id)"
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
        VStack(spacing: 8) {
            header
            if let pool, !finished {
                poolProgress(pool, photo: current)
            }
            if finished {
                finishedRound(pool)
            } else if let photo = current {
                let id = photo.id
                let group = store.sessionGroup(containing: id)
                printCard(photo, ids: ids, group: group)
                cardFooter(photo, group: group)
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
                caughtUp(pendingCount: count)
            }
        }
        .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 8)
        .foregroundStyle(KachaPalette.ink)
        .disabled(store.filing || launching)
        .overlay { if launching { ProgressView().padding().background(.regularMaterial, in: Circle()) } }
        .sheet(isPresented: $practice) { SortingPracticeView() }
        .sheet(item: $highlightSelection) { HighlightsView(ids: $0.ids) }
        .alert(L("开始新的整理？"), isPresented: Binding(get: { quickRequest != nil },
            set: { if !$0 { quickRequest = nil } }), presenting: quickRequest) { request in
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
            case .day(let photo, let date):
                NavigationStack {
                    DayContextView(anchor: photo, date: date)
                        .toolbar { Button(L("完成")) { sheet = nil }.accessibilityIdentifier("day.done") }
                }
            case .detail(let photo): PhotoDetailView(photo: photo, showsDayContext: true)
            case .preview(let photo): PhotoDetailView(photo: photo, protectedPreview: true)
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

    private var header: some View {
        let canUndo = !finished && store.session?.undoHistory.isEmpty == false
        return HStack(spacing: 8) {
            Menu {
                taskButtons
            } label: {
                HStack(spacing: 6) {
                    PixortSignature()
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .bold)).foregroundStyle(KachaPalette.secondary)
                }
                .frame(minHeight: 48).contentShape(Rectangle())
            }
            .buttonStyle(KachaPressStyle())
            .accessibilityLabel(L("整理方式"))
            .accessibilityIdentifier("home.taskMenu")

            Spacer(minLength: 0)
            if !finished {
                Button {
                    KachaHaptics.undo()
                    store.undo()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .frame(width: 44, height: 44)
                        .foregroundStyle(canUndo ? KachaPalette.ink : KachaPalette.tertiary)
                        .opacity(canUndo ? 1 : 0.52)
                        .contentShape(Circle())
                }
                .disabled(!canUndo)
                .accessibilityLabel(L("撤销上次决定"))
                .accessibilityIdentifier("home.undoLast")
            }
            Menu {
                randomSizes
            } label: {
                Image(systemName: "shuffle")
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .accessibilityLabel(L("随机一组"))
            .accessibilityIdentifier("home.quick")
            advancedButton(openTools).kachaControl(in: Circle())
        }
        .font(.system(size: 19, weight: .medium))
        .buttonStyle(KachaPressStyle())
        .padding(.horizontal, 2)
        .disabled(pending != nil)
    }

    private func taskMenu(_ title: String) -> some View {
        Menu {
            taskButtons
        } label: {
            HStack(spacing: 6) {
                Text(title).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
            }.frame(minHeight: 44)
        }
        .disabled(pending != nil)
    }

    private var randomSizes: some View {
        ForEach(RoundPlanner.sizes, id: \.self) { size in
            Button(L("%@ 张", String(size))) {
                request(SavedRound(source: store.source, title: "", scope: PhotoScope(), preset: .randomTwenty, size: size))
            }.accessibilityIdentifier("quick.\(size)")
        }
    }

    @ViewBuilder private var taskButtons: some View {
        let saved = store.savedRounds.filter { $0.source == store.source }
        Section {
            Button {
                request(SavedRound(source: store.source, title: L("历年今天"), scope: PhotoScope(), preset: .custom, anniversary: true))
            } label: { Label(L("历年今天"), systemImage: "clock.arrow.circlepath") }
                .accessibilityIdentifier("home.anniversary")
            Button { navigate(.history) } label: {
                Label(L("按月份回顾"), systemImage: "calendar")
            }.accessibilityIdentifier("menu.months")
            Button { requestScope(PhotoScope(category: .screenshots)) } label: {
                Label(L("截图"), systemImage: "viewfinder")
            }.accessibilityIdentifier("menu.screenshots")
            if !store.hasLimitedPhotoAccess {
                Button { requestScope(PhotoScope(unfiledOnly: true)) } label: {
                    Label(L("未归档照片"), systemImage: "tray")
                }.accessibilityIdentifier("menu.unfiled")
            }
            Button { requestScope(PhotoScope(favoriteFilter: .exclude)) } label: {
                Label(L("排除收藏"), systemImage: "heart.slash")
            }.accessibilityIdentifier("menu.excludeFavorites")
        }
        if !saved.isEmpty {
            Section(L("已固定")) {
                ForEach(saved) { task in
                    Button { request(task) } label: { Label(task.title, systemImage: "pin.fill") }
                        .accessibilityIdentifier("home.pinned.\(task.id)")
                }
                Menu(L("取消固定"), systemImage: "pin.slash") {
                    ForEach(saved) { task in
                        Button(task.title) { store.toggleSavedRound(task) }
                    }
                }
            }
        }
        Section {
            if !store.pendingReviews.isEmpty {
                Button { navigate(.pendingReview) } label: {
                    Label(L("待删与稍后 %@ 项", String(store.pendingReviews.count)), systemImage: "tray.full")
                }.accessibilityIdentifier("menu.pending")
            }
            Button { navigate(.protectedPhotos) } label: {
                Label(L("受保护照片"), systemImage: "shield")
            }.accessibilityIdentifier("menu.protected")
            Button { practice = true } label: { Label(L("用样片练习"), systemImage: "hand.draw") }
                .accessibilityIdentifier("home.practice")
        }
    }

    private func requestScope(_ scope: PhotoScope) {
        request(SavedRound(source: store.source, title: "", scope: scope, preset: .custom))
    }

    private func highlightsButton(_ getIDs: @escaping () -> [String]) -> some View {
        Button {
            highlightSelection = HighlightSelection(ids: getIDs())
        } label: { Label(L("本轮精选"), systemImage: "photo.stack") }
            .buttonStyle(KachaButtonStyle()).accessibilityIdentifier("home.highlights")
    }

    private func poolProgress(_ session: OrganizeSession, photo: PhotoItem?) -> some View {
        let progress = session.swipeProgress
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                taskMenu(poolTitle(session, photo: photo))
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
        if session.anniversaryDate != nil { return L("历年今天") }
        if session.isFeatured == true { return L("相册精选") }
        let scope = session.scope
        var parts: [String] = []
        if scope.category != .all { parts.append(scope.category.title) }
        if let person = scope.personName { parts.append(person) }
        if scope.hasPhotoInfo { parts.append(scope.photoInfoSummary(example: photo)) }
        if let source = scope.sourceSummary { parts.append(source) }
        if let preset = session.roundPreset, preset != .custom { parts.append(preset.title) }
        if session.roundPreset != .randomTwenty, let order = scope.dateOrder {
            if parts.isEmpty { parts.append(store.scopeTitle(scope.category)) }
            parts.append(order.title)
        }
        if session.roundPreset != .thisMonth, let start = scope.startDate, let end = scope.endDate {
            parts.append("\(LDate(start)) – \(LDate(end))")
        }
        return parts.isEmpty ? store.scopeTitle(scope.category) : parts.joined(separator: " · ")
    }

    private func printCard(_ photo: PhotoItem, ids: [String], group: PhotoGroup?) -> some View {
        let id = photo.id
        let next = ids.dropFirst().first.flatMap(store.photo)
        return GeometryReader { proxy in
            let available = max(1, proxy.size.width - 14)
            let naturalHeight = available / photo.printAspectRatio
            let surplus = proxy.size.height - naturalHeight - max(61, captionReserve) - 14
            let width = max(282, (proxy.size.height - max(61, captionReserve) - 14) * photo.printAspectRatio)
            VStack(spacing: 20) {
                VStack(spacing: 0) {
                    SwipePhotoCard(photo: photo, next: next,
                                   decision: pending?.photoID == id ? pending?.decision : nil,
                                   reduceMotion: reduceMotion,
                                   canRemove: !store.undeletableIDs.contains(id),
                                   onLater: { _ = choose(.later, for: id) },
                                   choose: { choose($0, for: id) },
                                   detail: { sheet = .detail(photo) },
                                   commit: { _ in finishChoice() }) { item in
                        PhotoImage(photo: item, fit: true,
                                   tracksViewing: isVisible && !practice && highlightSelection == nil && sheet == nil && item.id == id,
                                   printCorners: 18)
                    }
                    .frame(maxHeight: max(120, naturalHeight))
                    PrintCaption(photo: photo) {
                        isVisible && pending == nil && store.protect(photo)
                    }
                    .padding(.leading, 9).padding(.top, 8).padding(.bottom, 3)
                    .disabled(pending != nil)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: min(width, available))
                .padding(7)
                .background(KachaPalette.elevated, in: .rect(cornerRadius: 27))
                .overlay { RoundedRectangle(cornerRadius: 27).strokeBorder(KachaPalette.hairline, lineWidth: 0.5).allowsHitTesting(false) }
                .shadow(color: KachaPalette.shadow.opacity(0.7), radius: 12, y: 6)

                // Only use the space a full-width landscape print leaves free.
                // These small previews do not start a task or count as views.
                if surplus > 128, group != nil || next != nil {
                    let stripIDs = group.map { group -> [String] in
                        let ids = group.memberIDs
                        let position = ids.firstIndex(of: id) ?? 0
                        let start = max(0, min(position - 1, ids.count - 4))
                        return Array(ids.dropFirst(start).prefix(4))
                    } ?? Array(ids.dropFirst())
                    NearbyPrints(photos: stripIDs.compactMap(store.photo), currentID: group != nil ? id : nil,
                                 groupCount: group?.memberIDs.count,
                                 height: min(101, surplus - 68)) { item in
                        sheet = item.id == id ? .detail(item) : .preview(item)
                    }
                    .disabled(pending != nil)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }

    private func cardFooter(_ photo: PhotoItem, group: PhotoGroup?) -> some View {
        return HStack(spacing: 5) {
            if let group {
                let label = L("比较同组")
                utility(label, symbol: "square.on.square", id: "workspace.compare") {
                    KachaHaptics.selection()
                    sheet = .group(group, photo.id)
                }
                .accessibilityLabel(L("查看同组 %@ 张", String(group.memberIDs.count)))
            } else if let date = photo.createdAt {
                utility(L("查看当天"), symbol: "calendar", id: "home.day") {
                    sheet = .day(photo, date)
                }
            } else {
                utility(L("查看详情"), symbol: "info.circle", id: "home.detail") {
                    sheet = .detail(photo)
                }
            }
            utility(trayOpen ? L("收起相册栏") : L("加入相册"), compact: trayOpen ? L("收起") : L("相册"),
                    symbol: trayOpen ? "chevron.up" : "rectangle.stack.badge.plus", id: "workspace.albums") {
                trayOpen.toggle()
                if trayOpen { sheet = .albums(photo) }
            }
            utility(L("稍后再看"), compact: L("稍后"), symbol: "clock", id: "swipe.later") {
                _ = choose(.later, for: photo.id)
            }
        }
        .buttonStyle(KachaPressStyle())
        .disabled(pending != nil)
    }

    private func utility(_ title: String, compact: String? = nil, symbol: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ViewThatFits(in: .horizontal) {
                if !typeSize.isAccessibilitySize {
                    HStack(spacing: 6) {
                        Image(systemName: symbol)
                        Text(title)
                    }.fixedSize()
                    if let compact {
                        HStack(spacing: 5) { Image(systemName: symbol); Text(compact) }.fixedSize()
                    }
                }
                if let compact { Text(compact).fixedSize() }
                else { Text(title).fixedSize() }
                Image(systemName: symbol).font(.title3)
            }
            .font(.subheadline.weight(.medium))
            .lineLimit(1)
            .foregroundStyle(KachaPalette.secondary)
            .frame(maxWidth: .infinity, minHeight: 46)
            .contentShape(Rectangle())
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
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

/// A glance at the neighbouring negatives, never outside the current pool.
private struct NearbyPrints: View {
    let photos: [PhotoItem]
    let currentID: String?
    let groupCount: Int?
    let height: CGFloat
    let preview: (PhotoItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(groupCount.map { L("同组照片 · %@ 张", String($0)) } ?? L("接下来的照片"))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(KachaPalette.secondary)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 10) {
                ForEach(photos) { item in
                    let active = item.id == currentID
                    Button { preview(item) } label: {
                        PhotoImage(photo: item, thumbnailSize: 300)
                            .frame(maxWidth: 144)
                            .frame(height: height)
                            .clipShape(.rect(cornerRadius: 11))
                            .overlay(alignment: .bottomLeading) {
                                if item.isFavorite { PhotoCornerMark(symbol: "heart.fill") }
                            }
                            .printSelection(active)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel([item.subtitle, item.createdAt.map { LDate($0, time: true) },
                                         item.isFavorite ? L("系统已收藏") : nil].compactMap { $0 }.joined(separator: ", "))
                    .accessibilityAddTraits(active ? .isSelected : [])
                    .accessibilityIdentifier("home.preview.\(item.id)")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, 7)
        .buttonStyle(KachaPressStyle())
    }
}

private extension SwipeLandingView {
    /// Sample across the round, in constant space. A cover is never sourced
    /// from the removal list, from a protected photo, or from another library.
    func covers(from ids: [String]) -> [PhotoItem] {
        guard let last = ids.last else { return [] }
        var seen = Set<String>()
        return [last, ids[0], ids[ids.count / 2]].compactMap { id in
            guard seen.insert(id).inserted, !store.isProtected(id) else { return nil }
            return store.photo(id)
        }
    }

    func finishedRound(_ pool: OrganizeSession?) -> some View {
        let items = covers(from: store.finishedKeeps)
        let more = !store.homeSwipeIDs(limit: 1).isEmpty
        return RoundSummary(items: items, title: L("本次整理完成")) {
            if !store.finishedKeeps.isEmpty { Text(L("你留下了 %@ 张照片。", String(store.finishedKeeps.count))) }
            if pool != nil {
                Text(L("已保存进度，随时可以接着看。"))
            } else if more {
                Text(L("未看的照片仍留在相册中。"))
            } else {
                Text(store.hasLimitedPhotoAccess ? L("已看完允许访问的照片。") : L("全部照片都看过了。"))
            }
        } actions: {
            if !items.isEmpty { highlightsButton { store.finishedKeeps } }
        } primary: {
            Button {
                if more { finished = false } else { openTools() }
            } label: {
                Text(more ? (pool == nil ? L("继续整理") : L("继续滑动")) : L("重新筛选"))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(KachaButtonStyle(emphasis: .primary))
            .accessibilityIdentifier("home.continue")
        }
    }

    func caughtUp(pendingCount: Int) -> some View {
        let ids = store.session.map(store.keptIDs) ?? []
        let items = covers(from: ids)
        return RoundSummary(items: items, title: L("暂时没有新的照片可翻")) {
            if pendingCount > 0 {
                Text(L("%@ 张已加入待删清单，等你确认。", String(pendingCount)))
            } else {
                Text(L("随时可以按月份回顾，重新挑选。"))
            }
        } actions: {
            if !items.isEmpty { highlightsButton { ids } }
            if store.hasLimitedPhotoAccess {
                LimitedPhotoSelectionButton {
                    Label(L("调整可访问的照片"), systemImage: "photo.badge.plus")
                }.buttonStyle(KachaButtonStyle())
            }
            Button(action: openTools) {
                Text(L("重新筛选")).frame(minWidth: 88, minHeight: 44).contentShape(Rectangle())
            }
                .font(.subheadline.weight(.medium)).foregroundStyle(KachaPalette.accent)
                .accessibilityIdentifier("workspace.changePool")
        } primary: {
            if pendingCount > 0 {
                Button(action: finish) { Text(L("查看待删清单")).frame(maxWidth: .infinity) }
                    .buttonStyle(KachaButtonStyle(emphasis: .primary))
                    .accessibilityIdentifier("home.done")
            } else {
                Button { navigate(.history) } label: {
                    Label(L("按月份回顾"), systemImage: "calendar").frame(maxWidth: .infinity)
                }.buttonStyle(KachaButtonStyle(emphasis: .primary)).accessibilityIdentifier("home.months")
            }
        }
    }

    func completedPool(_ session: OrganizeSession, pendingCount: Int) -> some View {
        let inaccessible = session.firstUndecidedID != nil
        let kept = session.swipeKeepCount
        let ids = store.keptIDs(session)
        let items = covers(from: ids)
        return RoundSummary(items: items, title: inaccessible ? L("有些照片暂时无法访问") : L("这组看完了"),
                            titleID: "workspace.complete") {
            if kept > 0 { Text(L("你留下了 %@ 张照片。", String(kept))) }
            if pendingCount > 0 { Text(L("%@ 张已加入待删清单，等你确认。", String(pendingCount))) }
        } actions: {
            if trayOpen, store.lastFiling != nil {
                FilingTray(photo: nil, more: {}, close: { trayOpen = false })
            }
            if !items.isEmpty { highlightsButton { ids } }
            if session.roundPreset == .randomTwenty {
                Button(L("再看 %@ 张", String(session.roundSize ?? 20))) {
                    request(SavedRound(source: store.source, title: "", scope: session.scope,
                                       preset: .randomTwenty, size: session.roundSize ?? 20))
                }.buttonStyle(KachaButtonStyle()).accessibilityIdentifier("workspace.another")
            }
            Button(action: openTools) {
                Text(L("重新筛选")).frame(minWidth: 88, minHeight: 44).contentShape(Rectangle())
            }
                .font(.subheadline.weight(.medium)).foregroundStyle(KachaPalette.accent)
                .accessibilityIdentifier("workspace.changePool")
        } primary: {
            Button(action: finish) {
                Text(pendingCount > 0 ? L("查看待删清单") : L("完成本次整理")).frame(maxWidth: .infinity)
            }
            .buttonStyle(KachaButtonStyle(emphasis: .primary))
            .accessibilityIdentifier("workspace.finish")
        }
        .overlay {
            if let celebrationToken { KachaConfettiView().id(celebrationToken).allowsHitTesting(false).accessibilityHidden(true) }
        }
    }
}

struct RoundSummary<Description: View, Actions: View, Primary: View>: View {
    let items: [PhotoItem]
    let title: String
    var titleID = "round.title"
    @ViewBuilder let description: () -> Description
    @ViewBuilder let actions: () -> Actions
    @ViewBuilder let primary: () -> Primary
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        Spacer(minLength: 16)
                        PhotoPrints(items: items)
                            .frame(height: min(items.isEmpty ? 146 : 244, proxy.size.height * (typeSize.isAccessibilitySize ? 0.2 : 0.38)))
                        Text(title)
                            .font(.system(.title, design: .rounded, weight: .bold))
                            .foregroundStyle(KachaPalette.ink)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier(titleID)
                            .padding(.top, 22)
                        VStack(spacing: 3) { description() }
                            .font(.body).foregroundStyle(KachaPalette.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 10)
                        Spacer(minLength: 24)
                        VStack(spacing: 12) { actions() }
                            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                        Spacer(minLength: 12)
                    }
                    .frame(maxWidth: 400).padding(.horizontal, 14)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                    .multilineTextAlignment(.center)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            primary()
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 8).padding(.vertical, 10)
        }
    }
}
