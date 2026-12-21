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

func advancedButton(_ action: @escaping () -> Void) -> some View {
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
