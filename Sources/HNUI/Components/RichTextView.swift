import HNCore
import SwiftUI

/// Renders pre-parsed `[RichTextBlock]` natively with zero WebView overhead.
public struct RichTextView: View {
    public let blocks: [RichTextBlock]
    public let palette: ThemePalette
    public let typography: ThemeTypography
    public let highlightQuery: String?
    public let onOpenURL: (URL) -> Void

    public init(
        blocks: [RichTextBlock],
        palette: ThemePalette,
        typography: ThemeTypography,
        highlightQuery: String? = nil,
        onOpenURL: @escaping (URL) -> Void
    ) {
        self.blocks = blocks
        self.palette = palette
        self.typography = typography
        self.highlightQuery = highlightQuery
        self.onOpenURL = onOpenURL
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case let .paragraph(spans):
                    Text(buildAttributedString(from: spans, isQuote: false))
                        .font(typography.commentBody)
                        .tint(palette.accent)
                        .lineSpacing(typography.lineSpacing)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .environment(\.openURL, OpenURLAction { url in
                            onOpenURL(url)
                            return .handled
                        })

                case let .quote(spans):
                    Text(buildAttributedString(from: spans, isQuote: true))
                        .font(typography.commentBody)
                        .tint(palette.accent)
                        .lineSpacing(max(2, typography.lineSpacing - 0.5))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 12.5)
                        .overlay(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                                .fill(palette.quoteBorder)
                                .frame(width: 2.5)
                        }
                        .padding(.vertical, 2)
                        .environment(\.openURL, OpenURLAction { url in
                            onOpenURL(url)
                            return .handled
                        })

                case let .codeBlock(code):
                    ScrollView(.horizontal, showsIndicators: false) {
                        Text(code)
                            .font(typography.codeBody)
                            .foregroundStyle(palette.primaryText)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 9)
                            .textSelection(.enabled)
                    }
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(palette.codeBackground)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(palette.separator, lineWidth: 0.5)
                    )
                }
            }
        }
    }

    private func buildAttributedString(from spans: [RichTextSpan], isQuote: Bool) -> AttributedString {
        var result = AttributedString()
        let baseColor = isQuote ? palette.secondaryText : palette.primaryText

        for span in spans {
            switch span {
            case let .text(string):
                var part = AttributedString(string)
                part.foregroundColor = baseColor
                result.append(part)

            case let .italic(string):
                var part = AttributedString(string)
                part.foregroundColor = baseColor
                part.inlinePresentationIntent = .emphasized
                result.append(part)

            case let .code(string):
                var part = AttributedString(" \(string) ")
                part.font = typography.codeBody
                part.foregroundColor = palette.primaryText
                part.backgroundColor = palette.codeBackground
                result.append(part)

            case let .link(label, url):
                var part = AttributedString(label)
                part.foregroundColor = palette.accent
                part.underlineStyle = .single
                part.link = url
                result.append(part)
            }
        }

        if let query = highlightQuery?.trimmingCharacters(in: .whitespacesAndNewlines),
           !query.isEmpty
        {
            var searchStart = result.startIndex
            while searchStart < result.endIndex,
                  let range = result[searchStart...].range(of: query, options: .caseInsensitive)
            {
                result[range].backgroundColor = palette.accent.opacity(0.26)
                searchStart = range.upperBound
            }
        }

        return result
    }
}
