import Foundation
import Testing
@testable import HNCore

@Suite("HNHTMLParser")
struct HNHTMLParserTests {
    @Test func parsesUnclosedParagraphsAndEntities() {
        let html = "True.<p>And in both cases &quot;preach&quot; &amp; &#x27;build&#x27; &gt; 0 &lt; 1."
        let blocks = HNHTMLParser.parse(html)

        #expect(blocks.count == 2)
        #expect(blocks[0] == .paragraph([.text("True.")]))
        #expect(blocks[1] == .paragraph([.text("And in both cases \"preach\" & 'build' > 0 < 1.")]))
    }

    @Test func parsesLinksItalicsAndInlineCode() throws {
        let html = #"Check <i>this</i> and <code>swift test</code> at <a href="https://example.com/a?x=1&amp;y=2" rel="nofollow">example.com/a</a>."#
        let blocks = HNHTMLParser.parse(html)

        #expect(blocks.count == 1)
        guard case let .paragraph(spans) = blocks[0] else {
            Issue.record("Expected paragraph block")
            return
        }
        #expect(try spans == [
            .text("Check "),
            .italic("this"),
            .text(" and "),
            .code("swift test"),
            .text(" at "),
            .link(label: "example.com/a", url: #require(URL(string: "https://example.com/a?x=1&y=2"))),
            .text("."),
        ])
    }

    @Test func parsesQuotesAndDedentedCodeBlocks() {
        let html = """
        &gt; Quoted wisdom here<p>My reply:<pre><code>  let x = 1
          let y = 2
            let z = x + y</code></pre>
        """
        let blocks = HNHTMLParser.parse(html)

        #expect(blocks.count == 3)
        #expect(blocks[0] == .quote([.text("Quoted wisdom here")]))
        #expect(blocks[1] == .paragraph([.text("My reply:")]))
        #expect(blocks[2] == .codeBlock("let x = 1\nlet y = 2\n  let z = x + y"))
    }

    @Test func extractsPlainTextCleanly() {
        let html = "First paragraph.<p>Second <i>emphasized</i> <a href=\"https://hn.algolia.com\">link</a>."
        let plain = HNHTMLParser.plainText(from: html)
        #expect(plain == "First paragraph.\n\nSecond emphasized link.")
    }

    @Test func decodesDecimalAndHexEntities() {
        let decoded = HNHTMLParser
            .decodeEntities("Slash: &#x2F; Quote: &#39; Dash: &mdash; Amp: &amp; Unknown: &foo;")
        #expect(decoded == "Slash: / Quote: ' Dash: — Amp: & Unknown: &foo;")
    }
}
