import Foundation

extension AppStore {
    @discardableResult func commitDeletion(ids selectedIDs: Set<String>? = nil,
                                          onResolved: ((Bool) -> Void)? = nil) async -> Bool {
        func reject() -> Bool {
            onResolved?(false)
            return false
        }
        guard allowTaskMutation() else { return reject() }
        let targetSource = source
        guard let plan = DeletionPlan(source: source, selected: selectedIDs ?? swipeReviewIDs,
                                      queue: pendingQueue, protection: protection, undeletable: undeletableIDs,
                                      libraryCount: photoIndex.count, photo: photo) else {
            message = "没有可提交的已选照片。无法访问或不可删除的项目仍在待复核清单中。"
            return reject()
        }
        let ids = plan.ids
        // Persist the transaction boundary before invoking PhotoKit. A process
        // interruption becomes unknown, never a silently retried deletion.
        pendingQueue.setReason(.submitting, source: source, ids: ids, attempt: true)
        guard save() else {
            pendingQueue.setReason(.failed, source: source, ids: ids)
            return reject()
        }
        invalidateAnalysis()
        refreshGeneration = UUID()
        loading = false
        let confirmed: Bool
        if targetSource == .demo {
            if simulateFailure {
                simulateFailure = false
                message = "演示：处理暂未完成。你的选择已保存，下次可以继续。"
                session?.lastResult = "有 \(ids.count) 项待重试"
                pendingQueue.setReason(.failed, source: source, ids: ids)
                session?.lastDeletionSummary = nil
                reviewResult = .message("处理未完成，选择已保存")
                save()
                return reject()
            }
            removedDemoIDs.formUnion(ids)
            session?.lastResult = "已从演示图库移除 \(ids.count) 项"
            confirmed = true
        } else {
            deleting = true
            defer { deleting = false }
            do {
                try await library.delete(ids)
                session?.lastResult = "已提交删除 \(ids.count) 项。可在系统最近删除中查看。"
                let deletedIDs = Set(ids)
                photos.removeAll { deletedIDs.contains($0.id) }
                groups = groups.compactMap { original in
                    var group = original
                    group.memberIDs.removeAll { deletedIDs.contains($0) }
                    return group.memberIDs.count >= 2 ? group : nil
                }
                confirmed = true
            } catch {
                let cancelled = (error as? PhotoLibraryServiceError)?.isCancellation == true
                pendingQueue.setReason(cancelled ? .cancelled : .failed, source: targetSource, ids: ids)
                // Returning from Photos is the user's choice. The review list
                // reports it inline. Keep blocking alerts for actionable failures.
                let result = cancelled ? error.localizedDescription : "处理未完成，选择已保存"
                session?.lastResult = result
                session?.lastDeletionSummary = nil
                reviewResult = .message(result)
                if !cancelled { message = error.localizedDescription }
                confirmed = false
            }
        }
        if confirmed {
            plan.applyConfirmed(to: &session, queue: &pendingQueue, history: &history)
            if targetSource == .demo { loadDemo() }
            reviewResult = .deleted(plan.summary)
        }
        save(deferringIndex: true)
        // The system transaction is complete. Presentation can now overlap
        // index reconciliation, without keeping a large library on a spinner.
        onResolved?(confirmed)
        if targetSource == .system {
            // Reconcile changes deferred during confirmation, even if the initiating UI task was cancelled.
            await Task { await refresh() }.value
        } else {
            await cleanPreviewCache()
        }
        // The index just lost the deleted members. It is rebuildable, so it was
        // not serialized on the main actor while the presentation started; it is
        // persisted before the deletion is reported complete.
        if persistence.indexDirty { await saveAnalysisState() }
        return confirmed
    }
}
