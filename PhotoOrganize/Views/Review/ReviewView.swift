import SwiftUI

struct ReviewView: View {
    var global = false
    var onFinishSwipe: (() -> Void)? = nil
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    private enum Sheet: Identifiable {
        case information, detail(PhotoItem), revisit(PendingReview), related(PhotoGroup, String)

        var id: String {
            switch self {
            case .information: "information"
            case .related(_, let id): "related-" + id
            case .detail(let photo): "detail-\(photo.id)"
            case .revisit(let record): "revisit-\(record.id)"
            }
        }
    }
    @State private var sheet: Sheet?
    @State private var related = [String: PhotoGroup]()
    @State private var selected: Set<String> = []
    @State private var confirmationIDs: Set<String> = []
    @State private var confirming = false
    @State private var remainingAtConfirmation = 0
    @State private var initialized = false
    @State private var explicitSelections: Set<String> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var deletion = DeletionTransition()
    @State private var confirmationSource: LibrarySource?

    private var records: [PendingReview] {
        if global { return store.pendingReviews }
        let ids = store.swipeReviewIDs
        return store.pendingReviews.filter { ids.contains($0.photo.id) }
    }
    private func accessible(_ record: PendingReview) -> Bool {
        store.hasPhoto(record.photo.id) && !store.undeletableIDs.contains(record.photo.id)
            && !store.isProtected(record.photo.id)
    }
    private func eligibleIDs(in records: [PendingReview]) -> Set<String> {
        ReviewSelection.eligibleIDs(records, accessible: Set(records.lazy.filter(accessible).map { $0.photo.id }),
                                    undeletable: store.undeletableIDs)
    }

    private var showsDeletionSummary: Bool {
        if case .deleted = store.latestReviewResult { return true }
        return false
    }

    private func reviewList(_ records: [PendingReview], eligibleIDs: Set<String>) -> some View {
        let marked = records.filter { $0.intent == .delete }
        let deferred = records.filter { $0.intent == .later }
        let allSelected = !eligibleIDs.isEmpty && eligibleIDs.isSubset(of: selected)
        return List {
            Group {
                if let result = store.latestReviewResult {
                    Section {
                        resultRow(result)
                            .id("review.latestResult")
                    }
                }
                if global && !showsDeletionSummary && !marked.isEmpty {
                    Section {
                        Text(L("请重新勾选本次要删除的照片。"))
                            .font(.subheadline).foregroundStyle(KachaPalette.secondary)
                            .listRowInsets(EdgeInsets(top: 2, leading: 4, bottom: 2, trailing: 4))
                            .listRowBackground(Color.clear)
                    }
                }
                if !marked.isEmpty {
                    Section {
                        ForEach(marked) { record in markedRow(record) }
                    } header: {
                        HStack(spacing: 12) {
                            if !typeSize.isAccessibilitySize {
                                Text(L("待复核 %@ 项", String(marked.count)))
                                    .font(.footnote.weight(.semibold)).foregroundStyle(KachaPalette.secondary)
                            }
                            Spacer(minLength: 8)
                            Button(allSelected ? L("取消全选") : (typeSize.isAccessibilitySize ? L("全选") : L("全选待删"))) {
                                KachaHaptics.selection()
                                if allSelected { selected.removeAll() }
                                else {
                                    explicitSelections.formUnion(eligibleIDs)
                                    selected.formUnion(eligibleIDs)
                                }
                            }.font(.subheadline.weight(.semibold))
                                .foregroundStyle(KachaPalette.accent)
                                .frame(minHeight: 44)
                                .accessibilityValue(typeSize.isAccessibilitySize ? L("待复核 %@ 项", String(marked.count)) : "")
                                .accessibilityIdentifier("review.selectAll")
                                .disabled(eligibleIDs.isEmpty || store.deleting)
                        }.textCase(nil)
                    }
                }
                if !deferred.isEmpty {
                    Section {
                        ForEach(deferred) { record in
                            deferredRow(record)
                        }
                    } header: {
                        Text(L("稍后再看")).textCase(nil)
                    }
                }
                if records.isEmpty && !showsDeletionSummary {
                    Text(L("没有待复核照片")).foregroundStyle(KachaPalette.secondary)
                }
            }
            .listRowBackground(KachaPalette.glassRow)
            .listRowSeparatorTint(KachaPalette.rule)
        }
        .kachaList()
    }

