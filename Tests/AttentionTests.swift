import CoreGraphics
import Foundation

/// Replay the desktop's real destination solver and behaviour together.
/// No display, system pointer, accessibility permission or timer is required.
@main struct AttentionTests {
    static func check(_ ok: Bool, _ info: @autoclosure () -> String, line: Int = #line) {
        if !ok {
            print("AttentionTests failed at \(line): \(info())")
            exit(1)
        }
    }

    static let home = CGPoint(x: 410, y: 414)
    static func distance(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(b.x-a.x, b.y-a.y) }

    struct Trace {
        var fps = 60
        var size = 78.0
        var nap = 0.0
        var screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        var cat = Motion()
        var space = CompanionSpace()
        var frame = 0
        var now: Double { Double(frame) / Double(fps) }
        var status: Motion.Snapshot { cat.snapshot }
        var goal = CGPoint.zero
        var peak = 0.0

        @discardableResult mutating func step(_ input: Interest, at point: CGPoint = home,
                                               buttons: Int = 0, avoid: CGRect? = nil) -> Moment {
            let old = status.position
            goal = space.destination(mouse:point, screen:screen, size:size, avoid:avoid)
            let (center, m) = cat.update(now:now, mouse:point, screen:screen, size:size,
                                         buttons:buttons, napAfter:nap,
                                         companionTarget:goal, interest:input)
            let bounds = screen.insetBy(dx:size/2 - 1e-6, dy:size/2 - 1e-6)
            check(bounds.contains(center) && bounds.contains(goal), "off screen \(goal) -> \(center)")
            if frame > 0 {
                let speed = distance(center, old)*Double(fps)
                peak = max(peak, speed)
                check(speed <= Motion.maxSpeed(for:size)+1e-5, "jump at \(now)s: \(speed) pt/s")
            }
            check(status.position == center && status.pose == m.pose, "presentation diverged")
            check([m.gaze.x,m.gaze.y,m.gaze.z].allSatisfy { $0.isFinite }, "nonfinite gaze")
            check((0...1).contains(m.emphasis), "invalid emphasis")
            if m.interest != .plain {
                check(status.state == .interaction && m.pose == m.interest.pose,
                      "attention overrode \(status.state) at \(now)")
            } else { check(m.emphasis == 0, "stale expression") }
            frame += 1
            return m
        }
    }

    static func dwell(_ fps: Int) {
        for input in Interest.allCases where input != .plain {
            var trace = Trace(fps:fps)
            var starts = 0, active = false, peak = 0.0
            for _ in 0..<fps*6 {
                let t = trace.now
                let m = trace.step(input)
                if !active && m.interest == input {
                    starts += 1
                    let threshold = input == .app ? 0.08 : 0.16
                    check(t >= threshold && t <= threshold+1.01/Double(fps), "dwell \(input) at \(t)")
                }
                active = m.interest == input
                peak = max(peak, m.emphasis)
                if t > input.duration+0.25 { check(!active, "stuck \(input)") }
            }
            check(starts == 1 && peak > 0.99 && trace.peak == 0, "continuous \(input), starts \(starts)")
        }
    }

    static func debounce() {
        var trace = Trace()
        for i in 0..<72 {
            let m = trace.step(i%6 < 3 ? .app : .help)
            check(m.interest == .plain, "transient context became a gesture")
        }
        for _ in 0..<25 { trace.step(.help) }
        let tilted = trace.step(.help)
        check(tilted.interest == .help && tilted.gaze.z > 0.23, "no head tilt")
        let dropout = trace.step(.plain)
        let resumed = trace.step(.help)
        check(dropout.interest == .help && resumed.time > tilted.time, "one missed sample restarted the clip")
        for _ in 0..<14 { trace.step(.plain) }
        check(trace.step(.plain).interest == .plain, "did not cancel")
        for _ in 0..<12 { trace.step(.help) }
        check(trace.step(.help).interest == .help, "return did not rearm")

        // Motion below the first footstep still changes where Teemo looks.
        var eyes = Trace()
        for _ in 0..<85 { eyes.step(.plain) }
        let before = eyes.step(.plain)
        for _ in 0..<30 { eyes.step(.plain, at:CGPoint(x:home.x, y:home.y+4)) }
        let after = eyes.step(.plain, at:CGPoint(x:home.x, y:home.y+4))
        check(eyes.peak == 0 && after.pose == .sit && after.gaze.y > before.gaze.y+0.008,
              "small movement must affect the head without moving the body")
    }

