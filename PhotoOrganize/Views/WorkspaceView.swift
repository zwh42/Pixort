import SwiftUI

private enum WorkspaceSheet: Identifiable {
    case photo(PhotoItem), group(PhotoGroup)
    var id: String {
        switch self { case .photo(let item): "photo-\(item.id)"; case .group(let group): "group-\(group.id)" }
    }
}

struct WorkspaceView: View {
    @Environment(AppStore.self) private var store
    @State private var sheet: WorkspaceSheet?
    @State private var swipeDecision: PhotoDecision?
    @State private var comboCount = 0
    @State private var basketPulse = false
    @State private var hadRemainingOnAppear = true
    @State private var celebrationToken: UUID?
    @State private var confirmingQuickClean = false
    @State private var quickCleanTargetIDs: [String] = []
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let columns = [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)]

    var body: some View {
        VStack(spacing: 0) {
            if let session = store.session {
                let pendingBytes = store.estimatedBytes(for: session.pendingIDs)
                VStack(spacing: 8) {
                    if typeSize.isAccessibilitySize {
                        modePicker(session: session)
                    }
                    HStack(spacing: 8) {
                        Text(L("已决定 %@ / %@", String(describing: session.decidedCount), String(describing: session.photoIDs.count)))
                            .font(.footnote.weight(.bold)).fontDesign(.rounded).monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(KachaPalette.ink)
                            .accessibilityIdentifier("workspace.progress")

                        if !typeSize.isAccessibilitySize, comboCount >= 3 {
                            Label(L("连清 %@ 张", String(comboCount)), systemImage: "flame.fill")
                                .font(.caption2.weight(.bold)).fontDesign(.rounded).monospacedDigit()
                                .foregroundStyle(KachaPalette.warm)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(KachaPalette.warmSoft, in: Capsule(style: .continuous))
                                .transition(.scale.combined(with: .opacity))
                                .accessibilityIdentifier("workspace.combo")
                        }

                        Spacer()

                        if !typeSize.isAccessibilitySize {
                            if pendingBytes > 0 {
                                Label(L("约省 %@", PhotoStorageEstimator.formatted(pendingBytes)), systemImage: "sparkles")
                                    .font(.caption2.weight(.bold)).fontDesign(.rounded).monospacedDigit()
                                    .contentTransition(.numericText())
                                    .foregroundStyle(KachaPalette.danger)
                                    .padding(.horizontal, 9).padding(.vertical, 4)
                                    .background(KachaPalette.dangerSoft, in: Capsule(style: .continuous))
                            } else {
                                HStack(spacing: 4) {
                                    Image(systemName: store.isOnline ? "iphone" : "wifi.slash")
                                        .font(.caption2)
                                    Text(store.isOnline ? L("本机整理") : L("离线整理"))
                                        .font(.caption2.weight(.semibold))
                                }
                                .foregroundStyle(KachaPalette.secondary)
                                .padding(.horizontal, 9).padding(.vertical, 4)
                                .background(KachaPalette.surface, in: Capsule(style: .continuous))
                            }
                        }
                    }
                    KachaProgressBar(
                        value: Double(session.decidedCount),
                        total: Double(max(1, session.photoIDs.count)),
                        height: 6
                    )
                    .accessibilityLabel(L("本轮进度"))
                }.padding(.horizontal, 20).padding(.top, 6).padding(.bottom, 8)
                if session.mode == .swipe { swipeContent }
                else { batchContent }
            } else {
                ContentUnavailableView(L("暂无整理任务"), systemImage: "photo", description: Text(L("返回首页选择整理方式。")))
            }
        }
        .background(KachaAmbientBackdrop(overridePhoto: currentSwipePhoto))
        .toolbarBackground(.hidden, for: .navigationBar)
        .onAppear {
            hadRemainingOnAppear = store.session?.remainingIDs.isEmpty == false
            preheatUpcomingPhotos()
        }
        .onChange(of: store.session?.remainingIDs.first) { _, nextID in
            swipeDecision = nil
            preheatUpcomingPhotos()
            if nextID == nil && hadRemainingOnAppear {
                hadRemainingOnAppear = false
                celebrationToken = UUID()
                KachaHaptics.celebrate()
            } else if nextID != nil {
                hadRemainingOnAppear = true
            }
        }
        .onChange(of: store.session?.id) { _, _ in
            swipeDecision = nil
            comboCount = 0
            celebrationToken = nil
            hadRemainingOnAppear = store.session?.remainingIDs.isEmpty == false
            preheatUpcomingPhotos()
        }
        .onChange(of: store.session?.mode) { _, _ in swipeDecision = nil }
        .onChange(of: store.session?.pendingIDs.count ?? 0) { oldValue, newValue in
            guard newValue > oldValue, !reduceMotion else { return }
            withAnimation(.spring(duration: 0.22, bounce: 0.45)) { basketPulse = true }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(220))
                withAnimation(.spring(duration: 0.22, bounce: 0.2)) { basketPulse = false }
            }
        }
        .onDisappear { swipeDecision = nil }
        .foregroundStyle(KachaPalette.ink)
        .navigationTitle(store.session?.scope.category.title ?? L("整理")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !typeSize.isAccessibilitySize, let session = store.session {
                ToolbarItem(placement: .principal) {
                    modePicker(session: session).frame(width: 156)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if !store.pendingReviews.isEmpty {
                    NavigationLink { ReviewView(global: true) } label: {
                        Image(systemName: "tray.full")
                            .font(.subheadline.weight(.semibold))
                            .frame(minWidth: 44, minHeight: 44)
                    }.accessibilityLabel(L("查看各轮待复核 %@ 项", String(store.pendingReviews.count)))
                        .accessibilityIdentifier("workspace.pending")
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                if !typeSize.isAccessibilitySize, store.session?.mode == .swipe,
                   let id = store.session?.remainingIDs.first, let photo = store.photo(id) {
                    swipeActions(for: photo).padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 4)
                    Text(L("左右滑动决定去留，上滑稍后再看"))
                        .font(.caption2).foregroundStyle(KachaPalette.secondary).padding(.bottom, 6)
                } else if isSimilarBatchMode, !relevantGroups.isEmpty {
                    let targets = similarCleanupTargets
                    let targetBytes = store.estimatedBytes(for: targets)
                    VStack(spacing: 6) {
                        if targets.isEmpty && !typeSize.isAccessibilitySize {
                            Text(L("标 ✕ 的照片将被删除，未标记的会保留"))
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(KachaPalette.secondary)
                        }
                        Button {
                            KachaHaptics.delete()
                            quickCleanTargetIDs = targets
                            confirmingQuickClean = true
                        } label: {
                            HStack(spacing: 8) {
                                if store.deleting {
                                    ProgressView().tint(.white)
                                } else {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.subheadline.weight(.bold))
                                        .accessibilityHidden(true)
                                }
                                Text(targets.isEmpty
                                     ? L("一键清理")
                                     : (targetBytes > 0
                                        ? L("一键清理 %@ 张 · 约省 %@", String(targets.count), PhotoStorageEstimator.formatted(targetBytes))
                                        : L("一键清理 %@ 张", String(targets.count))))
                                    .monospacedDigit()
                            }
                            .frame(maxWidth: .infinity, minHeight: 24)
                        }
                        .buttonStyle(KachaButtonStyle(emphasis: .destructive))
                        .disabled(targets.isEmpty || store.deleting)
                        .accessibilityIdentifier("workspace.similarQuickClean")
                    }
                    .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 6)
                }
                Rectangle().fill(KachaPalette.rule).frame(height: 0.5)
                HStack(spacing: 16) {
                    Button {
                        KachaHaptics.undo()
                        comboCount = 0
                        store.undo()
                    } label: {
                        if typeSize.isAccessibilitySize {
                            Image(systemName: "arrow.uturn.backward").frame(width: 52, height: 52).accessibilityLabel(L("撤销"))
                        } else {
                            Label(L("撤销"), systemImage: "arrow.uturn.backward")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14).frame(minHeight: 44)
                                .background(Color.white.opacity(store.session?.undoHistory.isEmpty == false ? 0.72 : 0.38),
                                            in: Capsule(style: .continuous))
                                .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.88), lineWidth: 1))
                        }
                    }
                    .disabled(store.session?.undoHistory.isEmpty != false || swipeDecision != nil)
                    .accessibilityIdentifier("workspace.undo")
                    Spacer(minLength: 0)
                    let pendingCount = store.session?.pendingIDs.count ?? 0
                    NavigationLink { ReviewView() } label: {
                        HStack(spacing: 6) {
                            if !typeSize.isAccessibilitySize && pendingCount > 0 {
                                Image(systemName: "trash.fill").font(.caption.weight(.bold)).accessibilityHidden(true)
                            }
                            Text(typeSize.isAccessibilitySize
                                 ? L("复核 %@ 项", String(describing: pendingCount))
                                 : L("待删清单 %@ 项", String(describing: pendingCount)))
                                .font(.subheadline.weight(.bold)).monospacedDigit()
                                .contentTransition(.numericText())
                                .fixedSize(horizontal: false, vertical: true)
                            Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                        }
                        .foregroundStyle(pendingCount > 0 ? KachaPalette.danger : KachaPalette.ink)
                        .padding(.horizontal, typeSize.isAccessibilitySize ? 8 : 15)
                        .frame(minHeight: 44)
                        .background(pendingCount > 0 ? KachaPalette.dangerSoft : Color.white.opacity(0.72),
                                    in: Capsule(style: .continuous))
                        .overlay(Capsule(style: .continuous).strokeBorder(
                            pendingCount > 0 ? KachaPalette.danger.opacity(0.24) : Color.white.opacity(0.90),
                            lineWidth: 1
                        ))
                        .scaleEffect(basketPulse ? 1.08 : 1)
                    }.accessibilityIdentifier("workspace.review")
                }
                .padding(.horizontal, 20).padding(.vertical, 8)
            }.background(KachaFloatingBarBackground())
        }
        .sheet(item: $sheet) { destination in
            switch destination {
            case .photo(let photo): PhotoDetailView(photo: photo)
            case .group(let group): CompareView(group: group)
            }
        }
        .confirmationDialog(
            L("确认删除 %@ 张标 ✕ 照片？", String(quickCleanTargetIDs.count)),
            isPresented: $confirmingQuickClean,
            titleVisibility: .visible
        ) {
            Button(store.source == .demo ? L("确认清理") : L("继续系统删除"), role: .destructive) {
                let groups = relevantGroups
                Task {
                    if await store.quickCleanSimilar(groups: groups) {
                        KachaHaptics.celebrate()
                        celebrationToken = UUID()
                    }
                }
            }
            Button(L("取消"), role: .cancel) {}
        } message: {
            Text(store.source == .demo
                 ? L("仅移除已标 ✕ 的 %@ 张演示照片，其余未标记照片均保留，不会改变系统相册。", String(quickCleanTargetIDs.count))
                 : L("仅删除已标 ✕ 的 %@ 张照片（可在「最近删除」中恢复），其余未标记照片均保留。", String(quickCleanTargetIDs.count)))
        }
    }

    private var isSimilarBatchMode: Bool {
        store.session?.mode == .batch && store.session?.scope.category == .similar
    }

    private var similarCleanupTargets: [String] {
        isSimilarBatchMode ? store.similarCleanupTargetIDs(in: relevantGroups) : []
    }

    private var currentSwipePhoto: PhotoItem? {
        guard let session = store.session, session.mode == .swipe,
              let id = session.remainingIDs.first else { return nil }
        return store.photo(id)
    }

    private func preheatUpcomingPhotos() {
        guard let session = store.session, session.mode == .swipe else { return }
        let upcoming = Array(session.remainingIDs.dropFirst().prefix(3))
        store.preheatPreviews(for: upcoming, size: CGSize(width: 1200, height: 1200))
    }

    private func modePicker(session: OrganizeSession) -> some View {
        Picker(L("整理方式"), selection: Binding(get: { session.mode }, set: {
            KachaHaptics.selection()
            store.setMode($0)
        })) {
            ForEach(OrganizeMode.allCases) { mode in Text(mode.shortTitle).tag(mode) }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("workspace.mode")
        .disabled(swipeDecision != nil)
    }

    @ViewBuilder private var swipeContent: some View {
        if let id = store.session?.remainingIDs.first, let photo = store.photo(id) {
            if typeSize.isAccessibilitySize {
                ScrollView {
                    VStack(spacing: 16) {
                        photoStage(photo).frame(height: 240)
                        photoContext(photo)
                        swipeActions(for: photo)
                        Text(L("选择可撤销，删除前还会复核。"))
                            .font(.caption).foregroundStyle(KachaPalette.secondary)
                    }.padding(20)
                }
            } else {
                VStack(spacing: 10) {
                    photoStage(photo).frame(maxWidth: .infinity, maxHeight: .infinity)
                    photoContext(photo)
                }.padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 6)
            }
        } else if let id = store.session?.remainingIDs.first {
            ContentUnavailableView {
                Label(L("暂时无法访问这张照片"), systemImage: "photo.badge.exclamationmark")
            } description: { Text(L("可能是访问权限发生变化。选择不会丢失。")) } actions: {
                Button(L("稍后再看")) { store.decide(.later, ids: [id]) }
            }
        } else {
            ScrollView {
                completionContent
            }
            .accessibilityIdentifier("workspace.complete")
            .overlay {
                if let celebrationToken { KachaConfettiView().id(celebrationToken) }
            }
        }
    }

    private var completionContent: some View {
        VStack(spacing: 20) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(colors: [KachaPalette.accentSoft, KachaPalette.indigoSoft],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                    .frame(width: 96, height: 96)
                Image(systemName: "sparkles")
                    .font(.system(size: 38, weight: .semibold))
                    .foregroundStyle(KachaPalette.accent)
            }.accessibilityHidden(true)
            VStack(spacing: 6) {
                Text(store.session?.isComplete == true ? L("本轮已完成") : L("本轮已看完"))
                    .font(.title2.weight(.bold)).fontDesign(.rounded)
                Text(L("本轮选择已保存。"))
                    .font(.subheadline).foregroundStyle(KachaPalette.secondary).multilineTextAlignment(.center)
            }
            if let session = store.session {
                let keepCount = session.decisions.values.filter { $0 == .keep }.count
                let pendingBytes = store.estimatedBytes(for: session.pendingIDs)
                if pendingBytes > 0 {
                    Label(L("本轮约可腾出 %@", PhotoStorageEstimator.formatted(pendingBytes)), systemImage: "wind")
                        .font(.subheadline.weight(.bold)).fontDesign(.rounded).monospacedDigit()
                        .foregroundStyle(KachaPalette.warm)
                        .padding(.horizontal, 16).padding(.vertical, 9)
                        .background(KachaPalette.warmSoft, in: Capsule(style: .continuous))
                }
                (typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))) {
                    completionCount(keepCount, title: L("已保留"), tint: KachaPalette.accent)
                    completionCount(session.pendingIDs.count, title: L("待复核"), tint: session.pendingIDs.isEmpty ? KachaPalette.secondary : KachaPalette.danger)
                    completionCount(session.laterIDs.count, title: L("稍后再看"), tint: KachaPalette.warm)
                }
                if !session.pendingIDs.isEmpty {
                    NavigationLink { ReviewView() } label: {
                        Text(L("查看待删清单")).frame(maxWidth: .infinity)
                    }.buttonStyle(KachaButtonStyle(emphasis: .primary))
                }
                if !session.laterIDs.isEmpty {
                    NavigationLink { ReviewView(global: true) } label: {
                        Text(L("查看稍后再看的 %@ 项", String(session.laterIDs.count))).frame(maxWidth: .infinity)
                    }.buttonStyle(KachaButtonStyle()).accessibilityIdentifier("workspace.laterList")
                }
                Text(L("每次决定都会保存，全部保留也算完成。"))
                    .font(.footnote).foregroundStyle(KachaPalette.secondary).multilineTextAlignment(.center)
                if let preset = session.roundPreset, preset != .custom,
                   !store.roundPlan(scope: session.scope, preset: preset).photoIDs.isEmpty {
                    Button {
                        KachaHaptics.selection()
                        comboCount = 0
                        store.startSession(mode: session.mode, scope: session.scope, preset: preset)
                    } label: {
                        Label(L("继续下一轮"), systemImage: "arrow.triangle.2.circlepath").frame(maxWidth: .infinity)
                    }.buttonStyle(KachaButtonStyle(emphasis: session.pendingIDs.isEmpty ? .primary : .secondary))
                        .accessibilityIdentifier("workspace.nextRound")
                }
            }
        }.padding(24).padding(.top, 26)
    }

    private func completionCount(_ value: Int, title: String, tint: Color) -> some View {
        VStack(spacing: 5) {
            Text(String(value))
                .font(.title2.weight(.bold)).fontDesign(.rounded).monospacedDigit()
                .foregroundStyle(tint)
                .contentTransition(.numericText())
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(KachaPalette.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .kachaCard(cornerRadius: 20)
        .accessibilityElement(children: .combine)
    }

    private func photoStage(_ photo: PhotoItem) -> some View {
        let sessionID = store.session?.id
        let remaining = store.session?.remainingIDs ?? []
        let next = remaining.dropFirst().first.flatMap(store.photo)
        let hasThird = remaining.count >= 3
        return SwipePhotoCard(
            photo: photo,
            next: next,
            decision: swipeDecision,
            reduceMotion: reduceMotion,
            hasThird: hasThird,
            onLater: { _ = chooseSwipe(.later, photo: photo) },
            choose: { chooseSwipe($0, photo: photo) },
            detail: { sheet = .photo(photo) },
            commit: { decision in
                guard store.session?.id == sessionID, store.session?.mode == .swipe,
                      store.session?.remainingIDs.first == photo.id else { return }
                store.decide(decision, ids: [photo.id])
                if decision != .later { recordJoyfulCombo() }
                swipeDecision = nil
            }
        ) { item in PhotoImage(photo: item, fit: true) }.id(sessionID)
    }

    private func recordJoyfulCombo() {
        let next = comboCount + 1
        withAnimation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.35)) {
            comboCount = next
        }
        if next == 5 || next == 10 || next == 20 || (next > 20 && next.isMultiple(of: 10)) {
            KachaHaptics.combo()
        }
    }

    private func photoContext(_ photo: PhotoItem) -> some View {
        let placeLabel = photo.place?.names.last?.title
        return (typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if let date = photo.createdAt {
                        Text(LDate(date)).font(.subheadline.weight(.bold))
                    }
                    if let placeLabel, !placeLabel.isEmpty, !typeSize.isAccessibilitySize {
                        Text("· \(placeLabel)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(KachaPalette.indigo)
                            .lineLimit(1)
                    }
                }
                HStack(spacing: 6) {
                    Text(photo.subtitle)
                    if photo.pixelWidth > 0 && photo.pixelHeight > 0 && !typeSize.isAccessibilitySize {
                        Text("· \(photo.pixelWidth)×\(photo.pixelHeight)").monospacedDigit()
                    }
                    if photo.isFavorite { Image(systemName: "heart.fill").foregroundStyle(KachaPalette.danger).accessibilityLabel(L("已收藏")) }
                    if photo.isCloudPlaceholder { Label(L("预览"), systemImage: "icloud") }
                }.font(.caption).foregroundStyle(KachaPalette.secondary)
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            if let group = store.sessionGroups.first(where: { $0.memberIDs.contains(photo.id) }) {
                Button {
                    KachaHaptics.selection()
                    sheet = .group(group)
                } label: {
                    Label(L("查看同组 %@ 张", String(group.memberIDs.count)), systemImage: "square.on.square")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(KachaPalette.indigo)
                        .padding(.horizontal, 12).frame(minHeight: 36)
                        .background(KachaPalette.indigoSoft, in: Capsule(style: .continuous))
                }
                .frame(minHeight: 44)
                .accessibilityIdentifier("workspace.compare")
            } else {
                Button {
                    KachaHaptics.selection()
                    sheet = .photo(photo)
                } label: {
                    Label(L("查看详情"), systemImage: "info.circle")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(KachaPalette.ink)
                        .padding(.horizontal, 12).frame(minHeight: 36)
                        .background(KachaPalette.surface, in: Capsule(style: .continuous))
                }.frame(minHeight: 44)
            }
        }
        .padding(.horizontal, 4)
    }

    private func swipeActions(for photo: PhotoItem) -> some View {
        VStack(spacing: 6) {
            (typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))) {
                action(L("删除"), symbol: "xmark", id: "swipe.delete", emphasis: .caution) { chooseSwipe(.delete, photo: photo) }
                    .accessibilityHint(L("加入待删清单，复核后才会删除"))
                action(L("保留"), symbol: "checkmark", id: "swipe.keep", emphasis: .primary) { chooseSwipe(.keep, photo: photo) }
                    .accessibilityHint(L("保留会记入历史，快捷预设不再重复整理"))
            }
            (typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 10))) {
                Button {
                    KachaHaptics.selection()
                    store.decide(.later, ids: [photo.id])
                } label: {
                    Label(L("稍后再看"), systemImage: "clock.arrow.circlepath")
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Color.white.opacity(0.68), in: Capsule(style: .continuous))
                        .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.90), lineWidth: 1))
                }.accessibilityIdentifier("swipe.later")
                Button {
                    if store.protect(photo) { KachaHaptics.success() }
                } label: {
                    Label(L("保护照片"), systemImage: "lock.shield.fill")
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Color.white.opacity(0.68), in: Capsule(style: .continuous))
                        .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.90), lineWidth: 1))
                }.accessibilityIdentifier("swipe.protect")
                    .accessibilityHint(L("以后不再参与清理，只能从首页受保护照片中解除"))
            }.font(.footnote.weight(.semibold)).foregroundStyle(KachaPalette.secondary)
        }.disabled(swipeDecision != nil)
    }

    @discardableResult private func chooseSwipe(_ decision: PhotoDecision, photo: PhotoItem) -> Bool {
        guard swipeDecision == nil else { return false }
        if decision == .keep { KachaHaptics.keep() }
        else if decision == .delete { KachaHaptics.delete() }
        else { KachaHaptics.selection() }
        swipeDecision = decision
        return true
    }

    private var batchContent: some View {
        let items = store.sessionPhotos
        let groups = relevantGroups
        let groupedIDs = Set(groups.flatMap(\.memberIDs))
        let others = items.filter { item in
            guard !groupedIDs.contains(item.id) else { return false }
            if isSimilarBatchMode && store.decision(item.id) == .keep { return false }
            return true
        }
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(isSimilarBatchMode
                         ? L("轻点照片标 ✕ 删除，未标记的照片将保留")
                         : L("点击照片选择，点右下角打开详情"))
                        .font(.caption).foregroundStyle(KachaPalette.secondary)
                    Spacer()
                    Menu {
                        Button(L("保留未决定照片")) { KachaHaptics.keep(); store.decide(.keep, ids: store.session?.remainingIDs ?? []) }
                        Button(L("全选本次 %@ 项", String(items.count))) { store.decide(.delete, ids: items.map(\.id)) }
                        Button(L("取消待删选择")) { KachaHaptics.selection(); store.decide(nil, ids: store.session?.pendingIDs ?? []) }
                    } label: {
                        Image(systemName: "ellipsis.circle.fill")
                            .font(.title3)
                            .foregroundStyle(KachaPalette.secondary)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(L("批量操作"))
                }
                if !isSimilarBatchMode, store.session?.remainingIDs.isEmpty == false {
                    Button {
                        KachaHaptics.keep()
                        store.decide(.keep, ids: store.session?.remainingIDs ?? [])
                    } label: {
                        Text(L("保留剩余 %@ 项", String(store.session?.remainingIDs.count ?? 0)))
                            .frame(maxWidth: .infinity, minHeight: 24)
                            .contentShape(Rectangle())
                    }.buttonStyle(KachaButtonStyle())
                        .accessibilityIdentifier("workspace.keepRemaining")
                }
                // One lazy grid owns all tiles and section headers. Nesting a
                // full grid inside each lazy stack row defeats viewport sizing.
                LazyVGrid(columns: columns, spacing: 5) {
                    if store.session?.scope.category.isGroup == true {
                        ForEach(groups) { group in
                            let members = group.memberIDs.compactMap(store.photo)
                            Section {
                                if group.kind == .similar {
                                    similarTiles(members, in: group)
                                } else {
                                    tiles(members)
                                }
                            } header: {
                                groupHeader(group, members: members)
                            }
                        }
                        if !others.isEmpty {
                            Section { tiles(others) } header: {
                                Text(L("本次其余照片")).font(.subheadline.weight(.bold)).padding(.top, 14).padding(.bottom, 6)
                            }
                        }
                    } else { tiles(items) }
                }
                if items.isEmpty {
                    ContentUnavailableView(L("本次照片已处理"), systemImage: "checkmark")
                }
                if store.session?.remainingIDs.isEmpty == true {
                    completionContent.accessibilityIdentifier("workspace.complete")
                        .overlay {
                            if let celebrationToken { KachaConfettiView().id(celebrationToken) }
                        }
                }
            }.padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 16)
        }
    }

    @ViewBuilder
    private func groupHeader(_ group: PhotoGroup, members: [PhotoItem]) -> some View {
        if group.kind == .similar {
            let deleteCount = members.filter { store.decision($0.id) == .delete }.count
            let keepCount = max(0, members.count - deleteCount)
            HStack(spacing: 8) {
                Text(L("%@ 张%@照片", String(members.count), L("相似")))
                    .font(.subheadline.weight(.bold))
                Spacer()
                if deleteCount > 0 {
                    Text(L("留 %@ · 删 %@", String(keepCount), String(deleteCount)))
                        .font(.caption.weight(.bold)).monospacedDigit()
                        .foregroundStyle(KachaPalette.danger)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(KachaPalette.dangerSoft, in: Capsule(style: .continuous))
                } else if group.memberIDs.contains(group.suggestedKeepID) {
                    Button {
                        KachaHaptics.combo()
                        store.markNonSuggestedForDeletion(in: group)
                    } label: {
                        Label(L("只留推荐"), systemImage: "xmark.circle")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(KachaPalette.onAccent)
                            .padding(.horizontal, 11).padding(.vertical, 6)
                            .background(KachaPalette.accent, in: Capsule(style: .continuous))
                    }
                    .buttonStyle(KachaPressStyle())
                    .accessibilityIdentifier("workspace.markOthers.\(group.id)")
                }
                Button {
                    KachaHaptics.selection()
                    sheet = .group(group)
                } label: {
                    Text(L("比较"))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(KachaPalette.indigo)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(KachaPalette.indigoSoft, in: Capsule(style: .continuous))
                }
                .accessibilityIdentifier("workspace.compare.\(group.id)")
            }
            .padding(13)
            .kachaCard(cornerRadius: 20)
            .padding(.top, 10).padding(.bottom, 4)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(L("%@ 张%@照片", String(members.count), L("重复")))
                        .font(.subheadline.weight(.bold))
                    Spacer()
                    if group.memberIDs.contains(group.suggestedKeepID) {
                        Button {
                            KachaHaptics.combo()
                            store.selectOthers(in: group, keeping: group.suggestedKeepID)
                        } label: {
                            Label(L("只留推荐"), systemImage: "sparkles")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(KachaPalette.onAccent)
                                .padding(.horizontal, 11).padding(.vertical, 6)
                                .background(KachaPalette.accent, in: Capsule(style: .continuous))
                        }
                        .buttonStyle(KachaPressStyle())
                    }
                    Button {
                        KachaHaptics.selection()
                        sheet = .group(group)
                    } label: {
                        Text(L("比较"))
                            .font(.caption.weight(.bold))
                            .foregroundStyle(KachaPalette.indigo)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(KachaPalette.indigoSoft, in: Capsule(style: .continuous))
                    }
                    .accessibilityIdentifier("workspace.compare.\(group.id)")
                }
                Text(LT(group.reason)).font(.caption).foregroundStyle(KachaPalette.secondary)
            }
            .padding(13)
            .kachaCard(cornerRadius: 20)
            .padding(.top, 10).padding(.bottom, 4)
        }
    }

    private var relevantGroups: [PhotoGroup] {
        let kind: PhotoGroupKind = store.session?.scope.category == .duplicates ? .duplicate : .similar
        return store.sessionGroups.filter { $0.kind == kind }
    }

    private func similarTiles(_ items: [PhotoItem], in group: PhotoGroup) -> some View {
        ForEach(items) { photo in
            SimilarPhotoTile(
                photo: photo,
                isMarkedDelete: store.decision(photo.id) == .delete,
                isRecommended: photo.id == group.suggestedKeepID
            ) {
                if store.decision(photo.id) == .delete {
                    KachaHaptics.selection()
                } else {
                    KachaHaptics.delete()
                }
                store.togglePendingDeletion(photo.id)
            } detail: { sheet = .photo(photo) }
        }
    }

    private func tiles(_ items: [PhotoItem]) -> some View {
        ForEach(items) { photo in
            PhotoTile(photo: photo, decision: store.decision(photo.id)) {
                KachaHaptics.selection()
                store.togglePendingDeletion(photo.id)
            } detail: { sheet = .photo(photo) }
        }
    }

    private func action(_ title: String, symbol: String, id: String, emphasis: KachaButtonStyle.Emphasis, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            HStack { Text(title); Image(systemName: symbol).accessibilityHidden(true) }
                .frame(maxWidth: .infinity, minHeight: 24)
        }
            .buttonStyle(KachaButtonStyle(emphasis: emphasis, preservesEnabledAppearance: swipeDecision != nil)).accessibilityIdentifier(id)
    }
}

