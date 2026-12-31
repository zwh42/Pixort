import SwiftUI

/// A shortcut on the welcome screen works before Photos access is granted.
struct IconPickerButton: View {
    @State private var presented = false

    var body: some View {
        Button { presented = true } label: {
            PixortSignature().frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(KachaPressStyle())
        .accessibilityLabel(L("图甄，选择 App 图标"))
        .accessibilityIdentifier("welcome.icons")
        .sheet(isPresented: $presented) {
            NavigationStack {
                IconPickerView()
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button(L("关闭"), systemImage: "xmark") { presented = false }
                                .labelStyle(.iconOnly)
                                .accessibilityIdentifier("icons.done")
                        }
                    }
            }
            .tint(KachaPalette.accent)
        }
    }
}

private extension PixortIcon {
    var caption: String {
        switch self {
        case .beacon: L("玻璃里的手绘相册，封面是一座红白灯塔。")
        case .keepsake: L("一卷底片，弯成一颗心。")
        case .silver: L("银色机身，镜头里留着一束光。")
        case .wink: L("小猫眨一下眼，快门也响了一声。")
        case .shore: L("两张相片叠在一起，月亮落在远山。")
        }
    }

    var reflectedLight: Color {
        switch self {
        case .beacon: Color(red: 0.43, green: 0.55, blue: 0.72)
        case .keepsake: Color(red: 0.90, green: 0.53, blue: 0.41)
        case .silver: Color(red: 0.49, green: 0.60, blue: 0.70)
        case .wink: Color(red: 0.67, green: 0.52, blue: 0.73)
        case .shore: Color(red: 0.45, green: 0.60, blue: 0.57)
        }
    }
}

struct IconPickerView: View {
    @Environment(AppIconSelection.self) private var icons
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var preview: PixortIcon?
    @State private var lighting: ColorScheme?
    @State private var failed = false

    private var selected: PixortIcon { preview ?? icons.current }

    private var appearance: ColorScheme { lighting ?? scheme }

    var body: some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            let size = min(252, max(124, height * (typeSize.isAccessibilitySize ? 0.20 : 0.33)))
            ScrollView {
                VStack(spacing: 0) {
                    Picker(L("预览外观"), selection: Binding(get: { appearance }, set: { lighting = $0 })) {
                        Text(L("浅色预览")).tag(ColorScheme.light)
                        Text(L("深色预览")).tag(ColorScheme.dark)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 234)
                    .accessibilityIdentifier("icons.appearance")
                    Spacer(minLength: 8)
                    gallery(size: size)
                    VStack(spacing: 8) {
                        Text(selected.title)
                            .font(.system(.title, design: .serif, weight: .semibold))
                            .minimumScaleFactor(0.83).lineLimit(2)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("icons.name")
                        Text(selected.caption).font(.subheadline)
                            .foregroundStyle(KachaPalette.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 24)
                    Spacer(minLength: 24)
                    choices
                    Spacer(minLength: 24)
                    applyButton
                }
                .frame(minHeight: height - 36)
                .padding(.top, 12).padding(.bottom, 24)
                .multilineTextAlignment(.center)
                .foregroundStyle(KachaPalette.ink)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(KachaPalette.canvas)
        .navigationTitle(L("App 图标")).navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(KachaPalette.canvas, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(appearance, for: .navigationBar)
        // Only the gallery changes its lighting. The app's appearance and
        // the user's Home Screen preferences stay untouched.
        .environment(\.colorScheme, appearance)
        .onAppear { icons.refresh() }
        .interactiveDismissDisabled(icons.changing)
        .alert(L("未能更换图标"), isPresented: $failed) {
            Button(L("知道了"), role: .cancel) {}
        } message: {
            Text(L("请稍后再试。"))
        }
    }

    private func gallery(size: CGFloat) -> some View {
        TabView(selection: Binding(get: { selected }, set: { preview = $0 })) {
            ForEach(PixortIcon.allCases) { icon in
                Image(icon.sample).resizable().scaledToFit()
                    .frame(width: size, height: size)
                    .shadow(color: .black.opacity(appearance == .dark ? 0.20 : 0.13), radius: size * 0.06, y: size * 0.055)
                    .accessibilityLabel(icon.title)
                    .tag(icon)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .frame(height: size + 56)
        .disabled(icons.changing)
        .background {
            RadialGradient(colors: [selected.reflectedLight.opacity(0.24), .clear],
                           center: .center, startRadius: 0, endRadius: size)
                .padding(.vertical, -60)
                .allowsHitTesting(false)
        }
    }

    private var choices: some View {
        let rows = typeSize >= .accessibility2
        let columns = rows ? 1 : typeSize >= .xxLarge ? 3 : 5
        let layout = rows ? AnyLayout(HStackLayout(spacing: 20)) : AnyLayout(VStackLayout(spacing: 16))
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: columns),
                         alignment: .center, spacing: rows ? 24 : 18) {
            ForEach(PixortIcon.allCases) { icon in
                Button {
                    KachaHaptics.selection()
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.24)) { preview = icon }
                } label: {
                    layout {
                        Image(icon.sample).resizable().interpolation(.high).aspectRatio(1, contentMode: .fit)
                            .frame(maxWidth: 60)
                            .printSelection(selected == icon, radius: 13)
                            .overlay(alignment: .bottom) {
                                if icons.current == icon {
                                    HStack(spacing: 2) {
                                        Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy))
                                        Text(L("当前")).font(.system(size: 11, weight: .semibold))
                                    }
                                    .foregroundStyle(KachaPalette.onAccent)
                                    .padding(.horizontal, 6).padding(.vertical, 3)
                                    .background(KachaPalette.actionFill, in: Capsule())
                                    .background(KachaPalette.canvas, in: Capsule().inset(by: -1.5))
                                    .fixedSize().offset(y: 9)
                                }
                            }
                        Text(icon.title)
                            .font(.caption.weight(selected == icon ? .bold : .regular))
                            .foregroundStyle(selected == icon ? KachaPalette.ink : KachaPalette.secondary)
                            .multilineTextAlignment(rows ? .leading : .center)
                            .lineLimit(rows ? nil : 1)
                            .minimumScaleFactor(0.85)
                            .fixedSize(horizontal: false, vertical: true)
                        if rows { Spacer(minLength: 0) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(KachaPressStyle())
                .accessibilityLabel(icon.title)
                .accessibilityValue(icons.current == icon ? L("当前图标") : "")
                .accessibilityAddTraits(selected == icon ? .isSelected : [])
                .accessibilityIdentifier("icons.choice." + icon.id)
            }
        }
        .disabled(icons.changing)
        .frame(maxWidth: 420)
        .padding(.horizontal, 24)
    }

    @ViewBuilder private var applyButton: some View {
        if icons.supported {
            let design = selected
            Button {
                Task {
                    do { try await icons.apply(design) }
                    catch { failed = true }
                }
            } label: {
                Group {
                    if icons.changing { ProgressView() }
                    else if icons.current == design {
                        Label(L("当前图标"), systemImage: "checkmark")
                    } else {
                        Text(L("使用「%@」", design.title))
                    }
                }
                .font(.headline).frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(KachaButtonStyle(emphasis: .primary))
            .disabled(icons.current == design || icons.changing)
            .accessibilityIdentifier("icons.apply")
            .padding(.horizontal, 26)
        } else {
            Text(L("此设备仅支持预览图标。"))
                .font(.footnote).foregroundStyle(KachaPalette.secondary)
        }
    }
}
