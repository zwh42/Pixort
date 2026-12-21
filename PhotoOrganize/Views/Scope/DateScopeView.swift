import SwiftUI

struct DateScopeView: View {
    @Binding var scope: PhotoScope
    @Environment(\.dismiss) private var dismiss
    @State private var start = Date()
    @State private var end = Date()
    var body: some View {
        NavigationStack {
            Form {
                Group {
                    DatePicker(L("开始日期"), selection: $start, displayedComponents: .date)
                    DatePicker(L("结束日期"), selection: $end, in: start..., displayedComponents: .date)
                    Button(L("全部时间")) { scope.startDate = nil; scope.endDate = nil; dismiss() }
                    Text(L("包含结束日期当天。日期未知的照片保留在全部时间中。")).font(.footnote).foregroundStyle(KachaPalette.secondary)
                }.listRowBackground(KachaPalette.glassRow)
            }
            .kachaList()
            .navigationTitle(L("时间范围")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("取消")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("应用")) { scope.startDate = start; scope.endDate = max(start, end); dismiss() }
                }
            }
            .onAppear { start = scope.startDate ?? Calendar.current.date(byAdding: .month, value: -2, to: Date())!; end = scope.endDate ?? Date() }
            .onChange(of: start) { _, value in if end < value { end = value } }
        }.presentationDetents([.medium, .large])
    }
}
