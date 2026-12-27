import Foundation

extension AppStore {
    func isProtected(_ id: String) -> Bool { protection.contains(id, source: source) }

    @discardableResult func protect(_ photo: PhotoItem) -> Bool {
        guard allowTaskMutation(), !isProtected(photo.id), self.photo(photo.id) != nil else { return false }
        let previousProtection = protection, previousSession = session, previousQueue = pendingQueue, previousHistory = history
        history.remove([photo.id], source: source)
        protection.protect(photo, source: source, session: &session, queue: &pendingQueue)
        guard save() else {
            protection = previousProtection; session = previousSession; pendingQueue = previousQueue; history = previousHistory
            return false
        }
        invalidateAnalysis()
        reconcileAnalysisAfterProtectionChange(photo.id)
        scheduleAutomaticAnalysis()
        pickAmbientFeaturedPhotoIfNeeded()
        notice = "已加入图甄保护，不会更改系统收藏"
        Task { await cleanPreviewCache() }
        return true
    }

    @discardableResult func unprotectFromCollection(_ id: String) -> Bool {
        guard allowTaskMutation(), isProtected(id) else { return false }
        let previous = protection
        protection.unprotect(id, source: source)
        guard save() else { protection = previous; return false }
        invalidateAnalysis()
        reconcileAnalysisAfterProtectionChange(id)
        scheduleAutomaticAnalysis()
        notice = "已解除保护，下次新建整理时可见"
        return true
    }
}
