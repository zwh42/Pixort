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
    @AppStorage("kacha.appearance") private var appearanceRaw = AppAppearance.system.rawValue

    init() {
        BackgroundAnalysisScheduler.shared.register()
        // The bundled China place database is several megabytes of JSON. Parse
        // it before a location screen is the first to ask for it on the main actor.
        Task.detached(priority: .utility) { _ = OfflinePlaceLookup.shared }
    }

    @State private var store: AppStore?
    @State private var support = SupportInformation()

    private var appearance: AppAppearance {
        AppAppearance(rawValue: appearanceRaw) ?? .system
    }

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
                        .preferredColorScheme(appearance.colorScheme)
                        .tint(KachaPalette.accent)
                        .overlay(alignment: .bottom) {
                            LibraryNotice(notice: store.notice)
                                .padding(.bottom, 108)
                                .allowsHitTesting(false)
                        }
                        // Keyed on the assignment, not the text: the same message shown
                        // again still gets its full time on screen.
                        .task(id: store.noticeRevision) {
                            guard store.notice != nil else { return }
                            do { try await Task.sleep(for: .seconds(2.5)) } catch { return }
                            store.notice = nil
                        }
                        .task { await support.refresh() }
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(KachaAmbientBackdrop())
                        .preferredColorScheme(appearance.colorScheme)
                }
            }
            .task { if store == nil { store = await PhotoAppRuntime.shared.store() } }
            .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)) { _ in
                store?.energyDidChange()
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
                store?.energyDidChange()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                store?.refreshLibraryDay()
            }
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

/// Keep feedback clear of the photo date and scope animation to the notice.
private struct LibraryNotice: View {
    let notice: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let notice {
                Text(L(notice))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(KachaPalette.onAccent)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .kachaControl(in: RoundedRectangle(cornerRadius: 20), tint: KachaPalette.actionFill, interactive: false)
                    .padding(.horizontal)
                    .transition(.opacity)
                    .accessibilityIdentifier("protection.notice")
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: notice)
    }
}
