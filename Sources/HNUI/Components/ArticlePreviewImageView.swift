import HNCore
import ImageIO
import SwiftUI

#if os(iOS)
    import UIKit

    public typealias ArticlePreviewNativeImage = UIImage
#elseif os(macOS)
    import AppKit

    public typealias ArticlePreviewNativeImage = NSImage
#endif

/// Sendable wrapper around an immutable, pre-decoded platform image.
public struct DecodedPreviewImage: @unchecked Sendable {
    public let image: ArticlePreviewNativeImage

    public init(_ image: ArticlePreviewNativeImage) {
        self.image = image
    }
}

/// Synchronous decoded preview image state for Frame-0 rendering in SwiftUI `List` cells.
public enum ArticlePreviewDecodedState: Sendable {
    case pending
    case noImage
    case ready(DecodedPreviewImage)
}

/// Thread-safe, off-main-thread decoded preview image cache with LRU eviction and synchronous
/// negative caching. Decodes images with `ImageIO` downsampling + `preparingForDisplay()` on UIKit
/// so scrolling never triggers main-thread decompression or mid-scroll cell height shifts.
public final class ArticlePreviewImageCache: @unchecked Sendable {
    public static let shared = ArticlePreviewImageCache()

    private let fetcher: ArticlePreviewFetcher
    private let lock = NSLock()
    private var decodedByURL: [URL: DecodedPreviewImage] = [:]
    private var decodedLRU: [URL] = []
    private var invalidURLs: Set<URL> = []
    private var invalidOrder: [URL] = []
    private let maxDecodedImages = 72
    private let maxInvalidEntries = 400

    public init(fetcher: ArticlePreviewFetcher = .shared) {
        self.fetcher = fetcher
        #if os(iOS)
            NotificationCenter.default.addObserver(
                forName: UIApplication.didReceiveMemoryWarningNotification,
                object: nil,
                queue: nil
            ) { [weak self] _ in
                self?.evictDecodedImages()
            }
        #endif
    }

    /// Fast, synchronous lookup callable directly in SwiftUI `init` and `body` on Frame 0.
    public func cachedState(for articleURL: URL) -> ArticlePreviewDecodedState {
        lock.lock()
        if let decoded = decodedByURL[articleURL] {
            touchLocked(articleURL)
            lock.unlock()
            return .ready(decoded)
        }
        if invalidURLs.contains(articleURL) {
            lock.unlock()
            return .noImage
        }
        lock.unlock()

        switch fetcher.cachedState(for: articleURL) {
        case .noImage:
            return .noImage
        case .pending, .imageData:
            return .pending
        }
    }

    /// Proactively fetches OpenGraph URLs, downloads image bytes, and decodes images off the main
    /// thread with bounded concurrency so upcoming rows render at Frame 0 with zero layout shift.
    public func preload(urls: [URL], maxConcurrent: Int = 5) async {
        guard !urls.isEmpty else { return }

        var pending: [URL] = []
        pending.reserveCapacity(urls.count)
        for url in urls {
            switch cachedState(for: url) {
            case .ready, .noImage:
                continue
            case .pending:
                pending.append(url)
            }
        }
        guard !pending.isEmpty else { return }

        await fetcher.preload(urls: pending, maxConcurrent: maxConcurrent) { [self] url, data in
            if case .ready = cachedState(for: url) { return }
            let decoded = await Task.detached(priority: .utility) {
                Self.decodeOffMainThread(data)
            }.value
            if let decoded {
                storeDecoded(decoded, for: url)
            } else {
                markInvalid(for: url)
            }
        }
    }

