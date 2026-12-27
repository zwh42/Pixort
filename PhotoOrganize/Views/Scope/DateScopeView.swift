import SwiftUI

struct DateScopeView: View {
    @Binding var scope: PhotoScope
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var start: Date
    @State private var end: Date
    private let today: Date

    init(scope: Binding<PhotoScope>) {
        _scope = scope
        let calendar = Calendar.current
        let now = calendar.startOfDay(for: Date())
        today = now
        let fallback = calendar.date(byAdding: .month, value: -2, to: now) ?? now
        let first = calendar.startOfDay(for: scope.wrappedValue.startDate ?? fallback)
        _start = State(initialValue: first)
        _end = State(initialValue: max(first, calendar.startOfDay(for: scope.wrappedValue.endDate ?? now)))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8),
                                             count: typeSize.isAccessibilitySize ? 2 : 3), spacing: 8) {
                        ForEach(PhotoDateShortcut.allCases, id: \.self) { range in
                            if let dates = range.dates(at: today) {
                                shortcut(range, dates: dates)
                            }
                        }
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }

                Section {
                    DatePicker(L("开始日期"), selection: $start, displayedComponents: .date)
                        .accessibilityIdentifier("dates.start")
                    DatePicker(L("结束日期"), selection: $end, in: start..., displayedComponents: .date)
                        .accessibilityIdentifier("dates.end")
                    Button(L("全部时间")) { apply(start: nil, end: nil) }
                        .accessibilityIdentifier("dates.reset")
                } footer: {
                    Text(L("包含结束日期当天。日期未知的照片保留在全部时间中。"))
                        .font(.footnote).foregroundStyle(KachaPalette.secondary)
                }
                .listRowBackground(KachaPalette.glassRow)
            }
            .kachaList()
            .navigationTitle(L("时间范围")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("取消")) { dismiss() }.accessibilityIdentifier("dates.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("应用")) { apply(start: start, end: max(start, end)) }
                        .accessibilityIdentifier("dates.apply")
                }
            }
            .onChange(of: start) { _, value in if end < value { end = value } }
        }.presentationDetents([.height(448), .large])
    }

    private func apply(start: Date?, end: Date?) {
        var draft = scope
        draft.startDate = start
        draft.endDate = end
        scope = draft
        dismiss()
    }

    private func shortcut(_ range: PhotoDateShortcut, dates: ClosedRange<Date>) -> some View {
        let active = Calendar.current.isDate(start, inSameDayAs: dates.lowerBound)
            && Calendar.current.isDate(end, inSameDayAs: dates.upperBound)
        return Button {
            KachaHaptics.selection()
            start = dates.lowerBound
            end = dates.upperBound
        } label: {
            Text(range.title).font(.subheadline.weight(.medium))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4).padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: 46)
                .foregroundStyle(active ? KachaPalette.onAccent : KachaPalette.ink)
                .background(active ? KachaPalette.actionFill : KachaPalette.glassRow, in: .rect(cornerRadius: 15))
                .contentShape(Rectangle())
        }
        .buttonStyle(KachaPressStyle())
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("dates.\(range.rawValue)")
    }
}

private extension PhotoDateShortcut {
    var title: String {
        switch self {
        case .lastWeek: L("近 7 天")
        case .lastThirtyDays: L("近 30 天")
        case .thisMonth: L("本月")
        case .lastMonth: L("上月")
        case .thisYear: L("今年")
        case .lastYear: L("去年")
        }
    }
}
