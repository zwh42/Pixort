import Observation

/// Generic cancellation-safe worker for asynchronously derived view summaries.
/// Replaces duplicated preview state machines in ScopeView, LocationScopeView,
/// and SourceFiltersView while preserving interactive priority for user edits
/// and equality-deduped publishing to avoid unnecessary List invalidations.
@MainActor @Observable
final class AsyncDerivedState<Query: Equatable & Sendable, Output: Equatable & Sendable> {
    private(set) var query: Query?
    private(set) var output: Output?

    func output(matching query: Query) -> Output? {
        self.query == query ? output : nil
    }

    func update(query: Query, compute: @escaping @Sendable () -> Output?) async {
        // Background library revisions yield to UI work; direct user filter edits run interactively.
        let priority: TaskPriority = self.query == query ? .utility : .userInitiated
        let worker = Task.detached(priority: priority) { compute() }
        let result = await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
        guard !Task.isCancelled, let result else { return }
        if self.query != query { self.query = query }
        if output != result { output = result }
    }
}
