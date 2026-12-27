import SwiftUI
import Photos

/// Use the presenting scene of this button, including when it lives in Settings.
/// The anchor is weak so it doesn't keep a dismissed sheet or list row alive.
private struct PhotoSelectionAnchor: UIViewControllerRepresentable {
    final class Reference { weak var controller: UIViewController? }
    let reference: Reference

    func makeUIViewController(context: Context) -> UIViewController {
        let controller = UIViewController()
        controller.view.isUserInteractionEnabled = false
        return controller
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {
        reference.controller = controller
    }
}

struct LimitedPhotoSelectionButton<Label: View>: View {
    @Environment(AppStore.self) private var store
    @State private var anchor = PhotoSelectionAnchor.Reference()
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button {
            if let controller = anchor.controller { store.editPhotoAccess(from: controller) }
        } label: { label() }
        .background { PhotoSelectionAnchor(reference: anchor).allowsHitTesting(false).accessibilityHidden(true) }
        .accessibilityIdentifier("library.editSelection")
        .disabled(store.deleting || store.filing)
    }
}

private struct HomeDashboardRow<Status: View>: View {
    let title: String
    let symbol: String
    var iconTint: Color = KachaPalette.secondary
    @ViewBuilder var status: () -> Status
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 10))
        layout {
            Label {
                Text(title).foregroundStyle(KachaPalette.ink)
            } icon: {
                Image(systemName: symbol).foregroundStyle(iconTint)
            }
            .font(.footnote.weight(.medium))
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) { status() }
                .font(.footnote.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(KachaPalette.secondary)
        }
        .padding(.vertical, 10)
        .frame(minHeight: 40)
        .contentShape(Rectangle())
    }
}

struct HomeLibraryStatus: View {
    @Environment(AppStore.self) private var store
    @State private var showActivity = false

    private var reading: Bool {
        store.source == .system && (store.loading || store.starting)
            && (store.permission == .authorized || store.permission == .limited)
    }

    private var status: String {
        if store.source == .demo || store.hasLoadedSystemLibrary || !store.photos.isEmpty {
            return L("%@ 项照片", store.photos.count.formatted(.number.locale(AppLanguage.shared.locale)))
        }
        if store.permission == .denied || store.permission == .restricted { return L("需要授权") }
        return showActivity && reading ? L("读取中") : "—"
    }

    var body: some View {
        HomeDashboardRow(title: store.source.title, symbol: "photo.on.rectangle") {
            Text(status).accessibilityIdentifier("home.libraryStatus")
            if showActivity && reading {
                ProgressView()
                    .controlSize(.mini)
                    .tint(KachaPalette.accent)
                    .frame(width: 14, height: 14)
                    .accessibilityLabel(L("正在读取相册…"))
                    .accessibilityIdentifier("home.loading")
            }
        }
        .task(id: reading) {
            guard reading else { showActivity = false; return }
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            showActivity = true
        }
    }
}

struct HomeGroupStatus: View {
    @Environment(AppStore.self) private var store

    private var fraction: Double? {
        guard store.analyzing, !store.analysisRestoringCache, store.analysisTotalCount > 0 else { return nil }
        return photoAnalysisProgressFraction(analyzedCount: store.analyzedCount,
            totalCount: store.analysisTotalCount, localCheckCount: store.analysisLocalCheckCount)
    }

    var body: some View {
        let complete = !store.analyzing && store.hasAnalyzed
        let fraction = self.fraction
        HomeDashboardRow(title: L("重复与相似分组"), symbol: "square.on.square",
                         iconTint: complete && store.usableGroupCount > 0 ? KachaPalette.accent : KachaPalette.secondary) {
            Text(status(fraction: fraction, complete: complete))
                .foregroundStyle(complete && store.usableGroupCount > 0 ? KachaPalette.accent : KachaPalette.secondary)
                .accessibilityIdentifier(complete && store.source == .system ? "home.analysisComplete" : "home.groupStatus")
            ZStack {
                if let fraction {
                    KachaProgressRing(fraction: fraction, tint: KachaPalette.accent,
                                      track: KachaPalette.surface, lineWidth: 2)
                } else if store.analyzing {
                    ProgressView().controlSize(.mini).tint(KachaPalette.accent)
                } else if complete {
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(KachaPalette.accent)
                }
            }
            .frame(width: 14, height: 14)
            .accessibilityHidden(true)
        }
    }

    private func status(fraction: Double?, complete: Bool) -> String {
        if let fraction {
            let percentage = fraction.formatted(.percent.precision(.fractionLength(0)).locale(AppLanguage.shared.locale))
            return L("更新中 %@", percentage)
        }
        if store.analyzing { return L("更新中") }
        if complete { return L("%@ 组", store.usableGroupCount.formatted(.number.locale(AppLanguage.shared.locale))) }
        if store.photos.isEmpty { return "—" }
        return store.groupAnalysisStatus.map { L($0) } ?? "—"
    }
}
