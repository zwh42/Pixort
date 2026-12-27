import SwiftUI

struct ScopeCategoryCount: View {
    let category: PhotoCategory
    let count: Int?
    @Environment(AppStore.self) private var store

    var body: some View {
        if category.isGroup, !store.photos.isEmpty, let status = store.groupAnalysisStatus {
            if let count, count > 0, store.hasUsablePartialGroups {
                Text(L("已发现 %@ 组", String(count)))
            } else {
                Text(L(status))
            }
        } else if let count {
            Text(L(category.isGroup ? "%@ 组" : "%@ 项", String(count)))
        } else {
            Text("—")
        }
    }
}

struct ScopeContentAnalysisControls: View {
    let summary: ScopePreviewSummary?
    @Environment(AppStore.self) private var store

    var body: some View {
        Text(L("已识别 %@ / %@ 张照片", summary.map { String($0.contentRecognized) } ?? "—", summary.map { String($0.contentTotal) } ?? "—"))
            .font(.footnote).foregroundStyle(KachaPalette.secondary).accessibilityIdentifier("scope.contentCoverage")
        if store.classifyingContent {
            ProgressView(value: Double(store.contentProcessedCount), total: Double(max(1, store.contentTotalCount))) {
                Text(L("正在识别内容 %@ / %@", String(store.contentProcessedCount), String(store.contentTotalCount)))
            }.accessibilityIdentifier("scope.contentProgress")
            Button(L("暂停内容识别")) { store.stopContentAnalysis() }.accessibilityIdentifier("scope.pauseContent")
        } else {
            Button(L("识别照片内容")) { store.analyzeContent() }.accessibilityIdentifier("scope.classifyContent")
                .disabled(store.loading || store.deleting)
        }
        Text(L("仅识别本机可用预览。未完成或无法读取的照片保留在待识别分类，可稍后继续。"))
            .font(.footnote).foregroundStyle(KachaPalette.secondary)
    }
}

struct ScopeAnalysisSection: View {
    let hasPhotos: Bool
    @Environment(AppStore.self) private var store

    var body: some View {
        Section {
            Toggle(L("自动分析照片"), isOn: Binding(
                get: { store.automaticAnalysisEnabled },
                set: { store.setAutomaticAnalysisEnabled($0) }
            ))
            .disabled(store.deleting)
            .accessibilityIdentifier("scope.automaticAnalysis")
            if store.analyzing {
                LibraryAnalysisProgressView(accessibilityPrefix: "scope")
                Button(L("暂停")) { store.stopAnalysis() }
                    .accessibilityIdentifier("scope.pauseAnalysis")
            } else {
                if !store.automaticAnalysisEnabled && !store.hasAnalyzed {
                    Text(L("自动分析已关闭，可手动开始分析。"))
                        .font(.footnote).foregroundStyle(KachaPalette.secondary)
                } else if store.analysisPausedByUser && !store.hasAnalyzed {
                    Text(L("分析已暂停，下次将继续使用已保存的结果。"))
                        .font(.footnote).foregroundStyle(KachaPalette.secondary)
                } else if store.analysisNeedsUpdate {
                    Text(L("照片范围已变化，将自动更新分析。"))
                        .font(.footnote).foregroundStyle(KachaPalette.secondary)
                } else if store.hasAnalyzed {
                    Label(L("分析已完成"), systemImage: "checkmark.circle")
                        .font(.subheadline).foregroundStyle(KachaPalette.accent)
                        .accessibilityIdentifier("scope.analysisComplete")
                } else if store.analysisSnapshot != nil {
                    Text(L("分析未完成，将从已保存的进度继续。"))
                        .font(.footnote).foregroundStyle(KachaPalette.secondary)
                } else {
                    Text(L("相册读取后会自动分析重复与相似照片。"))
                        .font(.footnote).foregroundStyle(KachaPalette.secondary)
                }
                Button(store.analysisSnapshot != nil && !store.hasAnalyzed ? L("继续分析重复与相似照片")
                       : store.analysisNeedsUpdate || store.hasAnalyzed ? L("重新分析重复与相似照片") : L("分析重复与相似照片")) {
                    store.analyze()
                }
                .disabled(store.loading || store.deleting || !hasPhotos)
                .accessibilityIdentifier("scope.analyze")
                if store.unavailableCount > 0 {
                    Text(L("%@ 项尚未完整验证。仍可从其他分类查看。", String(store.unavailableCount)))
                        .font(.footnote).foregroundStyle(KachaPalette.secondary)
                }
            }
        } footer: {
            Text(L("Wi-Fi 下自动下载所需 iCloud 原件，使用流量前会询问你。未下载的资源不作完全重复判断。"))
        }
    }
}
