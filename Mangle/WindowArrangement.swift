import AppKit

/// Moving and sizing the editor and History from the keyboard, as pockagent does: ⌃⌘ and an
/// arrow nudge the window (⇧ for a bigger step), ⌃⌘= and ⌃⌘− grow and shrink it, and ⌘K's
/// Window commands send it to an edge, a corner or the middle of its screen, or give it a
/// preset size or a share of the screen. `AppDelegate.arrange` applies one; the sums are here.
enum WindowArrangement: Equatable {
    /// Points across and up (AppKit's y runs upwards).
    case nudge(dx: CGFloat, dy: CGFloat)
    /// One step bigger (+1) or smaller (-1) about its centre.
    case step(CGFloat)
    case size(WindowSize)
    case place(WindowPlace)

    static let nudge: CGFloat = 20
    static let bigNudge: CGFloat = 100
    /// How much each ⌃⌘= or ⌃⌘− grows or shrinks it. A step each way comes back to the same size.
    static let step: CGFloat = 0.1

    /// The arrangement a key press asks for, if it's one of the window keys.
    static func forKey(_ event: NSEvent) -> WindowArrangement? {
        let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if mods == [.control, .command] || mods == [.control, .command, .shift] {
            let distance = mods.contains(.shift) ? bigNudge : nudge
            switch event.keyCode {
            case 123: return .nudge(dx: -distance, dy: 0)   // ←
            case 124: return .nudge(dx: distance, dy: 0)    // →
            case 125: return .nudge(dx: 0, dy: -distance)   // ↓
            case 126: return .nudge(dx: 0, dy: distance)    // ↑
            default: break
            }
        }
        // = and −, and the keypad's + and −, by key code since ⌥ changes the typed character.
        // ⌃⌘ is the main pair; ⌥⌘ still works, though macOS Zoom takes it when that's on.
        guard mods == [.control, .command] || mods == [.option, .command] else { return nil }
        switch event.keyCode {
        case 24, 69: return .step(1)
        case 27, 78: return .step(-1)
        default: return nil
        }
    }
}

enum WindowSize: Hashable {
    case preset(WindowSizePreset)
    /// A percentage of the screen's usable area, both ways.
    case share(Int)

    /// The shares ⌘K offers. 100% fills the screen.
    static let shares = [50, 60, 70, 80, 90, 100]

    var title: String {
        switch self {
        case .preset(let preset): return preset.title
        case .share(100): return "Fill Screen"
        case .share(let share): return "\(share)% of Screen"
        }
    }

    /// "size 60", "size 60%", "window size large": a size typed straight into ⌘K. A share runs
    /// from 30% to 100%.
    static func typed(_ query: String) -> WindowSize? {
        let words = query.lowercased().split(separator: " ").map(String.init)
        guard let sizeIndex = words.firstIndex(of: "size"), sizeIndex <= 1, words.count == sizeIndex + 2,
              sizeIndex == 0 || words[0] == "window" else { return nil }
        let word = words[sizeIndex + 1]
        if let preset = WindowSizePreset.allCases.first(where: { $0.title.lowercased() == word }) { return .preset(preset) }
        let digits = word.hasSuffix("%") ? String(word.dropLast()) : word
        guard let share = Int(digits), (30...100).contains(share) else { return nil }
        return .share(share)
    }
}

enum WindowSizePreset: CaseIterable {
    case small, medium, large

    var title: String {
        switch self {
        case .small: return "Small"
        case .medium: return "Medium"
        case .large: return "Large"
        }
    }

    /// Medium is the size each window starts at.
    func size(history: Bool) -> NSSize {
        switch (self, history) {
        case (.small, false):  return NSSize(width: 520, height: 360)
        case (.medium, false): return NSSize(width: 680, height: 480)
        case (.large, false):  return NSSize(width: 960, height: 680)
        case (.small, true):   return NSSize(width: 620, height: 420)
        case (.medium, true):  return NSSize(width: 700, height: 500)
        case (.large, true):   return NSSize(width: 1000, height: 700)
        }
    }
}

enum WindowPlace: CaseIterable {
    case left, right, top, bottom, center, topLeft, topRight, bottomLeft, bottomRight

    var title: String {
        switch self {
        case .left: return "Left Edge"
        case .right: return "Right Edge"
        case .top: return "Top Edge"
        case .bottom: return "Bottom Edge"
        case .center: return "Center"
        case .topLeft: return "Top Left Corner"
        case .topRight: return "Top Right Corner"
        case .bottomLeft: return "Bottom Left Corner"
        case .bottomRight: return "Bottom Right Corner"
        }
    }
}

/// The sums behind `WindowArrangement`, on frames in screen coordinates.
enum WindowGeometry {
    /// How far a placed or sized window keeps from the screen's edges, so it never sits flush.
    static let margin: CGFloat = 24

    /// `rect` inside `area`, `margin` clear of its edges, shrunk if it's too big.
    static func clamp(_ rect: NSRect, in area: NSRect, margin: CGFloat = margin) -> NSRect {
        let inner = area.insetBy(dx: margin, dy: margin)
        let width = min(rect.width, inner.width)
        let height = min(rect.height, inner.height)
        return NSRect(x: max(inner.minX, min(rect.minX, inner.maxX - width)).rounded(),
                      y: max(inner.minY, min(rect.minY, inner.maxY - height)).rounded(),
                      width: width.rounded(), height: height.rounded())
    }

