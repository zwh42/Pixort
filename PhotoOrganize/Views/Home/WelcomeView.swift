import SwiftUI

/// An invitation to open the library, also useful when access is limited or denied.
/// All the images here are bundled. Opening practice does not touch the user's library.
struct WelcomeView: View {
    enum Access { case new, denied, restricted, empty }
    let access: Access
    let proceed: () -> Void
    let tools: () -> Void
    @State private var practice = false
    @State private var privacy = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(AppStore.self) private var store
    @ScaledMetric(relativeTo: .body) private var minimumReadingSpace: CGFloat = 375

    private var title: String {
        switch access {
        case .new: L("留下喜欢的。")
        case .denied: L("允许访问照片，开始整理")
        case .restricted: L("照片访问受限")
        case .empty: L("这里还没有照片")
        }
    }

    private var message: String {
        switch access {
        case .new: L("右滑保留，左滑标记待删。\n照片在本机分析，删除前由你复核。")
        case .denied: L("请在系统设置中允许访问全部或部分照片。照片留在本机，删除前由你确认。")
        case .restricted: L("此设备限制了照片访问。你仍然可以用样片练习。")
        case .empty: store.hasLimitedPhotoAccess
            ? L("只需选出想整理的照片，随时可以更改。")
            : L("当前没有可访问的照片，可在设置中调整照片权限。")
        }
    }

    private var action: String {
        switch access {
        case .new: L("打开我的相册")
        case .empty: L("管理照片访问权限")
        default: L("打开系统设置")
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let large = typeSize.isAccessibilitySize
            let printHeight = min(proxy.size.height * 0.47, proxy.size.height - minimumReadingSpace)
            ScrollView {
                VStack(spacing: 0) {
                    HStack {
                        IconPickerButton()
                        Spacer()
                        if access == .new {
                            Button { privacy = true } label: {
                                Label(L("隐私政策"), systemImage: "hand.raised")
                                    .font(.footnote.weight(.medium)).frame(minHeight: 44)
                                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                            }.accessibilityIdentifier("welcome.privacy")
                        } else {
                            advancedButton(tools).kachaControl(in: Circle())
                        }
                    }
                    .padding(.horizontal, 22)
                    Spacer(minLength: 12)
                    PhotoPrints(items: [DemoLibrary.photos[0], DemoLibrary.photos[6], DemoLibrary.photos[7]])
                        .frame(maxWidth: .infinity)
                        .frame(height: max(184, min(394, printHeight)))
                        .padding(.horizontal, 8)
                    Spacer(minLength: 20)
                    VStack(spacing: 14) {
                        Text(title)
                            .font(.system(.largeTitle, design: .serif, weight: .bold))
                            .lineLimit(access == .new && typeSize <= .large ? 1 : nil)
                            .minimumScaleFactor(0.8)
                            .foregroundStyle(KachaPalette.ink)
                            .accessibilityAddTraits(.isHeader)
                        Text(message)
                            .font(.body).foregroundStyle(KachaPalette.secondary)
                            .fixedSize(horizontal: false, vertical: true).lineSpacing(4)
                            .accessibilityIdentifier(access == .empty ? "home.emptyLibrary" : "welcome.explanation")
                    }
                    .frame(maxWidth: 330)
                    .padding(.horizontal, 28)
                    .multilineTextAlignment(.center)
                    Spacer(minLength: 26)
                    VStack(spacing: 10) {
                        if access == .empty && store.hasLimitedPhotoAccess {
                            LimitedPhotoSelectionButton {
                                Label(L("选择照片"), systemImage: "photo.badge.plus")
                                    .font(.headline).frame(maxWidth: .infinity, minHeight: 34)
                            }
                            .buttonStyle(KachaButtonStyle(emphasis: .primary))
                        } else if access != .restricted {
                            Button(action: proceed) {
                                HStack(spacing: 10) {
                                    if store.starting { ProgressView().tint(KachaPalette.onAccent) }
                                    Text(action).font(.headline)
                                    if !large { Image(systemName: "arrow.right").font(.subheadline.bold()) }
                                }
                                .frame(maxWidth: .infinity, minHeight: 34)
                            }
                            .buttonStyle(KachaButtonStyle(emphasis: .primary))
                            .accessibilityIdentifier(access == .new ? "welcome.library" : "home.permissionSettings")
                        }
                        Button { practice = true } label: {
                            Label(L("用样片练习"), systemImage: "hand.draw")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .accessibilityIdentifier("welcome.practice")
                    }
                    .disabled(store.starting)
                    .padding(.horizontal, 26)
                }
                .padding(.vertical, 12)
                .frame(minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .foregroundStyle(KachaPalette.accent)
        .background(KachaPalette.canvas)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $practice) { SortingPracticeView() }
        .sheet(isPresented: $privacy) {
            NavigationStack {
                PrivacyPolicyView()
                    .toolbar { Button(L("完成")) { privacy = false } }
            }
        }
    }
}

struct PixortSignature: View {
    @Environment(AppIconSelection.self) private var icons

    var body: some View {
        HStack(spacing: 7) {
            Image(icons.current.mark)
                .resizable().interpolation(.high).scaledToFit()
                .frame(width: 36, height: 36)
                .accessibilityHidden(true)
            Text(L("图甄"))
                .font(.system(.title2, design: .rounded, weight: .bold))
                .foregroundStyle(KachaPalette.ink)
                .lineLimit(1)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

/// The opening scene uses sample prints. A completed round uses only photos
/// the person kept. All three use small previews, without recording views.
struct PhotoPrints: View {
    let items: [PhotoItem]
    @Environment(AppIconSelection.self) private var icons
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spread = false

    var body: some View {
        GeometryReader { proxy in
            let w = min(proxy.size.height * 0.69, proxy.size.width * 0.51)
            let h = w * 1.24
            ZStack {
                if items.count >= 2 {
                    print(items[1], w, h)
                        .rotationEffect(.degrees(spread ? -15 : -3))
                        .offset(x: spread ? -w * (items.count == 2 ? 0.16 : 0.29) : 0, y: -w * 0.02)
                }
                if items.count >= 3 {
                    print(items[2], w, h)
                        .rotationEffect(.degrees(spread ? 14 : 2))
                        .offset(x: spread ? w * 0.30 : 0, y: w * 0.04)
                }
                if let first = items.first {
                    print(first, w, h)
                        .rotationEffect(.degrees(spread ? (items.count == 2 ? 7 : -3) : 0))
                        .offset(x: spread && items.count == 2 ? w * 0.16 : 0, y: -w * 0.02)
                } else {
                    Image(icons.current.mark).resizable().scaledToFit().frame(width: w, height: w)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.65, bounce: 0.13)) { spread = true }
        }
    }

    private func print(_ item: PhotoItem, _ w: CGFloat, _ h: CGFloat) -> some View {
        let edge = w * 0.034
        return PhotoImage(photo: item, thumbnailSize: 560)
            .frame(width: w - edge * 2, height: h - edge * 3.8)
            .clipShape(.rect(cornerRadius: w * 0.04))
            .padding(edge).padding(.bottom, edge * 1.8)
            .background(Color(white: 0.995), in: .rect(cornerRadius: w * 0.065))
            .shadow(color: .black.opacity(0.09), radius: 3, y: 2)
            .shadow(color: KachaPalette.shadow, radius: w * 0.06, y: w * 0.045)
    }
}
