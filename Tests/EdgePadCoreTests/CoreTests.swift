import Foundation
import Testing
@testable import EdgePadCore

private let layout = PadLayout(width: 156, height: 96, sideWidth: 9, topHeight: 10, topCount: 5)

private struct Pad {
    var recognizer = GestureRecognizer()
    var time = 0.0
    var config: Config?
    var blocked = false
    var layout = EdgePadCoreTests.layout
    var palmLimit: Double?

    /// One frame with touches of a given size.
    mutating func touches(_ fingers: Finger..., after dt: Double = 0.01) -> [GestureEvent] {
        time += dt
        return recognizer.process(fingers: fingers, time: time, layout: layout, palmLimit: palmLimit)
    }

    mutating func frame(_ points: (Double, Double)..., after dt: Double = 0.01) -> [GestureEvent] {
        time += dt
        let fingers = points.enumerated().map { Finger(id: $0.offset + 1, x: $0.element.0, y: $0.element.1) }
        let config = config, blocked = blocked
        return recognizer.process(
            fingers: fingers, time: time, layout: layout,
            isActive: { config == nil ? $0 : config!.active($0) }, blocked: { blocked })
    }
}

@Suite struct LayoutTests {
    @Test func topStripSplitsIntoEqualSections() {
        for (x, index) in [(20.0, 0), (40, 1), (78, 2), (100, 3), (140, 4)] {
            #expect(layout.hit(x: x, y: 95)?.top == index)
        }
    }
    @Test func outerEdgesStayInRange() {
        #expect(layout.hit(x: 156, y: 96) == Hit(top: 4, side: .right))
        #expect(layout.hit(x: 0, y: 96) == Hit(top: 0, side: .left))
    }
    @Test func middleIsNotAZone() {
        #expect(layout.hit(x: 78, y: 48) == nil)
        #expect(layout.hit(x: 10, y: 48) == nil)
    }
    @Test func sides() {
        #expect(layout.hit(x: 3, y: 40) == Hit(side: .left))
        #expect(layout.hit(x: 153, y: 40) == Hit(side: .right))
    }
}

