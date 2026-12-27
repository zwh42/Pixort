import SwiftUI

/// Keep the three hit areas in the same place while the review count changes.
/// The center button opens review and never sends a deletion request.
struct SwipeActionBar: View {
    let isHome: Bool
    let pendingCount: Int
    let choose: (PhotoDecision) -> Void
    let finish: () -> Void
    var canDelete = true
    @Environment(\.dynamicTypeSize) private var typeSize

    private var centerTitle: String {
        if !isHome { return L("取消") }
        return pendingCount == 0 ? L("结束本轮") : L("复核")
    }

    var body: some View {
        HStack(spacing: 10) {
            Button { choose(.delete) } label: {
                choiceLabel("trash", L("待删"))
                    .foregroundStyle(KachaPalette.danger)
                    .background(KachaPalette.dangerSoft, in: Capsule())
                    .contentShape(Capsule())
            }
            .disabled(!canDelete)
            .opacity(canDelete ? 1 : 0.55)
            .accessibilityLabel(L("标为待删"))
            .accessibilityHint(L("加入待删清单，复核后才会删除"))
            .accessibilityIdentifier(isHome ? "home.mark" : "swipe.delete")

            Button(action: finish) {
                HStack(spacing: 6) {
                    Text(centerTitle)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1).minimumScaleFactor(0.78)
                    if isHome && pendingCount > 0 {
                        Text(pendingCount.formatted(.number.locale(AppLanguage.shared.locale)))
                            .font(.footnote.bold().monospacedDigit())
                            .contentTransition(.numericText())
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .foregroundStyle(KachaPalette.danger)
                    }
                }
                .padding(.horizontal, 5)
                .frame(maxWidth: .infinity, minHeight: 54)
                .foregroundStyle(KachaPalette.ink)
                .kachaControl(in: Capsule())
                .contentShape(Capsule())
            }
            .accessibilityLabel(!isHome ? L("取消") : pendingCount > 0 ? L("查看待删清单") : L("完成本次整理"))
            .accessibilityValue(isHome ? L("待删清单 %@ 项", String(pendingCount)) : "")
            .accessibilityHint(isHome ? L("先复核本次待删照片，未看的照片保持不变") : "")
            .accessibilityIdentifier(isHome ? "home.done" : "swipe.done")

            Button { choose(.keep) } label: {
                choiceLabel("checkmark", L("保留"))
                    .foregroundStyle(KachaPalette.onAccent)
                    .background(KachaPalette.actionFill, in: Capsule())
                    .contentShape(Capsule())
            }
            .accessibilityLabel(L("保留"))
            .accessibilityHint(L("保留在相册中"))
            .accessibilityIdentifier(isHome ? "home.keep" : "swipe.keep")
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .buttonStyle(KachaPressStyle())
    }

    private func choiceLabel(_ symbol: String, _ title: String) -> some View {
        ViewThatFits(in: .horizontal) {
            if !typeSize.isAccessibilitySize {
                Label(title, systemImage: symbol).fixedSize()
            }
            Text(title).fixedSize()
            Image(systemName: symbol).font(.title3.bold())
        }
        .font(.body.weight(.semibold)).padding(.horizontal, 6)
        .frame(maxWidth: .infinity, minHeight: 54)
    }
}

/// Separate system favorites (heart) from Pixort protection (shield).
struct PrintCaption: View {
    let photo: PhotoItem
    let protect: () -> Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    private var secondaryLine: String {
        var parts: [String] = []
        if let date = photo.createdAt {
            parts.append(date.formatted(.dateTime.weekday(.abbreviated).hour().minute().locale(AppLanguage.shared.locale)))
        }
        if let city = photo.place?.names.first(where: { $0.level == .city })?.title {
            parts.append(city)
        }
        if photo.isLive || photo.isVideo || photo.isScreenshot { parts.append(photo.subtitle) }
        return parts.joined(separator: "  ·  ")
    }

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text(photo.createdAt.map { LDate($0) } ?? L("日期未知"))
                        .font(.system(.headline, design: .rounded, weight: .semibold))
                        .foregroundStyle(KachaPalette.ink).monospacedDigit()
                        .accessibilityIdentifier("home.captureDate")
                    if photo.isFavorite {
                        Image(systemName: "heart.fill")
                            .font(.footnote).foregroundStyle(KachaPalette.danger)
                            .accessibilityLabel(L("系统已收藏"))
                            .accessibilityIdentifier("home.systemFavorite")
                    }
                }
                let line = secondaryLine
                if !line.isEmpty {
                    Text(line)
                        .font(.footnote).monospacedDigit()
                        .foregroundStyle(KachaPalette.secondary)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            Button {
                if protect() { KachaHaptics.success() }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "shield")
                    if !typeSize.isAccessibilitySize {
                        Text(L("保护")).font(.subheadline.weight(.medium))
                    }
                }
                .font(.body.weight(.medium))
                .padding(.horizontal, 10)
                .frame(minWidth: 44, minHeight: 44)
                .foregroundStyle(KachaPalette.accent)
                .contentShape(Capsule())
            }
            .fixedSize()
            .buttonStyle(KachaPressStyle())
            .accessibilityLabel(L("保护照片"))
            .accessibilityHint(L("以后不再参与清理，只能从首页受保护照片中解除"))
            .accessibilityIdentifier("home.protect")
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .frame(minHeight: 50)
    }
}

