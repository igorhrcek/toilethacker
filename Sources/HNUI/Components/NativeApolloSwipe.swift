import SwiftUI

#if os(iOS)
    import UIKit
#endif

/// Configuration for a single Apollo-style swipe action.
public struct NativeSwipeAction: Sendable {
    public let systemImage: String
    public let color: Color
    public let action: @MainActor @Sendable () -> Void

    public init(
        systemImage: String,
        color: Color,
        action: @escaping @MainActor @Sendable () -> Void
    ) {
        self.systemImage = systemImage
        self.color = color
        self.action = action
    }
}

public extension View {
    /// Attaches a native UIKit horizontal-only `UIPanGestureRecognizer` to the enclosing `List` cell
    /// while rendering the colored reveal backdrop and 1:1 sliding offset directly inside a
    /// self-contained `ZStack` (immune to `UICollectionViewListCell` background/transform quirks).
    func nativeApolloSwipe(
        leadingShort: NativeSwipeAction? = nil,
        leadingLong: NativeSwipeAction? = nil,
        trailingShort: NativeSwipeAction? = nil,
        trailingLong: NativeSwipeAction? = nil,
        hapticsEnabled: Bool = true
    ) -> some View {
        modifier(
            NativeApolloSwipeModifier(
                leadingShort: leadingShort,
                leadingLong: leadingLong,
                trailingShort: trailingShort,
                trailingLong: trailingLong,
                hapticsEnabled: hapticsEnabled
            )
        )
    }
}

private enum NativeSwipeTier: Equatable {
    case none
    case leadingShort
    case leadingLong
    case trailingShort
    case trailingLong
}

private struct NativeApolloSwipeModifier: ViewModifier {
    let leadingShort: NativeSwipeAction?
    let leadingLong: NativeSwipeAction?
    let trailingShort: NativeSwipeAction?
    let trailingLong: NativeSwipeAction?
    let hapticsEnabled: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragOffset: CGFloat = 0
    @State private var activeTier: NativeSwipeTier = .none

    private var activeSpec: NativeSwipeAction? {
        if dragOffset > 0 {
            return activeTier == .leadingLong ? (leadingLong ?? leadingShort) : leadingShort
        } else if dragOffset < 0 {
            return activeTier == .trailingLong ? (trailingLong ?? trailingShort) : trailingShort
        }
        return nil
    }

    func body(content: Content) -> some View {
        content
            .offset(x: dragOffset)
            .background {
                if dragOffset != 0, let spec = activeSpec {
                    let armed = activeTier != .none
                    let absX = abs(dragOffset)
                    let iconDim: CGFloat = 26
                    let inset = max(14, min(absX * 0.5 - iconDim * 0.5, absX - iconDim - 8))

                    Rectangle()
                        .fill(spec.color.opacity(armed ? 1.0 : 0.45))
                        .overlay(alignment: dragOffset > 0 ? .leading : .trailing) {
                            Image(systemName: spec.systemImage)
                                .font(.system(size: armed ? 20 : 17, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: iconDim, height: iconDim)
                                .scaleEffect(armed ? 1.08 : 0.9)
                                .animation(
                                    HNMotion.adaptive(HNMotion.quick, reduceMotion: reduceMotion),
                                    value: activeTier
                                )
                                .padding(dragOffset > 0 ? .leading : .trailing, inset)
                        }
                }
            }
            .background(
                NativeApolloSwipeBridge(
                    config: SwipeGestureConfig(
                        hasLeadingShort: leadingShort != nil,
                        hasLeadingLong: leadingLong != nil,
                        hasTrailingShort: trailingShort != nil,
                        hasTrailingLong: trailingLong != nil,
                        hapticsEnabled: hapticsEnabled
                    ),
                    onDragChanged: { dx, tier in
                        dragOffset = dx
                        activeTier = tier
                    },
                    onDragEnded: { triggered in
                        if reduceMotion {
                            dragOffset = 0
                            activeTier = .none
                        } else {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                                dragOffset = 0
                            }
                            activeTier = .none
                        }
                        execute(tier: triggered)
                    }
                )
                .allowsHitTesting(false)
            )
            .clipped()
            .onDisappear {
                dragOffset = 0
                activeTier = .none
            }
    }

    private func execute(tier: NativeSwipeTier) {
        switch tier {
        case .leadingShort:
            leadingShort?.action()
        case .leadingLong:
            (leadingLong ?? leadingShort)?.action()
        case .trailingShort:
            trailingShort?.action()
        case .trailingLong:
            (trailingLong ?? trailingShort)?.action()
        case .none:
            break
        }
    }
}

private struct SwipeGestureConfig: Sendable {
    var hasLeadingShort = false
    var hasLeadingLong = false
    var hasTrailingShort = false
    var hasTrailingLong = false
    var hapticsEnabled = true
}

