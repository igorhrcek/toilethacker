import SwiftUI
#if os(iOS)
    import UIKit
#endif

/// Tracks vertical scroll travel distance without mutating any `@Observable` SwiftUI state per frame.
public extension View {
    func trackScrollDistance(_ onDelta: @escaping @MainActor (Double) -> Void) -> some View {
        modifier(ScrollDistanceModifier(onDelta: onDelta))
    }
}

/// Non-observable reference box so updating `lastY` during scroll never triggers SwiftUI re-renders.
@MainActor
private final class ScrollOffsetTracker {
    var lastY: CGFloat?
    var isPrimed = false
}

private struct ScrollDistanceModifier: ViewModifier {
    let onDelta: @MainActor (Double) -> Void
    @State private var tracker = ScrollOffsetTracker()

    func body(content: Content) -> some View {
        if #available(iOS 18.0, macOS 15.0, *) {
            content.onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y
            } action: { _, newY in
                guard tracker.isPrimed else {
                    tracker.lastY = newY
                    tracker.isPrimed = true
                    return
                }
                defer { tracker.lastY = newY }
                guard let previousY = tracker.lastY else { return }
                let delta = abs(newY - previousY)
                guard delta >= 0.5, delta <= 400 else { return }
                onDelta(Double(delta))
            }
        } else {
            #if os(iOS)
                content.background(
                    LegacyScrollDistanceObserver(onDelta: onDelta)
                        .frame(width: 0, height: 0)
                        .allowsHitTesting(false)
                )
            #else
                content
            #endif
        }
    }
}

#if os(iOS)
    private struct LegacyScrollDistanceObserver: UIViewRepresentable {
        let onDelta: @MainActor (Double) -> Void

        func makeUIView(context _: Context) -> ScrollObserverView {
            ScrollObserverView(onDelta: onDelta)
        }

        func updateUIView(_ uiView: ScrollObserverView, context _: Context) {
            uiView.onDelta = onDelta
            uiView.attachIfNeeded()
        }
    }

    @MainActor
    private final class ScrollObserverView: UIView {
        var onDelta: @MainActor (Double) -> Void
        private var observation: NSKeyValueObservation?
        private weak var observedScrollView: UIScrollView?

        init(onDelta: @escaping @MainActor (Double) -> Void) {
            self.onDelta = onDelta
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            isHidden = true
        }

        @available(*, unavailable)
        required init?(coder _: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil {
                detach()
            } else {
                attachIfNeeded()
            }
        }

        func attachIfNeeded() {
            guard observedScrollView == nil, window != nil,
                  let scrollView = findEnclosingScrollView() else { return }
            observedScrollView = scrollView
            observation = scrollView.observe(\.contentOffset, options: [
                .old,
                .new,
            ]) { [weak self] _, change in
                guard let oldY = change.oldValue?.y, let newY = change.newValue?.y else { return }
                let delta = abs(newY - oldY)
                guard delta >= 0.5, delta <= 400 else { return }
                MainActor.assumeIsolated {
                    guard let self,
                          let activeScrollView = self.observedScrollView,
                          activeScrollView.isDragging || activeScrollView.isDecelerating
                    else { return }
                    self.onDelta(Double(delta))
                }
            }
        }

        private func detach() {
            observation?.invalidate()
            observation = nil
            observedScrollView = nil
        }

        private func findEnclosingScrollView() -> UIScrollView? {
            var current: UIView? = superview
            var levels = 0
            while let view = current, levels < 6 {
                if let scrollView = view as? UIScrollView {
                    return scrollView
                }
                if let nested = firstScrollView(in: view, excluding: self) {
                    return nested
                }
                current = view.superview
                levels += 1
            }
            return nil
        }

        private func firstScrollView(in root: UIView, excluding ignored: UIView) -> UIScrollView? {
            for subview in root.subviews where subview !== ignored {
                if let scrollView = subview as? UIScrollView {
                    return scrollView
                }
                if let found = firstScrollView(in: subview, excluding: ignored) {
                    return found
                }
            }
            return nil
        }
    }
#endif
