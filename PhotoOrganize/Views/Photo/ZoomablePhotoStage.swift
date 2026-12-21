import SwiftUI

/// Pinch-to-zoom and double-tap detail viewer so users can inspect focus and sharpness.
@Observable final class PhotoZoom {
    var scale: CGFloat = 1
    var baseScale: CGFloat = 1
    var offset: CGSize = .zero
    var lastOffset: CGSize = .zero
}

struct ZoomablePhotoStage<Content: View>: View {
    var showsZoomControl = false
    var linkedZoom: PhotoZoom?
    @ViewBuilder var content: () -> Content
    @State private var localZoom = PhotoZoom()
    private var zoom: PhotoZoom { linkedZoom ?? localZoom }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            content()
                .frame(width: geometry.size.width, height: geometry.size.height)
                .scaleEffect(zoom.scale)
                .offset(zoom.offset)
                .contentShape(Rectangle())
                .gesture(
                    MagnifyGesture()
                        .onChanged { value in
                            let proposed = zoom.baseScale * value.magnification
                            zoom.scale = min(4, max(1, proposed))
                        }
                        .onEnded { _ in
                            if zoom.scale <= 1.05 {
                                resetZoom()
                            } else {
                                zoom.baseScale = zoom.scale
                            }
                        }
                )
                .simultaneousGesture(
                    DragGesture(minimumDistance: 10)
                        .onChanged { value in
                            guard zoom.scale > 1.05 else { return }
                            let maxX = geometry.size.width * (zoom.scale - 1) * 0.5
                            let maxY = geometry.size.height * (zoom.scale - 1) * 0.5
                            zoom.offset = CGSize(
                                width: min(maxX, max(-maxX, zoom.lastOffset.width + value.translation.width)),
                                height: min(maxY, max(-maxY, zoom.lastOffset.height + value.translation.height))
                            )
                        }
                        .onEnded { _ in zoom.lastOffset = zoom.offset },
                    including: zoom.scale > 1.05 ? .all : .none
                )
                .onTapGesture(count: 2) {
                    toggleZoom()
                }
                .overlay(alignment: .bottomTrailing) {
                    if showsZoomControl {
                        Button(action: toggleZoom) {
                            Image(systemName: zoom.scale > 1.05 ? "minus.magnifyingglass" : "plus.magnifyingglass")
                                .frame(width: 44, height: 44).kachaControl(in: Circle())
                        }
                        .accessibilityLabel(zoom.scale > 1.05 ? L("还原大小") : L("放大照片"))
                        .padding(8)
                    }
                }
        }
        .clipped()
    }

    private func toggleZoom() {
        if zoom.scale > 1.05 { resetZoom() }
        else {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.1)) {
                zoom.scale = 2.4; zoom.baseScale = zoom.scale
            }
        }
    }

    private func resetZoom() {
        withAnimation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.08)) {
            zoom.scale = 1; zoom.baseScale = 1; zoom.offset = .zero; zoom.lastOffset = .zero
        }
    }
}
