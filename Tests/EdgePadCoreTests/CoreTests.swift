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
        #expect(pad.frame((78, 92)) == [.grabbed])
        #expect(pad.frame((78.4, 92)) == [])
        #expect(pad.frame() == [.tapped(2), .released])
    }
    @Test func longRestIsNotATap() {
        var pad = Pad()
        _ = pad.frame((78, 92))
        #expect(pad.frame(after: 0.5) == [.released])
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
        #expect(pad.frame((78, 92)) == [.grabbed])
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
        #expect(pad.frame((153, 40)) == [.grabbed])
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
}
