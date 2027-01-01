import HNCore
import SwiftUI

/// Lightweight domain favicon badge supporting Small (14pt) and Large (28pt) sizes
/// with independent Full Color and Monochrome color modes.
public struct FaviconView: View {
    public let host: String
    public let palette: ThemePalette
    public let style: AppSettings.SiteIconStyle
    public let colorMode: AppSettings.SiteIconColorMode

    public init(
        host: String,
        palette: ThemePalette,
        style: AppSettings.SiteIconStyle = .small,
        colorMode: AppSettings.SiteIconColorMode = .fullColor
    ) {
        self.host = host
        self.palette = palette
        self.style = style
        self.colorMode = colorMode
    }

    public static func dimension(for style: AppSettings.SiteIconStyle) -> CGFloat {
        switch style {
        case .off: 0
        case .small: 14
        case .large: 28
        }
    }

    private var dimension: CGFloat {
        Self.dimension(for: style)
    }

    private var cornerRadius: CGFloat {
        style == .large ? 7 : 3.5
    }

    private var isMonochrome: Bool {
        colorMode == .monochrome
    }

    private var iconURL: URL? {
        let encoded = host.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? host
        let sz = style == .large ? 128 : 64
        return URL(string: "https://www.google.com/s2/favicons?domain=\(encoded)&sz=\(sz)")
    }

    private var initial: String {
        String(host.prefix(1)).uppercased()
    }

    public var body: some View {
        ZStack {
            if style == .large {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(palette.surface)
            }
            if let iconURL {
                AsyncImage(url: iconURL) { phase in
                    switch phase {
                    case let .success(image):
                        image
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .saturation(isMonochrome ? 0 : 1)
                            .opacity(isMonochrome ? 0.82 : 1.0)
                            .padding(style == .large ? 3 : 0)
                    default:
                        fallbackBadge
                    }
                }
            } else {
                fallbackBadge
            }
        }
        .frame(width: dimension, height: dimension)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay {
            if style == .large {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(palette.separator, lineWidth: 0.5)
            }
        }
    }

    private var fallbackBadge: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(palette.elevatedSurface)
            Text(initial)
                .font(.system(size: style == .large ? 13 : 8.5, weight: .bold, design: .rounded))
                .foregroundStyle(isMonochrome ? palette.secondaryText : palette.accent)
        }
    }
}