    static func interruptions() {
        var trace = Trace()
        for _ in 0..<24 { trace.step(.help) }
        let click = trace.step(.help, buttons:1)
        check(click.interest == .plain && click.pose == .left, "click lost to hover")
        for _ in 0..<90 { check(trace.step(.help).interest == .plain, "interrupted clip replayed") }
        trace.cat.trigger(.loading, now:trace.now, duration:0.65)
        for _ in 0..<38 { check(trace.step(.dock).pose == .loading, "explicit action was interrupted") }
        check(trace.step(.dock).pose == .loading, "explicit action ended early")

        var nap = Trace(nap:4.3)
        for i in 0..<348 {
            let m = nap.step(i%54 < 27 ? .palm : .menu)
            if i >= 132 && i < 258 { check(m.pose == .lie, "hover delayed lying down") }
            if i >= 258 { check(m.pose == .sleep && m.interest == .plain, "hover delayed sleep") }
        }
        check(nap.step(.dock, at:CGPoint(x:home.x+60, y:home.y)).pose == .wake, "real nap did not wake")

        // The brief crouch at the yellow traffic light is not a nap.
        var yellow = Trace()
        for _ in 0..<30 { yellow.step(.minimize) }
        check(yellow.status.pose == .lie, "missing minimize gesture")
        for _ in 0..<32 {
            let m = yellow.step(.plain, at:CGPoint(x:home.x+9, y:home.y))
            check(m.pose != .wake, "minimize caused a false wake")
        }
        check(yellow.peak > 0, "stuck after leaving minimize")
    }

    static func idleGrooming(_ fps: Int) {
        // Purr and stretch outlast the old 2.2 s threshold for lying down.
        for initial in [Interest.plain, .text, .palm, .resize] {
            var trace = Trace(fps:fps, nap:Motion.automaticNap)
            var washFrames = 0
            while trace.now < 18 {
                let t = trace.now
                // A cursor can change without moving. Hand tremor should
                // neither postpone the wash forever nor interrupt it.
                let input: Interest = (4..<6).contains(t) ? .help : initial
                let tremor = initial == .plain && t < 4 && !trace.frame.isMultiple(of:2)
                let dx = tremor ? 4.0 : (6..<8).contains(t) ? 4*sin(5*t) : 0
                let m = trace.step(input, at:CGPoint(x:home.x+dx,y:home.y))
                if m.pose == .groom {
                    let expected = Double(washFrames)/Double(fps)
                    check(abs(m.time - expected) < 0.001, "wash skipped or restarted at \(t)")
                    washFrames += 1
                }
                if trace.frame == fps*4 {
                    check(m.pose == .groom, "no automatic wash for \(initial) at \(fps) Hz")
                    var move = trace, click = trace
                    let away = CGPoint(x:home.x+40, y:home.y)
                    check(move.step(initial, at:away).pose != .groom, "wash ignored travel")
                    check(click.step(initial, buttons:1).pose != .groom, "wash ignored press")
                    check(click.step(initial, at:away, buttons:1).pose != .groom, "wash ignored drag")
                }
                if m.pose == .sleep { break }
            }
            check(Double(washFrames)/Double(fps) >= Pose.groom.clip.seconds, "incomplete wash at \(fps) Hz")
            check(trace.status.pose == .sleep, "automatic wash prevented sleep")
        }

        for seconds in [4.3, 5.0] {
            var trace = Trace(fps:fps, nap:seconds)
            var licked = false, wiped = false
            while trace.now < seconds {
                let m = trace.step(.plain)
                check(m.pose != .sleep, "early nap at \(trace.now)")
                guard m.pose == .groom else { continue }
                if (1.6...2.68).contains(m.time) || (4.29...4.9).contains(m.time) { licked = true }
                if (2.93...3.29).contains(m.time) || (5.12...5.4).contains(m.time) { wiped = licked }
            }
            check(wiped, "missing lick and ear wipe before the \(seconds) s nap at \(fps) Hz")
            check(trace.step(.plain).pose == .sleep, "wash delayed the \(seconds) s nap")
        }
    }

    static func selection() {
        var trace = Trace()
        for _ in 0..<30 { trace.step(.text) }
        // The pointer can leave a text field or lose an AX result mid-drag.
        for i in 0..<86 {
            let p = CGPoint(x:home.x+Double(i)*6, y:home.y)
            let input: Interest = (15..<28).contains(i) || i >= 62 ? .plain : .text
            let m = trace.step(input, at:p, buttons:1)
            check(![.left,.right,.both,.yarn].contains(m.pose), "selection became play on frame \(i)")
        }
        let end = CGPoint(x:home.x+510, y:home.y)
        trace.step(.plain, at:end)
        check(trace.step(.plain, at:end, buttons:1).pose == .left, "selection suppressed next click")
        check(trace.step(.plain, at:CGPoint(x:end.x+10,y:end.y), buttons:1).pose == .yarn,
              "selection suppressed next drag")
    }

