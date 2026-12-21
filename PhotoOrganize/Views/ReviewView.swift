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
                if !showsDeletionSummary && !marked.isEmpty {
                    Section {
                        Text(global ? L("请重新勾选本次要删除的照片。") : L("还没有删除。选好后，再一起确认。"))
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
                            Text(typeSize.isAccessibilitySize ? L("%@ 项", String(marked.count)) : L("待复核 %@ 项", String(marked.count)))
                                .font(.footnote.weight(.semibold)).foregroundStyle(KachaPalette.secondary)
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
                    } footer: {
                        Text(L("点「重新查看」，再左右滑动决定去留。"))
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
        .navigationBarTitleDisplayMode(finishedReview ? .inline : .large)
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
                                .font(.subheadline.weight(.medium)).monospacedDigit()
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
                        Text(store.source == .demo ? L("仅处理演示样例，不会改变系统相册。") : L("删除会同步到 iCloud，系统将再次确认。"))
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
                HStack(spacing: 12) {
                    PhotoImage(photo: photo, thumbnailSize: 160)
                        .frame(width: 66, height: 72)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(KachaPalette.hairline, lineWidth: 0.5)
                        }
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(photo.createdAt.map { LDate($0) } ?? photo.subtitle).font(.subheadline.weight(.semibold))
                            .foregroundStyle(KachaPalette.ink)
                        if let place = photo.place?.names.last?.title {
                            Text(place).font(.caption).foregroundStyle(KachaPalette.secondary)
                        }
                        Text(record.reason.title)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(record.intent == .later ? KachaPalette.secondary : KachaPalette.danger)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(record.intent == .later ? KachaPalette.surface : KachaPalette.dangerSoft,
                                        in: Capsule(style: .continuous))
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("review.preview.\(record.photo.id)")
                .accessibilityHint(L("查看详情"))
        } else {
            Image(systemName: "photo.badge.exclamationmark")
                .frame(width: 66, height: 72).foregroundStyle(KachaPalette.secondary)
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
            HStack(alignment: .center, spacing: 12) {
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
                Button { sheet = .related(group, record.photo.id) } label: {
                    Label(all ? L("整组已选待删，查看同组") : kept > 0 ? L("查看同组保留的 %@ 张", String(kept)) : L("查看同组照片"),
                          systemImage: all ? "exclamationmark.triangle" : "square.on.square")
                        .font(.footnote.weight(.medium)).frame(minHeight: 36)
                        .foregroundStyle(all ? KachaPalette.danger : KachaPalette.accent)
                }.buttonStyle(.borderless).accessibilityIdentifier("review.related.\(record.photo.id)")
            }
        }.padding(.vertical, 4)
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
                .foregroundStyle(isSelected ? KachaPalette.dangerFill : KachaPalette.secondary.opacity(0.65))
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.borderless)
            .accessibilityLabel(isSelected ? L("已选删除") : L("选中删除"))
            .accessibilityValue(record.photo.subtitle)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .disabled(!accessible(record) || record.reason == .submitting || store.deleting)
            .accessibilityIdentifier("review.select.\(record.photo.id)")
    }
}

/// A deferred photo may belong to another pool. Revisit just that record
/// without replacing the active queue or preselecting it for deletion.
private struct DeferredSwipeView: View {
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

private struct DeletionSummaryView: View {
    let summary: DeletionSummary
    let isDemo: Bool
    private var mediaCount: String {
        let style = IntegerFormatStyle<Int>.number.locale(AppLanguage.shared.locale)
        let photos = L("%@ 张照片", summary.photoCount.formatted(style))
        guard summary.videoCount > 0 else { return photos }
        let videos = L("%@ 段视频", summary.videoCount.formatted(style))
        return summary.photoCount > 0 ? "\(photos) · \(videos)" : videos
    }

