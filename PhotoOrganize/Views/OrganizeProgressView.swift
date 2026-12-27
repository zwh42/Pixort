import SwiftUI

struct OrganizeProgressView: View {
    var onStart: () -> Void
    @Environment(AppStore.self) private var store

    var body: some View {
        let metrics = store.homeMetrics
        let months = metrics.months
        let overview = metrics.overview
        List {
            Group {
                if overview.totalPhotos > 0 {
                    Section {
                        ProgressOverview(overview: overview)
                        DisclosureGroup(L("进度如何计算")) {
                            Text(L("保留、待删和已确认删除计入进度；稍后单独保存。这里只统计当前可访问、未保护的照片及本 App 已确认删除的记录。"))
                                .font(.footnote).foregroundStyle(KachaPalette.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .font(.subheadline)
                    }
                } else {
                    Section {
                        Text(L("每次决定都会保存，全部保留也算完成。"))
                        Text(L("保留、待删和已确认删除计入进度；稍后单独保存。这里只统计当前可访问、未保护的照片及本 App 已确认删除的记录。"))
                            .font(.footnote).foregroundStyle(KachaPalette.secondary)
                    }
                }
                if !store.pendingReviews.isEmpty {
                    Section {
                        NavigationLink { ReviewView(global: true) } label: {
                            Label(L("待删与稍后 %@ 项", String(store.pendingReviews.count)), systemImage: "tray.full.fill")
                        }.accessibilityIdentifier("history.pending")
                    }
                }
                Section {
                    ForEach(months) { month in
                        NavigationLink {
                            MonthHistoryView(month: month, onStart: onStart)
                        } label: { MonthProgressRow(month: month) }
                        .accessibilityIdentifier("history.month.\(month.id)")
                    }
                    if months.isEmpty {
                        Text(L("还没有可统计的照片")).foregroundStyle(KachaPalette.secondary)
                    }
                } header: { KachaSectionTitle(title: L("月份进度")) }
            }.listRowBackground(KachaPalette.glassRow)
        }.kachaList()
            .navigationTitle(L("月份进度与历史")).navigationBarTitleDisplayMode(.inline)
    }
}

private struct ProgressOverview: View {
    let overview: OrganizeOverviewStats
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(spacing: 18))
        layout {
            ZStack {
                KachaProgressRing(fraction: overview.fraction, tint: KachaPalette.accent,
                                  track: KachaPalette.surface, lineWidth: 7)
                Text(overview.fraction.formatted(.percent.precision(.fractionLength(0)).locale(AppLanguage.shared.locale)))
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    .foregroundStyle(KachaPalette.ink).padding(10)
            }
            .frame(width: 86, height: 86)
            .accessibilityLabel(L("总整理进度"))
            .accessibilityValue(overview.fraction.formatted(.percent.locale(AppLanguage.shared.locale)))
            VStack(alignment: .leading, spacing: 6) {
                Text(L("总整理进度")).font(.subheadline.weight(.medium)).foregroundStyle(KachaPalette.secondary)
                Text(L("已整理 %@ / %@ 张", String(overview.decidedCount), String(overview.totalPhotos)))
                    .font(.headline).monospacedDigit().foregroundStyle(KachaPalette.ink)
                Text(L("已完成 %@ / %@ 个月", String(overview.completedMonths), String(overview.totalMonths)))
                    .font(.footnote).monospacedDigit().foregroundStyle(KachaPalette.secondary)
                if overview.estimatedFreedBytes > 0 {
                    Text(L("累计约释放 %@", PhotoStorageEstimator.formatted(overview.estimatedFreedBytes)))
                        .font(.footnote.weight(.medium)).monospacedDigit().foregroundStyle(KachaPalette.accent)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 9)
    }
}

private struct MonthProgressRow: View {
    let month: MonthProgress
    @Environment(AppStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    private var completed: Bool { month.unreviewed == 0 && month.total > 0 }

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 14))
        layout {
            Group {
                if let id = month.coverID, !store.isProtected(id), let photo = store.photo(id) {
                    PhotoImage(photo: photo, thumbnailSize: 225)
                } else {
                    Image(systemName: completed ? "checkmark" : "calendar")
                        .font(.title2).foregroundStyle(KachaPalette.accent)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(KachaPalette.surface)
                }
            }
            .frame(width: 64, height: 72).clipShape(.rect(cornerRadius: 12))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .center, spacing: 6) {
                    Text(month.title).font(.headline).foregroundStyle(KachaPalette.ink)
                    Spacer(minLength: 0)
                    if completed {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(KachaPalette.accent)
                            .accessibilityLabel(L("已打卡"))
                    } else if !typeSize.isAccessibilitySize {
                        Text(L("%@ / %@", String(month.decided), String(month.total)))
                            .font(.footnote.weight(.semibold)).foregroundStyle(KachaPalette.secondary)
                            .monospacedDigit().lineLimit(1)
                    }
                }
                KachaProgressBar(value: Double(month.decided), total: Double(max(1, month.total)),
                                 tint: KachaPalette.accent, height: 4)
                    .accessibilityLabel(L("月份进度"))
                if typeSize.isAccessibilitySize || completed {
                    Text(L("已决定 %@ / %@", String(month.decided), String(month.total)))
                        .font(.caption.weight(.medium)).monospacedDigit().foregroundStyle(KachaPalette.ink)
                }
                if !completed || month.later > 0 {
                    Text(L("未整理 %@ · 稍后 %@ · 已确认删除 %@", String(month.unreviewed), String(month.later), String(month.deleted)))
                        .font(.caption).monospacedDigit().foregroundStyle(KachaPalette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.vertical, 4).accessibilityElement(children: .combine)
    }
}

private struct MonthHistoryView: View {
    let month: MonthProgress
    var onStart: () -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var replacing = false
    @State private var preset: RoundPreset = .unreviewed
    @State private var starting = false
    @State private var revisiting: PhotoHistoryRecord?
    @State private var detail: PhotoItem?

