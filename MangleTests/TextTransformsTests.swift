import Foundation
import Testing
@testable import Mangle

@Suite struct WhitespaceTests {
    @Test func trimTrailingWhitespaceKeepsCRLF() {
        #expect(TextTransforms.trimTrailingWhitespace("a  \nb\t\r\nc") == "a\nb\r\nc")
    }

    @Test func normalizeIndentationRemovesCommonIndent() {
        #expect(TextTransforms.normalizeIndentation("    a\n      b\n\n    c", tabSize: 4) == "a\n  b\n\nc")
    }

    @Test func outdentRemovesOneLevelPerLine() {
        #expect(TextTransforms.outdentLines("\ta\n      b\n  c", tabSize: 4) == "a\n  b\nc")
    }

    @Test func indentSkipsEmptyLines() {
        #expect(TextTransforms.indentLines("a\n\nb", unit: "  ") == "  a\n\n  b")
    }

    @Test func tabsExpandToTheNextStop() {
        #expect(TextTransforms.tabsToSpaces("a\tb\n\tc", tabSize: 4) == "a   b\n    c")
    }

    @Test func spacesToTabsKeepsTheRemainder() {
        #expect(TextTransforms.spacesToTabs("      x", tabSize: 4) == "\t  x")
    }

    @Test func reindentPreservesLevels() {
        let text = "  a\n    b\nc"
        #expect(TextTransforms.reindent(text, from: .spaces(2), to: .tabs, tabSize: 4) == "\ta\n\t\tb\nc")
        #expect(TextTransforms.reindent(text, from: .spaces(2), to: .spaces(4), tabSize: 4) == "    a\n        b\nc")
    }
}

@Suite struct DetectionTests {
    @Test func detectsSpaceIndentation() {
        #expect(Indentation.detect(in: "def f():\n    x\n        y\n    z") == .spaces(4))
    }

    @Test func detectsTabs() {
        #expect(Indentation.detect(in: "a\n\tb\n\tc") == .tabs)
    }

    @Test func noIndentationIsNil() {
        #expect(Indentation.detect(in: "a\nb") == nil)
    }

    @Test func lineEndings() {
        #expect(LineEnding.detect(in: "abc") == .lf)
        #expect(LineEnding.detect(in: "a\nb") == .lf)
        #expect(LineEnding.detect(in: "a\r\nb") == .crlf)
        #expect(LineEnding.detect(in: "a\rb") == .cr)
        #expect(LineEnding.detect(in: "a\nb\r\nc") == .mixed)
    }

    @Test func commentSyntaxForLanguages() {
        guard case .line("#") = CommentSyntax.forLanguage("python") else {
            Issue.record("python should use #"); return
        }
        guard case .block(open: "<!--", close: "-->") = CommentSyntax.forLanguage("markdown") else {
            Issue.record("markdown should use <!-- -->"); return
        }
        #expect(CommentSyntax.forLanguage("plaintext") == nil)
    }
}

@Suite struct CleanupTests {
    @Test func straightensSmartQuotes() {
        #expect(TextTransforms.straightenQuotes("\u{201C}hi\u{201D} it\u{2019}s") == "\"hi\" it's")
    }

    @Test func removesInvisiblesButKeepsZeroWidthJoiners() {
        let input = "a\u{200B}b\u{00A0}c\u{FEFF}\u{200D}"
        #expect(TextTransforms.removeInvisibleCharacters(input) == "ab c\u{200D}")
    }

    @Test func timestampRoundTripKeepsSurroundingWhitespace() throws {
        let date = try TextTransforms.convertTimestamp(" 1700000000 ")
        #expect(date.hasPrefix(" ") && date.hasSuffix(" "))
        #expect(try TextTransforms.convertTimestamp(date) == " 1700000000 ")
    }

    @Test func millisecondTimestampsAreDetected() throws {
        let fromSeconds = try TextTransforms.convertTimestamp("1700000000")
        #expect(try TextTransforms.convertTimestamp("1700000000000") == fromSeconds)
    }

    @Test func timestampRejectsOtherText() {
        #expect(throws: TransformError.self) { try TextTransforms.convertTimestamp("yesterday") }
    }
}

@Suite struct CaseTests {
    @Test func titleCaseKeepsSmallWordsLowerInTheMiddle() {
        #expect(TextTransforms.titleCase("the lord of the rings") == "The Lord of the Rings")
    }

    @Test func splitsAcronymRuns() {
        #expect(TextTransforms.splitIntoWords("XMLHttpRequest") == ["xml", "http", "request"])
    }

