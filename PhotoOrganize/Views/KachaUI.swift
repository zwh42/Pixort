import SwiftUI
import UIKit

enum KachaTypography {
    static func heading(size: CGFloat, relativeTo style: Font.TextStyle, fallback: Font) -> Font {
        AppLanguage.shared.code == "zh-Hans"
            ? .system(size: size, weight: .bold, design: .rounded)
            : fallback
    }

    static func editorial(size: CGFloat, relativeTo style: Font.TextStyle, fallback: Font) -> Font {
        AppLanguage.shared.code == "zh-Hans"
            ? .custom("SourceHanSerifCN-Regular", size: size, relativeTo: style)
            : fallback
    }
}

/// Bright Glassmorphism palette inspired by modern translucent file-manager dashboards
/// and airy travel-discovery surfaces. Designed exclusively for crisp, luminous light mode
/// with high-contrast deep slate ink and pastel refractive glass tints.
enum KachaPalette {
    private static func rgb(_ hex: UInt32, alpha: CGFloat = 1) -> Color {
        Color(
            red: Double((hex >> 16) & 255) / 255,
            green: Double((hex >> 8) & 255) / 255,
            blue: Double(hex & 255) / 255,
            opacity: Double(alpha)
        )
    }

    // Luminous base & glass surface fills
    static let canvas = rgb(0xF2F6FF)
    static let elevated = rgb(0xFFFFFF, alpha: 0.72)
    static let glassRow = rgb(0xFFFFFF, alpha: 0.64)
    static let surface = rgb(0xE9EFFB, alpha: 0.78)
    static let ink = rgb(0x13192B)
    static let secondary = rgb(0x525D78)
    static let rule = rgb(0xD3DCF0, alpha: 0.75)
    static let hairline = rgb(0xFFFFFF, alpha: 0.82)
    static let shadow = rgb(0x283C75, alpha: 0.09)

    // Primary emerald accent (keeps clean green dominance for primary CTA & accessibility)
    static let accent = rgb(0x0D946F)
    static let accentBright = rgb(0x1EC293)
    static let actionFill = rgb(0x0D946F)
    static let accentSoft = rgb(0xDDF9F0, alpha: 0.85)
    static let onAccent = rgb(0xFFFFFF)

    // Refractive indigo / sky-violet smart discovery accent
    static let indigo = rgb(0x4F52EA)
    static let indigoBright = rgb(0x7C7EFF)
    static let indigoSoft = rgb(0xEAEBFF, alpha: 0.85)

    // Warm sunset apricot & coral danger accents
    static let warm = rgb(0xE06220)
    static let warmSoft = rgb(0xFFEEE0, alpha: 0.88)
    static let danger = rgb(0xD92B4B)
    static let dangerFill = rgb(0xD92B4B)
    static let dangerSoft = rgb(0xFFE8ED, alpha: 0.88)

    // Bright glass hero & tinted pastel card tokens
    static let featurePanel = rgb(0xFFFFFF, alpha: 0.76)
    static let featureInset = rgb(0xFFFFFF, alpha: 0.56)
    static let onFeature = rgb(0x13192B)
    static let onFeatureMuted = rgb(0x4F5B78)

    static let featureMint = rgb(0xC9F5E7, alpha: 0.62)
    static let featureMintInk = rgb(0x0A4B3A)
    static let featurePink = rgb(0xDCE0FF, alpha: 0.62)
    static let featurePinkInk = rgb(0x272B6B)
    static let featurePeach = rgb(0xFFE7D3, alpha: 0.65)
    static let featurePeachInk = rgb(0x733210)
    static let onFeatureColor = rgb(0x13192B)

    // Ambient orb colors for luminous glass refraction
    static let orbBlue = rgb(0x7CA8FF, alpha: 0.36)
    static let orbMint = rgb(0x5EEAD4, alpha: 0.34)
    static let orbViolet = rgb(0xC4B5FD, alpha: 0.36)
    static let orbPeach = rgb(0xFDBA8C, alpha: 0.28)

