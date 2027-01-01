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
    /// Attaches a native UIKit `UIPanGestureRecognizer` directly to the enclosing `List` cell
    /// (`UICollectionViewCell`) for true 120fps Apollo-style short-pull (~52 pt) and long-pull (~118 pt)
    /// swipes with zero vertical scroll interference and zero SwiftUI body re-evaluations during drag.
    func nativeApolloSwipe(
        leadingShort: NativeSwipeAction? = nil,
        leadingLong: NativeSwipeAction? = nil,
        trailingShort: NativeSwipeAction? = nil,
        trailingLong: NativeSwipeAction? = nil,
        hapticsEnabled: Bool = true
    ) -> some View {
        background(
            NativeApolloSwipeBridge(
                leadingShort: leadingShort,
                leadingLong: leadingLong,
                trailingShort: trailingShort,
                trailingLong: trailingLong,
                hapticsEnabled: hapticsEnabled
            )
            .allowsHitTesting(false)
        )
    }
}

#if os(iOS)
    private struct NativeApolloSwipeBridge: UIViewRepresentable {
        let leadingShort: NativeSwipeAction?
        let leadingLong: NativeSwipeAction?
        let trailingShort: NativeSwipeAction?
        let trailingLong: NativeSwipeAction?
        let hapticsEnabled: Bool

        func makeCoordinator() -> Coordinator {
            Coordinator()
        }

        func makeUIView(context: Context) -> AnchorView {
            let view = AnchorView()
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false
            let coordinator = context.coordinator
            coordinator.update(
                leadingShort: leadingShort,
                leadingLong: leadingLong,
                trailingShort: trailingShort,
                trailingLong: trailingLong,
                hapticsEnabled: hapticsEnabled
            )
            view.onWindowAttach = { [weak coordinator, weak view] in
                guard let coordinator, let view else { return }
                coordinator.attachIfNeeded(from: view)
            }
            return view
        }

        func updateUIView(_ uiView: AnchorView, context: Context) {
            context.coordinator.update(
                leadingShort: leadingShort,
                leadingLong: leadingLong,
                trailingShort: trailingShort,
                trailingLong: trailingLong,
                hapticsEnabled: hapticsEnabled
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
            private var leadingShort: NativeSwipeAction?
            private var leadingLong: NativeSwipeAction?
            private var trailingShort: NativeSwipeAction?
            private var trailingLong: NativeSwipeAction?
            private var hapticsEnabled = true

            private weak var attachedCell: UICollectionViewCell?
            private var panGesture: UIPanGestureRecognizer?
            private var backdropView: UIView?
            private var iconView: UIImageView?

            private enum Tier: Equatable {
                case none
                case leadingShort
                case leadingLong
                case trailingShort
                case trailingLong
            }

            private var activeTier: Tier = .none
            private let shortThreshold: CGFloat = 50
            private let longThreshold: CGFloat = 116

            func update(
                leadingShort: NativeSwipeAction?,
                leadingLong: NativeSwipeAction?,
                trailingShort: NativeSwipeAction?,
                trailingLong: NativeSwipeAction?,
                hapticsEnabled: Bool
            ) {
                self.leadingShort = leadingShort
                self.leadingLong = leadingLong
                self.trailingShort = trailingShort
                self.trailingLong = trailingLong
                self.hapticsEnabled = hapticsEnabled
            }

            func attachIfNeeded(from anchor: UIView) {
                guard let cell = findEnclosingCell(from: anchor) else { return }
                if attachedCell === cell { return }

                detach()
                attachedCell = cell
                cell.clipsToBounds = true

                let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
                pan.delegate = self
                pan.cancelsTouchesInView = true
                cell.contentView.addGestureRecognizer(pan)
                panGesture = pan

                let backdrop = UIView(frame: cell.bounds)
                backdrop.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                backdrop.isHidden = true
                backdrop.isUserInteractionEnabled = false

                let icon = UIImageView()
                icon.contentMode = .scaleAspectFit
                icon.tintColor = .white
                backdrop.addSubview(icon)

                cell.insertSubview(backdrop, belowSubview: cell.contentView)
                backdropView = backdrop
                iconView = icon
            }

            func detach() {
                if let cell = attachedCell, let pan = panGesture {
                    cell.contentView.removeGestureRecognizer(pan)
                    cell.contentView.transform = .identity
                }
                backdropView?.removeFromSuperview()
                panGesture = nil
                backdropView = nil
                iconView = nil
                attachedCell = nil
                activeTier = .none
            }

            private func findEnclosingCell(from view: UIView) -> UICollectionViewCell? {
                var current: UIView? = view.superview
                while let candidate = current {
                    if let cell = candidate as? UICollectionViewCell {
                        return cell
                    }
                    current = candidate.superview
                }
                return nil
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
                    guard abs(velocity.x) > abs(velocity.y) * 1.6, abs(velocity.x) > 30 else {
                        return false
                    }

                    // Only engage if an action is configured in the swipe direction.
                    if velocity.x > 0 {
                        return leadingShort != nil
                    } else {
                        return trailingShort != nil
                    }
                }
            }

            nonisolated func gestureRecognizer(
                _ gestureRecognizer: UIGestureRecognizer,
                shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
            ) -> Bool {
                false
            }

            // MARK: - Pan Handling (100% UIKit / CoreAnimation 120fps)

            @objc
            private func handlePan(_ pan: UIPanGestureRecognizer) {
                guard let cell = attachedCell else { return }
                let translationX = pan.translation(in: cell.contentView).x

                switch pan.state {
                case .began:
                    activeTier = .none
                    backdropView?.frame = cell.bounds
                    backdropView?.isHidden = false

                case .changed:
                    let dx = dampedOffset(for: translationX)
                    cell.contentView.transform = CGAffineTransform(translationX: dx, y: 0)

                    let newTier = resolveTier(for: dx)
                    if newTier != activeTier {
                        fireHaptic(for: newTier)
                        activeTier = newTier
                    }
                    updateBackdrop(cell: cell, offset: dx, tier: newTier)

                case .ended, .cancelled, .failed:
                    let triggered = pan.state == .ended ? activeTier : .none
                    activeTier = .none

                    UIView.animate(
                        withDuration: 0.26,
                        delay: 0,
                        usingSpringWithDamping: 0.84,
                        initialSpringVelocity: 0.4,
                        options: [.allowUserInteraction, .curveEaseOut]
                    ) {
                        cell.contentView.transform = .identity
                    } completion: { [weak self] _ in
                        self?.backdropView?.isHidden = true
                    }

                    execute(tier: triggered)

                default:
                    break
                }
            }

            private func dampedOffset(for rawX: CGFloat) -> CGFloat {
                if rawX > 0 {
                    guard leadingShort != nil else { return 0 }
                    return rawX <= 140 ? rawX : 140 + (rawX - 140) * 0.25
                } else {
                    guard trailingShort != nil else { return 0 }
                    return rawX >= -140 ? rawX : -140 + (rawX + 140) * 0.25
                }
            }

            private func resolveTier(for dx: CGFloat) -> Tier {
                if dx >= longThreshold, leadingLong != nil { return .leadingLong }
                if dx >= shortThreshold, leadingShort != nil { return .leadingShort }
                if dx <= -longThreshold, trailingLong != nil { return .trailingLong }
                if dx <= -shortThreshold, trailingShort != nil { return .trailingShort }
                return .none
            }

            private func fireHaptic(for tier: Tier) {
                guard hapticsEnabled else { return }
                switch tier {
                case .leadingShort, .trailingShort:
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                case .leadingLong, .trailingLong:
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                case .none:
                    break
                }
            }

            private func updateBackdrop(cell: UICollectionViewCell, offset: CGFloat, tier: Tier) {
                guard let backdrop = backdropView, let icon = iconView else { return }
                let spec: NativeSwipeAction? = if offset > 0 {
                    tier == .leadingLong ? (leadingLong ?? leadingShort) : leadingShort
                } else {
                    tier == .trailingLong ? (trailingLong ?? trailingShort) : trailingShort
                }
                guard let spec else {
                    backdrop.backgroundColor = .clear
                    icon.image = nil
                    return
                }

                let armed = tier != .none
                backdrop.backgroundColor = UIColor(spec.color).withAlphaComponent(armed ? 1.0 : 0.42)
                let symbolSize: CGFloat = armed ? 20 : 17
                let config = UIImage.SymbolConfiguration(pointSize: symbolSize, weight: .semibold)
                icon.image = UIImage(systemName: spec.systemImage, withConfiguration: config)

                let iconDim: CGFloat = 26
                let cy = (cell.bounds.height - iconDim) * 0.5
                if offset > 0 {
                    let cx = min(max(14, offset * 0.5 - iconDim * 0.5), offset - iconDim - 8)
                    icon.frame = CGRect(x: max(12, cx), y: cy, width: iconDim, height: iconDim)
                } else {
                    let absX = -offset
                    let cx = cell.bounds.width - max(12 + iconDim, min(absX * 0.5 + iconDim * 0.5, absX - 8))
                    icon.frame = CGRect(x: cx, y: cy, width: iconDim, height: iconDim)
                }
            }

            private func execute(tier: Tier) {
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
    }
#else
    private struct NativeApolloSwipeBridge: View {
        let leadingShort: NativeSwipeAction?
        let leadingLong: NativeSwipeAction?
        let trailingShort: NativeSwipeAction?
        let trailingLong: NativeSwipeAction?
        let hapticsEnabled: Bool

        var body: some View {
            Color.clear
        }
    }
#endif
