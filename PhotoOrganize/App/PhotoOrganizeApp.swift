import SwiftUI

enum AppAppearance: String, CaseIterable {
    case system, light, dark

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
    var title: String {
        switch self {
        case .system: L("跟随系统")
        case .light: L("浅色")
        case .dark: L("深色")
        }
    }
}

@main
@MainActor
struct PhotoOrganizeApp: App {
    @Environment(\.scenePhase) private var scenePhase

    init() { BackgroundAnalysisScheduler.shared.register() }

    @State private var store: AppStore?
    @State private var support = SupportInformation()

    static func makeStore() async -> AppStore {
        #if DEBUG
        if ProcessInfo.processInfo.environment["PIXORT_DEMO_FIXTURES"] == "1",
           ProcessInfo.processInfo.arguments.contains("--analysis-cellular-ui-fixture") {
            // Dedicated UI fixture: no iCloud transfer; never shares normal saved results.
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("analysis-cellular-ui-state.json")
            let store = AppStore(snapshotURL: url, startServices: false, analyzer: CellularAnalysisUIFixture())
            store.updateConnectivity(.cellular)
            return store
        }
        if ProcessInfo.processInfo.environment["PIXORT_PERFORMANCE_VALIDATION"] == "1" {
            let filename = ProcessInfo.processInfo.environment["PIXORT_VALIDATION_STATE"] ?? "performance-ui-state.json"
            let url = FileManager.default.temporaryDirectory.appendingPathComponent((filename as NSString).lastPathComponent)
            let store = AppStore(snapshotURL: url)
            if ProcessInfo.processInfo.environment["PIXORT_DISABLE_ANALYSIS_FOR_VALIDATION"] == "1" {
                store.setAutomaticAnalysisEnabled(false)
            }
            return store
        }
        #endif
        return await AppStore.restoredForLaunch()
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let store {
                    HomeView()
                        .environment(store)
                        .environment(support)
                        .environment(\.locale, AppLanguage.shared.locale)
                        .preferredColorScheme(.light)
                        .tint(KachaPalette.accent)
                        .overlay(alignment: .top) {
                            if let notice = store.notice {
                                HStack(spacing: 8) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(KachaPalette.onAccent)
                                        .accessibilityHidden(true)
                                    Text(L(notice))
                                        .font(.footnote.weight(.medium))
                                        .foregroundStyle(KachaPalette.onAccent)
                                }
                                .padding(.horizontal, 16).padding(.vertical, 10)
                                .background(KachaPalette.accent, in: Capsule(style: .continuous))
                                .shadow(color: KachaPalette.shadow, radius: 14, x: 0, y: 6)
                                .padding(.top, 8).padding(.horizontal)
                                .allowsHitTesting(false)
                                .transition(.move(edge: .top).combined(with: .opacity))
                                .accessibilityIdentifier("protection.notice")
                            }
                        }
                        .animation(.spring(duration: 0.35, bounce: 0.2), value: store.notice)
                        .task(id: store.notice) {
                            guard store.notice != nil else { return }
                            do { try await Task.sleep(for: .seconds(2.5)) } catch { return }
                            store.notice = nil
                        }
                        .task { await support.refresh() }
                        .modifier(PhotoAnalysisAlertPresenter(store: store, isEnabled: !store.showingSettings))
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .task { if store == nil { store = await PhotoAppRuntime.shared.store() } }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background {
                    store?.applicationDidEnterBackground()
                    if store?.automaticAnalysisEnabled == true { BackgroundAnalysisScheduler.shared.schedule() }
                } else if phase == .active {
                    store?.applicationDidBecomeActive()
                }
            }
            .onChange(of: store?.automaticAnalysisEnabled) { _, enabled in
                if enabled == true { BackgroundAnalysisScheduler.shared.schedule() }
                else if enabled == false { BackgroundAnalysisScheduler.shared.cancel() }
            }
        }
    }
}