    static var glassBorderGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color.white.opacity(0.96),
                Color.white.opacity(0.54),
                rgb(0xB8C7E8, alpha: 0.34)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static var primaryGradient: LinearGradient {
        LinearGradient(
            colors: [accentBright, accent],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static var heroTintGradient: LinearGradient {
        LinearGradient(
            colors: [
                rgb(0xEEF4FF, alpha: 0.72),
                rgb(0xF6F2FF, alpha: 0.64),
                rgb(0xE8FBF4, alpha: 0.72)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

/// Frosted glass backdrop driven by the user's own photos:
/// 1. When disabled in Settings (or when the library has no favorite photos), falls back to
///    a crisp, minimalist pure-white frosted-glass canvas.
/// 2. When enabled, prefers the user's custom picked wallpaper photo if set; otherwise uses
///    the active swipe photo (`overridePhoto`) or a randomly selected favorite photo,
///    heavily Gaussian-blurred and glazed with bright frosted glass.
struct KachaAmbientBackdrop: View {
    var overridePhoto: PhotoItem? = nil
    @Environment(AppStore.self) private var store: AppStore?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var activePhoto: PhotoItem? {
        guard let store, store.photoBackdropEnabled, store.customBackdropImage == nil else { return nil }
        return overridePhoto ?? store.ambientFeaturedPhoto
    }

    var body: some View {
        ZStack {
            pureWhiteBackdrop

            if let store, store.photoBackdropEnabled {
                if let custom = store.customBackdropImage {
                    blurredPhotoLayer {
                        Image(uiImage: custom)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    }
                    .id(store.customBackdropRevision)
                    .transition(.opacity)
                } else if let photo = activePhoto {
                    blurredPhotoLayer {
                        PhotoImage(photo: photo, fit: false, allowNetwork: false, thumbnailSize: 240)
                    }
                    .id(photo.id)
                    .transition(.opacity)
                }
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.45), value: store?.photoBackdropEnabled)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.45), value: activePhoto?.id)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: store?.customBackdropRevision)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var pureWhiteBackdrop: some View {
        LinearGradient(
            colors: [
                Color(red: 0.99, green: 0.995, blue: 1.00),
                Color(red: 0.955, green: 0.965, blue: 0.985),
                Color(red: 0.98, green: 0.985, blue: 0.995)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private func blurredPhotoLayer<Content: View>(@ViewBuilder _ content: @escaping () -> Content) -> some View {
        GeometryReader { geo in
            ZStack {
                content()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .scaleEffect(1.28)
                    .saturation(1.18)
                    .blur(radius: 44)
                    .clipped()

                if !reduceTransparency {
                    Rectangle().fill(.ultraThinMaterial)
                }

                LinearGradient(
                    colors: [
                        Color.white.opacity(reduceTransparency ? 0.72 : 0.36),
                        Color.white.opacity(reduceTransparency ? 0.76 : 0.42),
                        Color.white.opacity(reduceTransparency ? 0.80 : 0.48)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
    }
}

/// Physical Taptic Engine cues tuned for joyful sorting momentum, streak combos,
/// gentle undo ticks, and rewarding round celebrations.
@MainActor
enum KachaHaptics {
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let selectionGenerator = UISelectionFeedbackGenerator()
    private static let notification = UINotificationFeedbackGenerator()

    static func selection() { selectionGenerator.selectionChanged() }
    static func detent() { light.impactOccurred(intensity: 0.7) }
    static func keep() { soft.impactOccurred(intensity: 0.9) }
    static func delete() { rigid.impactOccurred(intensity: 0.72) }
    static func undo() { light.impactOccurred(intensity: 0.55) }
    static func success() { notification.notificationOccurred(.success) }
    static func combo() {
        medium.impactOccurred(intensity: 0.8)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(75))
            light.impactOccurred(intensity: 0.9)
        }
    }
    static func celebrate() {
        notification.notificationOccurred(.success)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            soft.impactOccurred(intensity: 0.95)
        }
    }
}

/// Smooth capsule progress bar with frosted glass track and luminous gradient fill.
struct KachaProgressBar: View {
    let value: Double
    let total: Double
    var tint: Color = KachaPalette.accent
    var track: Color = Color.white.opacity(0.68)
    var height: CGFloat = 7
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
                    .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.85), lineWidth: 0.6))
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [tint.opacity(0.82), tint],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(fraction > 0 ? height : 0, geometry.size.width * fraction))
                    .animation(reduceMotion ? nil : .spring(duration: 0.38, bounce: 0.12), value: fraction)
            }
        }
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityValue(Text(fraction.formatted(.percent.precision(.fractionLength(0)).locale(AppLanguage.shared.locale))))
    }
}

/// Multi-segment File-Manager style glass analytics bar showing decided, deferred, and remaining ratios.
struct KachaSegmentedProgressBar: View {
    let decided: Int
    let later: Int
    let total: Int
    var height: CGFloat = 9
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
                    .fill(Color(red: 0.87, green: 0.91, blue: 0.98, opacity: 0.72))
                    .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.9), lineWidth: 0.75))
                HStack(spacing: 2) {
                    if decidedFraction > 0 {
                        Capsule(style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [KachaPalette.accentBright, KachaPalette.indigo],
                                    startPoint: .leading, endPoint: .trailing
                                )
                            )
                            .frame(width: max(height, width * decidedFraction))
                    }
                    if laterFraction > 0 {
                        Capsule(style: .continuous)
                            .fill(KachaPalette.warm)
                            .frame(width: max(height, width * laterFraction))
                    }
                }
                .animation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.12), value: decidedFraction)
                .animation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.12), value: laterFraction)
            }
        }
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityValue(Text(decidedFraction.formatted(.percent.precision(.fractionLength(0)).locale(AppLanguage.shared.locale))))
    }
}

