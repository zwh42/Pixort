import SwiftUI
import Photos

enum AppRoute: Hashable { case tools, finishReview, pendingReview, protectedPhotos, history }

struct HomeView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var path: [AppRoute] = []
    @State private var swipeFinished = false
    @State private var deferredRecovery = false
    @State private var showRecovery = false
    @State private var openRecoveredReview = false

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let access = entryAccess {
                    WelcomeView(access: access) {
                        if access == .new {
                            Task {
                                await store.start(requestingAccess: true)
                                offerRecovery(atEntry: true)
                            }
                        } else { openSettings() }
                    } tools: { path.append(.tools) }
                } else {
                    SwipeLandingView(isVisible: path.isEmpty, finished: $swipeFinished,
                                     openTools: { path.append(.tools) }, navigate: { path.append($0) }, finish: finishSelection)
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
            if newPath.last == .pendingReview { deferredRecovery = false }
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

    private var entryAccess: WelcomeView.Access? {
        guard store.source == .system else { return nil }
        switch store.permission {
        case .notDetermined: return .new
        case .denied: return .denied
        case .restricted: return .restricted
        default: return store.hasLoadedSystemLibrary && store.photos.isEmpty ? .empty : nil
        }
    }

    private var recoverySheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L("待复核 %@ 项", String(store.pendingReviews.count)))
                            .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        Text(L("打开清单不会删除照片。你可以重新勾选，也可以移出待删。"))
                            .font(.subheadline).foregroundStyle(KachaPalette.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if store.pendingReviews.count <= 2 || typeSize.isAccessibilitySize {
                        LazyVStack(spacing: 10) {
                            ForEach(store.pendingReviews) { record in
                                let layout = typeSize.isAccessibilitySize
                                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                                    : AnyLayout(HStackLayout(spacing: 14))
                                layout {
                                    recoveryPreview(record).frame(width: 80)
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(record.reason.title)
                                            .font(.subheadline.weight(.medium))
                                        if let date = record.photo.createdAt {
                                            Text(LDate(date, time: true))
                                                .font(.footnote).foregroundStyle(KachaPalette.secondary)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .padding(10).kachaCard()
                                .accessibilityElement(children: .combine)
                            }
                        }
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 10)], spacing: 14) {
                            ForEach(store.pendingReviews) { record in
                                VStack(spacing: 6) {
                                    recoveryPreview(record)
                                    Text(record.reason.title).font(.caption)
                                        .foregroundStyle(KachaPalette.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }.accessibilityElement(children: .combine)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20).padding(.vertical, 14)
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    openRecoveredReview = true
                    showRecovery = false
                } label: {
                    Text(L("查看清单")).frame(maxWidth: .infinity)
                }
                .buttonStyle(KachaButtonStyle(emphasis: .primary))
                .padding(.horizontal, 20).padding(.vertical, 10).kachaDock()
                .accessibilityIdentifier("recovery.review")
            }
            .background(KachaAmbientBackdrop())
            .navigationTitle(L("继续上次整理")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("稍后")) { showRecovery = false }.accessibilityIdentifier("recovery.later")
                }
            }
        }
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
    }

    @ViewBuilder private func recoveryPreview(_ record: PendingReview) -> some View {
        if let photo = store.photo(record.photo.id) {
            PhotoImage(photo: photo, thumbnailSize: 280)
                .frame(height: 80).clipShape(.rect(cornerRadius: 11))
        } else {
            Image(systemName: "photo")
                .frame(maxWidth: .infinity, minHeight: 80)
                .background(KachaPalette.surface, in: .rect(cornerRadius: 11))
                .accessibilityLabel(L("照片暂时无法加载，选择仍已保存"))
        }
    }

    private func offerRecovery(atEntry: Bool) {
        guard entryAccess == nil, !showRecovery, !store.loading, !store.deleting else { return }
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
        Label(L("筛选与工具"), systemImage: "slider.horizontal.3")
            .labelStyle(.iconOnly)
            .font(.system(size: 18, weight: .medium))
            .frame(width: 44, height: 44)
            .contentShape(Circle())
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