    static func chase(_ fps: Int, _ size: Double) {
        var trace = Trace(fps:fps, size:size)
        // Move within the field of view. A rightward jump behind the cat
        // deliberately starts a visual search and has a different delay.
        for _ in 0..<fps/2 { trace.step(.link, at:CGPoint(x:1010, y:414)) }
        let start = trace.status.position
        let target = home
        var delay = Double.infinity, arrived = false
        for i in 0..<fps*5 {
            let m = trace.step(.dock, at:target)
            let gap = distance(trace.status.position, trace.goal)
            if distance(trace.status.position, start)>0.01 { delay = min(delay,Double(i)/Double(fps)) }
            if gap > max(13,size*0.2) { check(m.interest == .plain, "interest while out of reach") }
            if m.interest == .dock { arrived = true }
        }
        let limit = Motion.maxSpeed(for:size)
        check((0.035...0.18).contains(delay), "reaction delay \(delay) at \(fps) Hz")
        check(trace.peak > 0.75*limit && arrived, "chase peak \(trace.peak) or missed arrival")
    }

    static func searchAndJump(_ fps: Int) {
        let behind = CGPoint(x:1010, y:414)
        for click in [false,true] {
            var trace = Trace(fps:fps)
            for _ in 0..<fps/2 { trace.step(.link) }
            if click { trace.cat.click(at:behind, now:trace.now) }
            var phases = Set<Motion.Hunt>()
            var lastPhase: Float = -1
            for _ in 0..<fps*5 {
                let m = trace.step(.dock, at:behind)
                phases.insert(m.hunt)
                if m.hunt != .tracking {
                    check(m.interest == .plain, "interest interrupted \(m.hunt)")
                }
                if m.hunt == .pouncing {
                    check((0...1).contains(m.pounce) && m.pounce >= lastPhase && m.pose == .both,
                          "jump progress or fallback pose")
                    lastPhase = m.pounce
                } else { check(m.pounce < 0, "jump leaked into another action") }
            }
            if click {
                check(lastPhase > 0.90 && phases.contains(.tracking), "missed far click")
            } else {
                check(phases.isSuperset(of:[.checking,.searching,.spotted,.tracking]),
                      "lost pointer sequence \(phases)")
            }
        }
    }

    static func orbit(_ fps: Int) {
        var trace = Trace(fps:fps)
        var seen = Set<Motion.State>()
        for i in 0..<fps*8 {
            let angle = 2*Double.pi*min(2.25,Double(i)/Double(fps))
            let p = CGPoint(x:home.x+90*cos(angle), y:home.y+90*sin(angle))
            let m = trace.step(.button, at:p)
            seen.insert(trace.status.state)
            if trace.status.locked || trace.status.state == .recovering {
                check(m.interest == .plain, "hover interrupted orbit")
            }
        }
        check(seen.isSuperset(of:[.circling,.dizzy,.recovering]), "orbit states \(seen)")
    }

    static func edges() {
        let display = CGRect(x:-1512, y:73, width:1512, height:924)
        var trace = Trace(screen:display)
        for dx in [8.0,display.width-8] {
            for dy in [8.0,display.height-8] {
                let p = CGPoint(x:display.minX+dx,y:display.minY+dy)
                let button = CGRect(x:p.x-7,y:p.y-7,width:14,height:14)
                for i in 0..<330 {
                    trace.step(.close, at:p, avoid:i%7 == 6 ? nil : button)
                }
                let c = trace.status.position
                let box = CGRect(x:c.x-39,y:c.y-39,width:78,height:78)
                check(!box.intersects(button) && distance(c,trace.goal) < 5, "obscured corner button \(p)")
            }
        }
    }

    static func main() {
        debounce()
        interruptions()
        selection()
        edges()
        for fps in [15,30,60,120] { idleGrooming(fps) }
        print("PASS automatic grooming, cursor changes and short pre-nap washes at 15/30/60/120 Hz")
        for fps in [30,60,120] {
            dwell(fps)
            orbit(fps)
            searchAndJump(fps)
            for size in [42.0,78,145] { chase(fps,size) }
        }
        print("PASS attention dwell, interruption, sleep, text selection, corners, orbit and pursuit at 30/60/120 Hz")
    }
}
