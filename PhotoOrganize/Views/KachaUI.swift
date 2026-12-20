import SwiftUI
import UIKit

enum KachaPalette {
    private static func dynamic(light: UInt32, lightAlpha: CGFloat = 1,
                                dark: UInt32, darkAlpha: CGFloat = 1) -> Color {
        Color(UIColor { traits in
            let isDark = traits.userInterfaceStyle == .dark
            let hex = isDark ? dark : light
            let opaque = traits.accessibilityContrast == .high || UIAccessibility.isReduceTransparencyEnabled
            let alpha = opaque && (lightAlpha > 0.5 && darkAlpha > 0.5) ? 1 : (isDark ? darkAlpha : lightAlpha)
            return UIColor(
                red: CGFloat((hex >> 16) & 255) / 255,
                green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255,
                alpha: alpha
            )
        })
    }

    static let canvas = dynamic(light: 0xE5EBEB, dark: 0x172129)
    static let sky = dynamic(light: 0x9BC8DE, dark: 0x23445B)
    static let ice = dynamic(light: 0xD7EAF3, dark: 0x263A46)
    static let pearl = dynamic(light: 0xF3F2E9, dark: 0x292E30)
    static let honey = dynamic(light: 0xE8C678, dark: 0x58482F)
    static let elevated = dynamic(light: 0xFCFDFD, dark: 0x292F35)
    static let glassRow = dynamic(light: 0xFFFFFF, lightAlpha: 0.72, dark: 0x242C33, darkAlpha: 0.87)
    static let surface = dynamic(light: 0xE4EAEB, dark: 0x343D44)
    static let ink = dynamic(light: 0x131A20, dark: 0xF6F8FA)
    static let secondary = dynamic(light: 0x43515B, dark: 0xC5D0D7)
    static let tertiary = dynamic(light: 0x596770, dark: 0xA9B5BD)
    static let rule = dynamic(light: 0x354954, lightAlpha: 0.15, dark: 0xDFEDF4, darkAlpha: 0.15)
    static let rim = dynamic(light: 0xFFFFFF, lightAlpha: 0.90, dark: 0xDFEFF9, darkAlpha: 0.33)
    static let hairline = dynamic(light: 0x344853, lightAlpha: 0.12, dark: 0xDBEAF4, darkAlpha: 0.18)
    static let shadow = dynamic(light: 0x394858, lightAlpha: 0.12, dark: 0x000509, darkAlpha: 0.26)

    static let accent = dynamic(light: 0x203C4B, dark: 0xC0E1F4)
    static let actionFill = dynamic(light: 0x19242B, dark: 0xD7EBF5)
    static let onAccent = dynamic(light: 0xFFFFFF, dark: 0x10232E)
    static let accentSoft = dynamic(light: 0xC9E4F0, dark: 0x334B59)
    static let indigo = dynamic(light: 0x295A72, dark: 0xAACFE6)
    static let indigoSoft = dynamic(light: 0xD6E8F0, dark: 0x31444F)
    static let warm = dynamic(light: 0x774809, dark: 0xF5CB79)
    static let warmSoft = dynamic(light: 0xFFDB8E, dark: 0x4E3D24)
    static let danger = dynamic(light: 0xA12D37, dark: 0xFFABB1)
    static let dangerFill = dynamic(light: 0xA72736, dark: 0xA43040)
    static let dangerSoft = dynamic(light: 0xF9E2DF, dark: 0x503337)
}

struct KachaAmbientBackdrop: View {
    var overridePhoto: PhotoItem? = nil
    @Environment(AppStore.self) private var store: AppStore?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var activePhoto: PhotoItem? {
        guard let store, store.photoBackdropEnabled, store.customBackdropImage == nil else { return nil }
        return overridePhoto ?? store.ambientFeaturedPhoto
    }

