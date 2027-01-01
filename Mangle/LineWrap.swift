import Foundation

/// How the editor wraps long lines, as pure functions of the text.
nonisolated enum LineWrap {
    /// How far a wrapped line's later rows are indented: the width of the spaces and tabs
    /// that start the line, read from `lineStart` up to (not past) `limit`. Tabs jump to the
    /// next tab stop, as the text system lays them out.
    static func leadingIndent(in text: NSString, lineStart: Int, limit: Int, spaceWidth: CGFloat,
                              tabStops: [CGFloat], defaultTabInterval: CGFloat) -> CGFloat {
        var x: CGFloat = 0
        var i = lineStart
        while i < min(limit, text.length) {
            switch text.character(at: i) {
            case 32: x += spaceWidth
            case 9: x = nextTabStop(after: x, tabStops: tabStops, defaultTabInterval: defaultTabInterval, spaceWidth: spaceWidth)
            default: return x
            }
            i += 1
        }
        return x
    }

    /// Where a tab at `x` ends: the next stop, then every `defaultTabInterval`. Past the last
    /// stop with no interval, a tab is as wide as a space.
    static func nextTabStop(after x: CGFloat, tabStops: [CGFloat], defaultTabInterval: CGFloat, spaceWidth: CGFloat) -> CGFloat {
        if let stop = tabStops.first(where: { $0 > x + 0.001 }) { return stop }
        if defaultTabInterval > 0 { return (floor(x / defaultTabInterval + 0.001) + 1) * defaultTabInterval }
        return x + spaceWidth
    }

    /// Whether a wrapped line may break before `index`. Not between "$" and "{", so a template
    /// placeholder isn't split as `$` / `{token}`.
    static func allowsBreak(in text: NSString, before index: Int) -> Bool {
        guard index > 0, index < text.length else { return true }
        return !(text.character(at: index - 1) == 36 && text.character(at: index) == 123)
    }
}
