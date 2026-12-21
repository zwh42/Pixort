import SwiftUI

/// A deferred photo may belong to another pool. Revisit just that record
/// without replacing the active queue or preselecting it for deletion.
struct DeferredSwipeView: View {
    let record: PendingReview
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var decision: PhotoDecision?
    @State private var detail: PhotoItem?

    private var photo: PhotoItem? {
        let id = record.photo.id
        guard store.source == record.source, !store.isProtected(id),
              let current = store.pendingQueue.record(source: record.source, id: id),
              current.createdAt == record.createdAt, current.intent == .later, current.reason != .submitting else { return nil }
        return store.photo(id)
    }

    private var canDelete: Bool { !store.undeletableIDs.contains(record.photo.id) }

    var body: some View {
        NavigationStack {
            Group {
                if let photo {
                    VStack(spacing: 14) {
                        SwipePhotoCard(
                            photo: photo, next: nil, decision: decision, reduceMotion: reduceMotion,
                            choose: choose, detail: { detail = photo }, commit: commit
                        ) { item in
                            PhotoImage(photo: item, fit: true, tracksViewing: detail == nil)
                        }
                        .padding(6).kachaCard(cornerRadius: 30)
                        Text(canDelete ? L("左滑待删，右滑保留，轻点查看详情") : L("系统暂不允许删除"))
                            .font(.footnote).foregroundStyle(KachaPalette.secondary)
                            .multilineTextAlignment(.center)
                        SwipeActionBar(isHome: false, pendingCount: 0, choose: { _ = choose($0) },
                                       finish: { dismiss() }, canDelete: canDelete)
                            .disabled(decision != nil)
                    }
                    .padding(14)
                } else {
                    ContentUnavailableView(L("照片当前无法访问"), systemImage: "photo.badge.exclamationmark")
                }
            }
            .background(KachaAmbientBackdrop(overridePhoto: photo))
            .navigationTitle(L("重新查看")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("取消")) { dismiss() }.disabled(decision != nil && photo != nil)
                        .accessibilityIdentifier("review.revisit.cancel")
                }
            }
        }
        .onChange(of: photo?.id) { _, _ in decision = nil }
        .interactiveDismissDisabled(decision != nil && photo != nil)
        .sheet(item: $detail) { PhotoDetailView(photo: $0, protectedPreview: true) }
    }

    private func choose(_ choice: PhotoDecision) -> Bool {
        guard decision == nil, detail == nil, !store.deleting, photo != nil,
              choice == .keep || (choice == .delete && canDelete) else { return false }
        if choice == .keep { KachaHaptics.keep() } else { KachaHaptics.delete() }
        decision = choice
        return true
    }

    private func commit(_ choice: PhotoDecision) {
        guard decision == choice, let photo, choice == .keep || canDelete,
              store.resolveReview(photo.id, decision: choice) else {
            decision = nil
            return
        }
        dismiss()
    }
}
