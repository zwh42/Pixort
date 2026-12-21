import SwiftUI

/// Observe high-frequency progress at the leaf, including when Home remains
/// mounted underneath the navigation destination's scrolling List.
struct LibraryAnalysisProgressView: View {
    let accessibilityPrefix: String
    @Environment(AppStore.self) private var store

    var body: some View {
        PhotoAnalysisProgressView(analyzedCount: store.analyzedCount,
            totalCount: store.analysisTotalCount, accessibilityPrefix: accessibilityPrefix,
            downloadProgress: store.analysisDownloadProgress,
            localCheckCount: store.analysisLocalCheckCount, usesLocalCheck: store.analysisUsesLocalCheck,
            restoringCache: store.analysisRestoringCache, restoredCount: store.analysisRestoredCount,
            discoveredGroupCount: store.usableGroupCount)
    }
}

func photoAnalysisProgressFraction(analyzedCount: Int, totalCount: Int, localCheckCount: Int?) -> Double {
    guard totalCount > 0 else { return 0 }
    let compared = Double(min(totalCount, max(0, analyzedCount))) / Double(totalCount)
    guard let localCheckCount else { return compared }
    let checked = Double(min(totalCount, max(0, localCheckCount))) / Double(totalCount)
    return 0.5 * checked + 0.5 * compared
}

struct PhotoAnalysisProgressView: View {
    let analyzedCount: Int
    let totalCount: Int
    let accessibilityPrefix: String
    var downloadProgress: Double? = nil
    var localCheckCount: Int? = nil
    var usesLocalCheck = false
    var restoringCache = false
    var restoredCount = 0
    var discoveredGroupCount = 0

    private var total: Int { max(0, totalCount) }
    private var completed: Int { min(max(0, analyzedCount), total) }
    private var fraction: Double {
        photoAnalysisProgressFraction(analyzedCount: analyzedCount, totalCount: totalCount, localCheckCount: localCheckCount)
    }
    private var percentage: String {
        restoringCache ? "—" : fraction.formatted(.percent.precision(.fractionLength(0)).locale(AppLanguage.shared.locale))
    }
    private var progressText: String {
        if restoringCache { return L("正在读取已保存的分析进度…") }
        if completed == 0, let localCheckCount { return L("核对本地原图 %@/%@", String(localCheckCount), String(total)) }
        if restoredCount > 0 { return L("正在更新分组 %@/%@", String(completed), String(total)) }
        return L("正在分析 %@/%@", String(completed), String(total))
    }

    var body: some View {
        let progressText = self.progressText
        let percentage = self.percentage
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(progressText)
                    .accessibilityIdentifier("\(accessibilityPrefix).analysisProgressLabel")
                Spacer(minLength: 0)
                Text(percentage).fixedSize()
                    .contentTransition(.numericText())
                    .accessibilityIdentifier("\(accessibilityPrefix).analysisPercentage")
            }
            .font(.footnote).monospacedDigit().foregroundStyle(KachaPalette.secondary)
            if restoringCache {
                ProgressView()
                    .progressViewStyle(.linear).tint(KachaPalette.accent)
                    .accessibilityLabel(L("照片分析"))
                    .accessibilityValue(Text("\(percentage), \(progressText)"))
                    .accessibilityIdentifier("\(accessibilityPrefix).analysisProgress")
            } else {
                KachaProgressBar(value: fraction, total: 1)
                    .accessibilityLabel(L("照片分析"))
                    .accessibilityValue(Text("\(percentage), \(progressText)"))
                    .accessibilityIdentifier("\(accessibilityPrefix).analysisProgress")
            }
            if discoveredGroupCount > 0 || restoredCount > 0 {
                HStack(spacing: 10) {
                    if discoveredGroupCount > 0 {
                        Text(L("已发现 %@ 组", String(discoveredGroupCount)))
                            .font(.footnote.weight(.semibold)).foregroundStyle(KachaPalette.accent)
                            .accessibilityIdentifier("\(accessibilityPrefix).analysisDiscovered")
                    }
                    if restoredCount > 0 {
                        Text(L("已恢复 %@ 张照片的分析记录", String(restoredCount)))
                            .font(.footnote).foregroundStyle(KachaPalette.secondary)
                            .accessibilityIdentifier("\(accessibilityPrefix).analysisRestored")
                    }
                }
            }
            if let progress = downloadProgress {
                let value = min(1, max(0, progress))
                Text(L("正在下载 iCloud 原件 %@", value.formatted(.percent.precision(.fractionLength(0)).locale(AppLanguage.shared.locale))))
                    .font(.footnote).foregroundStyle(KachaPalette.secondary)
                KachaProgressBar(value: value, total: 1, height: 3)
                    .accessibilityLabel(L("iCloud 原件下载进度"))
                    .accessibilityIdentifier("\(accessibilityPrefix).analysisDownloadProgress")
            }
        }
    }
}

struct PhotoAnalysisAlertPresenter: ViewModifier {
    let store: AppStore
    var isEnabled = true
    var presentsAnalysisConsent = true

    func body(content: Content) -> some View {
        let showsConsent = presentsAnalysisConsent && store.analysisCellularConsentRequired
        return content.alert(showsConsent ? L("使用流量下载 iCloud 原件？") : L("提示"),
                      isPresented: Binding(get: { isEnabled && (showsConsent || store.message != nil) }, set: {
                          if !$0 && isEnabled {
                              if showsConsent { store.respondToAnalysisCellularConsent(allow: false) }
                              else { store.message = nil }
                          }
                      })) {
            if showsConsent {
                Button(L("允许本次使用流量")) { store.respondToAnalysisCellularConsent(allow: true) }
                Button(L("仅分析本地照片"), role: .cancel) { store.respondToAnalysisCellularConsent(allow: false) }
            } else {
                Button(L("知道了"), role: .cancel) { store.message = nil }
            }
        } message: {
            Text(showsConsent
                 ? L("部分照片需要从 iCloud 下载才能完成分析，可能产生较多流量。是否允许本次分析使用移动数据？也可仅分析本地照片，连接 Wi-Fi 后再分析。")
                 : LT(store.message ?? ""))
        }
    }
}
