import HNCore
import SwiftUI

/// Asynchronously loads and displays an article's OpenGraph / Twitter Card featured image.
/// Gracefully collapses to zero height when the article has no preview image.
public struct ArticlePreviewImageView: View {
    public let articleURL: URL
    public let height: CGFloat
    public let cornerRadius: CGFloat
    public let palette: ThemePalette

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var imageURL: URL?

    public init(
        articleURL: URL,
        height: CGFloat = 180,
        cornerRadius: CGFloat = 12,
        palette: ThemePalette
    ) {
        self.articleURL = articleURL
        self.height = height
        self.cornerRadius = cornerRadius
        self.palette = palette
    }

    public var body: some View {
        Group {
            if let imageURL {
                AsyncImage(
                    url: imageURL,
                    transaction: Transaction(animation: reduceMotion ? nil : HNMotion.quick)
                ) { phase in
                    if case let .success(image) = phase {
                        image
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity)
                            .frame(height: height)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                    .strokeBorder(palette.separator, lineWidth: 0.5)
                            }
                            .transition(.opacity)
                    }
                }
            }
        }
        .task(id: articleURL) {
            let fetched = await ArticlePreviewFetcher.shared.featuredImageURL(for: articleURL)
            if !Task.isCancelled {
                imageURL = fetched
            }
        }
    }
}
