import SwiftUI
import Photos

private enum AppRoute: Hashable { case scope(OrganizeMode), workspace, review, pendingReview, protectedPhotos, history }

private struct QuickMission: Identifiable {
    let id: String
    let title: String
    let detail: String
    let symbol: String
    let tone: KachaIconBadge.Tone
    let mode: OrganizeMode
    let scope: PhotoScope
    let preset: RoundPreset
    var enabled: Bool = true
}

struct HomeView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var path: [AppRoute] = []
    @State private var sourceConfirmation: LibrarySource?
    @State private var pendingQuickMission: QuickMission?
    @State private var showRecovery = false
    @State private var openRecoveredReview = false

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                KachaAmbientBackdrop()

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if let session = store.session {
                            resumeCard(session)
                        }

                        // Keep primary mode Bento glass tiles anchored directly below the header/resume
                        // area so background analysis updates below never shift their frame.
                        let actionLayout = typeSize.isAccessibilitySize
                            ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
                        actionLayout {
                            modeTile(.swipe, detail: L("逐张决定去留"))
                            modeTile(.batch, detail: L("分组比较，多张处理"))
                        }

                        HomeDashboard {
                            let dups = store.duplicateGroupCount
                            let sims = store.similarGroupCount
                            if dups > 0 {
                                triggerQuickMission(QuickMission(
                                    id: "dashboard-duplicates", title: L("重复速清"), detail: L("%@ 组", String(dups)),
                                    symbol: "square.on.square.fill", tone: .accent, mode: .batch,
                                    scope: PhotoScope(category: .duplicates), preset: .custom
                                ))
                            } else if sims > 0 {
                                triggerQuickMission(QuickMission(
                                    id: "dashboard-similar", title: L("相似速清"), detail: L("%@ 组", String(sims)),
                                    symbol: "rectangle.stack.fill", tone: .warm, mode: .batch,
                                    scope: PhotoScope(category: .similar), preset: .custom
                                ))
                            }
                        }

                        libraryAccessNotice

                        if !typeSize.isAccessibilitySize, hasPlayablePhotos {
                            if store.session == nil {
                                memoryDiscoveryHero
                            }
                            bentoQuickMissionGrid
                        }

                        if !store.pendingReviews.isEmpty {
                            Button {
                                KachaHaptics.selection()
                                store.markRecoveryReviewed(); path.append(.pendingReview)
                            } label: {
                                KachaPropertyRow(
                                    symbol: "tray.full.fill",
                                    title: L("待复核 %@ 项", String(store.pendingReviews.count)),
                                    value: L("再看一眼，再做决定。"),
                                    badgeTone: .danger
                                )
                                .padding(.horizontal, 16).padding(.vertical, 10)
                                .kachaCard(cornerRadius: 24, tint: KachaPalette.dangerSoft, tintOpacity: 0.32)
                            }.buttonStyle(KachaPressStyle()).accessibilityIdentifier("home.pending")
                        }

                        if !typeSize.isAccessibilitySize, hasPlayablePhotos {
                            monthlyPassportStrip
                        }

                        VStack(spacing: 0) {
                            Button {
                                KachaHaptics.selection()
                                path.append(.history)
                            } label: {
                                KachaPropertyRow(symbol: "calendar.badge.checkmark", title: L("月份进度与历史"), value: L("查看已保存的决定"), badgeTone: .indigo)
                                    .padding(.horizontal, 16).padding(.vertical, 10)
                            }.accessibilityIdentifier("home.history")
                            Divider().overlay(KachaPalette.rule).padding(.leading, typeSize.isAccessibilitySize ? 16 : 68)
                            Button {
                                KachaHaptics.selection()
                                path.append(.protectedPhotos)
                            } label: {
                                KachaPropertyRow(symbol: "lock.shield.fill", title: L("受保护照片"), value: String(store.protectedPhotos.count), badgeTone: .warm)
                                    .padding(.horizontal, 16).padding(.vertical, 10)
                            }.accessibilityIdentifier("home.protected")
                        }
                        .buttonStyle(KachaPressStyle())
                        .kachaCard(cornerRadius: 24)

                        footerTrustSection
                    }
                    .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 32)
                    .frame(maxWidth: 600).frame(maxWidth: .infinity)
                }
            }
            .foregroundStyle(KachaPalette.ink)
            .navigationTitle("").navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        KachaHaptics.selection()
                        store.showingSettings = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                    .accessibilityLabel(L("设置"))
                    .accessibilityIdentifier("home.settings")
                }
            }
            .modifier(HomeSettingsSheetPresenter())
            .navigationDestination(for: AppRoute.self) { route in
                switch route {
                case .scope(let mode): ScopeView(mode: mode) { path = [.workspace] }
                case .workspace: WorkspaceView()
                case .review: ReviewView()
                case .pendingReview: ReviewView(global: true)
                case .protectedPhotos: ProtectedPhotosView()
                case .history: OrganizeProgressView(mode: .swipe) { path = [.workspace] }
                }
            }
            .confirmationDialog(L("切换照片来源"), isPresented: Binding(get: { sourceConfirmation != nil }, set: { if !$0 { sourceConfirmation = nil } }), titleVisibility: .visible) {
                Button(L("替换当前任务"), role: .destructive) {
                    let target = sourceConfirmation
                    sourceConfirmation = nil
                    if target == .system { Task { await store.connectSystemLibrary() } }
                    else { store.switchToDemo(reset: true) }
                }
                Button(L("取消"), role: .cancel) { sourceConfirmation = nil }
            } message: { Text(L("当前工作区会关闭。系统相册的待复核记录始终保留；选择重置演示只清除演示数据。")) }
            .confirmationDialog(L("开始新的整理？"), isPresented: Binding(get: { pendingQuickMission != nil }, set: { if !$0 { pendingQuickMission = nil } }), titleVisibility: .visible) {
                Button(L("替换上次任务"), role: .destructive) {
                    if let mission = pendingQuickMission {
                        pendingQuickMission = nil
                        launchQuickMission(mission)
                    }
                }
                Button(L("取消"), role: .cancel) { pendingQuickMission = nil }
            } message: { Text(L("将进入新的整理范围。之前的待删和稍后项目会保留在首页待复核清单，不会删除系统照片。")) }
        }
        .disabled(store.deleting)
        .task {
            await store.start()
            offerRecovery(atEntry: true)
        }
        .sheet(isPresented: $showRecovery, onDismiss: {
            if openRecoveredReview {
                openRecoveredReview = false
                path = [.pendingReview]
            }
        }) {
            recoverySheet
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
            if online { offerRecovery(atEntry: path.isEmpty) }
        }
    }

    private var hasPlayablePhotos: Bool { store.source != .system || !store.photos.isEmpty }

    @ViewBuilder private var libraryAccessNotice: some View {
        if store.source == .system {
            if store.permission == .denied || store.permission == .restricted {
                permissionCard
            } else if store.hasLoadedSystemLibrary && store.photos.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text(L("当前没有可访问的照片，可在设置中调整照片权限。"))
                        .font(.subheadline).foregroundStyle(KachaPalette.secondary)
                        .accessibilityIdentifier("home.emptyLibrary")
                    Button(L("管理照片访问权限")) { openSettings() }.buttonStyle(KachaButtonStyle())
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .kachaCard(cornerRadius: 24)
            }
        }
    }

    private var permissionCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                KachaIconBadge(symbol: "photo.badge.exclamationmark", tone: .danger, size: 42)
                Text(L("允许访问照片，开始整理")).font(.headline)
            }
            Text(L("请在系统设置中允许访问全部或部分照片。照片留在本机，删除前由你确认。"))
                .font(.subheadline).foregroundStyle(KachaPalette.secondary)
            Button(L("打开系统设置")) { openSettings() }
                .buttonStyle(KachaButtonStyle(emphasis: .primary))
                .accessibilityIdentifier("home.permissionSettings")
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kachaCard(cornerRadius: 26)
    }

    /// Luminous frosted glass Resume card with emerald-to-indigo gradient ring.
    private func resumeCard(_ session: OrganizeSession) -> some View {
        let fraction = Double(session.decidedCount) / Double(max(session.photoIDs.count, 1))
        return Button {
            KachaHaptics.selection()
            path.append(.workspace)
        } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 14) {
                    if !typeSize.isAccessibilitySize {
                        ZStack {
                            Circle()
                                .fill(Color.white.opacity(0.75))
                                .frame(width: 46, height: 46)
                            KachaProgressRing(fraction: fraction, tint: KachaPalette.accentBright,
                                              secondaryTint: KachaPalette.indigo, lineWidth: 4)
                                .frame(width: 46, height: 46)
                            Image(systemName: "play.fill")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(KachaPalette.accent)
                        }
                        .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L("继续上次整理")).font(.headline.weight(.bold)).foregroundStyle(KachaPalette.ink)
                        Text(L("%@ · %@/%@ 已决定", session.scope.category.title, String(session.decidedCount), String(session.photoIDs.count)))
                            .font(.subheadline).monospacedDigit()
                            .foregroundStyle(KachaPalette.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "arrow.right")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(KachaPalette.accent)
                        .frame(width: 36, height: 36)
                        .background(Color.white.opacity(0.78), in: Circle())
                        .overlay(Circle().strokeBorder(Color.white, lineWidth: 1))
                        .accessibilityHidden(true)
                }
                KachaProgressBar(
                    value: Double(session.decidedCount),
                    total: Double(max(session.photoIDs.count, 1)),
                    tint: KachaPalette.accent,
                    height: 7
                )
                .accessibilityLabel(L("整理进度"))
            }
            .padding(18)
            .kachaCard(cornerRadius: 26, tint: KachaPalette.accentSoft, tintOpacity: 0.42)
            .contentShape(Rectangle())
        }.buttonStyle(KachaPressStyle()).accessibilityIdentifier("home.resume")
    }

    /// Bounded, local-only previews for the TRIQ-inspired immersive memory discovery card.
    private var previewPhotos: [PhotoItem] {
        var resources = Set<String>()
        let candidates = Array(store.photos.prefix(120).filter {
            !$0.isScreenshot && !$0.isVideo && !store.isProtected($0.id)
        }.filter { resources.insert($0.demoResource ?? $0.id).inserted }.prefix(24))
        let indices = [0, candidates.count / 2, candidates.count - 1]
        var seen = Set<String>()
        return indices.compactMap { index in
            guard candidates.indices.contains(index), seen.insert(candidates[index].id).inserted else { return nil }
            return candidates[index]
        }
    }

    /// TRIQ-inspired full-bleed photographic memory card with floating frosted glass info dock.
    @ViewBuilder private var memoryDiscoveryHero: some View {
        if let throwback = store.memoryThrowback, let hero = throwback.photos.first {
            immersiveMemoryCard(
                photo: hero,
                thumbnails: Array(throwback.photos.dropFirst().prefix(2)),
                badge: throwback.title,
                headline: throwback.subtitle,
                cta: L("翻看回忆"),
                id: "home.throwback"
            ) {
                triggerQuickMission(QuickMission(
                    id: "throwback", title: throwback.title, detail: throwback.subtitle,
                    symbol: "sparkles", tone: .warm, mode: .swipe,
                    scope: throwback.scope, preset: .custom
                ))
            }
        } else if let hero = previewPhotos.first {
            immersiveMemoryCard(
                photo: hero,
                thumbnails: Array(previewPhotos.dropFirst().prefix(2)),
                badge: L("随机盲盒"),
                headline: L("随机选一小轮，随时可以停下。"),
                cta: L("随机20张"),
                id: "home.discovery"
            ) {
                triggerQuickMission(QuickMission(
                    id: "discovery-shuffle", title: L("随机盲盒"), detail: L("随机20张"),
                    symbol: "sparkles", tone: .warm, mode: .swipe,
                    scope: PhotoScope(), preset: .randomTwenty
                ))
            }
        }
    }

    private func immersiveMemoryCard(
        photo: PhotoItem,
        thumbnails: [PhotoItem],
        badge: String,
        headline: String,
        cta: String,
        id: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            ZStack(alignment: .bottomLeading) {
                PhotoImage(photo: photo, thumbnailSize: 720)
                    .frame(maxWidth: .infinity)
                    .frame(height: 214)
                    .clipped()

                LinearGradient(
                    colors: [Color.black.opacity(0.05), Color.black.opacity(0.14), Color.black.opacity(0.32)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top) {
                        Label(badge, systemImage: "sparkles")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(KachaPalette.ink)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(.ultraThinMaterial, in: Capsule(style: .continuous))
                            .background(Color.white.opacity(0.42), in: Capsule(style: .continuous))
                            .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.85), lineWidth: 1))
                        Spacer()
                        if !thumbnails.isEmpty {
                            HStack(spacing: -10) {
                                ForEach(thumbnails) { thumb in
                                    PhotoImage(photo: thumb, thumbnailSize: 160)
                                        .frame(width: 36, height: 36)
                                        .clipShape(Circle())
                                        .overlay(Circle().strokeBorder(Color.white.opacity(0.95), lineWidth: 2))
                                        .shadow(color: .black.opacity(0.18), radius: 5, y: 2)
                                }
                            }
                            .accessibilityHidden(true)
                        }
                    }

                    Spacer(minLength: 0)

                    // TRIQ signature floating bright frosted glass bottom dock over imagery.
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(headline)
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(KachaPalette.ink)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Text(cta)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(KachaPalette.accent)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up.right")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(KachaPalette.primaryGradient, in: Circle())
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.55), lineWidth: 1))
                            .shadow(color: KachaPalette.accent.opacity(0.32), radius: 8, y: 3)
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .background(Color.white.opacity(0.52), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.90), lineWidth: 1.1)
                    }
                }
                .padding(14)
            }
            .frame(height: 214)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.92), lineWidth: 1.3)
            }
            .shadow(color: KachaPalette.shadow, radius: 20, x: 0, y: 10)
        }
        .buttonStyle(KachaPressStyle())
        .accessibilityIdentifier(id)
    }

    private var quickMissions: [QuickMission] {
        var list: [QuickMission] = [
            QuickMission(id: "shuffle", title: L("随机盲盒"), detail: L("随机20张"),
                         symbol: "die.face.5.fill", tone: .warm, mode: .swipe,
                         scope: PhotoScope(), preset: .randomTwenty),
            QuickMission(id: "month", title: L("清理本月"), detail: L("本月未整理"),
                         symbol: "calendar", tone: .indigo, mode: .swipe,
                         scope: PhotoScope(), preset: .thisMonth)
        ]
        let shots = store.screenshotCount
        if shots > 0 {
            list.append(QuickMission(id: "screenshots", title: L("速清截图"), detail: L("%@ 项", String(shots)),
                                     symbol: "viewfinder", tone: .danger, mode: .batch,
                                     scope: PhotoScope(category: .screenshots), preset: .custom))
        }
        let dups = store.duplicateGroupCount
        if dups > 0 {
            list.append(QuickMission(id: "duplicates", title: L("重复速清"), detail: L("%@ 组", String(dups)),
                                     symbol: "square.on.square.fill", tone: .accent, mode: .batch,
                                     scope: PhotoScope(category: .duplicates), preset: .custom))
        }
        let sims = store.similarGroupCount
        let similarDetail: String
        if sims > 0 {
            similarDetail = L("%@ 组", String(sims))
        } else if let status = store.groupAnalysisStatus {
            similarDetail = L(status)
        } else {
            similarDetail = L("暂无相似照片")
        }
        list.append(QuickMission(id: "similar", title: L("相似速清"), detail: similarDetail,
                                 symbol: "rectangle.stack.fill", tone: sims > 0 ? .warm : .neutral, mode: .batch,
                                 scope: PhotoScope(category: .similar), preset: .custom, enabled: sims > 0))
        return list
    }

    /// 2-column Frosted Glass Bento grid for effortless 1-tap cleanup rounds.
    private var bentoQuickMissionGrid: some View {
        VStack(alignment: .leading, spacing: 11) {
            KachaSectionTitle(title: L("2 分钟随手整理"))
                .padding(.leading, 4)
            let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(quickMissions) { mission in
                    Button {
                        triggerQuickMission(mission)
                    } label: {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                KachaIconBadge(symbol: mission.symbol, tone: mission.tone, size: 40)
                                    .saturation(mission.enabled ? 1 : 0)
                                    .opacity(mission.enabled ? 1 : 0.48)
                                Spacer(minLength: 0)
                                Image(systemName: "arrow.up.right")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(KachaPalette.secondary.opacity(mission.enabled ? 0.72 : 0.34))
                                    .frame(width: 26, height: 26)
                                    .background(Color.white.opacity(mission.enabled ? 0.62 : 0.38), in: Circle())
                                    .accessibilityHidden(true)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(mission.title)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(mission.enabled ? KachaPalette.ink : KachaPalette.secondary.opacity(0.68))
                                    .lineLimit(1)
                                Text(mission.detail)
                                    .font(.caption).monospacedDigit()
                                    .foregroundStyle(mission.enabled ? KachaPalette.secondary : KachaPalette.secondary.opacity(0.55))
                                    .lineLimit(1)
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .kachaCard(cornerRadius: 22)
                        .opacity(mission.enabled ? 1 : 0.72)
                    }
                    .buttonStyle(KachaPressStyle())
                    .disabled(!mission.enabled)
                    .accessibilityIdentifier("home.quick.\(mission.id)")
                }
            }
        }
    }

    @ViewBuilder
    private var monthlyPassportStrip: some View {
        let months = Array(store.quickMonthProgress.prefix(8))
        if !months.isEmpty {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    KachaSectionTitle(title: L("按月打卡")).padding(.leading, 4)
                    Spacer()
                    Button {
                        KachaHaptics.selection()
                        path.append(.history)
                    } label: {
                        Text(L("全部月份"))
                            .font(.caption.weight(.bold))
                            .foregroundStyle(KachaPalette.indigo)
                    }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(months) { month in
                            let done = month.total > 0 && month.unreviewed == 0
                            let fraction = Double(month.decided) / Double(max(1, month.total))
                            Button {
                                KachaHaptics.selection()
                                if let start = month.start, month.unreviewed > 0 {
                                    let monthScope = RoundPlanner.monthScope(PhotoScope(), now: start)
                                    let mission = QuickMission(
                                        id: "month-\(month.id)",
                                        title: month.title,
                                        detail: L("剩余 %@", String(month.unreviewed)),
                                        symbol: "calendar",
                                        tone: .indigo,
                                        mode: .swipe,
                                        scope: monthScope,
                                        preset: .randomTwenty
                                    )
                                    triggerQuickMission(mission)
                                } else {
                                    path.append(.history)
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 11) {
                                    HStack {
                                        ZStack {
                                            KachaProgressRing(
                                                fraction: fraction,
                                                tint: done ? KachaPalette.warm : KachaPalette.accent,
                                                secondaryTint: done ? KachaPalette.warm : KachaPalette.indigo,
                                                lineWidth: 3.5
                                            )
                                            .frame(width: 30, height: 30)
                                            if done {
                                                Image(systemName: "checkmark")
                                                    .font(.system(size: 11, weight: .bold))
                                                    .foregroundStyle(KachaPalette.warm)
                                            }
                                        }
                                        Spacer()
                                        Text(done ? L("已打卡") : L("剩余 %@", String(month.unreviewed)))
                                            .font(.caption2.weight(.bold)).monospacedDigit()
                                            .foregroundStyle(done ? KachaPalette.warm : KachaPalette.secondary)
                                    }
                                    Text(month.title)
                                        .font(.footnote.weight(.bold))
                                        .foregroundStyle(KachaPalette.ink)
                                        .lineLimit(1)
                                }
                                .padding(13)
                                .frame(width: 134, alignment: .leading)
                                .kachaCard(cornerRadius: 20)
                            }
                            .buttonStyle(KachaPressStyle())
                        }
                    }
                    .padding(.vertical, 6)
                }
                .contentMargins(.horizontal, 20, for: .scrollContent)
                .padding(.horizontal, -20)
            }
        }
    }

    private func triggerQuickMission(_ mission: QuickMission) {
        KachaHaptics.selection()
        if store.session != nil {
            pendingQuickMission = mission
        } else {
            launchQuickMission(mission)
        }
    }

    private func launchQuickMission(_ mission: QuickMission) {
        if store.startSession(mode: mission.mode, scope: mission.scope, preset: mission.preset) {
            path = [.workspace]
        }
    }

    /// Tinted translucent frosted glass Bento tile with specular glass border & floating icon pill.
    private func modeTile(_ mode: OrganizeMode, detail: String) -> some View {
        let enabled = hasPlayablePhotos
        let tintColor = mode == .swipe ? Color(red: 0.48, green: 0.90, blue: 0.76) : Color(red: 0.64, green: 0.67, blue: 0.98)
        let ink = enabled ? (mode == .swipe ? KachaPalette.featureMintInk : KachaPalette.featurePinkInk) : KachaPalette.secondary
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return Button {
            KachaHaptics.selection()
            path.append(.scope(mode))
        } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Image(systemName: mode == .swipe ? "rectangle.portrait.on.rectangle.portrait.angled.fill" : "square.grid.2x2.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(ink)
                        .frame(width: 42, height: 42)
                        .background(Color.white.opacity(0.68), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.92), lineWidth: 1)
                        )
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(ink)
                        .frame(width: 30, height: 30)
                        .background(Color.white.opacity(0.62), in: Circle())
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.9), lineWidth: 0.9))
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    Text(mode.title).font(.headline.weight(.bold))
                    Text(detail).font(.caption).opacity(0.84)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 138, alignment: .topLeading)
            .foregroundStyle(ink)
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(
                        LinearGradient(
                            colors: enabled
                                ? [Color.white.opacity(0.56), tintColor.opacity(0.36)]
                                : [Color.white.opacity(0.50), Color.white.opacity(0.35)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                }
            }
            .overlay {
                shape.strokeBorder(KachaPalette.glassBorderGradient, lineWidth: 1.25)
            }
            .shadow(color: enabled ? tintColor.opacity(0.24) : KachaPalette.shadow, radius: 18, x: 0, y: 8)
            .contentShape(shape)
        }
        .buttonStyle(KachaPressStyle())
        .disabled(!enabled)
        .accessibilityIdentifier("home.\(mode.rawValue)")
    }

    private var footerTrustSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: store.isOnline ? "checkmark.shield.fill" : "wifi.slash")
                    .font(.caption)
                    .foregroundStyle(KachaPalette.accent)
                    .accessibilityHidden(true)
                Text(store.source == .demo ? L("演示画面，不会改变你的系统相册。") : L("100% 本机处理 · 无账号 · 删除前由你复核"))
                    .font(.footnote).foregroundStyle(KachaPalette.secondary)
            }
            if !store.isOnline {
                Text(L("离线也能继续整理")).font(.caption.weight(.medium)).foregroundStyle(KachaPalette.secondary)
            }
            if store.source == .demo {
                Button { requestSource(.system) } label: {
                    Text(L("连接系统相册")).frame(maxWidth: .infinity)
                }.buttonStyle(KachaButtonStyle(emphasis: .primary)).accessibilityIdentifier("home.connect")
            }
        }.padding(.horizontal, 4).padding(.top, 2)
    }

    private var recoverySheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                Text(L("上次还有 %@ 项待复核。部分照片当时未看清，或处理尚未完成。请确认后再决定，不会自动删除。", String(describing: store.pendingReviews.count)))
                    .foregroundStyle(.secondary)
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 90))], spacing: 8) {
                        ForEach(store.pendingReviews) { record in
                            VStack {
                                if let photo = store.photo(record.photo.id) {
                                    PhotoImage(photo: photo).frame(height: 80).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                } else {
                                    Image(systemName: "photo").frame(maxWidth: .infinity, minHeight: 80)
                                        .accessibilityLabel(L("照片暂时无法加载，选择仍已保存"))
                                }
                                Text(record.reason.title).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Button(L("查看并处理")) {
                    openRecoveredReview = true
                    showRecovery = false
                }.buttonStyle(KachaButtonStyle(emphasis: .primary)).frame(maxWidth: .infinity)
                    .accessibilityIdentifier("recovery.review")
            }
            .padding()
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
        showRecovery = store.shouldShowRecovery(atEntry: atEntry)
    }

    private func requestSource(_ source: LibrarySource) {
        if store.session != nil { sourceConfirmation = source }
        else if source == .system { Task { await store.connectSystemLibrary() } }
        else { store.switchToDemo() }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }
}

