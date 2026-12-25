import Foundation

/// Exercise the real pursuit, fatigue and rest clocks together. These traces
/// do not fake exhaustion or move the cat by writing to the snapshot.
@main struct BedTests {
    static func check(_ ok: Bool, _ detail: @autoclosure () -> String, line: Int = #line) {
        if !ok {
            print("BedTests failed at \(line): \(detail())")
            exit(1)
        }
    }
    static func gap(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(a.x-b.x,a.y-b.y) }
    static let home = CGPoint(x:-1180,y:530)
    static let cushion = CGPoint(x:-136,y:142)
    static let wide = CGRect(x:0,y:0,width:16000,height:1120)
    static let leftBed = CGPoint(x:-1464,y:142)

    struct Trace {
        let hz: Int
        var bed: CGPoint? = cushion
        var automatic = true
        var screen = CGRect(x:-1600,y:20,width:1600,height:980)
        var size = 78.0
        var nap = 0.0
        var cat = Motion()
        var space = CompanionSpace()
        var time = 0.0
        var lastTime: Double?
        var goal = CGPoint.zero
        var status: Motion.Snapshot { cat.snapshot }
        var position: CGPoint { status.position }
        var tiredDeparture = false
        var recoveredOnFoot = false
        var fastest = 0.0
        var slowed = false
        var returnBudget: Int {
            // Half a body width per second plus time to turn, brake and settle.
            let distance = gap(position,bed ?? position)
            return Int(ceil((distance/(size*0.5)+4)*Double(hz)))
        }

        @discardableResult mutating func step(_ point: CGPoint = home, buttons: Int = 0,
                                               interest: Interest = .plain) -> Moment {
            let previous = status
            goal = space.destination(mouse:point, screen:screen, size:size)
            let (center, m) = cat.update(now:time, mouse:point, screen:screen, size:size,
                                         buttons:buttons, napAfter:nap, companionTarget:goal,
                                         interest:interest, bed:bed, autoRest:automatic)
            let limits = screen.insetBy(dx:size/2-1e-6,dy:size/2-1e-6)
            check(limits.contains(center) && position == center, "out of bounds at \(time): \(center)")
            check((0...1).contains(status.stamina), "invalid energy")
            if let lastTime {
                let dt = time-lastTime
                let travel = gap(previous.position,center)
                let limit = Motion.maxSpeed(for:size)*min(dt,0.10)
                check(travel <= limit+1e-5, "\(status.den) at \(time)s moved \(travel) pt, limit \(limit)")
                check(abs(status.stamina-previous.stamina) <= 0.35*dt+1e-6,
                      "energy reset at \(time)s: \(previous.stamina) to \(status.stamina)")
                if status.den == .returning {
                    if previous.den != .returning {
                        tiredDeparture = status.exhausted
                        fastest = 0
                        slowed = false
                        recoveredOnFoot = false
                    }
                    // The previous sprint can still be visible during the crossfade.
                    check(m.pose == .walk, "return selected \(m.pose) at \(time)s")
                    let speed = travel/min(dt,0.10)/size
                    let cap = tiredDeparture ? 0.68 : 0.86
                    check(speed <= cap, "return moved \(speed) widths/s at \(time)s")
                    fastest = max(fastest,speed)
                    if tiredDeparture && !status.exhausted { recoveredOnFoot = true }
                    if let bed, gap(center,bed)<0.2*size && speed<0.8*fastest { slowed = true }
                } else if previous.den == .returning && status.den == .settling {
                    check(fastest > (tiredDeparture ? 0.50 : 0.68) && slowed, "missing walk or deceleration at the bed")
                }
            }
            lastTime = time
            time += 1/Double(hz)
            return m
        }
    }

    static func ordinaryInput(_ start: Trace) {
        var trace = start
        let spot = trace.position
        for i in 0..<trace.hz*3 {
            let phase = Double(i)*2*Double.pi/Double(trace.hz)
            let p = CGPoint(x:trace.screen.midX+190*cos(phase),y:trace.screen.midY+190*sin(phase))
            let tick = i%trace.hz
            if tick == 0 { trace.cat.click(at:p,now:trace.time) }
            if tick == 3 { trace.cat.scroll(delta:64,now:trace.time) }
            if tick == 7 { trace.cat.trigger(.right,now:trace.time,duration:0.42) }
            let mask = tick < 3 ? 1 : tick == 7 ? 2 : 0
            let m = trace.step(p,buttons:mask,interest:.link)
            check(trace.status.den == .asleep && m.pose == .sleep && m.pounce < 0 &&
                  m.interest == .plain && gap(spot,trace.position)<0.1, "ordinary input woke Teemo on frame \(i)")
        }
        check(trace.status.stamina >= min(1,start.status.stamina+0.24), "not recovering in bed")
    }

    static func wake(_ start: Trace, toward p: CGPoint) {
        var trace = start
        let energy = trace.status.stamina
        trace.cat.recall()
        check(abs(trace.status.stamina-energy)<1e-8, "recall reset energy")
        var stretched = false
        for _ in 0..<trace.hz*9 {
            let m = trace.step(p)
            check(trace.status.den == .emerging || trace.status.den == .away,
                  "returned immediately after recall at \(trace.time)")
            if trace.status.den == .emerging {
                stretched = stretched || m.pose == .wake || m.pose == .stretch
            }
        }
        check(stretched && trace.status.den == .away && gap(trace.goal,trace.position)<8,
              "recall did not stretch and resume pursuit: \(trace.status.den)")
    }