/// Circular progress ring with luminous glass styling.
struct KachaProgressRing: View {
    let fraction: Double
    var tint: Color = KachaPalette.accent
    var secondaryTint: Color? = nil
    var track: Color = Color(red: 0.84, green: 0.88, blue: 0.97, opacity: 0.65)
    var lineWidth: CGFloat = 5
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var clamped: Double { min(1, max(0, fraction)) }

    var body: some View {
        ZStack {
            Circle()
                .stroke(track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: clamped)
                .stroke(
                    LinearGradient(
                        colors: [tint, secondaryTint ?? tint],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.1), value: clamped)
        }
        .accessibilityHidden(true)
    }
}

/// Lightweight, self-stopping celebratory confetti burst rendered in Canvas.
/// Honors Reduce Motion automatically so celebrations stay joyful and accessible.
struct KachaConfettiView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var startedAt: Date?
    @State private var finished = false
    private static let duration = 2.4

    private struct Piece {
        let seed: Double
        let angle: Double
        let speed: Double
        let spin: Double
        let size: CGSize
        let colorIndex: Int
        let isCircle: Bool
    }

    private static let pieces: [Piece] = (0..<40).map { index in
        let t = Double(index) / 40.0
        let angle = -Double.pi * (0.15 + 0.70 * t) + sin(Double(index) * 2.3) * 0.18
        let speed = 150 + Double((index * 53) % 190)
        let spin = (index.isMultiple(of: 2) ? 1.0 : -1.0) * (3.0 + Double(index % 5))
        let w: CGFloat = CGFloat(6 + (index % 5))
        let h: CGFloat = CGFloat(index.isMultiple(of: 3) ? w : w * 0.55)
        return Piece(seed: Double(index) * 1.7, angle: angle, speed: speed, spin: spin,
                     size: CGSize(width: w, height: h), colorIndex: index % 4, isCircle: index.isMultiple(of: 5))
    }

    private struct Firework {
        let x: CGFloat
        let y: CGFloat
        let delay: TimeInterval
    }

    private static let fireworks = [
        Firework(x: 0.26, y: 0.20, delay: 0.24),
        Firework(x: 0.74, y: 0.24, delay: 0.57)
    ]

    private func drawFireworks(_ graphics: GraphicsContext, size: CGSize, elapsed: TimeInterval, colors: [Color]) {
        for (index, burst) in Self.fireworks.enumerated() {
            let progress = (elapsed - burst.delay) / 0.92
            guard (0..<1).contains(progress) else { continue }
            let eased = 1 - pow(1 - progress, 2)
            let radius = min(size.width, size.height) * (0.015 + 0.12 * eased)
            let center = CGPoint(x: size.width * burst.x, y: size.height * burst.y + 12 * progress * progress)
            var sparks = graphics
            sparks.opacity = 0.86 * (1 - progress)
            for ray in 0..<10 {
                let angle = Double(ray) * 2 * .pi / 10 + Double(index) * 0.23
                let distance = radius * (ray.isMultiple(of: 2) ? 1 : 0.72)
                let x = cos(angle) * distance
                let y = sin(angle) * distance
                var trail = Path()
                trail.move(to: CGPoint(x: center.x + x * 0.76, y: center.y + y * 0.76))
                trail.addLine(to: CGPoint(x: center.x + x, y: center.y + y))
                sparks.stroke(trail, with: .color(colors[(ray + index) % colors.count]),
                              style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
            }
        }
    }

    var body: some View {
        ZStack {
            if !reduceMotion, !finished, let startedAt {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
                    let elapsed = max(0, context.date.timeIntervalSince(startedAt))
                    Canvas { graphics, size in
                        let colors: [Color] = [
                            KachaPalette.accent,
                            KachaPalette.indigo,
                            KachaPalette.warm,
                            KachaPalette.danger
                        ]
                        let origin = CGPoint(x: size.width * 0.5, y: size.height * 0.24)
                        let gravity = 460.0
                        let fade = max(0, min(1, (Self.duration - elapsed) / 0.75))
                        for piece in Self.pieces {
                            let vx = cos(piece.angle) * piece.speed
                            let vy = sin(piece.angle) * piece.speed
                            let drag = 1 - min(0.35, elapsed * 0.14)
                            let x = origin.x + vx * elapsed * drag + sin(elapsed * 5 + piece.seed) * 6
                            let y = origin.y + vy * elapsed + 0.5 * gravity * elapsed * elapsed
                            var copy = graphics
                            copy.opacity = fade
                            copy.translateBy(x: x, y: y)
                            copy.rotate(by: .radians(elapsed * piece.spin))
                            let rect = CGRect(x: -piece.size.width / 2, y: -piece.size.height / 2,
                                              width: piece.size.width, height: piece.size.height)
                            let path = piece.isCircle ? Path(ellipseIn: rect)
                                : Path(roundedRect: rect, cornerRadius: 2)
                            copy.fill(path, with: .color(colors[piece.colorIndex]))
                        }
                        drawFireworks(graphics, size: size, elapsed: elapsed, colors: colors)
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

/// Frosted squircle badge with specular glass rim.
struct KachaIconBadge: View {
    enum Tone { case neutral, accent, indigo, warm, danger }
    let symbol: String
    var tone: Tone = .neutral
    var size: CGFloat = 38

    private var background: Color {
        switch tone {
        case .neutral: Color.white.opacity(0.75)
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
        let shape = RoundedRectangle(cornerRadius: size * 0.34, style: .continuous)
        Image(systemName: symbol)
            .font(.system(size: size * 0.44, weight: .semibold))
            .foregroundStyle(foreground)
            .frame(width: size, height: size)
            .background(.ultraThinMaterial, in: shape)
            .background(background, in: shape)
            .overlay(shape.strokeBorder(Color.white.opacity(0.88), lineWidth: 1))
            .shadow(color: foreground.opacity(0.12), radius: 6, x: 0, y: 3)
            .accessibilityHidden(true)
    }
}

/// Frosted floating glass dock background with crisp luminous top rim.
struct KachaFloatingBarBackground: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Group {
            if reduceTransparency {
                Color.white.opacity(0.96)
            } else {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .overlay(Color.white.opacity(0.42))
            }
        }
        .overlay(alignment: .top) {
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [Color.white.opacity(0.95), Color.white.opacity(0.55), Color.white.opacity(0.95)],
                        startPoint: .leading, endPoint: .trailing
                    )
                )
                .frame(height: 1)
        }
        .shadow(color: KachaPalette.shadow, radius: 16, x: 0, y: -4)
    }
}

/// True optical bright-glass card: real system blur material + translucent white/tinted glaze
/// + diagonal specular glass rim + soft diffused colored elevation shadow.
struct KachaCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 24
    var tint: Color? = nil
    var tintOpacity: Double = 0.42
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background {
                if reduceTransparency {
                    shape.fill(tint ?? Color.white.opacity(0.96))
                } else {
                    ZStack {
                        shape.fill(.ultraThinMaterial)
                        if let tint {
                            shape.fill(tint.opacity(tintOpacity))
                        } else {
                            shape.fill(Color.white.opacity(0.54))
                        }
                        // Soft top-edge glass sheen
                        LinearGradient(
                            colors: [Color.white.opacity(0.42), Color.white.opacity(0.0)],
                            startPoint: .top, endPoint: .center
                        )
                        .clipShape(shape)
                    }
                }
            }
            .overlay {
                shape.strokeBorder(KachaPalette.glassBorderGradient, lineWidth: 1.2)
            }
            .shadow(color: (tint ?? KachaPalette.shadow).opacity(tint == nil ? 1.0 : 0.18), radius: 18, x: 0, y: 8)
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
                KachaProgressBar(value: value, total: 1, height: 4)
                    .accessibilityLabel(L("iCloud 原件下载进度"))
                    .accessibilityIdentifier("\(accessibilityPrefix).analysisDownloadProgress")
            }
        }
    }
}

