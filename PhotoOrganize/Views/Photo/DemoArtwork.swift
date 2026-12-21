import SwiftUI

/// Original demonstration illustration, drawn in a fixed landscape composition.
struct LakePostcard: View {
    var body: some View {
        Canvas { context, size in
            let scale = max(size.width / 600, size.height / 360)
            context.translateBy(x: (size.width - 600 * scale) / 2, y: (size.height - 360 * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            let sky = Gradient(colors: [
                Color(red: 0.56, green: 0.71, blue: 0.72),
                Color(red: 0.97, green: 0.83, blue: 0.65),
                Color(red: 0.98, green: 0.74, blue: 0.53)
            ])
            context.fill(Path(CGRect(x: 0, y: 0, width: 600, height: 360)),
                         with: .linearGradient(sky, startPoint: .zero, endPoint: CGPoint(x: 210, y: 240)))
            context.fill(Path(ellipseIn: CGRect(x: 382, y: 106, width: 41, height: 41)),
                         with: .color(Color(red: 1, green: 0.91, blue: 0.72)))

            func ridge(_ points: [CGPoint], color: Color) {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: 360))
                path.addLines(points)
                path.addLine(to: CGPoint(x: 600, y: 360))
                path.closeSubpath()
                context.fill(path, with: .color(color))
            }
            ridge([.init(x: 0, y: 158), .init(x: 65, y: 140), .init(x: 127, y: 151),
                   .init(x: 197, y: 115), .init(x: 231, y: 123), .init(x: 269, y: 112),
                   .init(x: 342, y: 143), .init(x: 394, y: 158), .init(x: 491, y: 126),
                   .init(x: 545, y: 143), .init(x: 600, y: 137)],
                  color: Color(red: 0.52, green: 0.61, blue: 0.61).opacity(0.65))
            ridge([.init(x: 0, y: 145), .init(x: 66, y: 155), .init(x: 99, y: 151),
                   .init(x: 170, y: 170), .init(x: 213, y: 165), .init(x: 285, y: 186),
                   .init(x: 359, y: 179), .init(x: 457, y: 155), .init(x: 494, y: 159),
                   .init(x: 553, y: 140), .init(x: 600, y: 149)],
                  color: Color(red: 0.35, green: 0.49, blue: 0.49))
            let water = Gradient(colors: [Color(red: 0.83, green: 0.78, blue: 0.64),
                                          Color(red: 0.45, green: 0.62, blue: 0.60)])
            context.fill(Path(CGRect(x: 0, y: 192, width: 600, height: 168)),
                         with: .linearGradient(water, startPoint: CGPoint(x: 300, y: 192),
                                              endPoint: CGPoint(x: 300, y: 360)))
            for i in 0..<22 {
                let step = CGFloat(i)
                let width = 7 + step * 2.7
                let x = 403 + sin(step * 1.8) * (4 + step * 0.65)
                let y = 194 + step * 2 + step * step * 0.18
                context.fill(Path(ellipseIn: CGRect(x: x - width / 2, y: y, width: width, height: 1 + step * 0.06)),
                             with: .color(.white.opacity(0.40 - Double(i) * 0.01)))
            }
            let silhouette = Color(red: 0.16, green: 0.27, blue: 0.26)
            var boat = Path()
            boat.move(to: CGPoint(x: 218, y: 247))
            boat.addQuadCurve(to: CGPoint(x: 258, y: 246), control: CGPoint(x: 234, y: 251))
            boat.addQuadCurve(to: CGPoint(x: 218, y: 247), control: CGPoint(x: 233, y: 258))
            context.fill(boat, with: .color(silhouette))
            var sail = Path()
            sail.addLines([CGPoint(x: 239, y: 214), CGPoint(x: 239, y: 246), CGPoint(x: 220, y: 245)])
            sail.closeSubpath()
            context.fill(sail, with: .color(Color(red: 0.98, green: 0.91, blue: 0.75)))
        }
    }
}

/// Original, app-drawn sample artwork. Demo data never includes third-party photos.
struct DemoArtwork: View {
    let resource: String

    private var palette: (Color, Color, Color, String) {
        switch resource {
        case "artwork-city":
            return (Color(red: 0.78, green: 0.90, blue: 0.88), Color(red: 0.24, green: 0.48, blue: 0.48), Color(red: 0.95, green: 0.69, blue: 0.41), "building.2.fill")
        case "artwork-mountain":
            return (Color(red: 0.73, green: 0.82, blue: 0.88), Color(red: 0.24, green: 0.39, blue: 0.55), Color(red: 0.96, green: 0.86, blue: 0.68), "mountain.2.fill")
        case "artwork-coffee":
            return (Color(red: 0.91, green: 0.82, blue: 0.68), Color(red: 0.48, green: 0.36, blue: 0.30), Color(red: 0.98, green: 0.93, blue: 0.81), "cup.and.saucer.fill")
        default:
            return (Color(red: 0.93, green: 0.78, blue: 0.68), Color(red: 0.65, green: 0.36, blue: 0.35), Color(red: 0.99, green: 0.89, blue: 0.62), "sun.horizon.fill")
        }
    }

    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            ZStack {
                LinearGradient(colors: [palette.0, palette.1], startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle()
                    .fill(palette.2.opacity(0.78))
                    .frame(width: side * 0.76, height: side * 0.76)
                    .offset(x: side * 0.27, y: -side * 0.29)
                Circle()
                    .stroke(.white.opacity(0.28), lineWidth: max(1, side * 0.006))
                    .frame(width: side * 0.95, height: side * 0.95)
                    .offset(x: side * 0.27, y: -side * 0.29)
                Image(systemName: palette.3)
                    .font(.system(size: side * 0.43, weight: .ultraLight))
                    .foregroundStyle(.white.opacity(0.88))
                    .shadow(color: .black.opacity(0.08), radius: side * 0.04, y: side * 0.03)
                if side >= 80 {
                    HStack {
                        Text("PIXORT")
                            .font(.system(size: max(8, side * 0.042), weight: .semibold))
                            .tracking(side * 0.007)
                        Spacer()
                        Circle().frame(width: max(3, side * 0.018))
                    }
                    .foregroundStyle(.white.opacity(0.77))
                    .padding(side * 0.08)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
    }
}

struct DemoScreenshot: View {
    let ticket: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(ticket ? L("旅行计划") : L("购物清单")).font(.title2.bold())
            Divider()
            ForEach(ticket ? [L("周五出发"), L("杭州 · 西湖"), L("记得带相机"), L("周日返程")] : [L("咖啡豆"), L("面包"), L("牛奶"), L("苹果")], id: \.self) { line in
                Label(line, systemImage: ticket ? "circle" : "square").font(.body)
            }
            Spacer()
            Text(L("演示截图")).font(.caption).foregroundStyle(.secondary)
        }.padding(22).frame(maxWidth: .infinity, alignment: .leading).background(.white).environment(\.colorScheme, .light)
    }
}
