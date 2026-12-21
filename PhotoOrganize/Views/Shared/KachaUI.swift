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
