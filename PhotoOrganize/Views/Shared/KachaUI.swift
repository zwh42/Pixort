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

    // Warm photographic paper. Use deep teal for actions, amber for review,
    // and red only for pending removal and destructive confirmations.
    static let canvas = dynamic(light: 0xF5F6F3, dark: 0x101515)
    static let ice = dynamic(light: 0xD2EAE4, dark: 0x233E3D)
    static let pearl = dynamic(light: 0xF9EDDE, dark: 0x3D3228)
    static let elevated = dynamic(light: 0xFFFFFF, dark: 0x222929)
    static let glassRow = dynamic(light: 0xFFFFFF, lightAlpha: 0.90, dark: 0x222929, darkAlpha: 0.96)
    static let surface = dynamic(light: 0xE8EAE5, dark: 0x303B39)
    static let ink = dynamic(light: 0x1C2D30, dark: 0xF4F6F1)
    static let secondary = dynamic(light: 0x495D5C, dark: 0xC2D0CD)
    static let tertiary = dynamic(light: 0x586B69, dark: 0xA6B6B3)
    static let rule = dynamic(light: 0x244744, lightAlpha: 0.13, dark: 0xEDF9F4, darkAlpha: 0.14)
    static let hairline = dynamic(light: 0x2E4743, lightAlpha: 0.10, dark: 0xE0F4EF, darkAlpha: 0.15)
    static let shadow = dynamic(light: 0x263D39, lightAlpha: 0.13, dark: 0x000504, darkAlpha: 0.36)

    static let accent = dynamic(light: 0x315E60, dark: 0xAFD6D3)
    static let actionFill = dynamic(light: 0x31585B, dark: 0xBDDCD8)
    static let onAccent = dynamic(light: 0xFFFFFF, dark: 0x062E2B)
    static let accentSoft = dynamic(light: 0xDDEDE9, dark: 0x2A4545)
    static let indigo = dynamic(light: 0x245678, dark: 0x9CD7FA)
    static let indigoSoft = dynamic(light: 0xDFECF2, dark: 0x244455)
    static let warm = dynamic(light: 0x834112, dark: 0xFFC187)
    static let warmSoft = dynamic(light: 0xFFE6C3, dark: 0x493222)
    static let sun = dynamic(light: 0xB9673E, dark: 0xD7AA8B)
    static let danger = dynamic(light: 0x9C3631, dark: 0xF4B2A8)
    static let dangerFill = dynamic(light: 0xB42530, dark: 0xB32A34)
    static let dangerSoft = dynamic(light: 0xF6E5E2, dark: 0x4D292A)
}

/// Badges on photographs require their own contrast, regardless of the image.
struct PhotoCornerMark: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 25, height: 25)
            .background(.black.opacity(0.57), in: Circle())
            .padding(6)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

extension View {
    /// Give the ring a thin paper gap so dark leaves, skies and interior shadows
    /// cannot become part of the selection outline.
    func printSelection(_ active: Bool, radius: CGFloat = 11) -> some View {
        overlay {
            if active {
                RoundedRectangle(cornerRadius: radius + 3.5)
                    .inset(by: -3.5).strokeBorder(KachaPalette.elevated, lineWidth: 3.5)
                    .overlay {
                        RoundedRectangle(cornerRadius: radius + 4).inset(by: -4)
                            .strokeBorder(KachaPalette.accent, lineWidth: 2)
                    }
                    .allowsHitTesting(false)
            }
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

/// Crisp monochromatic / tinted architectural icon badge.
struct KachaIconBadge: View {
    enum Tone { case neutral, indigo, warm }
    let symbol: String
    var tone: Tone = .neutral
    var size: CGFloat = 34

    private var background: Color {
        switch tone {
        case .neutral: KachaPalette.surface
        case .indigo: KachaPalette.indigoSoft
        case .warm: KachaPalette.warmSoft
        }
    }

    private var foreground: Color {
        switch tone {
        case .neutral: KachaPalette.ink
        case .indigo: KachaPalette.indigo
        case .warm: KachaPalette.warm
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

struct KachaCardModifier: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content.background(reduceTransparency ? KachaPalette.elevated : KachaPalette.glassRow, in: shape)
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
            .kachaControl(in: .rect(cornerRadius: 24), tint: visuallyEnabled ? fill : KachaPalette.surface,
                          interactive: isEnabled && !reduceMotion)
            .contentShape(.rect(cornerRadius: 24))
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
    var body: some View {
        Text(title)
            .font(.headline)
            .foregroundStyle(KachaPalette.ink)
            .textCase(nil)
            .accessibilityAddTraits(.isHeader)
    }
}

struct KachaRowIcon: View {
    let symbol: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if !typeSize.isAccessibilitySize {
            Image(systemName: symbol)
                .font(.body)
                .foregroundStyle(KachaPalette.secondary)
                .frame(width: 24)
                .accessibilityHidden(true)
        }
    }
}

struct KachaPropertyRow: View {
    let symbol: String
    let title: String
    var value: String? = nil
    var showsChevron = true
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 12) {
            KachaRowIcon(symbol: symbol)
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                Text(title).font(.body).foregroundStyle(KachaPalette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                if let value, !value.isEmpty {
                    Text(value).font(.subheadline).foregroundStyle(KachaPalette.secondary)
                        .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(KachaPalette.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 44)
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
        frame(maxWidth: .infinity)
            .background(.regularMaterial, ignoresSafeAreaEdges: .bottom)
    }

    func kachaList() -> some View { modifier(KachaListStyle()) }
    func kachaCard(cornerRadius: CGFloat = 18) -> some View {
        modifier(KachaCardModifier(cornerRadius: cornerRadius))
    }
}
