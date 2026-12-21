import SwiftUI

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