/// Drag state lives with the card, so each gesture frame does not rebuild the
/// workspace or traverse its task. Decisions are persisted after the exit.
struct SwipePhotoCard<PhotoContent: View>: View {
    let photo: PhotoItem
    let next: PhotoItem?
    let decision: PhotoDecision?
    var reduceMotion = false
    var hasThird = false
    var onLater: (() -> Void)? = nil
    let choose: (PhotoDecision) -> Bool
    let detail: () -> Void
    let commit: (PhotoDecision) -> Void
    @ViewBuilder var image: (PhotoItem) -> PhotoContent
    @State private var drag: CGFloat = 0
    @State private var verticalDrag: CGFloat = 0
    @State private var departing = false
    @State private var exitToken = UUID()
    @State private var crossedThreshold = false

    var body: some View {
        GeometryReader { geometry in
            let horizontalProgress = min(1, abs(drag) / max(1, geometry.size.width * 0.55))
            let laterProgress = min(1, max(0, -verticalDrag) / 85)
            let progress = max(horizontalProgress, laterProgress)
            let cardShape = RoundedRectangle(cornerRadius: 28, style: .continuous)
            ZStack {
                // Subtle third-card frosted glass edge for tactile deck depth.
                if hasThird && !reduceMotion {
                    cardShape
                        .fill(.ultraThinMaterial)
                        .overlay(cardShape.fill(Color.white.opacity(0.45)))
                        .overlay(cardShape.strokeBorder(Color.white.opacity(0.85), lineWidth: 1))
                        .scaleEffect(0.89 + progress * 0.04)
                        .offset(y: 18 * (1 - progress * 0.5))
                        .opacity(0.88)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }

                // A loaded image keeps its identity when promoted from the
                // back to the front. Separate image slots would load it again.
                ForEach([photo] + (next.map { [$0] } ?? [])) { item in
                    let isCurrent = item.id == photo.id
                    let activeStampOpacity = isCurrent ? min(1, abs(drag) / 64) : 0
                    let activeLaterOpacity = isCurrent && onLater != nil ? laterProgress : 0
                    image(item)
                    .background(Color.white.opacity(0.78))
                    .clipShape(cardShape)
                    .overlay {
                        cardShape.strokeBorder(
                            isCurrent && abs(drag) > 12
                                ? (drag >= 0 ? KachaPalette.accent : KachaPalette.danger).opacity(min(0.88, Double(abs(drag) / 96)))
                                : (isCurrent && verticalDrag < -14 ? KachaPalette.warm.opacity(Double(laterProgress) * 0.88) : Color.white.opacity(0.92)),
                            lineWidth: isCurrent && (abs(drag) > 12 || verticalDrag < -14) ? 3.0 : 1.5
                        )
                    }
                    .overlay(alignment: drag >= 0 ? .topLeading : .topTrailing) {
                        HStack(spacing: 6) {
                            Image(systemName: drag >= 0 ? "heart.fill" : "xmark")
                                .font(.headline.weight(.bold))
                            Text(drag >= 0 ? L("保留") : L("待删"))
                                .font(.headline.weight(.bold)).fontDesign(.rounded)
                        }
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .foregroundStyle(drag >= 0 ? KachaPalette.onAccent : Color.white)
                        .background(drag >= 0 ? KachaPalette.accent : KachaPalette.dangerFill, in: Capsule(style: .continuous))
                        .shadow(color: .black.opacity(0.22), radius: 10, y: 4)
                        .scaleEffect(0.88 + activeStampOpacity * 0.14)
                        .rotationEffect(.degrees(reduceMotion ? 0 : drag >= 0 ? -9 : 9))
                        .padding(18).opacity(activeStampOpacity)
                        .allowsHitTesting(false)
                    }
                    .overlay(alignment: .bottom) {
                        if activeLaterOpacity > 0.05 {
                            Label(L("上滑稍后再看"), systemImage: "clock.arrow.circlepath")
                                .font(.subheadline.weight(.bold)).fontDesign(.rounded)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 16).padding(.vertical, 9)
                                .background(KachaPalette.warm, in: Capsule(style: .continuous))
                                .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
                                .padding(.bottom, 20)
                                .opacity(activeLaterOpacity)
                                .allowsHitTesting(false)
                        }
                    }
                    .scaleEffect(isCurrent || reduceMotion ? 1 : 0.94 + progress * 0.06)
                    .shadow(color: (isCurrent && abs(drag) > 20
                                    ? (drag >= 0 ? KachaPalette.accent : KachaPalette.danger).opacity(0.26)
                                    : KachaPalette.shadow.opacity(isCurrent ? 1.2 : 0.55)),
                            radius: isCurrent ? (abs(drag) > 1 ? 24 : 16) : 8,
                            y: isCurrent ? (abs(drag) > 1 ? 12 : 6) : 3)
                    .rotationEffect(.degrees(!isCurrent || reduceMotion ? 0 : Double(drag / max(1, geometry.size.width)) * 15), anchor: .bottom)
                    .offset(x: isCurrent && !reduceMotion ? drag : 0,
                            y: reduceMotion ? 0 : isCurrent ? (verticalDrag < 0 ? verticalDrag * 0.85 : -abs(drag) * 0.05) : 10 * (1 - progress))
                    .opacity(isCurrent && departing && reduceMotion ? 0 : 1)
                    .contentShape(Rectangle())
                    .onTapGesture { if isCurrent { detail() } }
                    .highPriorityGesture(DragGesture(minimumDistance: 18)
                        .onChanged { value in
                            guard isCurrent, decision == nil else { return }
                            if abs(value.translation.width) > abs(value.translation.height) {
                                verticalDrag = 0
                                drag = value.translation.width
                                let pastThreshold = abs(drag) > 75
                                if pastThreshold != crossedThreshold {
                                    crossedThreshold = pastThreshold
                                    if pastThreshold { KachaHaptics.detent() }
                                }
                            } else if onLater != nil, value.translation.height < -10 {
                                drag = 0
                                verticalDrag = value.translation.height
                                let pastUp = verticalDrag < -85
                                if pastUp != crossedThreshold {
                                    crossedThreshold = pastUp
                                    if pastUp { KachaHaptics.detent() }
                                }
                            }
                        }
                        .onEnded { value in
                            guard isCurrent, decision == nil else { return }
                            crossedThreshold = false
                            let horizontal = abs(value.translation.width) > abs(value.translation.height) * 1.3
                            let projected = value.predictedEndTranslation.width
                            if horizontal, abs(value.translation.width) > 75 || abs(projected) > geometry.size.width * 0.6 {
                                verticalDrag = 0
                                if choose(value.translation.width < 0 ? .delete : .keep) { return }
                            } else if let onLater, value.translation.height < -85,
                                      abs(value.translation.height) > abs(value.translation.width) * 1.3 {
                                onLater()
                                return
                            }
                            withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.72)) {
                                drag = 0
                                verticalDrag = 0
                            }
                        })
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(item.subtitle)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier(isCurrent ? "workspace.currentPhoto" : "workspace.nextPhoto")
                    .accessibilityHint(L("左滑待删，右滑保留，轻点查看详情"))
                    .accessibilityHidden(!isCurrent)
                    .allowsHitTesting(isCurrent && decision == nil)
                    .zIndex(isCurrent ? 1 : 0)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .allowsHitTesting(decision == nil)
            .onChange(of: photo.id) { _, _ in resetMotion() }
            .onChange(of: decision, initial: true) { _, decision in
                let token = UUID()
                exitToken = token
                guard let decision else { resetMotion(); return }
                withAnimation(.easeIn(duration: reduceMotion ? 0.14 : 0.24), completionCriteria: .removed) {
                    departing = true
                    if decision == .later {
                        drag = 0
                        verticalDrag = -(geometry.size.height * 1.3 + 80)
                    } else {
                        verticalDrag = 0
                        drag = (decision == .keep ? 1 : -1) * (geometry.size.width * 1.5 + 80)
                    }
                } completion: {
                    guard exitToken == token else { return }
                    var transaction = Transaction(animation: nil)
                    transaction.disablesAnimations = true
                    withTransaction(transaction) { commit(decision) }
                }
            }
            .onDisappear { exitToken = UUID() }
        }
    }

    private func resetMotion() {
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            exitToken = UUID()
            departing = false
            crossedThreshold = false
            drag = 0
            verticalDrag = 0
        }
    }
}