    @Test func convertsBetweenStyles() {
        #expect(TextTransforms.camelCase("hello_world-foo") == "helloWorldFoo")
        #expect(TextTransforms.snakeCase("helloWorld") == "hello_world")
        #expect(TextTransforms.kebabCase("Hello World") == "hello-world")
        #expect(TextTransforms.constantCase("maxValue") == "MAX_VALUE")
    }
}

@Suite struct LineTests {
    @Test func naturalSortIsCaseInsensitiveAndNumeric() {
        #expect(TextTransforms.sortLinesNatural("item10\nitem2\nItem1") == "Item1\nitem2\nitem10")
    }

    @Test func removesDuplicatesKeepingTheFirst() {
        #expect(TextTransforms.removeDuplicateLines("a\nb\na\nc\nb") == "a\nb\nc")
    }

    @Test func joinLinesSkipsBlankLines() {
        #expect(TextTransforms.joinLines("a  \n  b\n\n c") == "a b c")
    }

    @Test func lineEndingConversion() {
        #expect(TextTransforms.toCRLF("a\rb\nc\r\nd") == "a\r\nb\r\nc\r\nd")
        #expect(TextTransforms.toLF("a\r\nb\rc") == "a\nb\nc")
        #expect(TextTransforms.toCR("a\nb") == "a\rb")
    }
}

@Suite struct EncodingTests {
    @Test func base64RoundTrip() throws {
        let text = "h\u{E9}llo, world"
        #expect(try TextTransforms.base64Decode(TextTransforms.base64Encode(text)) == text)
    }

    @Test func base64AcceptsMissingPadding() throws {
        #expect(try TextTransforms.base64Decode("aGk") == "hi")
    }

    @Test func base64RejectsGarbage() {
        #expect(throws: TransformError.self) { try TextTransforms.base64Decode("!!!") }
    }

    @Test func urlEncodeOnlyKeepsUnreservedCharacters() throws {
        let encoded = TextTransforms.urlEncode("a b&c/\u{E9}")
        #expect(encoded == "a%20b%26c%2F%C3%A9")
        #expect(try TextTransforms.urlDecode(encoded) == "a b&c/\u{E9}")
    }

    @Test func htmlEntityEncode() {
        #expect(TextTransforms.htmlEntityEncode("<a href=\"x\">'&") == "&lt;a href=&quot;x&quot;&gt;&#39;&amp;")
    }

    @Test func htmlEntityDecodeIsSinglePass() {
        #expect(TextTransforms.htmlEntityDecode("&amp;lt;") == "&lt;")
        #expect(TextTransforms.htmlEntityDecode("&#39;&#x27;&nbsp;&bogus;") == "'' &bogus;")
    }
}

@Suite struct JSONTests {
    @Test func minifyKeepsKeyOrderAndStringSpaces() throws {
        #expect(try TextTransforms.minifyJSON("{ \"b\": 1, \"a\": \"x y\" }") == "{\"b\":1,\"a\":\"x y\"}")
    }

    @Test func prettyPrintKeepsEmptyContainersOnOneLine() throws {
        let pretty = try TextTransforms.prettyPrintJSON("{\"a\":[1,2],\"b\":{}}", indentation: .spaces(2))
        #expect(pretty == "{\n  \"a\": [\n    1,\n    2\n  ],\n  \"b\": {}\n}")
    }

    @Test func sortKeys() throws {
        #expect(try TextTransforms.sortJSONKeys("{\"b\":1,\"a\":2}", indentation: .spaces(2)) == "{\n  \"a\": 2,\n  \"b\": 1\n}")
    }

    @Test func validate() {
        #expect(TextTransforms.validateJSON("[1]") == nil)
        #expect(TextTransforms.validateJSON("{") != nil)
    }

    @Test func invalidJSONThrows() {
        #expect(throws: TransformError.self) { try TextTransforms.minifyJSON("{nope}") }
    }

    @Test func escapeAndUnescapeRoundTrip() throws {
        let text = "a\"b\\c\n\u{01}"
        let escaped = TextTransforms.escapeJSONString(text)
        #expect(escaped == "a\\\"b\\\\c\\n\\u0001")
        #expect(try TextTransforms.unescapeJSONString(escaped) == text)
        #expect(try TextTransforms.unescapeJSONString("\"\(escaped)\"") == text)
    }
}

