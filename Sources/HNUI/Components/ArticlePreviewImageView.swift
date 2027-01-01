import HNCore
import SwiftUI

#if os(iOS)
    import UIKit

    private typealias NativeImage = UIImage
#elseif os(macOS)
    import AppKit

    private typealias NativeImage = NSImage
#endif

/// Reliably loads and displays an article's OpenGraph / Twitter Card featured image directly
/// from `ArticlePreviewFetcher`'s decoded byte cache (avoiding `AsyncImage` 0x0 stalls inside `List`).
/// Renders zero layout space and zero phantom padding when an article has no featured image.
public struct ArticlePreviewImageView: View {
    public let articleURL: URL
    public let height: CGFloat
    public let cornerRadius: CGFloat
    public let topPadding: CGFloat
    public let palette: ThemePalette
    public let onTap: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var loadedImage: NativeImage?

    public init(
        articleURL: URL,
        height: CGFloat = 180,
        cornerRadius: CGFloat = 12,
        topPadding: CGFloat = 0,
        palette: ThemePalette,
        onTap: (() -> Void)? = nil
    ) {
        self.articleURL = articleURL
        self.height = height
        self.cornerRadius = cornerRadius
        self.topPadding = topPadding
        self.palette = palette
        self.onTap = onTap
    }

    public var body: some View {
        VStack(spacing: 0) {
            if let loadedImage {
                let rendered = swiftUIImage(loadedImage)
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
                    .padding(.top, topPadding)

                if let onTap {
                    Button(action: onTap) {
                        rendered
                    }
                    .buttonStyle(.borderless)
                } else {
                    rendered
                }
            }
        }
        .frame(maxWidth: .infinity)
        .task(id: articleURL) {
            if let cached = await ArticlePreviewFetcher.shared.cachedImageData(for: articleURL),
               let img = decodeImage(cached)
            {
                loadedImage = img
                return
            }
            let data = await ArticlePreviewFetcher.shared.featuredImageData(for: articleURL)
            guard !Task.isCancelled, let data, let img = decodeImage(data) else { return }
            if reduceMotion {
                loadedImage = img
            } else {
                withAnimation(HNMotion.quick) {
                    loadedImage = img
                }
            }
        }
    }

    private func decodeImage(_ data: Data) -> NativeImage? {
        #if os(iOS)
            UIImage(data: data)
        #elseif os(macOS)
            NSImage(data: data)
        #endif
    }

    private func swiftUIImage(_ image: NativeImage) -> Image {
        #if os(iOS)
            Image(uiImage: image)
        #elseif os(macOS)
            Image(nsImage: image)
        #endif
    }
}
