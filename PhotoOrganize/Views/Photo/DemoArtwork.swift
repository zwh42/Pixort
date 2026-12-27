import SwiftUI

extension PhotoItem {
    var printAspectRatio: CGFloat {
        pixelWidth > 0 && pixelHeight > 0 ? CGFloat(pixelWidth) / CGFloat(pixelHeight) : 0.75
    }
}

/// The same mock note scales all the way from a contact print to full screen.
struct DemoScreenshot: View {
    let ticket: Bool
    let fit: Bool
    let cornerRadius: CGFloat

    var body: some View {
        GeometryReader { proxy in
            let ratios = (proxy.size.width / 393, proxy.size.height / 852)
            let scale = fit ? min(ratios.0, ratios.1) : max(ratios.0, ratios.1)
            note.frame(width: 393, height: 852)
                .background(Color(white: 0.98))
                .clipShape(.rect(cornerRadius: cornerRadius / max(scale, 0.001)))
                .scaleEffect(scale)
                .frame(width: proxy.size.width, height: proxy.size.height)
                .clipped()
        }
        .environment(\.colorScheme, .light)
        .dynamicTypeSize(.large)
    }

    private var note: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(verbatim: "9:41").font(.body.bold())
                Spacer()
                Image(systemName: "wifi")
                Image(systemName: "battery.100percent")
            }
            Image(systemName: ticket ? "map.fill" : "basket.fill")
                .font(.system(size: 50, weight: .medium))
                .foregroundStyle(KachaPalette.accent)
                .padding(.top, 80)
            Text(ticket ? L("旅行计划") : L("购物清单"))
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
            Divider()
            ForEach(ticket ? [L("周五出发"), L("杭州 · 西湖"), L("记得带相机"), L("周日返程")] :
                       [L("咖啡豆"), L("面包"), L("牛奶"), L("苹果")], id: \.self) { line in
                Label(line, systemImage: ticket ? "circle" : "square")
                    .font(.title3).padding(.vertical, 5)
                Divider()
            }
            Spacer()
            Text(L("演示截图")).font(.footnote).foregroundStyle(KachaPalette.secondary)
        }
        .foregroundStyle(KachaPalette.ink)
        .padding(.horizontal, 32).padding(.top, 18).padding(.bottom, 46)
    }
}
