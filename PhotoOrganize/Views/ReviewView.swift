import SwiftUI

struct ReviewView: View {
    var global = false
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showInformation = false
    @State private var detail: PhotoItem?
    @State private var selected: Set<String> = []
    @State private var confirmationIDs: Set<String> = []
    @State private var confirming = false
    @State private var initialized = false
    @State private var explicitSelections: Set<String> = []
    @State private var deletionCelebration: UUID?

    private var records: [PendingReview] {
        let ids = Set(store.session?.pendingIDs ?? [])
        return store.pendingReviews.filter { global || ids.contains($0.photo.id) }
    }
    private func accessible(_ record: PendingReview) -> Bool {
        store.photo(record.photo.id) != nil && !store.undeletableIDs.contains(record.photo.id)
    }
    private var submittable: Set<String> {
        eligibleIDs.intersection(selected)
    }

    private var eligibleIDs: Set<String> {
        ReviewSelection.eligibleIDs(records, accessible: Set(records.filter(accessible).map { $0.photo.id }),
                                   undeletable: store.undeletableIDs)
    }

    private var allSelected: Bool { !eligibleIDs.isEmpty && eligibleIDs.isSubset(of: selected) }

    private var showsDeletionSummary: Bool {
        if case .deleted = store.latestReviewResult { return true }
        return false
    }

    private var finishedReview: Bool { showsDeletionSummary && records.isEmpty }