    /// Loads and decodes an image off the main thread for a cold-miss row.
    public func loadImage(for articleURL: URL) async -> DecodedPreviewImage? {
        switch cachedState(for: articleURL) {
        case let .ready(decoded):
            return decoded
        case .noImage:
            return nil
        case .pending:
            break
        }

        let data: Data? = if let cachedBytes = fetcher.cachedImageData(for: articleURL) {
            cachedBytes
        } else {
            await fetcher.featuredImageData(for: articleURL)
        }

        guard !Task.isCancelled else { return nil }
        if case let .ready(alreadyDecoded) = cachedState(for: articleURL) {
            return alreadyDecoded
        }
        guard let data else { return nil }

        let decoded = await Task.detached(priority: .userInitiated) {
            Self.decodeOffMainThread(data)
        }.value

        guard !Task.isCancelled else { return nil }

        if let decoded {
            storeDecoded(decoded, for: articleURL)
            return decoded
        } else {
            markInvalid(for: articleURL)
            return nil
        }
    }

    /// Clears decoded images (e.g. under memory pressure or in tests) while preserving negative cache.
    public func evictDecodedImages() {
        lock.lock()
        defer { lock.unlock() }
        decodedByURL.removeAll(keepingCapacity: false)
        decodedLRU.removeAll(keepingCapacity: false)
    }

    /// Clears all decoded and negative entries (primarily for tests).
    public func clearAll() {
        lock.lock()
        defer { lock.unlock() }
        decodedByURL.removeAll(keepingCapacity: false)
        decodedLRU.removeAll(keepingCapacity: false)
        invalidURLs.removeAll(keepingCapacity: false)
        invalidOrder.removeAll(keepingCapacity: false)
    }

    /// Downsamples and eagerly decodes image bytes off the main thread.
    public nonisolated static func decodeOffMainThread(
        _ data: Data,
        maxPixelSize: CGFloat = 1080
    ) -> DecodedPreviewImage? {
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false,
        ]
        if let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) {
            let thumbnailOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            ]
            if let cgImage = CGImageSourceCreateThumbnailAtIndex(
                source,
                0,
                thumbnailOptions as CFDictionary
            ) {
                #if os(iOS)
                    let uiImage = UIImage(cgImage: cgImage)
                    let prepared = uiImage.preparingForDisplay() ?? uiImage
                    return DecodedPreviewImage(prepared)
                #elseif os(macOS)
                    let size = NSSize(width: cgImage.width, height: cgImage.height)
                    return DecodedPreviewImage(NSImage(cgImage: cgImage, size: size))
                #endif
            }
        }

        #if os(iOS)
            guard let fallback = UIImage(data: data) else { return nil }
            return DecodedPreviewImage(fallback.preparingForDisplay() ?? fallback)
        #elseif os(macOS)
            guard let fallback = NSImage(data: data) else { return nil }
            return DecodedPreviewImage(fallback)
        #endif
    }

    private func storeDecoded(_ decoded: DecodedPreviewImage, for url: URL) {
        lock.lock()
        defer { lock.unlock() }
        invalidURLs.remove(url)
        decodedByURL[url] = decoded
        touchLocked(url)
        while decodedLRU.count > maxDecodedImages {
            let evicted = decodedLRU.removeFirst()
            decodedByURL.removeValue(forKey: evicted)
        }
    }

    private func markInvalid(for url: URL) {
        lock.lock()
        if decodedByURL.removeValue(forKey: url) != nil {
            decodedLRU.removeAll { $0 == url }
        }
        if invalidURLs.insert(url).inserted {
            invalidOrder.append(url)
            while invalidOrder.count > maxInvalidEntries {
                let evicted = invalidOrder.removeFirst()
                invalidURLs.remove(evicted)
            }
        }
        lock.unlock()
        fetcher.markImageInvalid(for: url)
    }

    private func touchLocked(_ url: URL) {
        if let idx = decodedLRU.firstIndex(of: url) {
            decodedLRU.remove(at: idx)
        }
        decodedLRU.append(url)
    }
}

/// Reliably displays an article's OpenGraph / Twitter Card featured image with zero layout shift:
/// - Reads `ArticlePreviewImageCache` synchronously on Frame 0 so preloaded images paint instantly
///   and articles without preview images take zero space without ever showing/collapsing a box.
/// - For rare cold misses, holds a fixed-height surface frame and fades the image in via opacity
///   only, never animating row height inside `List`.
public struct ArticlePreviewImageView: View {
    public let articleURL: URL
    public let height: CGFloat
    public let cornerRadius: CGFloat
    public let topPadding: CGFloat
    public let bottomPadding: CGFloat
    public let palette: ThemePalette
    public let onTap: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var loadedState: ArticlePreviewDecodedState
    @State private var loadedURL: URL
    @State private var didFadeInFromPlaceholder = false

