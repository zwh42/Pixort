import SwiftUI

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