    static func manual(_ hz: Int, _ size: Double, bed: CGPoint) {
        // Explicit rest still works when automatic returns have been disabled.
        var trace = Trace(hz:hz,bed:bed,automatic:false,size:size)
        for _ in 0..<hz { trace.step() }
        trace.cat.rest()
        var path = [Motion.Den]()
        var lowering = false
        for i in 0..<trace.returnBudget {
            if i == hz/3 { trace.time += 0.78 } // simulate a suspended timer
            let m = trace.step()
            let den = trace.status.den
            if den != path.last { path.append(den) }
            lowering = lowering || (den == .settling && m.pose == .lie)
            if den == .asleep { break }
        }
        check(path == [.returning,.settling,.asleep] && lowering, "manual path: \(path)")
        check(trace.status.pose == .sleep && gap(trace.position,bed)<5, "missed bed: \(trace.position)")
        ordinaryInput(trace)
        wake(trace,toward:home)
    }

    static func cancel() {
        var start = Trace(hz:60)
        start.step()
        start.cat.rest()
        for _ in 0..<27 { start.step() }
        check(start.status.den == .returning && gap(start.position,cushion)>400,"expected return in progress")
        for remove in [false,true] {
            var trace = start
            if remove { trace.bed = nil } else { trace.cat.recall() }
            for _ in 0..<300 {
                trace.step()
                check(trace.status.den != .settling && trace.status.den != .asleep,
                      "continued to bed after cancellation")
            }
            check(trace.status.den == .away && gap(trace.position,trace.goal)<8,"did not resume pursuit")
        }
    }

    static func ordinaryNap(_ hz: Int, bed: CGPoint) {
        var trace = Trace(hz:hz,bed:bed,nap:4.3)
        for _ in 0..<hz*5 { trace.step() }
        check(trace.status.pose == .sleep && trace.status.den == .away, "a nap became a bed visit")
        trace.cat.rest()
        for _ in 0..<trace.returnBudget {
            trace.step()
            if trace.status.den == .settling { break }
        }
        check(trace.status.den == .settling, "could not send a napping cat home")
        wake(trace,toward:home)
    }

    static func fromSprint(_ hz: Int, bed: CGPoint) {
        var trace = Trace(hz:hz,bed:bed)
        for i in 0...hz { trace.step(CGPoint(x:-300-880*Double(i)/Double(hz),y:home.y)) }
        check(trace.status.pose == .sprint, "expected a sprint before heading to bed")
        trace.cat.rest()
        for _ in 0..<trace.returnBudget {
            trace.step()
            if trace.status.den == .settling { break }
        }
        check(trace.status.den == .settling && gap(trace.position,bed)<5, "missed bed after sprint")
    }

    static func automatic(_ hz: Int, left: Bool) {
        // Leave enough distance for stamina to recover before arrival.
        let bed = CGPoint(x:left ? 6450 : 9340,y:518)
        var trace = Trace(hz:hz, bed:bed, screen:wide)
        var off = trace, absent = trace
        off.automatic = false
        absent.bed = nil
        var firstReturn: Trace?
        var slept: Trace?
        var sawFatigue = false, sawLie = false
        for i in 0...hz*12 {
            let p = CGPoint(x:11600-780*Double(i)/Double(hz),y:560)
            let m = trace.step(p)
            off.step(p)
            absent.step(p)
            check(off.status.den == .away && absent.status.den == .away, "disabled or missing bed")
            check(off.position == absent.position && off.status.stamina == absent.status.stamina,
                  "disabled bed changed pursuit")
            sawFatigue = sawFatigue || off.status.exhausted
            if trace.status.den == .returning && firstReturn == nil { firstReturn = trace }
            if trace.status.den == .settling && m.pose == .lie { sawLie = true }
            if trace.status.den == .asleep && slept == nil { slept = trace }
        }
        for _ in 0..<trace.returnBudget {
            if slept != nil { break }
            let m = trace.step(CGPoint(x:2240,y:560))
            if trace.status.den == .settling && m.pose == .lie { sawLie = true }
            if trace.status.den == .asleep { slept = trace }
        }
        guard let tired = firstReturn, let asleep = slept else {
            check(false,"no automatic return or sleep at \(hz) Hz, final \(trace.status.den)")
            return
        }
        check(sawFatigue && tired.status.exhausted && tired.status.stamina<0.25, "returned before fatigue")
        check((tired.position.x > bed.x) == left && trace.recoveredOnFoot, "missing long tired walk")
        check(sawLie && trace.status.den == .asleep && gap(trace.position,bed)<5, "automatic landing")
        let point = CGPoint(x:7630,y:560)
        wake(asleep,toward:point)
        ordinaryInput(asleep)

        // Cancel immediately, before the first tired frame can regain energy.
        var canceled = tired
        canceled.cat.recall()
        for _ in 0..<hz*4 {
            canceled.step(point)
            check(canceled.status.den != .returning, "low energy caused a second immediate return")
        }
        check(canceled.status.den == .away,"could not cancel automatic return")

        // The inhibition is temporary. After real recovery, the next bout of
        // exhaustion must still work without toggling the setting.
        for _ in 0..<hz*5 { canceled.step(point) }
        check(!canceled.status.exhausted && canceled.status.stamina > 0.9, "never recovered")
        for i in 1...hz*9 {
            canceled.step(CGPoint(x:point.x-780*Double(i)/Double(hz),y:point.y))
            if canceled.status.den == .returning { break }
        }
        check(canceled.status.den == .returning && canceled.status.exhausted,
              "automatic return did not rearm after recovery")
    }

    static func main() {
        cancel()
        for hz in [30,60,120] {
            for bed in [leftBed,cushion] {
                for size in [48.0,78,144] { manual(hz,size,bed:bed) }
                ordinaryNap(hz,bed:bed)
                fromSprint(hz,bed:bed)
                automatic(hz,left:bed == leftBed)
            }
        }
        print("PASS gradual walks to either bed from sprint, nap and fatigue, cancellation and recall at 30/60/120 Hz")
    }
}
