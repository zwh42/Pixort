import SwiftUI

/// Fractional image displacement lets two panes with different aspect ratios
/// share a point of interest without scrolling either image past its edge.
@Observable final class PhotoZoom {
    var scale: CGFloat = 1
    var displacement: CGSize = .zero
}

struct PhotoViewport {
    let size: CGSize
    let aspect: CGFloat

    private var fitted: CGSize {
        guard aspect.isFinite, aspect > 0, size.width > 0, size.height > 0 else { return .zero }
        return CGSize(width: min(size.width, size.height * aspect),
                      height: min(size.height, size.width / aspect))
    }

    /// A short axis with letterboxing has no pan range until it fills its pane.
    private func constrained(_ value: CGSize, at scale: CGFloat) -> CGSize {
        let width = max(0, (fitted.width * scale - size.width) / 2)
        let height = max(0, (fitted.height * scale - size.height) / 2)
        return CGSize(width: min(width, max(-width, value.width)), height: min(height, max(-height, value.height)))
    }

    func offset(for displacement: CGSize, at scale: CGFloat) -> CGSize {
        constrained(CGSize(width: displacement.width * fitted.width * scale,
                           height: displacement.height * fitted.height * scale), at: scale)
    }

    func displacement(for offset: CGSize, at scale: CGFloat) -> CGSize {
        let point = constrained(offset, at: scale)
        return CGSize(width: point.width / max(1, fitted.width * scale),
                      height: point.height / max(1, fitted.height * scale))
    }

    func zoom(around anchor: CGPoint, from start: CGFloat, to end: CGFloat, displacement initial: CGSize) -> CGSize {
        let startOffset = offset(for: initial, at: start)
        let ratio = end / max(1, start)
        let x = startOffset.width * ratio + (anchor.x - size.width * 0.5) * (1 - ratio)
        let y = startOffset.height * ratio + (anchor.y - size.height * 0.5) * (1 - ratio)
        return displacement(for: CGSize(width: x, height: y), at: end)
    }
}

struct ZoomablePhotoStage<Content: View>: View {
    let aspect: CGFloat
    var showsZoomControl = false
    var linkedZoom: PhotoZoom?
    @ViewBuilder var content: () -> Content
    @State private var localZoom = PhotoZoom()
    @State private var pinchOrigin: (scale: CGFloat, displacement: CGSize)?
    @State private var dragOrigin: CGSize?
    @GestureState private var pinching = false
    @GestureState private var dragging = false
    private var zoom: PhotoZoom { linkedZoom ?? localZoom }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            let viewport = PhotoViewport(size: geometry.size, aspect: aspect)
            let size = geometry.size
            ZStack {
                content()
                    .frame(width: size.width, height: size.height)
                    .scaleEffect(zoom.scale)
                    .offset(viewport.offset(for: zoom.displacement, at: zoom.scale))
            }
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
            .gesture(MagnifyGesture()
                .updating($pinching) { _, value, _ in value = true }
                .onChanged { value in
                    if pinchOrigin == nil {
                        dragOrigin = nil
                        pinchOrigin = (zoom.scale, zoom.displacement)
                    }
                    guard let origin = pinchOrigin else { return }
                    let scale = min(4, max(1, origin.scale * value.magnification))
                    zoom.displacement = viewport.zoom(around: value.startLocation, from: origin.scale,
                                                      to: scale, displacement: origin.displacement)
                    zoom.scale = scale
                }
                .onEnded { _ in
                    pinchOrigin = nil
                    if zoom.scale <= 1.05 { resetZoom() }
                })
            .simultaneousGesture(DragGesture(minimumDistance: 10)
                .updating($dragging) { _, value, _ in value = true }
                .onChanged { value in
                    guard !pinching, pinchOrigin == nil, zoom.scale > 1.05 else { return }
                    if dragOrigin == nil { dragOrigin = viewport.offset(for: zoom.displacement, at: zoom.scale) }
                    guard let origin = dragOrigin else { return }
                    let point = CGSize(width: origin.width + value.translation.width,
                                       height: origin.height + value.translation.height)
                    zoom.displacement = viewport.displacement(for: point, at: zoom.scale)
                }
                .onEnded { _ in dragOrigin = nil },
                including: zoom.scale > 1.05 ? .all : .none)
            .onChange(of: pinching) { _, active in if !active { pinchOrigin = nil } }
            .onChange(of: dragging) { _, active in if !active { dragOrigin = nil } }
            .onTapGesture(count: 2) { location in toggleZoom(at: location, in: viewport) }
            .overlay(alignment: .bottomTrailing) {
                if showsZoomControl {
                    Button {
                        toggleZoom(at: CGPoint(x: size.width / 2, y: size.height / 2), in: viewport)
                    } label: {
                        Image(systemName: zoom.scale > 1.05 ? "minus.magnifyingglass" : "plus.magnifyingglass")
                            .font(.system(size: 18, weight: .medium))
                            .frame(width: 44, height: 44).kachaControl(in: Circle())
                    }
                    .accessibilityLabel(zoom.scale > 1.05 ? L("还原大小") : L("放大照片"))
                    .padding(8)
                }
            }
        }
        .clipped()
    }

    private func toggleZoom(at location: CGPoint, in viewport: PhotoViewport) {
        if zoom.scale > 1.05 { resetZoom() }
        else {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.1)) {
                zoom.displacement = viewport.zoom(around: location, from: 1, to: 2.4, displacement: .zero)
                zoom.scale = 2.4
            }
        }
    }

    private func resetZoom() {
        withAnimation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.08)) {
            zoom.scale = 1
            zoom.displacement = .zero
        }
    }
}