    /// `current` at `size`, keeping its centre where it is, no smaller than `minSize`, inside `area`.
    static func resized(_ current: NSRect, to size: NSSize, minSize: NSSize, in area: NSRect, margin: CGFloat = margin) -> NSRect {
        let width = max(minSize.width, size.width)
        let height = max(minSize.height, size.height)
        let centred = NSRect(x: current.midX - width / 2, y: current.midY - height / 2, width: width, height: height)
        return clamp(centred, in: area, margin: margin)
    }

    /// One step bigger (`direction` 1) or smaller (-1) about its centre: `step` bigger, or as
    /// much smaller, so a step each way comes back to the same size. Held, steps are twice as big.
    static func stepped(_ current: NSRect, direction: CGFloat, held: Bool, minSize: NSSize, in area: NSRect) -> NSRect {
        let step = 1 + WindowArrangement.step * (held ? 2 : 1)
        let factor = direction > 0 ? step : 1 / step
        let size = NSSize(width: (current.width * factor).rounded(), height: (current.height * factor).rounded())
        // Flush to the edges is fine here: growing a window that's already as big as it can go
        // shouldn't make it jump inwards.
        return resized(current, to: size, minSize: minSize, in: area, margin: 0)
    }

    /// The window at `size`: a preset or a share of `area`, keeping its centre.
    static func sized(_ current: NSRect, to size: WindowSize, history: Bool, minSize: NSSize, in area: NSRect) -> NSRect {
        switch size {
        case .preset(let preset):
            return resized(current, to: preset.size(history: history), minSize: minSize, in: area)
        case .share(let share):
            let fraction = CGFloat(share) / 100
            // The whole usable screen at 100%, so no margin there.
            return resized(current, to: NSSize(width: area.width * fraction, height: area.height * fraction),
                           minSize: minSize, in: area, margin: share >= 100 ? 0 : margin)
        }
    }

    /// The window at `place` on its screen, keeping its size. An edge keeps it where it is
    /// along that edge; Center is the middle. A window too big for the margins sits flush.
    static func placed(_ current: NSRect, at place: WindowPlace, in area: NSRect) -> NSRect {
        let fits = current.width <= area.width - 2 * margin && current.height <= area.height - 2 * margin
        let inner = fits ? area.insetBy(dx: margin, dy: margin) : area
        var frame = current
        switch place {
        case .left, .topLeft, .bottomLeft: frame.origin.x = inner.minX
        case .right, .topRight, .bottomRight: frame.origin.x = inner.maxX - current.width
        case .center: frame.origin.x = area.midX - current.width / 2
        case .top, .bottom: break
        }
        switch place {
        case .top, .topLeft, .topRight: frame.origin.y = inner.maxY - current.height
        case .bottom, .bottomLeft, .bottomRight: frame.origin.y = inner.minY
        case .center: frame.origin.y = area.midY - current.height / 2
        case .left, .right: break
        }
        // Only the origin is kept on screen: placing never resizes.
        frame.origin.x = max(inner.minX, min(frame.minX, inner.maxX - frame.width)).rounded()
        frame.origin.y = max(inner.minY, min(frame.minY, inner.maxY - frame.height)).rounded()
        return frame
    }

    /// The window `dx` and `dy` points along. It goes as far as it can and stops at a screen's
    /// edge, right up to it, so it can sit flush. Where another screen carries on past that
    /// edge, it crosses onto it. One dragged partly off screen can come back on or slide along
    /// the edge, but goes no further off.
    static func nudged(_ current: NSRect, dx: CGFloat, dy: CGFloat, areas: [NSRect]) -> NSRect {
        let needed = min(current.width * current.height, shown(current, on: areas))
        let steps = Int(max(abs(dx), abs(dy)))
        // A point at a time back from the whole step, to the furthest it can go.
        for step in stride(from: steps, to: 0, by: -1) {
            let fraction = CGFloat(step) / CGFloat(steps)
            let moved = current.offsetBy(dx: (dx * fraction).rounded(), dy: (dy * fraction).rounded())
            if shown(moved, on: areas) >= needed - 0.5 { return moved }
        }
        return current
    }

    /// How much of `rect` is on the screens' usable areas. Screens don't overlap, so their shares add up.
    private static func shown(_ rect: NSRect, on areas: [NSRect]) -> CGFloat {
        areas.reduce(0) { sum, area in
            let overlap = rect.intersection(area)
            return sum + (overlap.isNull ? 0 : overlap.width * overlap.height)
        }
    }
}

/// What clicking another app does to the editor and History.
enum ClickAwayBehavior: String, CaseIterable, Identifiable {
    /// The default: they hide, and the hotkey brings them back.
    case hide
    /// They stay up, floating over other apps' windows.
    case stayOnTop
    /// They stay up, but drop behind the app you clicked.
    case stayBehind

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hide: return "Hide"
        case .stayOnTop: return "Stay on Top"
        case .stayBehind: return "Stay Behind"
        }
    }
}
