import AppKit
import Testing
@testable import Mangle

/// ⌃⇧⌘ and an arrow, as pockagent's `snapped` tests have it, in AppKit's coordinates (y up).
@Suite struct SnapTests {
    // The laptop's usable screen under the menu bar, and a monitor to its right, lower down.
    let laptop = NSRect(x: 0, y: 0, width: 1440, height: 875)
    let monitor = NSRect(x: 1440, y: -380, width: 1920, height: 1080)
    // Under half the laptop each way, so every place is a stop.
    let window = NSRect(x: 0, y: 0, width: 440, height: 400)

    func at(_ place: WindowPlace, on area: NSRect? = nil, size: NSRect? = nil) -> NSRect {
        WindowGeometry.placed(size ?? window, at: place, in: area ?? laptop)
    }

    func snap(_ rect: NSRect, _ direction: SnapDirection, _ areas: [NSRect]? = nil) -> NSRect {
        WindowGeometry.snapped(rect, direction, areas: areas ?? [laptop])
    }

    @Test func placesAreTheCornersTheMiddlesOfTheEdgesAndTheCentre() {
        #expect(at(.bottomLeft) == NSRect(x: 24, y: 24, width: 440, height: 400))
        #expect(at(.topRight) == NSRect(x: 976, y: 451, width: 440, height: 400))
        #expect(at(.left) == NSRect(x: 24, y: 238, width: 440, height: 400))
        #expect(at(.center) == NSRect(x: 500, y: 238, width: 440, height: 400))
    }

    @Test func stepsFromTheMiddleToAnEdgeThenRoundToACorner() {
        #expect(snap(at(.center), .left) == at(.left))
        #expect(snap(at(.left), .up) == at(.topLeft))
        #expect(snap(at(.topLeft), .right) == at(.top))
        #expect(snap(at(.top), .right) == at(.topRight))
        #expect(snap(at(.topRight), .down) == at(.right))
        #expect(snap(at(.right), .down) == at(.bottomRight))
        #expect(snap(at(.bottomRight), .left) == at(.bottom))
        #expect(snap(at(.bottom), .up) == at(.center))
    }

    @Test func staysAtTheLastPlaceWithNoScreenPastIt() {
        #expect(snap(at(.left), .left) == at(.left))
        #expect(snap(at(.topRight), .up) == at(.topRight))
    }

    @Test func fromSomewhereElseGoesToTheNearestPlaceThatWayAndNotBack() {
        // Just left of the middle, a little high: right goes to the middle, not past it.
        #expect(snap(NSRect(x: 480, y: 260, width: 440, height: 400), .right) == at(.center))
        // Just right of the middle: right goes on to the right edge.
        #expect(snap(NSRect(x: 520, y: 260, width: 440, height: 400), .right) == at(.right))
        // Flush right after nudges, past the last place: right lines it up there, 24 pt in.
        #expect(snap(NSRect(x: 1000, y: 10, width: 440, height: 400), .right) == at(.bottomRight))
    }

    @Test func crossesOntoTheScreenBeyondInTheSameRow() {
        let both = [laptop, monitor]
        #expect(snap(at(.topRight), .right, both) == at(.topLeft, on: monitor))
        #expect(snap(at(.right), .right, both) == at(.left, on: monitor))
        #expect(snap(at(.left, on: monitor), .left, both) == at(.right))
        // Nothing above the monitor, so up from its top stays.
        #expect(snap(at(.top, on: monitor), .up, both) == at(.top, on: monitor))
    }

    @Test func ofTwoStackedScreensCrossesToTheOneMostLevelWithIt() {
        let upper = NSRect(x: 1440, y: 400, width: 1920, height: 1000)
        let lower = NSRect(x: 1440, y: -600, width: 1920, height: 1000)
        // At the laptop's bottom right: mostly beside the lower one, whatever the order.
        #expect(snap(at(.bottomRight), .right, [laptop, upper, lower]) == at(.bottomLeft, on: lower))
        #expect(snap(at(.bottomRight), .right, [laptop, lower, upper]) == at(.bottomLeft, on: lower))
        // At its top right: all of it is beside the upper one.
        #expect(snap(at(.topRight), .right, [laptop, lower, upper]) == at(.topLeft, on: upper))
    }

    @Test func ofTwoScreensSideBySidePastTheEdgeADockDoesNotDecide() {
        // Two monitors above the laptop, the left one with its Dock along the bottom, so its
        // usable area starts 70 pt further up than the right one's.
        let left = NSRect(x: -500, y: 970, width: 1920, height: 985)
        let right = NSRect(x: 1420, y: 900, width: 1920, height: 1055)
        // At the laptop's top left, under the left monitor: up goes there, whatever the order.
        #expect(snap(at(.topLeft), .up, [laptop, right, left]) == at(.bottomLeft, on: left))
        #expect(snap(at(.topLeft), .up, [laptop, left, right]) == at(.bottomLeft, on: left))
        // A screen well past a nearer one still loses to it.
        let beyond = NSRect(x: 0, y: 1500, width: 1440, height: 875)
        #expect(snap(at(.topRight), .up, [laptop, beyond, right]) == at(.bottomRight, on: right))
    }