struct CompareView: View {
    let group: PhotoGroup
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var detail: PhotoItem?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(group.kind == .duplicate ? L("选择想保留的一张，也可以全部保留。") : L("相似不代表多余，可以保留多张。"))
                            .font(.subheadline.weight(.medium)).foregroundStyle(KachaPalette.ink)
                        if group.kind != .similar && !group.reason.isEmpty {
                            Text(LT(group.reason))
                                .font(.caption).foregroundStyle(KachaPalette.secondary)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .kachaCard(cornerRadius: 18)

                    ForEach(group.memberIDs.filter { !store.isProtected($0) }.compactMap(store.photo)) { photo in
                        let decision = store.decision(photo.id)
                        let suggested = photo.id == group.suggestedKeepID
                        VStack(alignment: .leading, spacing: 12) {
                            Button { detail = photo } label: {
                                PhotoImage(photo: photo, fit: true, thumbnailSize: 720)
                                    .frame(height: 250)
                                    .frame(maxWidth: .infinity)
                                    .background(Color.white.opacity(0.65))
                                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint(L("查看详情"))
                            .overlay(alignment: .topLeading) {
                                if suggested {
                                    Label(L("建议保留"), systemImage: "sparkles")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(KachaPalette.onAccent)
                                        .padding(.horizontal, 10).padding(.vertical, 5)
                                        .background(KachaPalette.accent, in: Capsule(style: .continuous))
                                        .padding(10)
                                        .allowsHitTesting(false)
                                }
                            }
                            .overlay(alignment: .topTrailing) {
                                if decision == .keep {
                                    Label(L("已保留"), systemImage: "checkmark")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(KachaPalette.accent)
                                        .padding(.horizontal, 10).padding(.vertical, 5)
                                        .background(KachaPalette.accentSoft, in: Capsule(style: .continuous))
                                        .padding(10)
                                        .allowsHitTesting(false)
                                } else if decision == .delete {
                                    Text(L("待删"))
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(KachaPalette.danger)
                                        .padding(.horizontal, 10).padding(.vertical, 5)
                                        .background(KachaPalette.dangerSoft, in: Capsule(style: .continuous))
                                        .padding(10)
                                        .allowsHitTesting(false)
                                }
                            }

                            HStack(spacing: 8) {
                                Text(photo.subtitle).font(.subheadline.weight(.semibold))
                                if photo.pixelWidth > 0 && photo.pixelHeight > 0 {
                                    Text("\(photo.pixelWidth)×\(photo.pixelHeight)")
                                        .font(.caption).monospacedDigit().foregroundStyle(KachaPalette.secondary)
                                }
                                if let date = photo.createdAt {
                                    Text(LDate(date, time: true))
                                        .font(.caption).foregroundStyle(KachaPalette.secondary)
                                }
                                Spacer()
                                if photo.isFavorite {
                                    Image(systemName: "heart.fill").font(.caption).foregroundStyle(KachaPalette.danger)
                                }
                            }

                            VStack(spacing: 8) {
                                let layout = typeSize.isAccessibilitySize
                                    ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
                                layout {
                                    Button {
                                        KachaHaptics.keep()
                                        store.decide(.keep, ids: [photo.id])
                                    } label: {
                                        Text(L("保留这张")).frame(maxWidth: .infinity)
                                    }.buttonStyle(KachaButtonStyle(emphasis: decision == .keep ? .primary : .secondary))

                                    Button {
                                        KachaHaptics.selection()
                                        store.togglePendingDeletion(photo.id)
                                    } label: {
                                        Text(decision == .delete ? L("取消待删") : L("标为待删")).frame(maxWidth: .infinity)
                                    }
                                    .buttonStyle(KachaButtonStyle(emphasis: decision == .delete ? .destructive : .secondary))
                                    .accessibilityAddTraits(decision == .delete ? .isSelected : [])
                                    .accessibilityIdentifier("compare.delete.\(photo.id)")
                                }
                                Button {
                                    KachaHaptics.combo()
                                    store.selectOthers(in: group, keeping: photo.id)
                                } label: {
                                    Text(L("保留这张，选择其余")).frame(maxWidth: .infinity)
                                }.buttonStyle(KachaButtonStyle(emphasis: suggested && decision == nil ? .primary : .secondary))
                                Button {
                                    if store.protect(photo) { KachaHaptics.success(); dismiss() }
                                } label: {
                                    Label(L("保护照片"), systemImage: "lock.shield.fill")
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(KachaPalette.secondary)
                                        .frame(maxWidth: .infinity, minHeight: 36)
                                }.accessibilityIdentifier("compare.protect.\(photo.id)")
                            }
                        }
                        .padding(14)
                        .kachaCard(cornerRadius: 24)
                    }
                }.padding(16)
            }
            .background(KachaAmbientBackdrop())
            .toolbarBackground(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .bottom) {
                Button {
                    KachaHaptics.keep()
                    store.decide(.keep, ids: group.memberIDs)
                    dismiss()
                } label: {
                    Text(L("全部保留")).frame(maxWidth: .infinity)
                }
                .buttonStyle(KachaButtonStyle())
                .padding(.horizontal, 20).padding(.vertical, 12)
                .background(KachaFloatingBarBackground())
            }
            .navigationTitle(L("组内比较")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("完成")) { dismiss() } } }
            .sheet(item: $detail) { PhotoDetailView(photo: $0) }
        }
    }
}
