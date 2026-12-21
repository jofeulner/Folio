import Foundation
import Testing
@testable import FolioCore

struct SyntaxHighlighterTests {
    private func parts(_ text: String, _ language: CodeLanguage) -> [String] {
        SyntaxHighlighter.tokens(in: text, language: language).map {
            "\($0.kind):" + (text as NSString).substring(with: NSRange($0.range))
        }
    }

    @Test func swiftTokens() {
        #expect(parts("let höhe = max(1.5, 2) // \"x\"", .swift)
            == ["keyword:let", "function:max", "number:1.5", "number:2", "comment:// \"x\""])
        #expect(parts("/* a /* b */ c */ @State \"👋 \\\" let\" URL", .swift)
            == ["comment:/* a /* b */ c */", "keyword:@State", "string:\"👋 \\\" let\"", "type:URL"])
        #expect(parts("0..<3", .swift) == ["number:0", "number:3"])
    }

    @Test func otherLanguages() {
        #expect(parts("def f(x): # c\n '''a\nb'''", .python) == ["keyword:def", "function:f", "comment:# c", "string:'''a\nb'''"])
        #expect(parts("{\"a\": \"b\", \"c\": true}", .json) == ["property:\"a\"", "string:\"b\"", "property:\"c\"", "keyword:true"])
        #expect(parts("SELECT a FROM t -- x", .sql) == ["keyword:SELECT", "keyword:FROM", "comment:-- x"])
        #expect(parts("<a href=\"x\">if</a><!-- c -->", .html)
            == ["keyword:<a", "property:href", "string:\"x\"", "keyword:>", "keyword:</a", "keyword:>", "comment:<!-- c -->"])
        #expect(parts("name: it's # c", .yaml) == ["property:name", "comment:# c"])
        #expect(parts("fn f<'a>() 'x'", .rust) == ["keyword:fn", "string:'x'"])
        #expect(parts("a { color: #fff; }", .css) == ["property:color", "number:#fff"])
    }

    @Test(arguments: CodeLanguage.allCases)
    func brokenInputStaysInBounds(language: CodeLanguage) {
        for text in ["", "\"", "'", "\"\\", "/*", "<", "<!--", "<a b='", "@", "#", "\"\"\"", "👩‍💻'\\", "a:", "`x"] {
            let tokens = SyntaxHighlighter.tokens(in: text, language: language)
            #expect(tokens.allSatisfy { $0.range.lowerBound >= 0 && $0.range.upperBound <= text.utf16.count })
            #expect(zip(tokens, tokens.dropFirst()).allSatisfy { $0.range.upperBound <= $1.range.lowerBound })
        }
    }

    @Test func languageSurvivesFileAndMarkdown() throws {
        let blocks = MarkdownParser.blocks(from: "```py\nx = 1\n```\n```mermaid\ngraph\n```")
        #expect(blocks.map(\.language) == ["python", "mermaid"])
        let page = Page(title: "T", blocks: blocks)
        #expect(try PageCodec.decode(PageCodec.encode(page)) == page)
        #expect(MarkdownExporter.markdown(for: page).contains("```python\nx = 1\n```"))
        var block = blocks[0]
        block.setKind(.paragraph)
        #expect(block.language == nil)
    }
}
