import SwiftUI

/// Non-intrusive floating pill toast for optimistic action feedback.
public struct ToastOverlay: View {
    public let toast: ToastMessage?
    public let palette: ThemePalette

    public init(toast: ToastMessage?, palette: ThemePalette) {
        self.toast = toast
        self.palette = palette
    }

    public var body: some View {
        if let toast {
            HStack(spacing: 8) {
                Image(systemName: toast.systemImage)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(iconColor(for: toast.style))
                Text(toast.text)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(2)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                Capsule(style: .continuous)
                    .fill(palette.elevatedSurface)
                    .shadow(color: .black.opacity(palette.isDark ? 0.45 : 0.12), radius: 14, y: 6)
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(palette.separator, lineWidth: 0.5)
            )
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .padding(.bottom, 16)
            .padding(.horizontal, 20)
        }
    }

    private func iconColor(for style: ToastMessage.Style) -> Color {
        switch style {
        case .info: palette.secondaryText
        case .success: palette.accent
        case .error: Color.red
        }
    }
}