/// File-Manager inspired bright frosted-glass analytics card: layered translucent blur,
/// gradient progress ring, multi-segment bar, and nested glass status capsule.
private struct HomeDashboard: View {
    @Environment(AppStore.self) private var store
    var onTapGroups: () -> Void

    var body: some View {
        let stats = store.overviewStats
        let laterCount = store.quickMonthProgress.reduce(0) { $0 + $1.later }
        let percentage = stats.fraction.formatted(.percent.precision(.fractionLength(0)).locale(AppLanguage.shared.locale))
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(L("整理概览"))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(KachaPalette.indigo)
                        .accessibilityAddTraits(.isHeader)
                    Text(L("已整理 %@ 张", stats.decidedCount.formatted(.number.locale(AppLanguage.shared.locale))))
                        .font(.title2.weight(.bold)).fontDesign(.rounded)
                        .foregroundStyle(KachaPalette.ink)
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                    if stats.estimatedFreedBytes > 0 {
                        Label(L("累计约释放 %@", PhotoStorageEstimator.formatted(stats.estimatedFreedBytes)), systemImage: "wind")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(KachaPalette.accent)
                    }
                }
                Spacer(minLength: 0)
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.68))
                    KachaProgressRing(fraction: stats.fraction, tint: KachaPalette.accentBright,
                                      secondaryTint: KachaPalette.indigo, lineWidth: 5.5)
                    Text(percentage).font(.footnote.weight(.bold)).fontDesign(.rounded).monospacedDigit()
                        .foregroundStyle(KachaPalette.ink)
                        .lineLimit(1).minimumScaleFactor(0.55).padding(7)
                }
                .frame(width: 64, height: 64)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L("整理进度"))
                .accessibilityValue(percentage)
            }

            KachaSegmentedProgressBar(
                decided: stats.decidedCount,
                later: laterCount,
                total: max(1, stats.totalPhotos)
            )

            VStack(spacing: 0) {
                HomeLibraryStatus()
                Divider().overlay(KachaPalette.rule)
                if store.usableGroupCount > 0 {
                    Button(action: onTapGroups) {
                        HomeGroupStatus(showsActionCue: true)
                    }
                    .buttonStyle(.plain)
                } else {
                    HomeGroupStatus(showsActionCue: false)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 3)
            .background(Color.white.opacity(0.58), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.90), lineWidth: 1)
            }
        }
        .padding(18)
        .foregroundStyle(KachaPalette.ink)
        .background {
            ZStack {
                shape.fill(.regularMaterial)
                shape.fill(KachaPalette.heroTintGradient)
            }
        }
        .overlay {
            shape.strokeBorder(KachaPalette.glassBorderGradient, lineWidth: 1.3)
        }
        .shadow(color: KachaPalette.shadow, radius: 22, x: 0, y: 10)
    }
}

