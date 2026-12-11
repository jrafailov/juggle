import CoreGraphics
import Testing
@testable import Juggle

@Suite("Window snapping geometry")
struct SnapperTests {
    // A 1440×900 laptop with a 25pt menu bar, and a 1920×1080 display to its right.
    let laptop = Snapper.Screen(full: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                visible: CGRect(x: 0, y: 25, width: 1440, height: 875))
    let external = Snapper.Screen(full: CGRect(x: 1440, y: 0, width: 1920, height: 1080),
                                  visible: CGRect(x: 1440, y: 0, width: 1920, height: 1080))
    let window = CGRect(x: 200, y: 200, width: 800, height: 500)

    private func target(_ action: Snapper.Action, _ frame: CGRect? = nil, _ screens: [Snapper.Screen]? = nil) -> CGRect? {
        Snapper.target(for: action, frame: frame ?? window, screens: screens ?? [laptop])
    }

    @Test func draggingToEdgesPicksASnap() {
        let screens = [laptop, external]
        func zone(_ x: CGFloat, _ y: CGFloat) -> Snapper.Action? {
            DragSnapper.zone(at: CGPoint(x: x, y: y), screens: screens)?.action
        }
        #expect(zone(0, 450) == .leftHalf)
        #expect(zone(700, 0) == .maximize)
        #expect(zone(0, 40) == .topLeft)
        #expect(zone(50, 0) == .topLeft)
        #expect(zone(0, 880) == .bottomLeft)
        #expect(zone(3359, 500) == .rightHalf)
        #expect(zone(3359, 1079) == .bottomRight)
        #expect(zone(700, 899) == nil)
        #expect(zone(700, 450) == nil)
        // The preview lands on the display the cursor is on.
        #expect(DragSnapper.zone(at: CGPoint(x: 3359, y: 500), screens: screens)?.screen == external)
    }

    @Test func onlyAMoveCountsAsADrag() {
        #expect(DragSnapper.isMove(from: window, to: window.offsetBy(dx: -150, dy: 10)))
        #expect(!DragSnapper.isMove(from: window, to: window))
        // Resizing from the top-left corner moves the origin too, but changes the size.
        #expect(!DragSnapper.isMove(from: window, to: CGRect(x: 100, y: 150, width: 900, height: 550)))
    }

    @Test func halvesFillTheVisibleArea() {
        #expect(target(.leftHalf) == CGRect(x: 0, y: 25, width: 720, height: 875))
        #expect(target(.rightHalf) == CGRect(x: 720, y: 25, width: 720, height: 875))
        #expect(target(.topHalf) == CGRect(x: 0, y: 25, width: 1440, height: 437.5).integral)
        #expect(target(.maximize) == laptop.visible)
    }

    @Test func quartersTileTheScreen() {
        let quarters: [Snapper.Action] = [.topLeft, .topRight, .bottomLeft, .bottomRight]
        let rects = quarters.compactMap { target($0) }
        #expect(rects.count == 4)
        #expect(rects.reduce(0) { $0 + $1.width * $1.height } >= laptop.visible.width * laptop.visible.height - 1440)
        #expect(rects[0].maxX <= rects[1].minX + 1)
    }

    @Test func thirdsFollowTheLongEdge() {
        #expect(target(.firstThird)!.width == 480)
        #expect(target(.lastTwoThirds) == CGRect(x: 480, y: 25, width: 960, height: 875))
        // On a portrait display thirds stack vertically.
        let portrait = Snapper.Screen(full: CGRect(x: 0, y: 0, width: 1080, height: 1920),
                                      visible: CGRect(x: 0, y: 0, width: 1080, height: 1920))
        let third = Snapper.target(for: .firstThird, frame: window, screens: [portrait])!
        #expect(third == CGRect(x: 0, y: 0, width: 1080, height: 640))
    }

    @Test func centerKeepsSizeAndClampsToScreen() {
        let c = target(.center)!
        #expect(c.size == window.size)
        #expect(c.midX == laptop.visible.midX)
        let huge = target(.center, CGRect(x: 0, y: 0, width: 3000, height: 3000))!
        #expect(huge.size == laptop.visible.size)
    }

    @Test func largerAndSmallerStepAndStayOnScreen() {
        #expect(target(.larger) == window.insetBy(dx: -30, dy: -30))
        #expect(target(.smaller) == window.insetBy(dx: 30, dy: 30))
        #expect(laptop.visible.contains(target(.larger, laptop.visible)!))
        // Too small to shrink further.
        #expect(target(.smaller, CGRect(x: 100, y: 100, width: 220, height: 170)) == nil)
    }

    @Test func repeatingAHalfMovesToTheNextDisplay() {
        let screens = [laptop, external]
        let rightOnLaptop = Snapper.target(for: .rightHalf, frame: window, screens: screens)!
        #expect(rightOnLaptop == CGRect(x: 720, y: 25, width: 720, height: 875))
        // Press → again: lands on the external display's left half.
        let moved = Snapper.target(for: .rightHalf, frame: rightOnLaptop, screens: screens)!
        #expect(moved == CGRect(x: 1440, y: 0, width: 960, height: 1080))
        // And ← from there comes back to the laptop's right half.
        let back = Snapper.target(for: .leftHalf, frame: moved, screens: screens)!
        #expect(back == rightOnLaptop)
    }

    @Test func repeatingAtTheEdgeStaysPut() {
        let left = target(.leftHalf)!
        #expect(target(.leftHalf, left) == left)
    }

    @Test func displayMovesScaleProportionally() {
        let screens = [laptop, external]
        let moved = Snapper.target(for: .nextDisplay, frame: CGRect(x: 0, y: 25, width: 720, height: 875), screens: screens)!
        #expect(moved == CGRect(x: 1440, y: 0, width: 960, height: 1080))
        // Wraps around in both directions, and does nothing with one display.
        #expect(Snapper.target(for: .previousDisplay, frame: window, screens: screens)!.minX >= 1440)
        #expect(target(.nextDisplay) == nil)
    }

    @Test func picksTheScreenHoldingMostOfTheWindow() {
        let straddling = CGRect(x: 1300, y: 100, width: 800, height: 500) // mostly on the external display
        let r = Snapper.target(for: .maximize, frame: straddling, screens: [laptop, external])
        #expect(r == external.visible)
    }

    @Test func diagramsMatchTheActions() {
        #expect(Snapper.Action.leftHalf.unitRect == CGRect(x: 0, y: 0, width: 0.5, height: 1))
        #expect(Snapper.Action.bottomRight.unitRect == CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5))
        #expect(Snapper.Action.restore.unitRect == nil)
        for action in Snapper.Action.allCases {
            if let r = action.unitRect { #expect(CGRect(x: 0, y: 0, width: 1, height: 1).insetBy(dx: -0.001, dy: -0.001).contains(r)) }
        }
    }

    @Test func defaultShortcutsAreUniqueAndUseControlOption() {
        let all = Snapper.Action.allCases.map(\.defaultShortcut)
        #expect(Set(all.map { "\($0.keyCode)-\($0.modifiers)" }).count == all.count)
        #expect(Snapper.Action.leftHalf.defaultShortcut.display == "⌃⌥←")
        #expect(Snapper.Action.nextDisplay.defaultShortcut.display == "⌃⌥⌘→")
        #expect(Snapper.Action.maximize.defaultShortcut.display == "⌃⌥↩")
    }
}
