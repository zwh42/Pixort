import BackgroundTasks
import OSLog
import Photos
import UIKit

@MainActor
final class BackgroundAnalysisScheduler {
    static let shared = BackgroundAnalysisScheduler()
    static let identifier = "com.photoorganize.prototype.photo-analysis"
    private var registered = false
    private let logger = Logger(subsystem: "com.photoorganize.prototype", category: "BackgroundAnalysis")

    func register(run: @escaping @MainActor @Sendable () async -> Bool) {
        guard !registered else { return }
        registered = true
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.identifier, using: .main) { task in
            let execution = BackgroundAnalysisExecution { success in task.setTaskCompleted(success: success) }
            task.expirationHandler = { execution.expire() }
            let worker = Task { @MainActor in
                // Requests are one-shot. Keep an opportunity for future library changes.
                self.schedule()
                guard !Task.isCancelled else { execution.finish(success: false); return }
                let success = await run()
                execution.finish(success: success)
            }
            execution.install(worker)
        }
    }

    func schedule() {
        let authorization = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard UIApplication.shared.backgroundRefreshStatus == .available,
              authorization == .authorized || authorization == .limited else { return }
        let request = BGProcessingTaskRequest(identifier: Self.identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        request.requiresNetworkConnectivity = false
        request.requiresExternalPower = true
        BGTaskScheduler.shared.submitTaskRequest(request) { [logger] error in
            if let error { logger.debug("Unable to schedule photo analysis: \(error.localizedDescription, privacy: .public)") }
        }
    }

    func cancel() { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.identifier) }
}

/// Expiration may race installation or completion. Cancel promptly and report to
/// iOS exactly once, without waiting for a PhotoKit callback or UI restoration.
final class BackgroundAnalysisExecution: @unchecked Sendable {
    private let lock = NSLock()
    private var worker: Task<Void, Never>?
    private var completed = false
    private let completion: @Sendable (Bool) -> Void

    init(completion: @escaping @Sendable (Bool) -> Void) { self.completion = completion }

    func install(_ worker: Task<Void, Never>) {
        lock.lock()
        let stopped = completed
        if !stopped { self.worker = worker }
        lock.unlock()
        if stopped { worker.cancel() }
    }

    func expire() { finish(success: false) }

    func finish(success: Bool) {
        lock.lock()
        guard !completed else { lock.unlock(); return }
        completed = true
        let worker = self.worker
        self.worker = nil
        lock.unlock()
        if !success { worker?.cancel() }
        completion(success)
    }
}