    var body: some View {
        let records = self.records
        let eligible = eligibleIDs(in: records)
        let submittable = eligible.intersection(selected)
        let finishedReview = (showsDeletionSummary || onFinishSwipe != nil) && records.isEmpty
        let reviewing = deletion.phase == .review
        ZStack {
            if reviewing {
                reviewList(records, eligibleIDs: eligible)
                    .transition(.opacity)
            } else {
                DeletionTransitionView(transition: deletion)
                    .transition(.opacity)
            }
        }
        .navigationBarBackButtonHidden(!reviewing)
        .toolbar(reviewing ? .automatic : .hidden, for: .navigationBar)
        .navigationTitle(finishedReview ? L("整理结果") : (global ? L("待复核清单") : L("待删清单")))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { sheet = .information } label: { Image(systemName: "info.circle") }
                    .accessibilityLabel(L("删除说明")).accessibilityIdentifier("review.information")
            }
        }
        .safeAreaInset(edge: .bottom) {
            if reviewing && (finishedReview || records.contains { $0.intent == .delete }) {
                reviewActions(finishedReview: finishedReview, submittable: submittable, records: records)
            }
        }
        .onDisappear { deletion.discardPreview() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { deletion.discardPreview() }
        }
        .onChange(of: reduceMotion) { _, reduced in
            if reduced { deletion.discardPreview() }
        }
        .alert(L("确认处理已选的 %@ 项？", String(confirmationIDs.count)), isPresented: $confirming) {
            Button(store.source == .demo ? L("确认处理") : L("继续系统删除"), role: .destructive) {
                submit()
            }
            Button(L("取消"), role: .cancel) {
                confirmationIDs.removeAll()
                deletion.discardPreview()
            }
        } message: {
            Text(confirmationMessage)
        }
        .sheet(item: $sheet) { destination in
            switch destination {
            case .information: ReviewInformationView()
            case .related(let group, let id):
                ReviewComparison(group: group, current: id, selected: selected)
            case .detail(let photo): PhotoDetailView(photo: photo, protectedPreview: true)
            case .revisit(let record): DeferredSwipeView(record: record)
            }
        }
        .task(id: store.scopeRevision) {
            let ids = Set(records.filter { $0.intent == .delete }.map { $0.photo.id })
            let result = await store.reviewGroups(for: ids)
            if !Task.isCancelled { related = result }
        }
        .task {
            guard !initialized else { return }
            initialized = true
            if !reduceMotion, !records.isEmpty { _ = SandPipeline.shared }
            store.markRecoveryReviewed()
            // Home and the library observer keep assets current; entering review must not rescan the library.
            // Recovered/global choices always need a fresh explicit selection.
            if !global {
                selected = Set(records.filter {
                    accessible($0) && $0.intent == .delete && [.marked, .offline].contains($0.reason)
                }.map { $0.photo.id })
            }
        }
        .onChange(of: records) { _, value in
            selected.formIntersection(value.filter {
                accessible($0) && $0.intent == .delete
                && (explicitSelections.contains($0.photo.id) || ![.needsPreview, .needsMedia].contains($0.reason))
            }.map { $0.photo.id })
        }
        .disabled(store.deleting)
    }

    private var confirmationMessage: String {
        let demo = confirmationSource == .demo
        let explanation = demo ? L("仅处理演示样例，不会改变系统相册。") : L("只有本次勾选的照片会提交系统确认。未选中及不可处理项目继续保留。")
        guard remainingAtConfirmation > 0 else { return explanation }
        let remaining = L("待删清单中另有 %@ 项，本次不处理。", String(remainingAtConfirmation))
        return remaining + "\n" + (demo ? explanation : L("系统会再次确认。开启 iCloud 照片后，删除会同步到其他设备。"))
    }

    private func submit() {
        let ids = confirmationIDs
        let source = confirmationSource
        guard !ids.isEmpty, deletion.begin() else { return }
        // Never wait for the animation to prepare or use its sample as the deletion scope.
        Task { @MainActor in
            guard source == store.source, ids.isSubset(of: selected),
                  ids.isSubset(of: eligibleIDs(in: self.records)) else {
                deletion.resolve(success: false)
                return
            }
            await store.commitDeletion(ids: ids) { success in
                deletion.resolve(success: success)
                if success, deletion.phase == .review { KachaHaptics.success() }
            }
        }
    }

    private func reviewActions(finishedReview: Bool, submittable: Set<String>, records: [PendingReview]) -> some View {
        Group {
            if finishedReview {
                Button {
                    if let onFinishSwipe { onFinishSwipe() } else { dismiss() }
                } label: {
                    Text(L("完成")).frame(maxWidth: .infinity, minHeight: 24)
                }
                .buttonStyle(KachaButtonStyle(emphasis: .primary))
                .padding(.horizontal, 20)
                .accessibilityIdentifier("review.done")
            } else {
                VStack(spacing: 10) {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(typeSize.isAccessibilitySize ? L("已选 %@", String(submittable.count)) : L("已选 %@ 项", String(submittable.count)))
                                .font(.subheadline.weight(.semibold)).monospacedDigit()
                                .foregroundStyle(KachaPalette.ink)
                                .accessibilityIdentifier("review.selectionCount")
                            if !typeSize.isAccessibilitySize, !submittable.isEmpty {
                                let bytes = store.estimatedBytes(for: submittable)
                                Text(L("预计腾出 %@", PhotoStorageEstimator.formatted(bytes))).font(.caption)
                            }
                        }
                        .foregroundStyle(KachaPalette.secondary)
                        Spacer(minLength: 0)
                        Button {
                            KachaHaptics.selection()
                            if store.resolveReviews(submittable, decision: .keep) { selected.removeAll() }
                        } label: {
                            if typeSize.isAccessibilitySize {
                                Image(systemName: "arrow.uturn.backward")
                                    .frame(width: 52, height: 52).accessibilityLabel(L("保留所选"))
                            } else { Text(L("保留所选")).frame(minHeight: 44) }
                        }.font(.subheadline.weight(.semibold))
                            .accessibilityIdentifier("review.keepSelected")
                            .disabled(submittable.isEmpty || store.deleting)
                    }.padding(.horizontal, 20)
                    Button {
                        KachaHaptics.delete()
                        confirmationIDs = submittable
                        remainingAtConfirmation = ReviewSelection.remainingCount(records, submitting: submittable)
                        confirmationSource = store.source
                        confirming = true
                        if !reduceMotion {
                            let sample = DeletionMosaic.sample(records: records, selected: submittable)
                            deletion.prepare(photos: sample, store: store)
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if store.deleting { ProgressView().tint(.white) }
                            Text(typeSize.isAccessibilitySize
                                 ? (store.source == .demo ? L("处理 %@", String(submittable.count)) : L("删除 %@", String(submittable.count)))
                                 : (store.source == .demo ? L("处理 %@ 项演示样例", String(submittable.count)) : L("删除已选 %@ 项", String(submittable.count))))
                        }.frame(maxWidth: .infinity, minHeight: 24)
                    }.buttonStyle(KachaButtonStyle(emphasis: .destructive))
                        .disabled(submittable.isEmpty || store.deleting)
                        .accessibilityIdentifier("review.commit")
                        .accessibilityLabel(store.source == .demo ? L("处理 %@ 项演示样例", String(submittable.count)) : L("删除已选 %@ 项", String(submittable.count)))
                        .padding(.horizontal, 20)
                    if !typeSize.isAccessibilitySize {
                        Text(store.source == .demo ? L("仅处理演示样例，不会改变系统相册。") : L("系统会再次确认。开启 iCloud 照片后，删除会同步到其他设备。"))
                            .font(.caption).foregroundStyle(KachaPalette.secondary)
                            .multilineTextAlignment(.center).padding(.horizontal, 20)
                    }
                }
            }
        }
        .padding(.top, 10).padding(.bottom, 12)
        .kachaDock()
    }

    @ViewBuilder private func resultRow(_ result: AppStore.ReviewResult) -> some View {
        switch result {
        case .deleted(let summary):
            DeletionSummaryView(summary: summary, isDemo: store.source == .demo)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                .listRowBackground(Color.clear)
        case .message(let message):
            HStack(spacing: 12) {
                KachaIconBadge(symbol: "info.circle", tone: .neutral, size: 34)
                    .accessibilityHidden(true)
                Text(LT(message)).font(.subheadline.weight(.semibold)).accessibilityIdentifier("review.result")
            }.padding(.vertical, 4)
        }
    }

    @ViewBuilder private func preview(_ record: PendingReview) -> some View {
        if let photo = store.photo(record.photo.id) {
            Button { sheet = .detail(photo) } label: {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                    : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    PhotoImage(photo: photo, thumbnailSize: 264)
                        .frame(width: 84, height: 84)
                        .clipShape(.rect(cornerRadius: 12))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        if let date = photo.createdAt {
                            let style = Date.FormatStyle(date: typeSize.isAccessibilitySize ? .numeric : .abbreviated,
                                                         time: .omitted).locale(AppLanguage.shared.locale)
                            Text(date.formatted(style))
                                .font(.subheadline.weight(.semibold)).foregroundStyle(KachaPalette.ink)
                                .lineLimit(1).minimumScaleFactor(0.75)
                            Text(date.formatted(.dateTime.hour().minute().second().locale(AppLanguage.shared.locale)))
                                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                        } else {
                            Text(photo.subtitle).font(.subheadline.weight(.semibold)).foregroundStyle(KachaPalette.ink)
                        }
                        if let place = photo.place?.names.last?.title { Text(place) }
                        if record.reason != .marked {
                            Text(record.reason.title)
                                .foregroundStyle(record.intent == .later ? KachaPalette.secondary : KachaPalette.danger)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .font(.footnote).foregroundStyle(KachaPalette.secondary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("review.preview.\(record.photo.id)")
                .accessibilityHint(L("查看详情"))
        } else {
            Image(systemName: "photo.badge.exclamationmark")
                .frame(width: 84, height: 84).foregroundStyle(KachaPalette.secondary)
                .background(KachaPalette.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            Text(L("当前无法访问，未认定已删除")).font(.footnote)
                .foregroundStyle(KachaPalette.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func deferredRow(_ record: PendingReview) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            preview(record)
            if store.hasPhoto(record.photo.id) {
                Button {
                    KachaHaptics.selection()
                    sheet = .revisit(record)
                } label: {
                    Text(L("重新查看")).frame(minHeight: 44)
                }
                .disabled(store.isProtected(record.photo.id) || record.reason == .submitting)
                .accessibilityIdentifier("review.revisit.\(record.photo.id)")
            } else {
                Button(L("移出稍后清单")) {
                    store.cancelUnavailableDeferral(record)
                }
                .frame(minHeight: 44)
                .disabled(record.reason == .submitting)
                .accessibilityIdentifier("review.cancelLater.\(record.photo.id)")
            }
        }
        .buttonStyle(.borderless)
        .font(.subheadline.weight(.medium))
        .padding(.vertical, 4)
    }

    private func markedRow(_ record: PendingReview) -> some View {
        let isSelected = selected.contains(record.photo.id)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: typeSize.isAccessibilitySize ? .top : .center, spacing: 12) {
                preview(record)
                if !accessible(record) && record.reason != .submitting {
                    Button(L("移出清单")) {
                        store.resolveReview(record.photo.id, decision: .keep)
                    }
                    .buttonStyle(.borderless).frame(minHeight: 44)
                    .accessibilityIdentifier("review.keep.\(record.photo.id)")
                } else {
                    selectionButton(record, isSelected: isSelected)
                }
            }
            if let group = related[record.photo.id], accessible(record) {
                let kept = group.memberIDs.filter { store.history.record($0, source: store.source)?.status == .keep }.count
                let all = group.memberIDs.allSatisfy(selected.contains)
                let title = all ? L("整组已选待删，查看同组") : kept > 0 ? L("查看同组保留的 %@ 张", String(kept)) : L("查看同组照片")
                Button { sheet = .related(group, record.photo.id) } label: {
                    HStack(spacing: 8) {
                        if !typeSize.isAccessibilitySize {
                            Image(systemName: all ? "exclamationmark.triangle" : "square.on.square")
                                .accessibilityHidden(true)
                        }
                        Text(title).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.footnote.weight(.medium))
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                    .foregroundStyle(all ? KachaPalette.danger : KachaPalette.accent)
                }.buttonStyle(.borderless).accessibilityIdentifier("review.related.\(record.photo.id)")
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(L("移出清单")) { KachaHaptics.selection(); store.resolveReview(record.photo.id, decision: .keep) }
                .tint(KachaPalette.actionFill).accessibilityIdentifier("review.keep.\(record.photo.id)")
        }
        .contextMenu {
            Button(L("移出清单"), systemImage: "arrow.uturn.backward") {
                KachaHaptics.selection()
                store.resolveReview(record.photo.id, decision: .keep)
            }
        }
        .accessibilityAction(named: L("移出清单")) { store.resolveReview(record.photo.id, decision: .keep) }
    }

    private func selectionButton(_ record: PendingReview, isSelected: Bool) -> some View {
        Button {
            KachaHaptics.selection()
            if isSelected { selected.remove(record.photo.id) }
            else {
                explicitSelections.insert(record.photo.id)
                selected.insert(record.photo.id)
            }
        } label: {
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .font(.title2.weight(.regular))
                .symbolRenderingMode(.palette)
                .foregroundStyle(isSelected ? Color.white : KachaPalette.secondary, KachaPalette.dangerFill)
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.borderless)
            .accessibilityLabel(isSelected ? L("已选删除") : L("选中删除"))
            .accessibilityValue(record.photo.subtitle)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .disabled(!accessible(record) || record.reason == .submitting || store.deleting)
            .accessibilityIdentifier("review.select.\(record.photo.id)")
    }
}