    private func belongs(_ photo: PhotoItem) -> Bool {
        month.contains(photo)
    }
    private var records: [PhotoHistoryRecord] {
        store.history.items(for: store.source).filter {
            belongs($0.photo) && !store.isProtected($0.photo.id)
                && ($0.status == .deleted || store.photo($0.photo.id) != nil)
        }
    }
    private var currentMonth: MonthProgress { store.monthProgress.first { $0.id == month.id } ?? month }
    private var scope: PhotoScope {
        guard let start = month.start else { return PhotoScope() }
        return RoundPlanner.monthScope(PhotoScope(), now: start)
    }

    var body: some View {
        let current = currentMonth
        // One pass per evaluation: the list below used to filter the whole history twice.
        let records = self.records
        let startEnabled = current.unreviewed > 0 && !store.loading && !starting
        List {
            Group {
                Section { MonthProgressRow(month: current) }
                if month.start != nil {
                    Section {
                        Button {
                            request(.unreviewed)
                        } label: {
                            Label(current.unreviewed == 0 ? L("已看完这个月") : L("整理余下的 %@ 张", String(current.unreviewed)), systemImage: current.unreviewed == 0 ? "checkmark.circle" : "rectangle.stack")
                                .font(.body.weight(.medium)).frame(minHeight: 42)
                        }
                        .disabled(!startEnabled)
                        .accessibilityIdentifier("history.startMonth")
                        if current.unreviewed > 20 {
                            Button { request(.randomTwenty) } label: {
                                Label(L("随机整理这个月20张"), systemImage: "shuffle")
                                    .font(.body).frame(minHeight: 42)
                            }
                            .disabled(!startEnabled)
                            .accessibilityIdentifier("history.randomMonth")
                        }
                    }
                }
                Section(L("已保存的决定")) {
                    if records.isEmpty { Text(L("这个月还没有决定记录")).foregroundStyle(KachaPalette.secondary) }
                    ForEach(records) { record in
                        let photo = store.photo(record.photo.id)
                        (typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                         : AnyLayout(HStackLayout(spacing: 12))) {
                            if let photo {
                                Button { detail = photo } label: {
                                    PhotoImage(photo: photo, thumbnailSize: 180).frame(width: 60, height: 60)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .overlay {
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .strokeBorder(KachaPalette.hairline, lineWidth: 0.5)
                                        }
                                }.buttonStyle(.plain).accessibilityLabel(L("查看详情"))
                            } else {
                                Image(systemName: "photo").frame(width: 60, height: 60).foregroundStyle(.secondary)
                                    .background(KachaPalette.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            VStack(alignment: .leading, spacing: 5) {
                                Text(record.status.title)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(statusForeground(record.status))
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(statusBackground(record.status), in: Capsule(style: .continuous))
                                Text(LDate(record.photo.createdAt ?? record.updatedAt)).font(.caption).foregroundStyle(KachaPalette.secondary)
                            }
                            Spacer(minLength: 0)
                            if photo != nil && (record.status == .keep || record.status == .deleted) {
                                Button(L("重新整理")) { revisiting = record }
                                    .buttonStyle(.borderless).font(.subheadline.weight(.medium)).frame(minHeight: 44)
                                    .accessibilityIdentifier("history.revisit.\(record.photo.id)")
                            } else if record.status == .pendingDeletion || record.status == .later {
                                NavigationLink { ReviewView(global: true) } label: { Text(L("待复核")) }
                                    .font(.subheadline).frame(minHeight: 44)
                            }
                        }.padding(.vertical, 4)
                    }
                }
            }.listRowBackground(KachaPalette.glassRow)
        }.kachaList()
            .navigationTitle(month.title).navigationBarTitleDisplayMode(.inline)
            .sheet(item: $detail) { PhotoDetailView(photo: $0) }
            .alert(L("开始新的整理？"), isPresented: $replacing) {
                Button(L("开始新一组")) { begin() }
                Button(L("取消"), role: .cancel) {}
            } message: { Text(L("未看的照片仍留在相册中。之前的待删和稍后记录会单独保留。")) }
            .alert(L("将这张照片放回未整理？"), isPresented: Binding(get: { revisiting != nil }, set: { if !$0 { revisiting = nil } }), presenting: revisiting) { record in
                Button(L("重新整理")) { store.revisitHistory(record.photo.id); revisiting = nil }
                Button(L("取消"), role: .cancel) { revisiting = nil }
            } message: { _ in Text(L("只清除本 App 的这次决定，不会删除照片，也不会清空待复核清单。")) }
            .disabled(store.deleting)
    }

    private func statusForeground(_ status: PhotoHistoryStatus) -> Color {
        switch status {
        case .keep: KachaPalette.accent
        case .pendingDeletion: KachaPalette.danger
        case .later, .deleted: KachaPalette.secondary
        }
    }

    private func statusBackground(_ status: PhotoHistoryStatus) -> Color {
        switch status {
        case .keep: KachaPalette.accentSoft
        case .pendingDeletion: KachaPalette.dangerSoft
        case .later, .deleted: KachaPalette.surface
        }
    }

    private func request(_ choice: RoundPreset) {
        preset = choice
        if store.session != nil { replacing = true } else { begin() }
    }

    private func begin() {
        // A selected historical month is a fixed range, not the current month preset.
        guard !starting else { return }
        starting = true
        let request = SavedRound(source: store.source, title: "", scope: scope, preset: preset)
        Task {
            defer { starting = false }
            if await store.startRound(request) { onStart() }
        }
    }
}