private struct HomeDashboardRow<Status: View>: View {
    let title: String
    let symbol: String
    var iconTint: Color = KachaPalette.indigo
    @ViewBuilder var status: () -> Status
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Label {
                Text(title).foregroundStyle(KachaPalette.ink)
            } icon: {
                Image(systemName: symbol).foregroundStyle(iconTint)
            }
            .font(.footnote.weight(.semibold))
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) { status() }
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(KachaPalette.secondary)
        }
        .padding(.vertical, 9)
        .frame(minHeight: 40)
        .contentShape(Rectangle())
    }
}

private struct HomeLibraryStatus: View {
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
        HomeDashboardRow(title: store.source.title, symbol: "photo.on.rectangle.angled", iconTint: KachaPalette.indigo) {
            Text(status).accessibilityIdentifier("home.libraryStatus")
            ZStack {
                if showActivity && reading {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(KachaPalette.accent)
                        .accessibilityLabel(L("正在读取相册…"))
                        .accessibilityIdentifier("home.loading")
                }
            }.frame(width: 15, height: 15)
        }
        .task(id: reading) {
            guard reading else { showActivity = false; return }
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            showActivity = true
        }
    }
}

private struct HomeGroupStatus: View {
    @Environment(AppStore.self) private var store
    var showsActionCue = false

