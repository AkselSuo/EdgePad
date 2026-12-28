import Foundation
import Testing
@testable import EdgePadCore

private let layout = PadLayout(width: 156, height: 96, sideWidth: 9, topHeight: 10, topCount: 5)

private struct Pad {
    var recognizer = GestureRecognizer()
    var time = 0.0
    var config: Config?
    var blocked = false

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
    }

    @Test func hiddenMessagesStayHiddenAfterAnUpdate() throws {
        let config = try JSONDecoder().decode(Config.self, from: Data(#"{"showHUD":false}"#.utf8))
        #expect(config.display == .none)
    }

    @Test func settingsSurviveSaving() throws {
        var config = Config()
        config.display = .messages
        config.keyboardLight = true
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