    var body: some View {
        ZStack(alignment: .top) {
            if reduceTransparency {
                KachaPalette.canvas
            } else {
                MeshGradient(width: 3, height: 3,
                    points: [[0, 0], [0.5, 0], [1, 0],
                             [0, 0.5], [0.48, 0.56], [1, 0.5],
                             [0, 1], [0.5, 1], [1, 1]],
                    colors: [KachaPalette.ice, KachaPalette.canvas, KachaPalette.pearl,
                             KachaPalette.sky, KachaPalette.ice, KachaPalette.honey,
                             KachaPalette.ice, KachaPalette.pearl, KachaPalette.canvas])
            }

            if let store, store.photoBackdropEnabled, !reduceTransparency {
                if let custom = store.customBackdropImage {
                    ambientWash {
                        Image(uiImage: custom)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    }
                    .id(store.customBackdropRevision)
                    .transition(.opacity)
                } else if let photo = activePhoto {
                    ambientWash {
                        PhotoImage(photo: photo, fit: false, allowNetwork: false, thumbnailSize: 96)
                    }
                    .id(photo.id)
                    .transition(.opacity)
                }
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: store?.photoBackdropEnabled)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: activePhoto?.id)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: store?.customBackdropRevision)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func ambientWash<Content: View>(@ViewBuilder _ content: @escaping () -> Content) -> some View {
        GeometryReader { geo in
            content()
                .frame(width: geo.size.width, height: min(geo.size.height * 0.52, 420))
                .scaleEffect(1.35)
                .saturation(colorScheme == .dark ? 0.95 : 0.85)
                .blur(radius: 36)
                .opacity(colorScheme == .dark ? 0.24 : 0.22)
                .clipped()
                .mask {
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0),
                            .init(color: .black.opacity(0.65), location: 0.48),
                            .init(color: .clear, location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .drawingGroup()
        }
    }
}

/// Calibrated Taptic Engine cues for crisp, non-fatiguing feedback during sorting.
@MainActor
enum KachaHaptics {
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let selectionGenerator = UISelectionFeedbackGenerator()
    private static let notification = UINotificationFeedbackGenerator()

    static func selection() { selectionGenerator.selectionChanged() }
    static func detent() { light.impactOccurred(intensity: 0.65) }
    static func keep() { soft.impactOccurred(intensity: 0.85) }
    static func delete() { rigid.impactOccurred(intensity: 0.68) }
    static func undo() { light.impactOccurred(intensity: 0.5) }
    static func success() { notification.notificationOccurred(.success) }
    static func combo() {
        medium.impactOccurred(intensity: 0.72)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(70))
            light.impactOccurred(intensity: 0.8)
        }
    }
    static func celebrate() {
        notification.notificationOccurred(.success)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(110))
            soft.impactOccurred(intensity: 0.85)
        }
    }
}

/// Precision slim progress track.
struct KachaProgressBar: View {
    let value: Double
    let total: Double
    var tint: Color = KachaPalette.accent
    var track: Color = KachaPalette.surface
    var height: CGFloat = 4
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var fraction: Double {
        guard total > 0 else { return 0 }
        return min(1, max(0, value / total))
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(track)
                Capsule(style: .continuous)
                    .fill(tint)
                    .animation(nil, value: tint)
                    .frame(width: max(fraction > 0 ? height : 0, geometry.size.width * fraction))
                    .animation(reduceMotion ? nil : .spring(duration: 0.34, bounce: 0.05), value: fraction)
            }
        }
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityValue(Text(fraction.formatted(.percent.precision(.fractionLength(0)).locale(AppLanguage.shared.locale))))
    }
}

/// Multi-segment precision analytics bar showing decided vs. deferred ratios.
struct KachaSegmentedProgressBar: View {
    let decided: Int
    let later: Int
    let total: Int
    var height: CGFloat = 6
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var decidedFraction: Double {
        guard total > 0 else { return 0 }
        return min(1, max(0, Double(decided) / Double(total)))
    }

    private var laterFraction: Double {
        guard total > 0 else { return 0 }
        return min(max(0, 1 - decidedFraction), max(0, Double(later) / Double(total)))
    }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(KachaPalette.surface)
                HStack(spacing: 2) {
                    if decidedFraction > 0 {
                        Capsule(style: .continuous)
                            .fill(KachaPalette.accent)
                            .frame(width: max(height, width * decidedFraction))
                    }
                    if laterFraction > 0 {
                        Capsule(style: .continuous)
                            .fill(KachaPalette.warm)
                            .frame(width: max(height, width * laterFraction))
                    }
                }
                .animation(reduceMotion ? nil : .spring(duration: 0.36, bounce: 0.05), value: decidedFraction)
                .animation(reduceMotion ? nil : .spring(duration: 0.36, bounce: 0.05), value: laterFraction)
            }
        }
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityValue(Text(decidedFraction.formatted(.percent.precision(.fractionLength(0)).locale(AppLanguage.shared.locale))))
    }
}

/// Minimal hairline progress ring.
struct KachaProgressRing: View {
    let fraction: Double
    var tint: Color = KachaPalette.accent
    var secondaryTint: Color? = nil
    var track: Color = KachaPalette.surface
    var lineWidth: CGFloat = 3.5
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var clamped: Double { min(1, max(0, fraction)) }

