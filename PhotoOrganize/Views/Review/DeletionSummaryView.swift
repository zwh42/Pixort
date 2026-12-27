import SwiftUI

struct DeletionSummaryView: View {
    @Environment(AppIconSelection.self) private var icons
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
            Image(icons.current.mark)
                .resizable().scaledToFit()
                .frame(width: 90, height: 90)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "checkmark")
                        .font(.body.bold())
                        .foregroundStyle(KachaPalette.onAccent)
                        .frame(width: 32, height: 32)
                        .background(KachaPalette.actionFill, in: Circle())
                        .padding(3).background(KachaPalette.elevated, in: Circle())
                        .dynamicTypeSize(...DynamicTypeSize.large)
                }
                .shadow(color: KachaPalette.shadow, radius: 6, y: 3)
                .accessibilityHidden(true)
                .padding(.bottom, 14)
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
            Divider().padding(.vertical, 18)
            Text(L("预计腾出空间"))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(KachaPalette.secondary)
            Text(PhotoStorageEstimator.formatted(summary.estimatedBytes))
                .font(.system(.title, design: .rounded, weight: .semibold))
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
            .padding(.top, 18)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 22).padding(.top, 28).padding(.bottom, 18)
        .frame(maxWidth: .infinity)
        .foregroundStyle(KachaPalette.ink)
        .kachaCard(cornerRadius: 28)
    }
}