@Suite struct GestureTests {
    @Test func tapInTopSection() {
        var pad = Pad()
        #expect(pad.frame((78, 92)) == [.grabbed(2)])
        #expect(pad.frame((78.4, 92)) == [])
        #expect(pad.frame() == [.tapped(2), .released])
    }
    @Test func restingOnASectionActsWhenTheFingerLifts() {
        var pad = Pad()
        _ = pad.frame((78, 92))
        #expect(pad.frame(after: 0.5) == [.chosen(2), .released])
    }
    @Test func draggingAlongTheTopActsOnlyOnTheLastSection() {
        var pad = Pad()
        #expect(pad.frame((20, 92)) == [.grabbed(0)])
        #expect(pad.frame((25, 92)) == [.choosing(0)])
        #expect(pad.frame((40, 91), after: 0.1) == [.choosing(1)])
        #expect(pad.frame((45, 91)) == [])
        #expect(pad.frame((78, 90), after: 0.1) == [.choosing(2)])
        #expect(pad.frame((40, 90), after: 0.1) == [.choosing(1)])
        #expect(pad.frame() == [.chosen(1), .released])
    }
    @Test func leavingTheTopEdgeCancelsAndComingBackDoesNot() {
        var pad = Pad()
        _ = pad.frame((78, 92)); _ = pad.frame((84, 92))
        #expect(pad.frame((84, 80), after: 0.3) == []) // a small stray keeps it
        #expect(pad.frame((84, 70)) == [.choosing(nil)])
        var back = pad
        #expect(pad.frame() == [.released])
        #expect(back.frame((84, 92)) == [.choosing(2)])
        #expect(back.frame() == [.chosen(2), .released])
    }
    @Test func sectionBordersDoNotFlicker() {
        var pad = Pad() // sections are 31.2 mm wide
        _ = pad.frame((25, 92))
        #expect(pad.frame((28, 92)) == [.choosing(0)])
        #expect(pad.frame((32, 92)) == [])
        #expect(pad.frame((33, 92)) == [.choosing(1)])
        #expect(pad.frame((30.5, 92)) == [])
    }
    @Test func fastSwipeAndDownwardMoveAreOrdinaryPointing() {
        var swipe = Pad()
        _ = swipe.frame((60, 92)); _ = swipe.frame((80, 92)); _ = swipe.frame((100, 92))
        #expect(swipe.frame() == [.released])
        var down = Pad()
        _ = down.frame((78, 92))
        #expect(down.frame((78, 88), after: 0.3) == [.released])
        #expect(down.frame() == [])
    }
    @Test func draggingFromACornerChoosesASection() {
        var pad = Pad()
        _ = pad.frame((154, 92))
        #expect(pad.frame((148, 92), after: 0.3) == [.choosing(4)])
        #expect(pad.frame() == [.chosen(4), .released])
    }
    @Test func secondFingerCancelsChoosing() {
        var pad = Pad()
        _ = pad.frame((78, 92)); _ = pad.frame((84, 92), after: 0.3)
        #expect(pad.frame((84, 92), (60, 40)) == [.released])
        #expect(pad.frame() == [])
    }
    @Test func typingWithAHandOnTheTopEdgeDoesNothing() {
        var pad = Pad()
        _ = pad.frame((78, 92))
        pad.blocked = true
        #expect(pad.frame((78, 92)) == [.released])
        pad.blocked = false
        #expect(pad.frame(after: 1) == [])
    }
    @Test func slideReportsFractionOfHeightWithoutAJump() {
        var pad = Pad()
        _ = pad.frame((153, 20))
        #expect(pad.frame((153, 23)) == [.slideBegan(.right)])
        for (y, expected) in [(32.6, 0.1), (23, -0.1)] {
            guard case let .slid(side, delta)? = pad.frame((153, y)).first else { Issue.record("no slide"); return }
            #expect(side == .right)
            #expect(abs(delta - expected) < 1e-9)
        }
        #expect(pad.frame() == [.slideEnded(.right), .released])
    }
    @Test func slideContinuesOutsideTheZone() {
        var pad = Pad()
        _ = pad.frame((3, 20)); _ = pad.frame((3, 24))
        guard case .slid(.left, _)? = pad.frame((30, 60)).first else { Issue.record("slide stopped"); return }
    }
    @Test func cornerTapsTheTopButSlidesTheSide() {
        var tap = Pad()
        _ = tap.frame((154, 94))
        #expect(tap.frame() == [.tapped(4), .released])
        var slide = Pad()
        _ = slide.frame((154, 94))
        #expect(slide.frame((154, 90)) == [.slideBegan(.right)])
    }
    @Test func horizontalMoveFromTheSideGivesThePointerBack() {
        var pad = Pad()
        _ = pad.frame((153, 40))
        #expect(pad.frame((148, 41)) == [.released])
        #expect(pad.frame((148, 60)) == [])
    }
    @Test func pointingIntoAZoneDoesNothing() {
        var pad = Pad()
        #expect(pad.frame((100, 48)) == [])
        #expect(pad.frame((153, 48)) == [])
        #expect(pad.frame((153, 70)) == [])
        #expect(pad.frame() == [])
    }
    @Test func twoFingerScrollAtTheEdgeIsIgnored() {
        var together = Pad()
        #expect(together.frame((153, 40), (140, 40)) == [])
        var staggered = Pad()
        _ = staggered.frame((153, 40))
        #expect(staggered.frame((153, 40), (140, 40)) == [.released])
        #expect(staggered.frame((153, 60)) == [])
    }
    @Test func secondFingerEndsASlide() {
        var pad = Pad()
        _ = pad.frame((153, 40)); _ = pad.frame((153, 44))
        #expect(pad.frame((153, 45), (80, 40)) == [.slideEnded(.right), .released])
    }
    @Test func blockedWhileTyping() {
        var pad = Pad(); pad.blocked = true
        #expect(pad.frame((78, 92)) == [])
        #expect(pad.frame() == [])
    }
    @Test func pressingCancelsTheTap() {
        var pad = Pad()
        _ = pad.frame((78, 92))
        #expect(pad.recognizer.cancel(fingersDown: true) == [.released])
        #expect(pad.frame() == [])
        #expect(pad.frame((78, 92)) == [.grabbed(2)])
    }
    @Test func unassignedZonesAreLeftAlone() {
        var config = Config()
        config.top[2] = TapAction(.none)
        config.top[3] = TapAction(.openApp)
        config.left = .none
        var pad = Pad(); pad.config = config
        for point in [(78.0, 92.0), (100, 92), (3, 40)] {
            #expect(pad.frame(point) == [])
            #expect(pad.frame() == [])
        }
        #expect(pad.frame((153, 40)) == [.grabbed(nil)])
        _ = pad.frame()
        // Dragging over an empty section lights nothing there.
        config = Config(); config.setTopCount(5); config.top[2] = TapAction(.none)
        pad.config = config
        _ = pad.frame((50, 92)); _ = pad.frame((55, 92), after: 0.3)
        #expect(pad.frame((78, 92)) == [.choosing(nil)])
        #expect(pad.frame() == [.released])
    }
}

