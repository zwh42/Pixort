import SwiftUI
import Photos

struct SwipeLandingView: View {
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
        VStack(spacing: 8) {
            header(photo: current)
            if let pool, !finished {
                poolProgress(pool, photo: current)
            } else if (!trayOpen || finished || current == nil) && !store.photos.isEmpty {
                quickTasks
            }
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

    @ViewBuilder private var quickTasks: some View {
        if typeSize.isAccessibilitySize {
            taskMenu(L("整理方式"))
                .font(.footnote.weight(.medium))
                .accessibilityIdentifier("home.taskMenu")
        } else {
            quickTaskStrip
        }
    }

    private func taskMenu(_ title: String) -> some View {
        Menu {
            taskButtons
        } label: {
            HStack(spacing: 6) {
                Text(title).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption2.weight(.bold))
            }.frame(minHeight: 44)
        }
        .disabled(pending != nil)
    }

    private var quickTaskStrip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 24) {
                taskButtons
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(KachaPalette.accent)
            .buttonStyle(QuickTaskStyle())
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .disabled(pending != nil)
    }

    @ViewBuilder private var taskButtons: some View {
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
    }

    private struct QuickTaskStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .opacity(configuration.isPressed ? 0.6 : 1)
        }
    }

    private func highlightsButton(_ getIDs: @escaping () -> [String]) -> some View {
        Button {
            highlightSelection = HighlightSelection(ids: getIDs())
        } label: { Label(L("本轮精选"), systemImage: "photo.stack") }
            .buttonStyle(KachaButtonStyle()).accessibilityIdentifier("home.highlights")
    }

    private func header(photo: PhotoItem?) -> some View {
        let canUndo = !finished && store.session?.undoHistory.isEmpty == false
        let dateBelowControls = typeSize.isAccessibilitySize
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
                    .kachaControl(in: Circle())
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
        if session.roundPreset != .thisMonth, let start = scope.startDate, let end = scope.endDate {
            parts.append("\(LDate(start)) – \(LDate(end))")
        }
        return parts.isEmpty ? scope.category.title : parts.formatted(.list(type: .and).locale(AppLanguage.shared.locale))
    }

    private func cardFooter(_ photo: PhotoItem) -> some View {
        let city = photo.place?.names.first { $0.level == .city }?.title
        let group = store.sessionGroup(containing: photo.id)
        return HStack(spacing: 12) {
            if !typeSize.isAccessibilitySize && group == nil {
                if photo.isScreenshot || photo.isLive || photo.isVideo {
                    Text(photo.isLive ? L("实况照片") : photo.subtitle)
                } else if let city {
                    Label(city, systemImage: "mappin.and.ellipse")
                }
            }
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
            }
            Spacer(minLength: 0)
            Button { trayOpen = true; sheet = .albums(photo) } label: {
                ViewThatFits(in: .horizontal) {
                    Label(L("加入相册"), systemImage: "rectangle.stack.badge.plus")
                    Image(systemName: "rectangle.stack.badge.plus")
                }.frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }.accessibilityLabel(L("加入相册")).layoutPriority(1).accessibilityIdentifier("workspace.albums")
            Button { _ = choose(.later, for: photo.id) } label: {
                ViewThatFits(in: .horizontal) {
                    Label(L("稍后再看"), systemImage: "clock")
                    Image(systemName: "clock")
                }.frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(L("稍后再看"))
            .accessibilityIdentifier("swipe.later")
        }
        .buttonStyle(KachaPressStyle())
        .disabled(pending != nil)
        .lineLimit(1).font(.subheadline.weight(.medium)).foregroundStyle(KachaPalette.secondary)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .padding(.horizontal, 6).padding(.top, 4)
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