    @Test func crossingOntoASmallerScreenShrinksItToFit() {
        let big = NSRect(x: 0, y: 0, width: 1500, height: 1000)
        let onMonitor = at(.left, on: monitor, size: big)
        #expect(snap(onMonitor, .left, [laptop, monitor]) == NSRect(x: 24, y: 24, width: 1392, height: 827))
    }

    @Test func offEveryScreenItGoesToTheScreenWithTheNearestEdge() {
        // A big monitor and a laptop to its right. The window is just below the monitor's bottom
        // right corner: the laptop's centre is nearer, but the monitor's edge is.
        let big = NSRect(x: 0, y: 0, width: 3840, height: 2085)
        let side = NSRect(x: 3840, y: 0, width: 1440, height: 875)
        let below = NSRect(x: 3300, y: -500, width: 440, height: 400)
        #expect(snap(below, .right, [big, side]) == at(.bottomRight, on: big))
    }

    @Test func aScreenAboveIsNotBesideIt() {
        let above = NSRect(x: 3000, y: 875, width: 1920, height: 1025)
        #expect(snap(at(.right), .right, [laptop, above]) == at(.right))
    }

    @Test func worksOutItsScreenFromWhereMostOfItIsOrTheNearest() {
        let both = [laptop, monitor]
        var rect = at(.right)
        // Mostly on the laptop, a little on the monitor: left goes to the laptop's right edge.
        rect.origin.x = 1100
        #expect(snap(rect, .left, both) == at(.right))
        // Mostly on the monitor, left of its first place: left goes over to the laptop.
        rect.origin.x = 1300
        #expect(snap(rect, .left, both) == at(.topRight))
        // On no screen, off the laptop's left: right brings it on at the left.
        #expect(snap(NSRect(x: -900, y: 180, width: 440, height: 400), .right, both) == at(.left))
    }

    @Test func skipsTheMiddleUpOrDownWhenOverHalfTheScreenTall() {
        let tall = NSRect(x: 0, y: 0, width: 440, height: 500)
        func on(_ place: WindowPlace, _ area: NSRect? = nil) -> NSRect { at(place, on: area, size: tall) }
        #expect(snap(on(.topLeft), .down) == on(.bottomLeft))
        #expect(snap(on(.bottomLeft), .up) == on(.topLeft))
        // Narrow, so across it still stops in the middle.
        #expect(snap(on(.topLeft), .right) == on(.top))
        // Put in the middle row by ⌘K: across keeps the row, up or down leaves it.
        #expect(snap(on(.left), .right) == on(.center))
        #expect(snap(on(.left), .down) == on(.bottomLeft))
        #expect(snap(on(.left), .up) == on(.topLeft))
        // Under half the monitor, so there the middle is back.
        #expect(snap(on(.bottomRight), .right, [laptop, monitor]) == on(.bottomLeft, monitor))
        #expect(snap(on(.bottomLeft, monitor), .up, [laptop, monitor]) == on(.left, monitor))
    }

    @Test func skipsBothMiddlesWhenOverHalfTheScreenEachWay() {
        let big = NSRect(x: 0, y: 0, width: 980, height: 700)
        func on(_ place: WindowPlace) -> NSRect { at(place, size: big) }
        #expect(snap(on(.topLeft), .right) == on(.topRight))
        #expect(snap(on(.topRight), .down) == on(.bottomRight))
        #expect(snap(on(.bottomRight), .left) == on(.bottomLeft))
        #expect(snap(on(.center), .left) == on(.left))
    }

    @Test func keepsTheMiddleAtExactlyHalf() {
        let half = NSRect(x: 0, y: 0, width: 440, height: 875 / 2)
        #expect(snap(at(.topLeft, size: half), .down) == at(.left, size: half))
    }

    @Test func aWindowTallerThanTheScreenKeepsItsTopOnScreen() {
        let tall = NSRect(x: 0, y: 0, width: 440, height: 1000)
        #expect(at(.bottomLeft, size: tall).maxY == laptop.maxY)
        #expect(at(.topLeft, size: tall).maxY == laptop.maxY)
    }

    @Test func shiftArrowsSnapAndPlainArrowsNudge() throws {
        func key(_ code: UInt16, _ flags: NSEvent.ModifierFlags) throws -> WindowArrangement? {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                                      windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                                                      isARepeat: false, keyCode: code))
            return WindowArrangement.forKey(event)
        }
        #expect(try key(123, [.control, .shift, .command]) == .snap(.left))
        #expect(try key(126, [.control, .shift, .command]) == .snap(.up))
        #expect(try key(123, [.control, .command]) == .nudge(dx: -20, dy: 0))
        #expect(try key(125, [.control, .command]) == .nudge(dx: 0, dy: -20))
        #expect(try key(123, [.option, .command]) == nil)
    }
}