@Suite struct JWTTests {
    private func base64URL(_ json: String) -> String {
        Data(json.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    @Test func decodesHeaderAndPayload() throws {
        let token = "Bearer \(base64URL("{\"alg\":\"HS256\"}")).\(base64URL("{\"sub\":\"1\"}")).signature"
        let decoded = try TextTransforms.decodeJWT(token, indentation: .spaces(2))
        #expect(decoded == "// Header\n{\n  \"alg\": \"HS256\"\n}\n\n// Payload\n{\n  \"sub\": \"1\"\n}")
    }

    @Test func notesExpiry() throws {
        let token = "\(base64URL("{}")).\(base64URL("{\"exp\":1}")).x"
        #expect(try TextTransforms.decodeJWT(token, indentation: .spaces(2)).hasSuffix("(expired)"))
    }

    @Test func rejectsNonTokens() {
        #expect(throws: TransformError.self) { try TextTransforms.decodeJWT("hello", indentation: .tabs) }
    }
}

@Suite struct CommentTests {
    @Test func lineCommentsLineUpAndRoundTrip() {
        let text = "  a\n\n    b"
        let commented = TextTransforms.toggleComment(text, syntax: .line("//"))
        #expect(commented == "  // a\n\n  //   b")
        #expect(TextTransforms.toggleComment(commented, syntax: .line("//")) == text)
    }

    @Test func blockCommentsRoundTrip() {
        let commented = TextTransforms.toggleComment("  a", syntax: .block(open: "/*", close: "*/"))
        #expect(commented == "  /* a */")
        #expect(TextTransforms.toggleComment(commented, syntax: .block(open: "/*", close: "*/")) == "  a")
    }

    @Test func mixedLinesGetCommented() {
        #expect(TextTransforms.toggleComment("# a\nb", syntax: .line("#")) == "# # a\n# b")
    }
}

@Suite struct FuzzyTests {
    @Test func matchesSubsequences() {
        #expect(TextTransforms.fuzzyMatch("gc", in: "git commit")?.positions == [0, 4])
        #expect(TextTransforms.fuzzyScore("zz", in: "abc") == nil)
    }

    @Test func wordStartsScoreHigher() throws {
        let wordStarts = try #require(TextTransforms.fuzzyScore("tc", in: "Title Case"))
        let middle = try #require(TextTransforms.fuzzyScore("tc", in: "fetch"))
        #expect(wordStarts > middle)
    }

    @Test func matchesRunsAndWordPieces() {
        #expect(TextTransforms.fuzzyMatch("script", in: "TypeScript")?.positions == [4, 5, 6, 7, 8, 9])
        #expect(TextTransforms.fuzzyMatch("jsonmin", in: "JSON Minify") != nil)
        #expect(TextTransforms.fuzzyMatch("fmt", in: "Format") != nil)
        #expect(TextTransforms.fuzzyMatch("cc", in: "camelCase")?.positions == [0, 5])
        // Skips the "t" in "Set" for the word that starts with one.
        #expect(TextTransforms.fuzzyMatch("te", in: "Set Text")?.positions == [4, 5])
    }

    @Test func matchesTitlesTypedWithTheirPunctuation() {
        #expect(TextTransforms.fuzzyMatch("set language: py", in: "Set Language: Python") != nil)
        #expect(TextTransforms.fuzzyMatch("open in: zed", in: "Open In: Zed") != nil)
        #expect(TextTransforms.fuzzyMatch("when clicking away: hide", in: "When Clicking Away: Hide") != nil)
    }

    @Test func ignoresLettersScatteredAcrossWords() {
        #expect(TextTransforms.fuzzyMatch("paste", in: "Set Appearance: System") == nil)
        #expect(TextTransforms.fuzzyMatch("gc", in: "magic cat") == nil)
    }
}

@Suite struct ListTests {
    @Test func parsesTaskItems() throws {
        let item = try #require(ListItem("  - [ ] milk"))
        #expect(item.indent == "  ")
        #expect(item.bullet == "-")
        #expect(item.checkbox == "[ ]")
        #expect(item.content == "milk")
        #expect(item.nextPrefix == "  - [ ] ")
    }

    @Test func nextNumberedPrefix() throws {
        #expect(try #require(ListItem("3) x")).nextPrefix == "4) ")
    }

    @Test func bulletAndNumberLines() {
        #expect(TextTransforms.bulletLines("a\n\n* b") == "- a\n\n- b")
        #expect(TextTransforms.numberLines("- [ ] a\nb") == "1. [ ] a\n2. b")
    }

    @Test func renumberKeepsEachLevelsCount() {
        let text = "1. a\n5. b\n   1. c\n   7. d\n9. e"
        #expect(TextTransforms.renumberLists(text) == "1. a\n2. b\n   1. c\n   2. d\n3. e")
    }

    @Test func unindentedTextStartsANewList() {
        #expect(TextTransforms.renumberLists("1. a\n4. b\ntext\n3. c\n9. d") == "1. a\n2. b\ntext\n3. c\n4. d")
    }
}
