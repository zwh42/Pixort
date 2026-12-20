import SwiftUI

/// Only this view's explicit submission can start playback. A saved summary,
/// a library notification or a late preview can never replay it.
@MainActor @Observable
final class DeletionTransition {
    enum Phase { case review, submitting, dissolving }

    private(set) var phase: Phase = .review
    private(set) var image: CGImage?
    private(set) var frame: SandPipeline.Frame?
    @ObservationIgnored private(set) var preparation: Task<Void, Never>?

    func prepare(photos: [PhotoItem], store: AppStore) {
        guard phase == .review else { return }
        discardPreview()
        preparation = Task { [weak self] in
            let pipeline = SandPipeline.shared
            guard let image = await DeletionMosaic.make(photos: photos, store: store),
                  !Task.isCancelled else { return }
            self?.image = image
            let frame = await pipeline.value?.load(image)
            guard !Task.isCancelled else { return }
            self?.frame = frame
        }
    }

    func begin() -> Bool {
        guard phase == .review else { return false }
        phase = .submitting
        return true
    }

    func resolve(success: Bool) {
        guard phase == .submitting else { return }
        preparation?.cancel()
        preparation = nil
        if success, image != nil {
            phase = .dissolving
        } else {
            phase = .review
            discardPreview()
        }
    }

    /// Skipping or leaving the foreground affects presentation only. A pending
    /// PhotoKit operation still owns its eventual success or failure.
    func discardPreview() {
        preparation?.cancel()
        preparation = nil
        image = nil
        frame = nil
        if phase == .dissolving { phase = .review }
    }
}

struct DeletionTransitionView: View {
    let transition: DeletionTransition
    @State private var showWaiting = false
    @State private var fade = false
    @State private var appeared = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [KachaPalette.ice, KachaPalette.canvas, KachaPalette.pearl],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
            GeometryReader { geometry in
                let size = min(geometry.size.width, geometry.size.height * 0.72, 470)
                ZStack {
                    if transition.phase == .dissolving, let frame = transition.frame {
                        DeletionSand(frameData: frame)
                    } else if let image = transition.image {
                        Image(decorative: image, scale: 1)
                            .resizable()
                            .frame(width: size * 0.63, height: size * 0.63)
                            .clipShape(RoundedRectangle(cornerRadius: size * 0.053))
                            .opacity(fade ? 0 : 1)
                    }
                }
                .frame(width: size, height: size / 0.72)
                .opacity(appeared ? 1 : 0)
                .onAppear { withAnimation(.easeOut(duration: 0.14)) { appeared = true } }
                .position(x: geometry.size.width * 0.5, y: geometry.size.height * 0.48)
                .accessibilityHidden(true)
            }
            .allowsHitTesting(false)
        }
        .overlay(alignment: .bottom) {
            if transition.phase == .dissolving {
                Button(action: finish) {
                    Text(L("跳过动画"))
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 18).frame(minHeight: 44)
                        .foregroundStyle(KachaPalette.secondary)
                        .kachaControl(in: Capsule())
                }
                .buttonStyle(KachaPressStyle())
                .accessibilityIdentifier("review.skipAnimation")
                .padding(.bottom, 24)
            } else if showWaiting {
                ProgressView(L("正在处理所选照片…")).padding(.bottom, 24)
            }
        }
        .task(id: transition.phase) {
            switch transition.phase {
            case .review: return
            case .submitting:
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                showWaiting = true
            case .dissolving:
                let fallback = transition.frame == nil
                if fallback { withAnimation(.easeOut(duration: 0.24)) { fade = true } }
                do { try await Task.sleep(for: .seconds(fallback ? 0.24 : SandPipeline.duration)) }
                catch { return }
                finish()
            }
        }
    }

    private func finish() {
        guard transition.phase == .dissolving else { return }
        withAnimation(.easeOut(duration: 0.18)) { transition.discardPreview() }
        KachaHaptics.success()
    }
}
