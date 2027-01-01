import SwiftUI

/// Minimalist floating capsule for effortless jumping between top-level comments.
public struct FloatingJumpBar: View {
    public let palette: ThemePalette
    public let onPrevious: () -> Void
    public let onNext: () -> Void

    public init(
        palette: ThemePalette,
        onPrevious: @escaping () -> Void,
        onNext: @escaping () -> Void
    ) {
        self.palette = palette
        self.onPrevious = onPrevious
        self.onNext = onNext
    }

    public var body: some View {
        HStack(spacing: 2) {
            Button(action: onPrevious) {
                Image(systemName: "chevron.up")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 40, height: 38)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Previous root comment")

            Divider()
                .frame(height: 18)

            Button(action: onNext) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 40, height: 38)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Next root comment")
        }
        .foregroundStyle(palette.primaryText)
        .background(
            Capsule(style: .continuous)
                .fill(palette.elevatedSurface.opacity(0.95))
                .shadow(color: Color.black.opacity(palette.isDark ? 0.45 : 0.12), radius: 12, y: 4)
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(palette.separator, lineWidth: 0.5)
        )
    }
}
