import SwiftUI

struct SwipeActionBar: View {
    let isHome: Bool
    let pendingCount: Int
    let choose: (PhotoDecision) -> Void
    let finish: () -> Void
    var canDelete = true

    var body: some View {
        let side: CGFloat = isHome ? 64 : 58
        GlassEffectContainer(spacing: 4) {
            HStack(spacing: 18) {
                Button { choose(.delete) } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 23, weight: .medium))
                        .foregroundStyle(KachaPalette.danger)
                        .frame(width: side, height: side)
                        .kachaControl(in: Circle())
                        .contentShape(Circle())
                }
                .disabled(!canDelete)
                .accessibilityLabel(L("标为待删"))
                .accessibilityHint(L("加入待删清单，复核后才会删除"))
                .accessibilityIdentifier(isHome ? "home.mark" : "swipe.delete")

                Spacer(minLength: 0)
                Button(action: finish) {
                    Image(systemName: isHome ? "checkmark.circle" : "xmark")
                        .font(.system(size: 25, weight: .medium))
                        .foregroundStyle(KachaPalette.warm)
                        .frame(width: side, height: side)
                        .kachaControl(in: Circle(), tint: isHome ? KachaPalette.warmSoft : nil)
                        .contentShape(Circle())
                }
                .accessibilityLabel(isHome ? L("完成本次整理") : L("取消"))
                .accessibilityValue(isHome ? L("待删清单 %@ 项", String(pendingCount)) : "")
                .accessibilityHint(isHome ? L("先复核本次待删照片，未看的照片保持不变") : "")
                .accessibilityIdentifier(isHome ? "home.done" : "swipe.done")

