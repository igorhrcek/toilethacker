import SwiftUI

/// Centralized motion tokens following strict UI motion discipline:
/// - Strong ease-out (`cubic-bezier(0.23, 1, 0.32, 1)`) for entrances and state feedback
/// - All UI transitions under 250ms; zero bounce on high-frequency confirmation elements
/// - Reduced-motion variants automatically drop positional/scale movement for gentle fades
public enum HNMotion {
    /// Strong UI ease-out (`cubic-bezier(0.23, 1, 0.32, 1)`).
    public static func easeOut(duration: Double) -> Animation {
        .timingCurve(0.23, 1.0, 0.32, 1.0, duration: duration)
    }

    /// Crisp tactile button press (140ms ease-out).
    public static let press = easeOut(duration: 0.14)

    /// Quick UI state transition (180ms ease-out).
    public static let quick = easeOut(duration: 0.18)

    /// Comment collapse / expand accordion response (220ms zero-bounce snappy).
    public static let collapse = Animation.snappy(duration: 0.22, extraBounce: 0)

    /// Frequent confirmation toast enter (220ms ease-out) & faster exit (170ms ease-out).
    public static let toastEnter = easeOut(duration: 0.22)
    public static let toastExit = easeOut(duration: 0.17)

    /// Returns a gentler opacity-safe animation when Reduce Motion is enabled.
    public static func adaptive(_ animation: Animation, reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeOut(duration: 0.12) : animation
    }
}

/// Tactile press-feedback button style (`scale(0.97)` + subtle dim on press, 140ms strong ease-out).
/// Automatically degrades to opacity-only feedback when Reduce Motion is enabled.
public struct TactileButtonStyle: ButtonStyle {
    public let pressedScale: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(pressedScale: CGFloat = 0.97) {
        self.pressedScale = pressedScale
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? pressedScale : 1.0)
            .opacity(configuration.isPressed ? 0.86 : 1.0)
            .animation(HNMotion.press, value: configuration.isPressed)
    }
}