    private var reviewList: some View {
        let estimatedBytes = store.estimatedBytes(for: submittable)
        return List {
            Group {
                if let result = store.latestReviewResult {
                    Section {
                        resultRow(result)
                            .id("review.latestResult")
                    }
                }
                if !showsDeletionSummary {
                    Section {
                        Text(typeSize.isAccessibilitySize
                             ? (global ? L("请重新选择") : L("尚未删除"))
                             : (global ? L("请重新勾选本次要删除的照片。") : L("还没有删除。选好后，再一起确认。")))
                            .font(.subheadline).foregroundStyle(KachaPalette.secondary)
                            .listRowInsets(EdgeInsets(top: 2, leading: 4, bottom: 2, trailing: 4))
                            .listRowBackground(Color.clear)
                    }
                }
                if !typeSize.isAccessibilitySize && !submittable.isEmpty && estimatedBytes > 0 {
                    Section {
                        HStack(spacing: 12) {
                            KachaIconBadge(symbol: "wind", tone: .warm, size: 36)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L("轻松减负"))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(KachaPalette.warm)
                                Text(L("已选 %@ 张 · 约可释放 %@", String(submittable.count), PhotoStorageEstimator.formatted(estimatedBytes)))
                                    .font(.subheadline.weight(.bold)).fontDesign(.rounded).monospacedDigit()
                                    .contentTransition(.numericText())
                                    .foregroundStyle(KachaPalette.ink)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 4)
                    }
                }
                if !showsDeletionSummary || !records.isEmpty {
                    Section {
                        ForEach(records) { record in
                            reviewRow(record)
                        }
                        if records.isEmpty { Text(L("没有待复核照片")).foregroundStyle(KachaPalette.secondary) }
                    } header: {
                        HStack(spacing: 12) {
                            Text(typeSize.isAccessibilitySize ? L("%@ 项", String(records.count)) : L("待复核 %@ 项", String(records.count)))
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
            }
            .listRowBackground(KachaPalette.glassRow)
            .listRowSeparatorTint(KachaPalette.rule)
        }
        .kachaList()
    }

    var body: some View {
        ZStack {
            ScrollViewReader { scroll in
                reviewList.onChange(of: deletionCelebration) { _, _ in
                    scroll.scrollTo("review.latestResult", anchor: .top)
                }
            }
            if let deletionCelebration {
                KachaConfettiView().id(deletionCelebration)
            }
        }
        .navigationTitle(finishedReview ? L("整理结果") : (global ? L("待复核清单") : L("待删清单")))
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showInformation = true } label: { Image(systemName: "info.circle") }
                    .accessibilityLabel(L("删除说明")).accessibilityIdentifier("review.information")
            }
        }
        .safeAreaInset(edge: .bottom) {
            Group {
                if finishedReview {
                    Button { dismiss() } label: {
                        Text(L("完成")).frame(maxWidth: .infinity, minHeight: 24)
                    }
                    .buttonStyle(KachaButtonStyle(emphasis: .primary))
                    .padding(.horizontal, 20)
                    .accessibilityIdentifier("review.done")
                } else {
                    VStack(spacing: 10) {
                        HStack(spacing: 12) {
                            Text(typeSize.isAccessibilitySize ? L("已选 %@", String(submittable.count)) : L("已选 %@ 项", String(submittable.count)))
                                .font(.subheadline.weight(.medium)).monospacedDigit()
                                .contentTransition(.numericText())
                                .foregroundStyle(KachaPalette.secondary)
                                .accessibilityIdentifier("review.selectionCount")
                            Spacer(minLength: 0)
                            Button {
                                KachaHaptics.selection()
                                if store.resolveReviews(selected, decision: .keep) { selected.removeAll() }
                            } label: {
                                if typeSize.isAccessibilitySize {
                                    Image(systemName: "arrow.uturn.backward")
                                        .frame(width: 52, height: 52).accessibilityLabel(L("移出已选"))
                                } else { Text(L("移出已选")).frame(minHeight: 44) }
                            }.font(.subheadline.weight(.semibold))
                                .accessibilityIdentifier("review.keepSelected")
                                .disabled(selected.isEmpty || store.deleting)
                        }.padding(.horizontal, 20)
                        Button {
                            KachaHaptics.delete()
                            confirmationIDs = submittable
                            confirming = true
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
            .background(KachaFloatingBarBackground())
        }
        .confirmationDialog(L("确认处理已选的 %@ 项？", String(describing: confirmationIDs.count)), isPresented: $confirming, titleVisibility: .visible) {
            Button(store.source == .demo ? L("确认处理") : L("继续系统删除"), role: .destructive) {
                let ids = confirmationIDs
                Task {
                    if await store.commitDeletion(ids: ids) {
                        KachaHaptics.celebrate()
                        deletionCelebration = UUID()
                    }
                }
            }
            Button(L("取消"), role: .cancel) {}
        } message: {
            Text(store.source == .demo ? L("仅改变演示数据，可以在首页重置。") : L("只有本次勾选的照片会提交系统确认。未选中及不可处理项目继续保留。"))
        }
        .sheet(item: $detail) { PhotoDetailView(photo: $0) }
        .sheet(isPresented: $showInformation) { ReviewInformationView() }
        .task {
            guard !initialized else { return }
            initialized = true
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

    private func reviewRow(_ record: PendingReview) -> some View {
        let isSelected = selected.contains(record.photo.id)
        return HStack(alignment: .center, spacing: 12) {
            if let photo = store.photo(record.photo.id) {
                Button { detail = photo } label: {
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
                            Text(photo.subtitle).font(.subheadline.weight(.semibold))
                                .foregroundStyle(KachaPalette.ink)
                            if let date = photo.createdAt {
                                Text(LDate(date)).font(.caption).foregroundStyle(KachaPalette.secondary)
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
            Button {
                KachaHaptics.selection()
                if isSelected { selected.remove(record.photo.id) }
                else if record.intent == .delete || store.resolveReview(record.photo.id, decision: .delete) {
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
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                .disabled(!accessible(record) || record.reason == .submitting || store.deleting)
                .accessibilityIdentifier("review.select.\(record.photo.id)")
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
}

private struct DeletionSummaryView: View {
    let summary: DeletionSummary
    let isDemo: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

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
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(KachaPalette.primaryGradient, in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.65), lineWidth: 1))
                    .shadow(color: KachaPalette.accent.opacity(0.28), radius: 8, y: 3)
                    .accessibilityHidden(true)
                Text(isDemo ? L("演示整理完成") : L("已确认删除"))
                    .font(.headline.weight(.bold))
                    .foregroundStyle(KachaPalette.ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("review.result")
            }
            Text(mediaCount)
                .font(.title.weight(.bold)).fontDesign(.rounded)
                .foregroundStyle(KachaPalette.accent)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("review.result.count")
            let metricsLayout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
            metricsLayout {
                metric(L("预计腾出空间"), value: PhotoStorageEstimator.formatted(summary.estimatedBytes), id: "space")
                metric(L("占删除前相册的比例"), value: libraryPercentage, id: "percentage")
            }
            Text(isDemo ? L("比例按移除前的演示图库项目数计算。空间为演示估算。")
                 : L("比例按删除前可访问的项目数计算。已删除项目可在「最近删除」查看，本机实际腾出的空间以系统为准。"))
                .font(.footnote).foregroundStyle(KachaPalette.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(KachaPalette.ink)
        .background {
            ZStack {
                shape.fill(.regularMaterial)
                shape.fill(KachaPalette.heroTintGradient)
            }
        }
        .overlay {
            shape.strokeBorder(KachaPalette.glassBorderGradient, lineWidth: 1.3)
        }
        .shadow(color: KachaPalette.shadow, radius: 18, x: 0, y: 8)
    }

    private func metric(_ title: String, value: String, id: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(KachaPalette.secondary)
            Text(value)
                .font(.title3.weight(.bold)).fontDesign(.rounded)
                .foregroundStyle(KachaPalette.ink)
                .monospacedDigit()
                .accessibilityIdentifier("review.result.\(id)")
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.white.opacity(0.64), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.90), lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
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