@Suite struct BottomToolbarTests {
    private var pad: Pad {
        var pad = Pad()
        pad.layout.toolbarEdge = .bottom
        return pad
    }

    @Test func sectionsAreAtTheBottomAndNotAtTheTop() {
        #expect(pad.layout.hit(x: 78, y: 4)?.top == 2)
        #expect(pad.layout.hit(x: 78, y: 92) == nil)
        #expect(pad.layout.hit(x: 154, y: 2) == Hit(top: 4, side: .right))
        #expect(pad.layout.hit(x: 154, y: 94) == Hit(side: .right))
    }
    @Test func tapDragAndLetGo() {
        var tap = pad
        #expect(tap.frame((78, 4)) == [.grabbed(2)])
        #expect(tap.frame() == [.tapped(2), .released])
        var drag = pad
        _ = drag.frame((20, 4))
        #expect(drag.frame((25, 4)) == [.choosing(0)])
        #expect(drag.frame((40, 5), after: 0.3) == [.choosing(1)])
        #expect(drag.frame() == [.chosen(1), .released])
    }
    @Test func movingUpIsPointingAndLeavingUpwardsCancels() {
        var up = pad
        _ = up.frame((78, 4))
        #expect(up.frame((78, 8), after: 0.3) == [.released])
        var leave = pad
        _ = leave.frame((78, 4)); _ = leave.frame((84, 4))
        #expect(leave.frame((84, 16), after: 0.3) == []) // a small stray keeps it
        #expect(leave.frame((84, 26)) == [.choosing(nil)])
        #expect(leave.frame() == [.released])
    }
    @Test func cornerStillSlidesTheSide() {
        var slide = pad
        _ = slide.frame((154, 2))
        #expect(slide.frame((154, 6)) == [.slideBegan(.right)])
    }
}

@Suite struct PalmTests {
    private var pad: Pad {
        var pad = Pad()
        pad.palmLimit = 14
        return pad
    }
    private func finger(_ x: Double, _ y: Double, id: Int = 1) -> Finger { Finger(id: id, x: x, y: y, size: 9) }
    private func palm(_ x: Double, _ y: Double, id: Int = 1) -> Finger { Finger(id: id, x: x, y: y, size: 22) }

    @Test func palmOnAnEdgeDoesNothing() {
        for (x, y) in [(153.0, 40.0), (3, 40), (78, 92)] {
            var pad = pad
            #expect(pad.touches(palm(x, y)) == [])
            #expect(pad.touches(palm(x, y + 3)) == [])
            #expect(pad.touches() == [])
        }
    }
    @Test func palmThatLandsSmallIsDroppedWithoutATap() {
        var pad = pad
        #expect(pad.touches(finger(78, 92)) == [.grabbed(2)])
        #expect(pad.touches(palm(78, 92)) == [.released])
        #expect(pad.touches(finger(78, 92)) == []) // it stays a palm while it lifts
        #expect(pad.touches() == [])
        #expect(pad.touches(finger(78, 92)) == [.grabbed(2)])
    }
    @Test func slideByALandingPalmIsUndone() {
        var pad = pad
        _ = pad.touches(finger(153, 40))
        #expect(pad.touches(finger(153, 44)) == [.slideBegan(.right)])
        // The slowest real palm took 0.38 s to grow.
        #expect(pad.touches(palm(153, 45), after: 0.38) == [.slideUndone(.right), .released])
        #expect(pad.touches() == [])
    }
    @Test func fingerThatFlattensDuringALongSlideKeepsSliding() {
        var pad = pad
        _ = pad.touches(finger(153, 40)); _ = pad.touches(finger(153, 44))
        guard case .slid? = pad.touches(palm(153, 50), after: 0.6).first else { Issue.record("slide stopped"); return }
        #expect(pad.touches() == [.slideEnded(.right), .released])
    }
    @Test func fingerWorksWhileAPalmRestsButNotRightBesideIt() {
        var far = pad
        _ = far.touches(palm(153, 20))
        #expect(far.touches(palm(153, 20), finger(20, 92, id: 2)) == [.grabbed(0)])
        #expect(far.touches(palm(153, 20)) == [.tapped(0), .released])
        var beside = pad
        _ = beside.touches(palm(153, 20))
        #expect(beside.touches(palm(153, 20), finger(153, 40, id: 2)) == [])
        #expect(beside.touches(palm(153, 20), finger(153, 46, id: 2)) == [])
    }
    @Test func nothingIsAPalmWhenTurnedOff() {
        var pad = pad; pad.palmLimit = nil
        #expect(pad.touches(palm(78, 92)) == [.grabbed(2)])
        var config = Config()
        #expect(config.palmLimit == 14)
        config.palmSize = Config.palmRange.upperBound
        #expect(config.palmLimit == nil)
    }
}