/// Drag state lives with the card, so each gesture frame does not rebuild the
/// workspace or traverse its task. Decisions are persisted after the exit.
struct SwipePhotoCard<PhotoContent: View>: View {
    let photo: PhotoItem
    let next: PhotoItem?
    let decision: PhotoDecision?
    var reduceMotion = false
    var canRemove = true
    var canKeep = true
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
            let cardShape = RoundedRectangle(cornerRadius: 20, style: .continuous)
            ZStack {
                // A loaded image keeps its identity when promoted from the
                // back to the front. Separate image slots would load it again.
                ForEach([photo] + (next.map { [$0] } ?? [])) { item in
                    let isCurrent = item.id == photo.id
                    let permitted = drag < 0 ? canRemove : canKeep
                    let activeStampOpacity = isCurrent && permitted && abs(drag) > 6 ? min(1, abs(drag) / 56) : 0
                    let activeLaterOpacity = isCurrent && onLater != nil ? laterProgress : 0
                    image(item)
                        .background(KachaPalette.elevated)
                        .clipShape(cardShape)
                        .overlay {
                            if isCurrent && permitted && abs(drag) > 12 {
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
                                Image(systemName: drag >= 0 ? "checkmark" : "trash")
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
                        .accessibilityLabel([item.subtitle, item.isFavorite ? L("系统已收藏") : nil]
                            .compactMap { $0 }.joined(separator: ", "))
                        .accessibilityAddTraits(.isButton)
                        .accessibilityIdentifier(isCurrent ? "workspace.currentPhoto" : "workspace.nextPhoto")
                        .accessibilityHint(gestureHint)
                        .accessibilityActions {
                            if canRemove { Button(L("标为待删")) { _ = choose(.delete) } }
                            if canKeep { Button(L("保留")) { _ = choose(.keep) } }
                            if let onLater { Button(L("稍后再看"), action: onLater) }
                        }
                        .scaleEffect(isCurrent || reduceMotion ? 1 : 0.95 + progress * 0.05)
                        .overlay { cardShape.strokeBorder(KachaPalette.hairline, lineWidth: 0.5).allowsHitTesting(false) }
                        .rotationEffect(.degrees(!isCurrent || reduceMotion ? 0 : Double(drag / max(1, geometry.size.width)) * 12), anchor: .bottom)
                        .offset(x: isCurrent ? drag : 0,
                                y: isCurrent ? verticalDrag : 0)
                        .opacity(isCurrent && departing && reduceMotion ? 0 : 1)
                        .highPriorityGesture(DragGesture(minimumDistance: 14, coordinateSpace: .global)
                            .onChanged { value in
                                guard isCurrent, decision == nil else { return }
                                if abs(value.translation.width) > abs(value.translation.height) {
                                    verticalDrag = 0
                                    drag = value.translation.width
                                    let pastThreshold = (drag < 0 ? canRemove : canKeep) && abs(drag) > 75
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
                                } else {
                                    crossedThreshold = false
                                    drag = 0
                                    verticalDrag = 0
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

    private var gestureHint: String {
        if !canKeep { return L("向左滑，或者点下方的待删按钮。") }
        if !canRemove { return L("系统暂不允许删除") }
        return onLater == nil ? L("左滑待删，右滑保留，轻点查看详情") :
            L("左滑待删，右滑保留，上滑稍后再看，轻点查看详情")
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