struct PhotoAnalysisAlertPresenter: ViewModifier {
    let store: AppStore
    var isEnabled = true

    func body(content: Content) -> some View {
        content.alert(store.analysisCellularConsentRequired ? L("使用流量下载 iCloud 原件？") : L("提示"),
                      isPresented: Binding(get: { isEnabled && (store.analysisCellularConsentRequired || store.message != nil) }, set: {
                          if !$0 && isEnabled {
                              if store.analysisCellularConsentRequired { store.respondToAnalysisCellularConsent(allow: false) }
                              else { store.message = nil }
                          }
                      })) {
            if store.analysisCellularConsentRequired {
                Button(L("允许本次使用流量")) { store.respondToAnalysisCellularConsent(allow: true) }
                Button(L("仅分析本地照片"), role: .cancel) { store.respondToAnalysisCellularConsent(allow: false) }
            } else {
                Button(L("知道了"), role: .cancel) { store.message = nil }
            }
        } message: {
            Text(store.analysisCellularConsentRequired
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
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        configuration.label
            .font(.body.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18).padding(.vertical, 12)
            .frame(minHeight: 50)
            .foregroundStyle(filled ? Color.white
                             : (visuallyEnabled ? (emphasis == .caution ? KachaPalette.danger : KachaPalette.ink) : KachaPalette.secondary))
            .background {
                if filled {
                    if emphasis == .destructive {
                        shape.fill(
                            LinearGradient(
                                colors: [Color(red: 0.94, green: 0.25, blue: 0.38), KachaPalette.dangerFill],
                                startPoint: .topLeading, endPoint: .bottomTrailing
                            )
                        )
                    } else {
                        shape.fill(KachaPalette.primaryGradient)
                    }
                } else {
                    ZStack {
                        shape.fill(.ultraThinMaterial)
                        shape.fill(emphasis == .caution && visuallyEnabled
                                   ? KachaPalette.dangerSoft
                                   : Color.white.opacity(visuallyEnabled ? 0.68 : 0.45))
                    }
                }
            }
            .overlay(
                shape.strokeBorder(
                    filled ? Color.white.opacity(0.38)
                        : (emphasis == .caution && visuallyEnabled
                           ? KachaPalette.danger.opacity(0.28)
                           : Color.white.opacity(0.90)),
                    lineWidth: 1.15
                )
            )
            .shadow(color: filled ? (emphasis == .destructive ? KachaPalette.danger : KachaPalette.accent).opacity(0.28) : KachaPalette.shadow,
                    radius: filled ? 14 : 10, x: 0, y: filled ? 6 : 4)
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.965 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.24), value: configuration.isPressed)
    }
}

