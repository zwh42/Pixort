import SwiftUI
import Photos
import PhotosUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("kacha.appearance") private var appearanceRaw = AppAppearance.system.rawValue
    @State private var showingBackdropPicker = false

    private var appearance: AppAppearance {
        AppAppearance(rawValue: appearanceRaw) ?? .system
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    SettingsBackdropSection(appearanceRaw: $appearanceRaw) { showingBackdropPicker = true }
                    Section(L("语言 / Language")) {
                        Picker(L("语言"), selection: Binding(get: { AppLanguage.shared.choice }, set: { AppLanguage.shared.choice = $0 })) {
                            Text(L("跟随系统 / System")).tag("system")
                            Text(L("简体中文")).tag("zh-Hans")
                            Text("English").tag("en")
                        }.pickerStyle(.inline).labelsHidden().accessibilityIdentifier("settings.language")
                    }
                    SettingsSourceSection()
                    SettingsAnalysisSection()
                    SettingsAboutSection()
                }
                .listRowBackground(KachaPalette.glassRow)
                .listRowSeparatorTint(KachaPalette.rule)
            }
            .kachaList()
            .navigationTitle(L("设置")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("完成")) { dismiss() } } }
        }
        .preferredColorScheme(appearance.colorScheme)
        .sheet(isPresented: $showingBackdropPicker) {
            BackdropPhotoPicker(isPresented: $showingBackdropPicker, beginImport: store.beginCustomBackdropImport) { payload, importID in
                Task {
                    let saved: Bool
                    switch payload {
                    case .data(let data):
                        saved = await store.setCustomBackdropAsync(imageData: data, importID: importID)
                    case .image(let image):
                        saved = await store.setCustomBackdropAsync(image: image, importID: importID)
                    }
                    if saved { KachaHaptics.success() }
                }
            }
            .ignoresSafeArea()
        }
        .modifier(PhotoAnalysisAlertPresenter(store: store))
    }
}

private struct SettingsBackdropSection: View {
    @Environment(AppStore.self) private var store
    @Environment(AppIconSelection.self) private var icons
    @Binding var appearanceRaw: String
    let onPickBackdrop: () -> Void

    var body: some View {
        Section {
            Picker(L("外观"), selection: $appearanceRaw) {
                ForEach(AppAppearance.allCases, id: \.rawValue) { option in
                    Text(option.title).tag(option.rawValue)
                }
            }
            .accessibilityIdentifier("settings.appearance")
            NavigationLink {
                IconPickerView()
            } label: {
                LabeledContent(L("App 图标")) {
                    HStack(spacing: 8) {
                        Text(icons.current.title)
                        Image(icons.current.sample).resizable().frame(width: 30, height: 30)
                            .accessibilityHidden(true)
                    }
                }
            }
            .accessibilityIdentifier("settings.icons")
            Toggle(L("照片氛围背景"), isOn: Binding(
                get: { store.photoBackdropEnabled },
                set: { enabled in
                    store.photoBackdropEnabled = enabled
                    if enabled { store.pickAmbientFeaturedPhotoIfNeeded() }
                }
            ))
            .accessibilityIdentifier("settings.photoBackdrop")
            if store.photoBackdropEnabled {
                let hasCustomBackdrop = store.customBackdropImage != nil
                Button {
                    KachaHaptics.selection()
                    onPickBackdrop()
                } label: {
                    Label(hasCustomBackdrop ? L("更换自选背景照片") : L("自选背景照片"),
                          systemImage: "photo.on.rectangle")
                }
                .accessibilityIdentifier("settings.pickBackdrop")
                if hasCustomBackdrop {
                    Button(L("恢复随机精选背景"), role: .destructive) {
                        KachaHaptics.selection()
                        store.clearCustomBackdrop()
                    }
                    .accessibilityIdentifier("settings.clearBackdrop")
                } else if store.hasFeaturedBackdropCandidates {
                    Button(L("换一张精选背景")) {
                        KachaHaptics.selection()
                        store.shuffleAmbientFeaturedPhoto()
                    }
                    .accessibilityIdentifier("settings.shuffleBackdrop")
                }
            }
        } header: { Text(L("背景外观")) }
    }
}

private struct SettingsSourceSection: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        Section(L("照片来源")) {
            Text(store.source.title)
            Button(L("刷新照片")) { Task { await store.refresh() } }
            if store.hasLimitedPhotoAccess {
                LimitedPhotoSelectionButton { Text(L("调整可访问的照片")) }
            }
            Button(L("管理照片访问权限")) {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            #if DEBUG
            if store.source == .demo {
                Toggle(L("演示离线状态"), isOn: Binding(get: { store.simulateOffline }, set: { store.simulateOffline = $0 }))
                    .accessibilityIdentifier("home.offline")
            }
            #endif
        }
    }
}

private struct SettingsAboutSection: View {
    @Environment(SupportInformation.self) private var support
    @Environment(AppIconSelection.self) private var icons