    private var fraction: Double? {
        guard store.analyzing, !store.analysisRestoringCache, store.analysisTotalCount > 0 else { return nil }
        return photoAnalysisProgressFraction(analyzedCount: store.analyzedCount,
            totalCount: store.analysisTotalCount, localCheckCount: store.analysisLocalCheckCount)
    }

    var body: some View {
        let complete = !store.analyzing && store.hasAnalyzed
        let fraction = self.fraction
        HomeDashboardRow(title: L("重复与相似分组"), symbol: "square.on.square", iconTint: KachaPalette.accent) {
            Text(status(fraction: fraction, complete: complete))
                .foregroundStyle(complete && store.usableGroupCount > 0 ? KachaPalette.accent : KachaPalette.secondary)
                .accessibilityIdentifier(complete && store.source == .system ? "home.analysisComplete" : "home.groupStatus")
            ZStack {
                if let fraction {
                    KachaProgressRing(fraction: fraction, tint: KachaPalette.accent,
                                      track: KachaPalette.rule, lineWidth: 2)
                } else if store.analyzing {
                    ProgressView().controlSize(.mini).tint(KachaPalette.accent)
                } else if showsActionCue {
                    Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(KachaPalette.accent)
                } else if complete {
                    Image(systemName: "checkmark").font(.caption2.weight(.bold)).foregroundStyle(KachaPalette.accent)
                }
            }
            .frame(width: 15, height: 15)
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