    private var libraryPercentage: String {
        let style = FloatingPointFormatStyle<Double>.Percent.percent
            .precision(.fractionLength(0...1)).locale(AppLanguage.shared.locale)
        let fraction = summary.libraryFraction
        if fraction > 0 && fraction < 0.001 { return L("小于 %@", 0.001.formatted(style)) }
        return fraction.formatted(style)
    }

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "checkmark")
                .font(.system(size: 25, weight: .semibold))
                .foregroundStyle(KachaPalette.warm)
                .frame(width: 60, height: 60)
                .kachaControl(in: Circle(), tint: KachaPalette.warmSoft, interactive: false)
                .accessibilityHidden(true)
                .padding(.bottom, 16)
            Text(isDemo ? L("演示整理完成") : L("已确认删除"))
                .font(.headline)
                .foregroundStyle(KachaPalette.secondary)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("review.result")
            Text(mediaCount)
                .font(.largeTitle.bold())
                .foregroundStyle(KachaPalette.ink)
                .monospacedDigit()
                .padding(.top, 5)
                .accessibilityIdentifier("review.result.count")
            Divider().padding(.vertical, 22)
            Text(L("预计腾出空间"))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(KachaPalette.secondary)
            Text(PhotoStorageEstimator.formatted(summary.estimatedBytes))
                .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(KachaPalette.accent)
                .padding(.top, 4)
                .accessibilityIdentifier("review.result.space")
            Text(isDemo ? L("演示估算，不会改变系统相册。") : L("可以在系统相册的「最近删除」中找到。"))
                .font(.footnote)
                .foregroundStyle(KachaPalette.secondary)
                .padding(.top, 10)
            DisclosureGroup(L("估算说明")) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("约占原相册的 %@", libraryPercentage))
                        .accessibilityIdentifier("review.result.percentage")
                    Text(isDemo ? L("比例按移除前的演示图库项目数计算。空间为演示估算。")
                         : L("比例按删除前可访问的项目数计算。已删除项目可在「最近删除」查看，本机实际腾出的空间以系统为准。"))
                }
                .font(.footnote)
                .foregroundStyle(KachaPalette.secondary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.subheadline)
            .padding(.top, 22)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 22).padding(.top, 28).padding(.bottom, 18)
        .frame(maxWidth: .infinity)
        .foregroundStyle(KachaPalette.ink)
        .kachaCard(cornerRadius: 28)
    }
}

private struct ReviewInformationView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Group {
                    Section {
                        Text(L("标记还没有删除照片。确认本次选择后再处理。"))
                        Text(store.source == .demo ? L("仅处理演示样例，不会改变系统相册。")
                             : L("删除会影响 iCloud 同步图库。通常可在系统“最近删除”中恢复，不代表本机立即释放同等空间。"))
                        if !store.isOnline { Text(L("离线也可确认可辨认的照片；未完成的选择会保留。")) }
                    }.font(.subheadline)
                    if store.source == .demo {
                        Section {
                            Toggle(L("演示一次处理失败"), isOn: Binding(get: { store.simulateFailure }, set: { store.simulateFailure = $0 }))
                                .accessibilityIdentifier("review.simulateFailure")
                        } footer: { Text(L("失败后保留选择，不会自动重试。")) }
                    }
                }.listRowBackground(KachaPalette.glassRow)
            }.kachaList()
                .navigationTitle(L("删除说明")).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("完成")) { dismiss() } } }
        }
    }
}

private struct ReviewComparison: View {
    let group: PhotoGroup
    let current: String
    let selected: Set<String>
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var detail: PhotoItem?

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 16) {
                    ForEach([current] + group.memberIDs.filter { $0 != current }, id: \.self) { id in
                        if let item = store.photo(id), !store.isProtected(id) {
                            Button { detail = item } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        if id == current { Text(L("当前照片")).bold() }
                                        Spacer()
                                        Text(selected.contains(id) ? L("已选待删") :
                                            store.history.record(id, source: store.source)?.status.title ?? L("未整理"))
                                            .foregroundStyle(selected.contains(id) ? KachaPalette.danger : KachaPalette.secondary)
                                    }
                                    PhotoImage(photo: item, fit: true).frame(height: 230)
                                    MediaFacts(photo: item)
                                }.padding().kachaCard(cornerRadius: 20)
                            }.buttonStyle(.plain)
                        }
                    }
                }.padding()
            }
            .navigationTitle(L("查看同组照片")).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(L("完成")) { dismiss() } }
            .sheet(item: $detail) { PhotoDetailView(photo: $0, protectedPreview: true) }
        }
    }
}
