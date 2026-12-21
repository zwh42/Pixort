import Foundation

/// Coalesce rapid PhotoKit callbacks before publishing observable state. The
/// final drain is awaited before saving, including on analysis cancellation.
final class PhotoAnalysisUIBuffer: @unchecked Sendable {
    struct Update: Sendable {
        var originals: [String: Bool] = [:]
        var cachedOriginals: [String: LocalOriginalRecord] = [:]
        var processed: Int?
        var restoredCount: Int?
        var hasLocalCheck = false
        var localCheck: Int?
        var hasDownload = false
        var download: Double?
        var partialGroups: [PhotoGroup]?
    }
    private let lock = NSLock()
    private var pending = Update()
    private var scheduled = false
    private let deliver: @MainActor @Sendable (Update) -> Void

    init(deliver: @escaping @MainActor @Sendable (Update) -> Void) { self.deliver = deliver }

    func update(_ mutation: (inout Update) -> Void) {
        lock.lock()
        mutation(&pending)
        let needsSchedule = !scheduled
        scheduled = true
        lock.unlock()
        if needsSchedule {
            Task(priority: .utility) {
                try? await Task.sleep(for: .milliseconds(350))
                await flush()
            }
        }
    }

    private func take() -> Update {
        lock.lock(); defer { lock.unlock() }
        let value = pending
        pending = Update()
        scheduled = false
        return value
    }

    @MainActor func flush() { deliver(take()) }
}
