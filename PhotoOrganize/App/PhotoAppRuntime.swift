import Foundation

/// A single store is shared by UI and background launches. In particular, a
/// background launch must not depend on WindowGroup's .task ever being called.
@MainActor
final class PhotoAppRuntime {
    static let shared = PhotoAppRuntime()
    private var loading: Task<AppStore, Never>?

    func store() async -> AppStore {
        if let loading { return await loading.value }
        let task = Task { await Self.makeStore() }
        loading = task
        return await task.value
    }

    private static func makeStore() async -> AppStore {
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
}