    var body: some View {
        ZStack {
            Circle()
                .stroke(track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: clamped)
                .stroke(
                    tint,
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .spring(duration: 0.4, bounce: 0.05), value: clamped)
        }
        .accessibilityHidden(true)
    }
}

/// Lightweight, self-stopping celebratory confetti burst rendered in Canvas.
/// Honors Reduce Motion automatically so celebrations stay subtle and accessible.
struct KachaConfettiView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var startedAt: Date?
    @State private var finished = false
    private static let duration = 2.0

    private struct Piece {
        let seed: Double
        let angle: Double
        let speed: Double
        let spin: Double
        let size: CGSize
        let colorIndex: Int
        let isCircle: Bool
    }

    private static let pieces: [Piece] = (0..<28).map { index in
        let t = Double(index) / 28.0
        let angle = -Double.pi * (0.18 + 0.64 * t) + sin(Double(index) * 2.3) * 0.16
        let speed = 150 + Double((index * 53) % 170)
        let spin = (index.isMultiple(of: 2) ? 1.0 : -1.0) * (3.0 + Double(index % 4))
        let w: CGFloat = CGFloat(5 + (index % 4))
        let h: CGFloat = CGFloat(index.isMultiple(of: 3) ? w : w * 0.55)
        return Piece(seed: Double(index) * 1.7, angle: angle, speed: speed, spin: spin,
                     size: CGSize(width: w, height: h), colorIndex: index % 3, isCircle: index.isMultiple(of: 4))
    }

    var body: some View {
        ZStack {
            if !reduceMotion, !finished, let startedAt {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
                    let elapsed = max(0, context.date.timeIntervalSince(startedAt))
                    Canvas { graphics, size in
                        let colors: [Color] = [
                            KachaPalette.accent,
                            KachaPalette.warm,
                            KachaPalette.indigo
                        ]
                        let origin = CGPoint(x: size.width * 0.5, y: size.height * 0.22)
                        let gravity = 460.0
                        let fade = max(0, min(1, (Self.duration - elapsed) / 0.65))
                        for piece in Self.pieces {
                            let vx = cos(piece.angle) * piece.speed
                            let vy = sin(piece.angle) * piece.speed
                            let drag = 1 - min(0.32, elapsed * 0.14)
                            let x = origin.x + vx * elapsed * drag + sin(elapsed * 5 + piece.seed) * 5
                            let y = origin.y + vy * elapsed + 0.5 * gravity * elapsed * elapsed
                            var copy = graphics
                            copy.opacity = fade * 0.85
                            copy.translateBy(x: x, y: y)
                            copy.rotate(by: .radians(elapsed * piece.spin))
                            let rect = CGRect(x: -piece.size.width / 2, y: -piece.size.height / 2,
                                              width: piece.size.width, height: piece.size.height)
                            let path = piece.isCircle ? Path(ellipseIn: rect)
                                : Path(roundedRect: rect, cornerRadius: 1.5)
                            copy.fill(path, with: .color(colors[piece.colorIndex]))
                        }
                    }
                }
            }
        }
        .task(id: reduceMotion) {
            guard !reduceMotion, !finished else { return }
            let start = startedAt ?? Date()
            startedAt = start
            let remaining = max(0, Self.duration - Date().timeIntervalSince(start))
            do { try await Task.sleep(for: .seconds(remaining)) } catch { return }
            finished = true
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Crisp monochromatic / tinted architectural icon badge.
struct KachaIconBadge: View {
    enum Tone { case neutral, accent, indigo, warm, danger }
    let symbol: String
    var tone: Tone = .neutral
    var size: CGFloat = 34

    private var background: Color {
        switch tone {
        case .neutral: KachaPalette.surface
        case .accent: KachaPalette.accentSoft
        case .indigo: KachaPalette.indigoSoft
        case .warm: KachaPalette.warmSoft
        case .danger: KachaPalette.dangerSoft
        }
    }

    private var foreground: Color {
        switch tone {
        case .neutral: KachaPalette.ink
        case .accent: KachaPalette.accent
        case .indigo: KachaPalette.indigo
        case .warm: KachaPalette.warm
        case .danger: KachaPalette.danger
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        Image(systemName: symbol)
            .font(.system(size: size * 0.44, weight: .semibold))
            .foregroundStyle(foreground)
            .frame(width: size, height: size)
            .background(background, in: shape)
            .accessibilityHidden(true)
    }
}

/// A light-catching edge lets a still content panel pick up the canvas colors.
struct KachaCardModifier: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background {
                shape.fill(reduceTransparency ? KachaPalette.elevated : KachaPalette.glassRow)
            }
            .overlay {
                shape.strokeBorder(LinearGradient(colors: [KachaPalette.rim, KachaPalette.hairline, KachaPalette.rim],
                                                  startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .shadow(color: KachaPalette.shadow, radius: 8, y: 3)
    }
}

private struct KachaControlSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    let tint: Color?
    let interactive: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(tint ?? KachaPalette.elevated, in: shape)
                .overlay { shape.strokeBorder(KachaPalette.hairline, lineWidth: 1).allowsHitTesting(false) }
        } else {
            content.glassEffect(.regular.tint(tint).interactive(interactive), in: shape)
        }
    }
}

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

