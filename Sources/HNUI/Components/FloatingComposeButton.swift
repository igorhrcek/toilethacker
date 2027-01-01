import SwiftUI

/// Floating Liquid Glass circular action button for quickly adding a comment to the current story.
public struct FloatingComposeButton: View {
    public let palette: ThemePalette
    public let action: () -> Void

    public init(palette: ThemePalette, action: @escaping () -> Void) {
        self.palette = palette
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            iconView
        }
        .buttonStyle(TactileButtonStyle(pressedScale: 0.94))
        .accessibilityLabel("Add comment to story")
        .accessibilityIdentifier("floating-add-comment")
    }

    @ViewBuilder
    private var iconView: some View {
        let symbol = Image(systemName: "plus.bubble")
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(palette.accent)
            .frame(width: 52, height: 52)

        #if os(iOS)
            if #available(iOS 26.0, *) {
                symbol
                    .glassEffect(.regular.interactive(), in: .circle)
            } else {
                fallbackGlass(symbol)
            }
        #else
            fallbackGlass(symbol)
        #endif
    }

    private func fallbackGlass(_ content: some View) -> some View {
        content
            .background(
                Circle()
                    .fill(.ultraThinMaterial)
                    .shadow(color: Color.black.opacity(palette.isDark ? 0.45 : 0.14), radius: 12, y: 4)
            )
            .overlay(
                Circle()
                    .strokeBorder(palette.separator.opacity(0.9), lineWidth: 0.75)
            )
    }
}