@Suite struct ClickGuardTests {
    @Test func swallowsOnlyTheTapsOwnClick() {
        var clicks = ClickGuard()
        clicks.zoneTapped(at: 10)
        #expect(clicks.shouldSwallowDown(at: 10.05) == true)
        #expect(clicks.shouldSwallowUp() == true)
        #expect(clicks.shouldSwallowDown(at: 10.1) == false)
        #expect(clicks.shouldSwallowUp() == false)
    }
    @Test func laterClicksPass() {
        var clicks = ClickGuard()
        clicks.zoneTapped(at: 10)
        #expect(clicks.shouldSwallowDown(at: 10.5) == false)
        #expect(clicks.shouldSwallowUp() == false)
    }
}

@Suite struct LevelTests {
    @Test func clamps() {
        #expect(Level.adjusted(0.9, by: 0.5, sensitivity: 1) == 1)
        #expect(Level.adjusted(0.1, by: -0.5, sensitivity: 1) == 0)
        #expect(Level.adjusted(0.5, by: 0.1, sensitivity: 2) == 0.7)
    }
    @Test func ticks() {
        #expect(Level.tick(from: 0.50, to: 0.51) == .none)
        #expect(Level.tick(from: 0.49, to: 0.51) == .step)
        #expect(Level.tick(from: 0.99, to: 1) == .end)
        #expect(Level.tick(from: 1, to: 1) == .none)
    }
}

@Suite struct ConfigTests {
    @Test func topCountKeepsExistingActionsAndStaysInRange() {
        var config = Config()
        config.setTopCount(3)
        #expect(config.top == Array(Config().top.prefix(3)))
        config.setTopCount(99)
        #expect(config.top.count == 6)
        #expect(config.top[5].kind == .none)
        #expect(!config.collectsScreenshots)
        #expect(Config().collectsScreenshots)
        config.setTopCount(0)
        #expect(config.top.count == 1)
    }

    @Test func settingsFromAnOlderVersionAreKept() throws {
        let old = #"{"enabled":false,"left":"micLevel","right":"volume","top":[{"kind":"openApp","value":"/A.app"}],"sideWidth":9,"topHeight":11,"sensitivity":2,"haptics":false,"showHUD":true}"#
        let config = try JSONDecoder().decode(Config.self, from: Data(old.utf8))
        #expect(!config.enabled && !config.haptics)
        #expect(config.left == .micLevel)
        #expect(config.top == [TapAction(.openApp, value: "/A.app")])
        #expect(config.sideWidth == 9 && config.topHeight == 11 && config.sensitivity == 2)
        #expect(config.display == .toolbar && !config.keyboardLight)
        #expect(config.toolbarEdge == .top && config.palmSize == Config().palmSize)
    }

    @Test func hiddenMessagesStayHiddenAfterAnUpdate() throws {
        let config = try JSONDecoder().decode(Config.self, from: Data(#"{"showHUD":false}"#.utf8))
        #expect(config.display == .none)
    }

    @Test func settingsSurviveSaving() throws {
        var config = Config()
        config.display = .messages
        config.keyboardLight = true
        config.toolbarEdge = .bottom
        config.palmSize = 18
        #expect(config.layout(width: 156, height: 96).toolbarEdge == .bottom)
        config.setTopCount(2)
        #expect(try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config)) == config)
    }
}

@Suite struct KeyboardPulseTests {
    @Test func keyboardPulseIsVisibleAndRespectsOff() {
        #expect(KeyboardPulse.peak(from: 0) == nil)
        for level in [0.05, 0.3, 0.5, 0.51, 0.8, 1] {
            let peak = KeyboardPulse.peak(from: level)!
            #expect(abs(peak - level) >= 0.4 && (0...1).contains(peak))
        }
        #expect(KeyboardPulse.following(0) > 0 && KeyboardPulse.following(1) == 1)
    }
}
