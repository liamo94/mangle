import AppKit

/// Moving and sizing the editor and History from the keyboard, as pockagent does: ⌃⌘ and an
/// arrow nudge the window, ⌃⇧⌘ and an arrow step it between its screen's nine places (the
/// corners, the middle of each edge and the centre), ⌃⌘= and ⌃⌘− grow and shrink it, and ⌘K's
/// Window commands send it to one of those places, or give it a preset size or a share of the
/// screen. `AppDelegate.arrange` applies one; the sums are here.
nonisolated enum WindowArrangement: Equatable {
    /// Points across and up (AppKit's y runs upwards).
    case nudge(dx: CGFloat, dy: CGFloat)
    /// The next of the screen's nine places that way, or onto the screen beyond.
    case snap(SnapDirection)
    /// One step bigger (+1) or smaller (-1) about its centre.
    case step(CGFloat)
    case size(WindowSize)
    case place(WindowPlace)

    static let nudge: CGFloat = 20
    /// How much each ⌃⌘= or ⌃⌘− grows or shrinks it. A step each way comes back to the same size.
    static let step: CGFloat = 0.1

    /// The arrangement a key press asks for, if it's one of the window keys.
    static func forKey(_ event: NSEvent) -> WindowArrangement? {
        let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if mods == [.control, .command] || mods == [.control, .command, .shift],
           let direction = SnapDirection(keyCode: event.keyCode) {
            if mods.contains(.shift) { return .snap(direction) }
            let (dx, dy) = direction.unit
            return .nudge(dx: dx * nudge, dy: dy * nudge)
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

nonisolated enum WindowSize: Hashable {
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

nonisolated enum WindowSizePreset: CaseIterable {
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

/// The way an arrow key points.
nonisolated enum SnapDirection: CaseIterable {
    case left, right, up, down

    init?(keyCode: UInt16) {
        switch keyCode {
        case 123: self = .left
        case 124: self = .right
        case 125: self = .down
        case 126: self = .up
        default: return nil
        }
    }

    /// One point that way, across and up.
    var unit: (dx: CGFloat, dy: CGFloat) {
        switch self {
        case .left: return (-1, 0)
        case .right: return (1, 0)
        case .up: return (0, 1)
        case .down: return (0, -1)
        }
    }

    var name: String {
        switch self {
        case .left: return "Left"
        case .right: return "Right"
        case .up: return "Up"
        case .down: return "Down"
        }
    }

    var arrow: String {
        switch self {
        case .left: return "←"
        case .right: return "→"
        case .up: return "↑"
        case .down: return "↓"
        }
    }
}

/// The nine places on a screen, 3 × 3, in ⌘K's order: across the top, the middle, the bottom.
/// An edge is the middle of that edge, so ⌃⇧⌘ and an arrow step between the same nine.
nonisolated enum WindowPlace: CaseIterable {
    case topLeft, top, topRight, left, center, right, bottomLeft, bottom, bottomRight

    var title: String {
        switch self {
        case .topLeft: return "Top Left"
        case .top: return "Top Middle"
        case .topRight: return "Top Right"
        case .left: return "Middle Left"
        case .center: return "Center"
        case .right: return "Middle Right"
        case .bottomLeft: return "Bottom Left"
        case .bottom: return "Bottom Middle"
        case .bottomRight: return "Bottom Right"
        }
    }

    /// Its column from the left and row from the bottom, 0 to 2.
    var cell: (column: Int, row: Int) {
        switch self {
        case .topLeft: return (0, 2)
        case .top: return (1, 2)
        case .topRight: return (2, 2)
        case .left: return (0, 1)
        case .center: return (1, 1)
        case .right: return (2, 1)
        case .bottomLeft: return (0, 0)
        case .bottom: return (1, 0)
        case .bottomRight: return (2, 0)
        }
    }
}

/// The sums behind `WindowArrangement`, on frames in screen coordinates.
nonisolated enum WindowGeometry {
    /// How far a placed or sized window keeps from the screen's edges, so it never sits flush.
    static let margin: CGFloat = 24
    /// How much further one screen past an edge can be than the nearest and still count as
    /// beside it too: room for a Dock and a menu bar.
    static let sameGap: CGFloat = 200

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

    /// The window at `place` on its screen (⌘K's Move Window commands), keeping its size.
    static func placed(_ current: NSRect, at place: WindowPlace, in area: NSRect) -> NSRect {
        cell(current, column: place.cell.column, row: place.cell.row, in: area)
    }

    /// ⌃⇧⌘ and an arrow: the next of the screen's nine places that way, keeping its size, past
    /// the middle when it's over half the screen that way (the places either side then cover it
    /// all between them). From somewhere else (a drag, a nudge) it goes to the nearest place that
    /// way, never back the other way, and lines up with the nearest row or column across. From
    /// the last place on that side it goes onto the screen beyond, at the place on its near side
    /// in the same row or column, shrunk to fit if it's too big there; with no screen there it stays.
    static func snapped(_ current: NSRect, _ direction: SnapDirection, areas: [NSRect]) -> NSRect {
        guard let area = screen(of: current, areas: areas) else { return current }
        let across = direction == .left || direction == .right
        let forward = direction == .right || direction == .up
        let inset = inset(for: current.size, in: area)
        let columns = stops(from: area.minX, length: area.width, size: current.width, inset: inset)
        let rows = stops(from: area.minY, length: area.height, size: current.height, inset: inset, pinEnd: true)
        // Where it is along the way it's going, and which row or column it's nearest across it.
        let along = across ? columns : rows
        let at = across ? current.minX : current.minY
        let line = nearest(across ? current.minY : current.minX, in: across ? rows : columns)
        func place(_ index: Int, on screen: NSRect) -> NSRect {
            var window = current
            if screen != area {
                window.size = NSSize(width: min(current.width, screen.width - 2 * margin),
                                     height: min(current.height, screen.height - 2 * margin))
            }
            return across ? cell(window, column: index, row: line, in: screen) : cell(window, column: line, row: index, in: screen)
        }
        // Only the way it's going: the row or column across keeps its middle, and ⌘K still goes there.
        let skip = (across ? current.width / area.width : current.height / area.height) > 0.5 ? 1 : -1
        // A point's slack, for a place rounded to the middle.
        let next = forward
            ? along.indices.first { $0 != skip && along[$0] > at + 1 }
            : along.indices.last { $0 != skip && along[$0] < at - 1 }
        if let next { return place(next, on: area) }
        // Of the nearest, the one most level with the window. Gaps are between usable areas, so a
        // Dock or menu bar on one screen and not another makes it look further away than it is.
        let past = areas.filter { $0 != area && carriesOn(area, $0, direction) }
        let closest = past.map { gap(area, $0, direction) }.min() ?? 0
        let beyond = past.filter { gap(area, $0, direction) <= closest + Self.sameGap }
            .max { level(current, $0, direction) < level(current, $1, direction) }
        if let beyond { return place(forward ? 0 : 2, on: beyond) }
        return place(forward ? 2 : 0, on: area)
    }

    /// The window in `column` (from the left) and `row` (from the bottom) of `area`'s nine places.
    private static func cell(_ current: NSRect, column: Int, row: Int, in area: NSRect) -> NSRect {
        let inset = inset(for: current.size, in: area)
        return NSRect(x: stops(from: area.minX, length: area.width, size: current.width, inset: inset)[column],
                      y: stops(from: area.minY, length: area.height, size: current.height, inset: inset, pinEnd: true)[row],
                      width: current.width, height: current.height)
    }

    /// `margin`, or flush when the window is too big to fit inside the margins. Placing never resizes.
    private static func inset(for size: NSSize, in area: NSRect) -> CGFloat {
        size.width <= area.width - 2 * margin && size.height <= area.height - 2 * margin ? margin : 0
    }

    /// The three places along one side of a screen: its start, middle and end. One bigger than
    /// the screen starts at the start, or with `pinEnd` at the end, so a tall window keeps its
    /// title bar on screen.
    private static func stops(from start: CGFloat, length: CGFloat, size: CGFloat, inset: CGFloat, pinEnd: Bool = false) -> [CGFloat] {
        var near = (start + inset).rounded()
        var far = (start + length - inset - size).rounded()
        if far < near {
            if pinEnd { near = far } else { far = near }
        }
        return [near, (near + (far - near) / 2).rounded(), far]
    }

    /// Which of `stops` `value` is nearest.
    private static func nearest(_ value: CGFloat, in stops: [CGFloat]) -> Int {
        stops.indices.min { abs(value - stops[$0]) < abs(value - stops[$1]) } ?? 0
    }

    /// The screen it's mostly on, or the nearest edge to it when it's on none.
    private static func screen(of rect: NSRect, areas: [NSRect]) -> NSRect? {
        func distance(_ area: NSRect) -> CGFloat {
            hypot(max(area.minX - rect.maxX, rect.minX - area.maxX, 0), max(area.minY - rect.maxY, rect.minY - area.maxY, 0))
        }
        return areas.min { a, b in
            let overlapA = overlap(rect, a), overlapB = overlap(rect, b)
            return overlapA != overlapB ? overlapA > overlapB : distance(a) < distance(b)
        }
    }

    /// Whether `other` carries on past `area`'s edge that way, beside it rather than above or below.
    private static func carriesOn(_ area: NSRect, _ other: NSRect, _ direction: SnapDirection) -> Bool {
        let side = direction == .left || direction == .right
            ? min(area.maxY, other.maxY) - max(area.minY, other.minY)
            : min(area.maxX, other.maxX) - max(area.minX, other.minX)
        return side > 0 && gap(area, other, direction) >= 0
    }

    /// How much of the window's height (going across) or width (going up or down) `other` spans.
    private static func level(_ rect: NSRect, _ other: NSRect, _ direction: SnapDirection) -> CGFloat {
        direction == .left || direction == .right
            ? min(rect.maxY, other.maxY) - max(rect.minY, other.minY)
            : min(rect.maxX, other.maxX) - max(rect.minX, other.minX)
    }

    /// How far past `area`'s edge that way `other` starts, give or take a point; below 0 when it isn't past it.
    private static func gap(_ area: NSRect, _ other: NSRect, _ direction: SnapDirection) -> CGFloat {
        switch direction {
        case .right: return other.minX - area.maxX + 1
        case .left: return area.minX - other.maxX + 1
        case .up: return other.minY - area.maxY + 1
        case .down: return area.minY - other.maxY + 1
        }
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
        areas.reduce(0) { $0 + overlap(rect, $1) }
    }

    private static func overlap(_ rect: NSRect, _ area: NSRect) -> CGFloat {
        let overlap = rect.intersection(area)
        return overlap.isNull ? 0 : overlap.width * overlap.height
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