#if os(iOS)
    private struct NativeApolloSwipeBridge: UIViewRepresentable {
        let config: SwipeGestureConfig
        let onDragChanged: @MainActor (CGFloat, NativeSwipeTier) -> Void
        let onDragEnded: @MainActor (NativeSwipeTier) -> Void

        func makeCoordinator() -> Coordinator {
            Coordinator()
        }

        func makeUIView(context: Context) -> AnchorView {
            let view = AnchorView()
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false
            let coordinator = context.coordinator
            coordinator.update(
                config: config,
                onDragChanged: onDragChanged,
                onDragEnded: onDragEnded
            )
            view.onWindowAttach = { [weak coordinator, weak view] in
                guard let coordinator, let view else { return }
                coordinator.attachIfNeeded(from: view)
            }
            return view
        }

        func updateUIView(_ uiView: AnchorView, context: Context) {
            context.coordinator.update(
                config: config,
                onDragChanged: onDragChanged,
                onDragEnded: onDragEnded
            )
            context.coordinator.attachIfNeeded(from: uiView)
        }

        static func dismantleUIView(_ uiView: AnchorView, coordinator: Coordinator) {
            coordinator.detach()
        }

        final class AnchorView: UIView {
            var onWindowAttach: (() -> Void)?

            override func didMoveToWindow() {
                super.didMoveToWindow()
                if window != nil {
                    onWindowAttach?()
                }
            }
        }

        @MainActor
        final class Coordinator: NSObject, UIGestureRecognizerDelegate {
            private var config = SwipeGestureConfig()
            private var onDragChanged: (@MainActor (CGFloat, NativeSwipeTier) -> Void)?
            private var onDragEnded: (@MainActor (NativeSwipeTier) -> Void)?

            private weak var attachedHostView: UIView?
            private var panGesture: UIPanGestureRecognizer?

            private var activeTier: NativeSwipeTier = .none
            private let shortThreshold: CGFloat = 50
            private let longThreshold: CGFloat = 116

            func update(
                config: SwipeGestureConfig,
                onDragChanged: @escaping @MainActor (CGFloat, NativeSwipeTier) -> Void,
                onDragEnded: @escaping @MainActor (NativeSwipeTier) -> Void
            ) {
                self.config = config
                self.onDragChanged = onDragChanged
                self.onDragEnded = onDragEnded
            }

            func attachIfNeeded(from anchor: UIView) {
                guard let hostView = findEnclosingGestureHost(from: anchor) else { return }
                if attachedHostView === hostView { return }

                detach()
                attachedHostView = hostView

                let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
                pan.delegate = self
                pan.cancelsTouchesInView = true
                hostView.addGestureRecognizer(pan)
                panGesture = pan
            }

            func detach() {
                if let hostView = attachedHostView, let pan = panGesture {
                    hostView.removeGestureRecognizer(pan)
                }
                panGesture = nil
                attachedHostView = nil
                activeTier = .none
            }

            private func findEnclosingGestureHost(from view: UIView) -> UIView? {
                var current: UIView? = view.superview
                while let candidate = current {
                    if let cell = candidate as? UICollectionViewCell {
                        return cell.contentView
                    }
                    if let cell = candidate as? UITableViewCell {
                        return cell.contentView
                    }
                    current = candidate.superview
                }
                return view.superview
            }

            // MARK: - UIGestureRecognizerDelegate

            nonisolated func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
                MainActor.assumeIsolated {
                    guard let pan = gestureRecognizer as? UIPanGestureRecognizer,
                          let view = pan.view
                    else { return false }

                    let velocity = pan.velocity(in: view)
                    let location = pan.location(in: view)

                    // Never intercept iOS interactive edge-swipe back navigation.
                    if location.x < 28, velocity.x > 0 {
                        return false
                    }

                    // Strict horizontal intent check: vertical pans go 100% natively to UIScrollView.
                    guard abs(velocity.x) > abs(velocity.y) * 1.5, abs(velocity.x) > 15 else {
                        return false
                    }

                    // Only engage if an action is configured in the swipe direction.
                    if velocity.x > 0 {
                        return config.hasLeadingShort
                    } else {
                        return config.hasTrailingShort
                    }
                }
            }

            nonisolated func gestureRecognizer(
                _ gestureRecognizer: UIGestureRecognizer,
                shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
            ) -> Bool {
                false
            }

            // MARK: - Pan Handling

            @objc
            private func handlePan(_ pan: UIPanGestureRecognizer) {
                guard let hostView = attachedHostView else { return }
                let translationX = pan.translation(in: hostView).x

                switch pan.state {
                case .began:
                    activeTier = .none
                    let dx = dampedOffset(for: translationX)
                    onDragChanged?(dx, .none)

                case .changed:
                    let dx = dampedOffset(for: translationX)
                    let newTier = resolveTier(for: dx)
                    if newTier != activeTier {
                        fireHaptic(for: newTier)
                        activeTier = newTier
                    }
                    onDragChanged?(dx, newTier)

                case .ended, .cancelled, .failed:
                    let triggered = pan.state == .ended ? activeTier : .none
                    activeTier = .none
                    onDragEnded?(triggered)

                default:
                    break
                }
            }

            private func dampedOffset(for rawX: CGFloat) -> CGFloat {
                if rawX > 0 {
                    guard config.hasLeadingShort else { return 0 }
                    return rawX <= 140 ? rawX : 140 + (rawX - 140) * 0.25
                } else {
                    guard config.hasTrailingShort else { return 0 }
                    return rawX >= -140 ? rawX : -140 + (rawX + 140) * 0.25
                }
            }

            private func resolveTier(for dx: CGFloat) -> NativeSwipeTier {
                if dx >= longThreshold, config.hasLeadingLong { return .leadingLong }
                if dx >= shortThreshold, config.hasLeadingShort { return .leadingShort }
                if dx <= -longThreshold, config.hasTrailingLong { return .trailingLong }
                if dx <= -shortThreshold, config.hasTrailingShort { return .trailingShort }
                return .none
            }

            private func fireHaptic(for tier: NativeSwipeTier) {
                guard config.hapticsEnabled else { return }
                switch tier {
                case .leadingShort, .trailingShort:
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                case .leadingLong, .trailingLong:
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                case .none:
                    break
                }
            }
        }
    }
#else
    private struct NativeApolloSwipeBridge: View {
        let config: SwipeGestureConfig
        let onDragChanged: @MainActor (CGFloat, NativeSwipeTier) -> Void
        let onDragEnded: @MainActor (NativeSwipeTier) -> Void

        var body: some View {
            Color.clear
        }
    }
#endif