/// Shared tactile feedback for custom rows and cards without moving hit targets.
struct KachaPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.975 : 1)
            .opacity(configuration.isPressed ? 0.90 : 1)
            .animation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.2), value: configuration.isPressed)
    }
}

struct KachaSectionTitle: View {
    let title: String
    var font: Font? = nil
    var body: some View {
        Text(title)
            .font(font ?? .footnote.weight(.bold))
            .foregroundStyle(KachaPalette.secondary)
            .textCase(nil).accessibilityAddTraits(.isHeader)
    }
}

struct KachaPropertyRow: View {
    let symbol: String
    let title: String
    let value: String
    var showsChevron = true
    var badgeTone: KachaIconBadge.Tone = .neutral
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            if !typeSize.isAccessibilitySize {
                KachaIconBadge(symbol: symbol, tone: badgeTone, size: 38)
            }
            (typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
             : AnyLayout(HStackLayout(spacing: 12))) {
                Text(title).font(.body.weight(.semibold)).foregroundStyle(KachaPalette.ink)
                    .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
                    .layoutPriority(1)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
                Text(value).font(.subheadline).foregroundStyle(KachaPalette.secondary)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                    .minimumScaleFactor(0.88)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if showsChevron {
                Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                    .foregroundStyle(KachaPalette.secondary.opacity(0.65)).accessibilityHidden(true)
            }
        }.frame(minHeight: 48).contentShape(Rectangle())
    }
}

struct KachaListStyle: ViewModifier {
    func body(content: Content) -> some View {
        content.listStyle(.insetGrouped).scrollContentBackground(.hidden)
            .listSectionSpacing(18)
            .environment(\.defaultMinListRowHeight, 50)
            .background(KachaAmbientBackdrop())
            .foregroundStyle(KachaPalette.ink)
    }
}

extension View {
    func kachaList() -> some View { modifier(KachaListStyle()) }
    func kachaCard(cornerRadius: CGFloat = 24, tint: Color? = nil, tintOpacity: Double = 0.42) -> some View {
        modifier(KachaCardModifier(cornerRadius: cornerRadius, tint: tint, tintOpacity: tintOpacity))
    }
    func kachaCard(cornerRadius: CGFloat = 24, background: Color) -> some View {
        modifier(KachaCardModifier(cornerRadius: cornerRadius, tint: background, tintOpacity: 0.48))
    }
}