                Spacer(minLength: 0)
                Button { choose(.keep) } label: {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(KachaPalette.onAccent)
                        .frame(width: side, height: side)
                        .kachaControl(in: Circle(), tint: KachaPalette.actionFill)
                        .contentShape(Circle())
                }
                .accessibilityLabel(L("保留"))
                .accessibilityHint(L("保留在相册中"))
                .accessibilityIdentifier(isHome ? "home.keep" : "swipe.keep")
            }
        }
        .frame(maxWidth: 310)
        .buttonStyle(KachaPressStyle())
        // Glass composites above its children. Keep the badge above that surface.
        .overlay {
            if pendingCount > 0 {
                Text(String(pendingCount))
                    .font(.system(size: 12, weight: .bold)).monospacedDigit()
                    .padding(.horizontal, 6).frame(minWidth: 22, minHeight: 22)
                    .foregroundStyle(.white)
                    .background(KachaPalette.dangerFill, in: Capsule())
                    .overlay { Capsule().strokeBorder(KachaPalette.elevated, lineWidth: 1) }
                    .offset(x: 23, y: -22)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// Drag state lives with the card, so each gesture frame does not rebuild the
/// workspace or traverse its task. Decisions are persisted after the exit.
struct SwipePhotoCard<PhotoContent: View>: View {
    let photo: PhotoItem
    let next: PhotoItem?
    let decision: PhotoDecision?
    var reduceMotion = false
    var protectID = "swipe.protect"
    var protect: (() -> Bool)? = nil
    var onLater: (() -> Void)? = nil
    let choose: (PhotoDecision) -> Bool
    let detail: () -> Void
    let commit: (PhotoDecision) -> Void
    @ViewBuilder var image: (PhotoItem) -> PhotoContent
    @State private var drag: CGFloat = 0
    @State private var releaseSpeed: CGFloat = 0
    @State private var verticalDrag: CGFloat = 0
    @State private var departing = false
    @State private var exitToken = UUID()
    @State private var crossedThreshold = false

    var body: some View {
        GeometryReader { geometry in
            let horizontalProgress = min(1, abs(drag) / max(1, geometry.size.width * 0.55))
            let laterProgress = min(1, max(0, -verticalDrag) / 85)
            let progress = max(horizontalProgress, laterProgress)
            let cardShape = RoundedRectangle(cornerRadius: 24, style: .continuous)
            ZStack {
                // A loaded image keeps its identity when promoted from the
                // back to the front. Separate image slots would load it again.
                ForEach([photo] + (next.map { [$0] } ?? [])) { item in
                    let isCurrent = item.id == photo.id
                    let activeStampOpacity = isCurrent ? min(1, abs(drag) / 64) : 0
                    let activeLaterOpacity = isCurrent && onLater != nil ? laterProgress : 0
                    image(item)
                        .background(KachaPalette.elevated)
                        .clipShape(cardShape)
                        .overlay {
                            if isCurrent && abs(drag) > 12 {
                                cardShape.strokeBorder(
                                    (drag >= 0 ? KachaPalette.accent : KachaPalette.danger)
                                        .opacity(min(0.85, Double(abs(drag) / 96))), lineWidth: 2
                                )
                            } else if isCurrent && verticalDrag < -14 {
                                cardShape.strokeBorder(KachaPalette.warm.opacity(Double(laterProgress) * 0.85), lineWidth: 2)
                            }
                        }
                        .overlay(alignment: drag >= 0 ? .topLeading : .topTrailing) {
                            HStack(spacing: 5) {
                                Image(systemName: drag >= 0 ? "checkmark" : "xmark")
                                    .font(.subheadline.weight(.bold))
                                Text(drag >= 0 ? L("保留") : L("待删"))
                                    .font(.subheadline.weight(.bold))
                            }
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .foregroundStyle(drag >= 0 ? KachaPalette.onAccent : Color.white)
                            .background(drag >= 0 ? KachaPalette.actionFill : KachaPalette.dangerFill, in: Capsule(style: .continuous))
                            .scaleEffect(0.9 + activeStampOpacity * 0.1)
                            .rotationEffect(.degrees(reduceMotion ? 0 : drag >= 0 ? -6 : 6))
                            .padding(16).opacity(activeStampOpacity)
                            .allowsHitTesting(false)
                        }
                        .overlay(alignment: .bottom) {
                            if activeLaterOpacity > 0.05 {
                                Label(L("上滑稍后再看"), systemImage: "clock")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(KachaPalette.warm)
                                    .padding(.horizontal, 14).padding(.vertical, 8)
                                    .background(KachaPalette.warmSoft, in: Capsule(style: .continuous))
                                    .padding(.bottom, 16)
                                    .opacity(activeLaterOpacity)
                                    .allowsHitTesting(false)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { if isCurrent { detail() } }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(item.subtitle)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityIdentifier(isCurrent ? "workspace.currentPhoto" : "workspace.nextPhoto")
                        .accessibilityHint(onLater == nil ? L("左滑待删，右滑保留，轻点查看详情") : L("左滑待删，右滑保留，上滑稍后再看，轻点查看详情"))
                        .overlay(alignment: .topTrailing) {
                            if isCurrent, let protect {
                                protectButton(protect)
                                    .padding(10)
                                    .opacity(1 - activeStampOpacity)
                                    .allowsHitTesting(drag == 0 && verticalDrag == 0 && decision == nil)
                            }
                        }
                        .scaleEffect(isCurrent || reduceMotion ? 1 : 0.955 + progress * 0.045)
                        .shadow(color: KachaPalette.shadow, radius: 5, y: 2)
                        .rotationEffect(.degrees(!isCurrent || reduceMotion ? 0 : Double(drag / max(1, geometry.size.width)) * 12), anchor: .bottom)
                        .offset(x: isCurrent ? drag : 0,
                                y: isCurrent ? verticalDrag : (reduceMotion ? 0 : 6 * (1 - progress)))
                        .opacity(isCurrent && departing && reduceMotion ? 0 : 1)
                        .highPriorityGesture(DragGesture(minimumDistance: 14, coordinateSpace: .global)
                            .onChanged { value in
                                guard isCurrent, decision == nil else { return }
                                if abs(value.translation.width) > abs(value.translation.height) {
                                    verticalDrag = 0
                                    drag = value.translation.width
                                    let pastThreshold = abs(drag) > 75
                                    if pastThreshold != crossedThreshold {
                                        crossedThreshold = pastThreshold
                                        if pastThreshold { KachaHaptics.detent() }
                                    }
                                } else if onLater != nil, value.translation.height < -10 {
                                    drag = 0
                                    verticalDrag = value.translation.height
                                    let pastUp = verticalDrag < -85
                                    if pastUp != crossedThreshold {
                                        crossedThreshold = pastUp
                                        if pastUp { KachaHaptics.detent() }
                                    }
                                }
                            }
                            .onEnded { value in
                                guard isCurrent, decision == nil else { return }
                                crossedThreshold = false
                                let horizontal = abs(value.translation.width) > abs(value.translation.height) * 1.3
                                let projected = value.predictedEndTranslation.width
                                let flick = abs(value.translation.width) >= 24 && projected * value.translation.width > 0
                                    && abs(projected) > geometry.size.width * 0.6
                                if horizontal, abs(value.translation.width) > 75 || flick {
                                    releaseSpeed = max(0, value.velocity.width * (value.translation.width < 0 ? -1 : 1))
                                    verticalDrag = 0
                                    if choose(value.translation.width < 0 ? .delete : .keep) { return }
                                } else if let onLater, value.translation.height < -85,
                                          abs(value.translation.height) > abs(value.translation.width) * 1.3 {
                                    releaseSpeed = max(0, -value.velocity.height)
                                    onLater()
                                    return
                                }
                                releaseSpeed = 0
                                withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.12)) {
                                    drag = 0
                                    verticalDrag = 0
                                }
                            })
                        .accessibilityHidden(!isCurrent)
                        .allowsHitTesting(isCurrent && decision == nil)
                        .zIndex(isCurrent ? 1 : 0)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .allowsHitTesting(decision == nil)
            .onChange(of: photo.id) { _, _ in resetMotion() }
            .onChange(of: decision, initial: true) { _, decision in
                let token = UUID()
                exitToken = token
                guard let decision else { resetMotion(); return }
                let distance = decision == .later ? geometry.size.height : geometry.size.width
                let velocity = min(6, releaseSpeed / max(1, distance))
                let exit: Animation = reduceMotion ? .easeOut(duration: 0.1)
                    : .interpolatingSpring(duration: 0.19, bounce: 0, initialVelocity: velocity)
                withAnimation(exit, completionCriteria: .logicallyComplete) {
                    departing = true
                    guard !reduceMotion else { return }
                    if decision == .later {
                        drag = 0
                        verticalDrag = -(geometry.size.height * 1.3 + 80)
                    } else {
                        verticalDrag = 0
                        drag = (decision == .keep ? 1 : -1) * (geometry.size.width * 1.5 + 80)
                    }
                } completion: {
                    guard exitToken == token else { return }
                    var transaction = Transaction(animation: nil)
                    transaction.disablesAnimations = true
                    withTransaction(transaction) { commit(decision) }
                }
            }
            .onDisappear { exitToken = UUID() }
        }
    }

    private func protectButton(_ protect: @escaping () -> Bool) -> some View {
        Button {
            guard decision == nil, !departing, drag == 0, verticalDrag == 0 else { return }
            if protect() { KachaHaptics.success() }
        } label: {
            Image(systemName: "heart")
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(KachaPalette.danger)
                .frame(width: 46, height: 46)
                .kachaControl(in: Circle(), tint: KachaPalette.elevated.opacity(0.88))
                .contentShape(Circle())
        }
        .buttonStyle(KachaPressStyle())
        .accessibilityLabel(L("收藏并保护"))
        .accessibilityHint(L("以后不再参与清理，只能从首页受保护照片中解除"))
        .accessibilityIdentifier(protectID)
    }

    private func resetMotion() {
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            exitToken = UUID()
            departing = false
            releaseSpeed = 0
            crossedThreshold = false
            drag = 0
            verticalDrag = 0
        }
    }
}