struct KachaButtonStyle: ButtonStyle {
    enum Emphasis { case primary, secondary, destructive, caution }
    var emphasis: Emphasis = .secondary
    // Short interaction locks should not flash a filled button into gray.
    var preservesEnabledAppearance = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let visuallyEnabled = isEnabled || preservesEnabledAppearance
        let filled = (emphasis == .primary || emphasis == .destructive) && visuallyEnabled
        let fill = filled ? (emphasis == .destructive ? KachaPalette.dangerFill : KachaPalette.actionFill) : nil
        let ink = filled ? (emphasis == .destructive ? Color.white : KachaPalette.onAccent)
                         : (emphasis == .caution && visuallyEnabled ? KachaPalette.danger : KachaPalette.ink)
        configuration.label
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16).padding(.vertical, 11)
            .frame(minHeight: 48)
            .foregroundStyle(visuallyEnabled ? ink : KachaPalette.secondary)
            .kachaControl(in: Capsule(), tint: visuallyEnabled ? fill : KachaPalette.surface,
                          interactive: isEnabled && !reduceMotion)
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.88 : 1)
    }
}

/// Shared tactile feedback for custom rows and cards without moving hit targets.
struct KachaPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.982 : 1)
            .opacity(configuration.isPressed ? 0.86 : 1)
            .animation(reduceMotion ? nil : .spring(duration: 0.18, bounce: 0.1), value: configuration.isPressed)
    }
}

struct KachaSectionTitle: View {
    let title: String
    var font: Font? = nil
    var body: some View {
        Text(title)
            .font(font ?? .caption.weight(.semibold))
            .foregroundStyle(KachaPalette.secondary)
            .tracking(0.3)
            .textCase(nil)
            .accessibilityAddTraits(.isHeader)
    }
}

struct KachaPropertyRow: View {
    let symbol: String
    let title: String
    let value: String
    var subtitle: String? = nil
    var showsChevron = true
    var badgeTone: KachaIconBadge.Tone = .neutral
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            if !typeSize.isAccessibilitySize || subtitle?.isEmpty == false {
                KachaIconBadge(symbol: symbol, tone: badgeTone, size: 32)
            }
            if let subtitle, !subtitle.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(KachaPalette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(KachaPalette.secondary)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !value.isEmpty {
                    Text(value)
                        .font(.subheadline).monospacedDigit()
                        .foregroundStyle(KachaPalette.secondary)
                }
            } else {
                (typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                 : AnyLayout(HStackLayout(spacing: 10))) {
                    Text(title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(KachaPalette.ink)
                        .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
                        .layoutPriority(1)
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
                    if !value.isEmpty {
                        Text(value)
                            .font(.subheadline)
                            .foregroundStyle(KachaPalette.secondary)
                            .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                            .minimumScaleFactor(0.88)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(KachaPalette.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 46)
        .contentShape(Rectangle())
    }
}

struct KachaListStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .toolbarBackground(.hidden, for: .navigationBar)
            .listSectionSpacing(18)
            .environment(\.defaultMinListRowHeight, 48)
            .background(KachaAmbientBackdrop())
            .foregroundStyle(KachaPalette.ink)
    }
}

extension View {
    func kachaControl<S: InsettableShape>(in shape: S, tint: Color? = nil, interactive: Bool = true) -> some View {
        modifier(KachaControlSurface(shape: shape, tint: tint, interactive: interactive))
    }

    func kachaDock() -> some View {
        // The backing keeps scrolling text from showing through the space between controls.
        self.background(.regularMaterial, in: .rect(cornerRadius: 28))
            .overlay {
                RoundedRectangle(cornerRadius: 28).strokeBorder(KachaPalette.rim, lineWidth: 0.75)
                    .allowsHitTesting(false)
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
    }

    func kachaList() -> some View { modifier(KachaListStyle()) }
    func kachaCard(cornerRadius: CGFloat = 18) -> some View {
        modifier(KachaCardModifier(cornerRadius: cornerRadius))
    }
}