    var body: some View {
        Section(L("关于 Pixort")) {
            HStack(spacing: 15) {
                Image(icons.current.sample).resizable().scaledToFit().frame(width: 54, height: 54)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(L("版本 %@", ReleaseConfiguration.version)).font(.subheadline.weight(.semibold))
                    Text(L("照片留在本机，删除前由你确认。")).font(.footnote).foregroundStyle(KachaPalette.secondary)
                }
            }.padding(.vertical, 6)
            NavigationLink { PrivacyPolicyView() } label: { Text(L("隐私政策")) }
                .accessibilityIdentifier("settings.privacy")
            NavigationLink {
                ScrollView {
                    Text(Localization.resourceBundle.url(forResource: "offline-place-data-notices", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "cn-atlas / CTAmap")
                        .font(.footnote).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding()
                }
                .background(KachaAmbientBackdrop())
                .navigationTitle(L("离线地名库与许可"))
            } label: { Text(L("离线地名库与许可")) }
            .accessibilityIdentifier("settings.placeData")
            if let url = ReleaseConfiguration.webURL("supportURL") {
                Link(L("帮助与支持"), destination: url)
            }
            if !support.message.isEmpty {
                Text(support.message).font(.footnote).foregroundStyle(KachaPalette.secondary)
            }
            if let number = ReleaseConfiguration.value("icpFilingNumber"),
               let url = URL(string: "https://beian.miit.gov.cn/") {
                Link(L("App 备案号：%@", number), destination: url)
                    .font(.footnote)
                    .accessibilityIdentifier("settings.icpFilingNumber")
            }
        }
    }
}

private enum PickedBackdropPayload: @unchecked Sendable {
    case data(Data)
    case image(UIImage)
}

/// UIKit-backed PHPickerViewController presented outside SwiftUI Form cells with
/// a no-op `updateUIViewController`, preventing remote-view reloads and visual
/// flickering while background library analysis updates SettingsView's Form.
private struct BackdropPhotoPicker: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    let beginImport: @MainActor () -> UUID
    let onPick: @MainActor (PickedBackdropPayload, UUID) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = 1
        configuration.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        private let parent: BackdropPhotoPicker
        private var handled = false

        init(parent: BackdropPhotoPicker) {
            self.parent = parent
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            guard !handled else { return }
            handled = true
            let provider = results.first?.itemProvider
            let onPick = parent.onPick
            DispatchQueue.main.async { [parent] in
                parent.isPresented = false
            }
            guard let provider else { return }
            let importID = parent.beginImport()
            if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    if let data {
                        Task { @MainActor in onPick(.data(data), importID) }
                    } else if provider.canLoadObject(ofClass: UIImage.self) {
                        provider.loadObject(ofClass: UIImage.self) { object, _ in
                            if let image = object as? UIImage {
                                Task { @MainActor in onPick(.image(image), importID) }
                            }
                        }
                    }
                }
            } else if provider.canLoadObject(ofClass: UIImage.self) {
                provider.loadObject(ofClass: UIImage.self) { object, _ in
                    if let image = object as? UIImage {
                        Task { @MainActor in onPick(.image(image), importID) }
                    }
                }
            }
        }
    }
}

/// Isolate analysis controls and lightweight coverage counting from the rest of
/// SettingsView, without copying or enriching the full library on every render.
private struct SettingsAnalysisSection: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        Section {
            let ignored = store.corrections.count(store.source)
            if ignored > 0 {
                Button(L("恢复已忽略的相似组（%@）", String(ignored))) {
                    store.correctSimilarity(nil, restore: true)
                }.accessibilityIdentifier("settings.restoreSimilarity")
            }
            Toggle(L("自动分析照片"), isOn: Binding(
                get: { store.automaticAnalysisEnabled },
                set: { store.setAutomaticAnalysisEnabled($0) }
            ))
            .disabled(store.deleting)
            .accessibilityIdentifier("settings.automaticAnalysis")
            if store.source == .system {
                if store.energyLimited && store.automaticAnalysisEnabled {
                    Label(L("低电量模式或设备较热，自动分析将在恢复后继续。"), systemImage: "leaf")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if store.analyzing {
                    LibraryAnalysisProgressView(accessibilityPrefix: "settings")
                    Button(L("暂停分析")) { store.stopAnalysis() }
                        .accessibilityIdentifier("settings.pauseAnalysis")
                } else {
                    if store.hasAnalyzed {
                        Text(L("分析已完成")).font(.footnote).foregroundStyle(.secondary)
                            .accessibilityIdentifier("settings.analysisComplete")
                    }
                    Button(store.hasAnalyzed ? L("重新分析重复与相似照片")
                           : store.analysisSnapshot != nil ? L("继续分析重复与相似照片") : L("分析重复与相似照片")) { store.analyze() }
                        .disabled(store.loading || store.deleting || !store.hasCleaningPhotos)
                        .accessibilityIdentifier("settings.analyze")
                }
                SettingsContentAnalysisControls()
            }
        } header: { Text(L("照片分析")) }
          footer: { Text(L("包括重复、相似和内容分类。进度会保存，系统允许时在后台更新。关闭后仍可手动分析。")) }
    }
}

private struct SettingsContentAnalysisControls: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let coverage = store.contentCoverage
        Text(L("已识别 %@ / %@ 张照片", String(coverage.recognized), String(coverage.total)))
            .font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("settings.contentCoverage")
        if store.classifyingContent {
            ProgressView(value: Double(store.contentProcessedCount), total: Double(max(1, store.contentTotalCount))) {
                Text(L("正在识别内容 %@ / %@", String(store.contentProcessedCount), String(store.contentTotalCount)))
            }.accessibilityIdentifier("settings.contentProgress")
            Button(L("暂停内容识别")) { store.stopContentAnalysis() }
        } else {
            Button(L("识别照片内容")) { store.analyzeContent() }
                .disabled(store.loading || store.deleting).accessibilityIdentifier("settings.classifyContent")
        }
    }
}