    public init(
        articleURL: URL,
        height: CGFloat = 180,
        cornerRadius: CGFloat = 12,
        topPadding: CGFloat = 0,
        bottomPadding: CGFloat = 0,
        palette: ThemePalette,
        onTap: (() -> Void)? = nil
    ) {
        self.articleURL = articleURL
        self.height = height
        self.cornerRadius = cornerRadius
        self.topPadding = topPadding
        self.bottomPadding = bottomPadding
        self.palette = palette
        self.onTap = onTap
        let initial = ArticlePreviewImageCache.shared.cachedState(for: articleURL)
        _loadedState = State(initialValue: initial)
        _loadedURL = State(initialValue: articleURL)
    }

    private var effectiveState: ArticlePreviewDecodedState {
        if loadedURL == articleURL {
            switch loadedState {
            case .ready, .noImage:
                return loadedState
            case .pending:
                break
            }
        }
        return ArticlePreviewImageCache.shared.cachedState(for: articleURL)
    }

    public var body: some View {
        let state = effectiveState

        Group {
            switch state {
            case .noImage:
                EmptyView()
            case .pending:
                cardContainer(image: nil)
            case let .ready(decoded):
                cardContainer(image: decoded)
            }
        }
        .task(id: articleURL) {
            let cached = ArticlePreviewImageCache.shared.cachedState(for: articleURL)
            switch cached {
            case .ready, .noImage:
                if loadedURL != articleURL || isPending(loadedState) {
                    var tx = Transaction()
                    tx.disablesAnimations = true
                    withTransaction(tx) {
                        didFadeInFromPlaceholder = false
                        loadedURL = articleURL
                        loadedState = cached
                    }
                }
                return
            case .pending:
                break
            }

            let decoded = await ArticlePreviewImageCache.shared.loadImage(for: articleURL)
            guard !Task.isCancelled else { return }

            if let decoded {
                didFadeInFromPlaceholder = true
                if reduceMotion {
                    var tx = Transaction()
                    tx.disablesAnimations = true
                    withTransaction(tx) {
                        loadedURL = articleURL
                        loadedState = .ready(decoded)
                    }
                } else {
                    withAnimation(HNMotion.quick) {
                        loadedURL = articleURL
                        loadedState = .ready(decoded)
                    }
                }
            } else {
                // Never animate row height inside List when collapsing a cold-miss no-image slot.
                var tx = Transaction()
                tx.disablesAnimations = true
                withTransaction(tx) {
                    loadedURL = articleURL
                    loadedState = .noImage
                }
            }
        }
    }

    @ViewBuilder
    private func cardContainer(image decoded: DecodedPreviewImage?) -> some View {
        // Fixed-geometry Rectangle owns the exact layout bounds; the image lives inside
        // `.overlay` so wide aspect ratios can never push `List` row width or shift height.
        let card = Rectangle()
            .fill(palette.surface)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .overlay {
                if let decoded {
                    swiftUIImage(decoded.image)
                        .resizable()
                        .scaledToFill()
                        .transition(didFadeInFromPlaceholder && !reduceMotion ? .opacity : .identity)
                }
            }
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(palette.separator, lineWidth: 0.5)
            }
            .padding(.top, topPadding)
            .padding(.bottom, bottomPadding)

        if let onTap {
            Button(action: onTap) {
                card
            }
            .buttonStyle(.borderless)
        } else {
            card
        }
    }

    private func isPending(_ state: ArticlePreviewDecodedState) -> Bool {
        if case .pending = state { return true }
        return false
    }

    private func swiftUIImage(_ image: ArticlePreviewNativeImage) -> Image {
        #if os(iOS)
            Image(uiImage: image)
        #elseif os(macOS)
            Image(nsImage: image)
        #endif
    }
}
