import Foundation
import Testing
@testable import Mangle

@Suite struct LineWrapTests {
    private func indent(_ text: String, limit: Int? = nil, tabStops: [CGFloat] = [], interval: CGFloat = 0) -> CGFloat {
        let ns = text as NSString
        return LineWrap.leadingIndent(in: ns, lineStart: 0, limit: limit ?? ns.length, spaceWidth: 7,
                                      tabStops: tabStops, defaultTabInterval: interval)
    }

    @Test func spacesCountTheirWidth() {
        #expect(indent("    let x = 1") == 28)
        #expect(indent("let x = 1") == 0)
    }

    @Test func stopsAtTheLimit() {
        #expect(indent("        x", limit: 3) == 21)
    }

    @Test func tabsJumpToTheNextStop() {
        // AppKit's default: a stop every 28 points.
        #expect(indent("\t\tx", tabStops: [28, 56, 84]) == 56)
        // A space then a tab still ends at the first stop.
        #expect(indent(" \tx", tabStops: [28, 56]) == 28)
        // Past the last stop, the interval takes over.
        #expect(indent("\t\t\tx", tabStops: [28], interval: 14) == 56)
    }

    @Test func tabsPastTheLastStopWithNoIntervalAreASpace() {
        #expect(LineWrap.nextTabStop(after: 30, tabStops: [28], defaultTabInterval: 0, spaceWidth: 7) == 37)
    }

    @Test func keepsTemplatePlaceholdersTogether() {
        let text = "status ${res.status}" as NSString
        #expect(!LineWrap.allowsBreak(in: text, before: 8))   // between "$" and "{"
        #expect(LineWrap.allowsBreak(in: text, before: 7))    // before "$"
        #expect(LineWrap.allowsBreak(in: text, before: 0))
        #expect(LineWrap.allowsBreak(in: text, before: text.length))
    }
}

@Suite struct FindSeedTests {
    @Test func shortSingleLineSelectionsBecomeTheSearch() {
        #expect(EditorView.findSeed(for: "foo", useRegex: false) == "foo")
        #expect(EditorView.findSeed(for: "a.b", useRegex: true) == "a\\.b")
    }

    @Test func otherSelectionsKeepTheLastSearch() {
        #expect(EditorView.findSeed(for: "", useRegex: false) == nil)
        #expect(EditorView.findSeed(for: "two\nlines", useRegex: false) == nil)
        #expect(EditorView.findSeed(for: String(repeating: "x", count: 201), useRegex: false) == nil)
    }
}
