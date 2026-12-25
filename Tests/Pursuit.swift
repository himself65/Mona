import CoreGraphics
import Foundation

/// Use the actual on-screen centres for speed and acceleration. A capped
/// velocity in the controller is insufficient if a later offset can warp it.
@main struct Pursuit {
    struct Sample {
        let time: Double
        let point: CGPoint
        let center: CGPoint
        let moment: Moment
        var gap: Double { hypot(point.x-center.x, point.y-center.y) }
    }

    struct Run {
        let label: String
        let frames: [Sample]
        let speed: Double
        let acceleration: Double
        let size: Double

        func check(_ ok: Bool, _ detail: @autoclosure () -> String, line: Int = #line) {
            if !ok {
                print("Pursuit failed at \(line) [\(label)] \(detail())")
                exit(1)
            }
        }

        func checkLimits(accelerating: Bool = true) {
            let v = Motion.maxSpeed(for:size)
            let a = Motion.maxAcceleration(for:size)
            check(v.isFinite && v>0 && speed<=v+1e-5,"measured \(speed) pt/s, limit \(v)")
            if accelerating {
                check(a.isFinite && a>0 && acceleration<=a+1e-3,
                      "measured \(acceleration) pt/s², limit \(a)")
            }
        }
    }

    static func run(_ name: String, _ hz: Int, _ seconds: Double, size: Double = 78,
                    screen: CGRect = CGRect(x:-3000,y:-2000,width:6000,height:4000),
                    napAfter: Double = Motion.automaticNap,
                    buttons: (Double)->Int = { _ in 0 },
                    events: (Double,inout Motion)->Void = { _,_ in },
                    centerTarget: (Double)->CGPoint? = { _ in nil },
                    _ path: (Double)->CGPoint) -> Run {
        var cat = Motion()
        let fps = Double(hz)
        var frames: [Sample] = []
        var priorVelocity = CGPoint.zero
        var speed = 0.0, acceleration = 0.0
        for i in 0...Int((seconds*fps).rounded()) {
            let t = Double(i)/fps
            let p = path(t)
            events(t,&cat)
            let frame = cat.update(now:t,mouse:p,screen:screen,size:size,buttons:buttons(t),napAfter:napAfter,
                                   centerTarget:centerTarget(t))
            let q = frame.center
            if let last = frames.last {
                let v = CGPoint(x:(q.x-last.center.x)*fps,y:(q.y-last.center.y)*fps)
                speed = max(speed,hypot(v.x,v.y))
                acceleration = max(acceleration,hypot(v.x-priorVelocity.x,v.y-priorVelocity.y)*fps)
                priorVelocity = v
            }
            frames.append(Sample(time:t,point:p,center:q,moment:frame.moment))
        }
        return Run(label:"\(name), \(hz) Hz, \(size) pt",frames:frames,
                   speed:speed,acceleration:acceleration,size:size)
    }

    struct Travel {
        var path = 0.0, turn = 0.0, cycles = 0.0
        var flips = 0, changes = 0
        var height: Double
        init(_ samples: ArraySlice<Sample>) {
            let y = samples.map { $0.center.y }
            height = y.max()! - y.min()!
            for (a,b) in zip(samples,samples.dropFirst()) {
                path += hypot(a.center.x-b.center.x,a.center.y-b.center.y)
                let d = b.moment.yaw-a.moment.yaw
                turn += abs(atan2(sin(d),cos(d)))
                if a.moment.facingLeft != b.moment.facingLeft { flips += 1 }
                if a.moment.pose != b.moment.pose { changes += 1 }
                if b.moment.pose.isGait && a.moment.pose == b.moment.pose {
                    let dt = (b.moment.time-a.moment.time)/b.moment.pose.clip.seconds
                    cycles += dt<0 ? dt+1 : dt
                }
            }
        }
    }

    static func tinyInputs(_ fps: Int) {
        for offset in [-4.0,4.0] {
            let r = run("single adjustment \(offset)",fps,1.4) { t in
                CGPoint(x:t<0.30 ? 0:offset,y:0)
            }
            r.checkLimits()
            let d = Travel(r.frames[...])
            r.check(d.height<=4 && d.path<=12 && d.flips==0,"tiny adjustment amplified \(d)")
            r.check(!r.frames.contains { $0.moment.pose == .pivot || $0.moment.pose == .brake },
                    "unexpected turn or brake")
        }
        let jitter = run("quantized jitter",fps,4) { t in
            CGPoint(x:round(2.8*sin(35*t)),y:round(1.9*cos(19*t)))
        }
        jitter.checkLimits()
        let j = Travel(jitter.frames[...])
        jitter.check(j.flips==0 && j.height<7 && j.path<55 && j.changes<=4,
                     "repeated tiny corrections \(j)")
        let corrections = run("slow repeated corrections",fps,4) { t in
            CGPoint(x:round(4*sin(2*Double.pi*t*1.75)),y:0)
        }
        corrections.checkLimits()
        let c = Travel(corrections.frames[...])
        corrections.check(c.flips==0 && c.height<4 && c.path<120,
                          "short corrections changed sides \(c)")
        // The start threshold alone cannot cover this. Pursuit is already
        // active when the user stops and just the quantization noise remains.
        for amplitude in [1.0,2.0,4.0] {
            let stopped = run("jitter after chasing ±\(amplitude)",fps,6) { t in
                CGPoint(x:min(t*260,260)+round(amplitude*sin(23*t)),y:round(amplitude*cos(15*t)))
            }
            stopped.checkLimits()
            let rest = stopped.frames[(fps*2)...]
            let movement = Travel(rest)
            stopped.check(movement.flips<=1 && movement.turn<Double.pi && movement.path<12,
                          "restless after stopping \(movement)")
            stopped.check(!rest.suffix(2*fps).contains { $0.moment.pose.isGait },
                          "still walking after a noisy stop")
        }
    }

    static func slowMovement(_ fps: Int) {
        for speed in [6.0,12,18,48] {
            // Mouse reports are whole points. Add ±1 pt of transverse noise.
            let r = run("slow \(speed)",fps,6) { t in
                CGPoint(x:round(speed*t+0.3*sin(19*t)),y:round(0.8*sin(24*t)))
            }
            r.checkLimits()
            let steady = r.frames[(fps*2)...]
            let d = Travel(steady)
            let net = steady.last!.center.x-steady.first!.center.x
            let gait = steady.filter { $0.moment.pose == .creep || $0.moment.pose == .walk }
            r.check(abs(net-4*speed)<10 && d.path<4*speed*1.35+5,"net displacement \(net), \(d)")
            r.check(d.height<3 && d.turn<0.9 && d.flips==0 && d.changes<=4,"unstable direction or gait \(d)")
            r.check(gait.count*10>=steady.count*9 && d.cycles>1,"lost footsteps \(gait.count), \(d)")
        }
    }

    static func pursuit(_ fps: Int) {
        for size in [48.0,78,128] {
            let limit = Motion.maxSpeed(for:size)
            let duration = 2.0 + 900/limit
            // Diagonals expose independent per-axis clamps that let an
            // oblique chase exceed the advertised limit by a factor of √2.
            for direction in [CGPoint(x:1,y:0), CGPoint(x:-0.6,y:0.8)] {
                let r = run("900 pt flick \(direction)",fps,duration,size:size) { t in
                    let distance = 900*min(1,max(0,(t-0.2)*4))
                    return CGPoint(x:distance*direction.x,y:distance*direction.y)
                }
                r.checkLimits()
                let start = r.frames[0].center
                let onset = r.frames.first { hypot($0.center.x-start.x,$0.center.y-start.y)>0.05 }
                r.check((0.24...0.38).contains(onset?.time ?? -1),
                        "expected a short reaction delay after t=0.2, moved at \(String(describing:onset?.time))")
                let release = r.frames.first { $0.time>=0.45 }!
                r.check(release.gap>450 && r.speed>0.75*limit,
                        "expected a visible lead followed by a run, gap \(release.gap) speed \(r.speed)")
                let far = r.frames.filter { $0.time>0.48 && $0.gap>size*1.8 }
                r.check(!far.isEmpty && far.allSatisfy { $0.moment.pose.isGait },
                        "stopped running before catching up")
                let end = r.frames.last!
                r.check(end.gap<size*0.70 && !end.moment.pose.isGait,
                        "failed to settle, gap \(end.gap) pose \(end.moment.pose)")
            }
        }
        let zig = run("600 pt reversals",fps,0.8) { t in
            let z = (t*5).truncatingRemainder(dividingBy:2)
            return CGPoint(x:600*(1-abs(z-1)),y:50*t)
        }
        zig.checkLimits()
        let first = zig.frames[fps/5]
        zig.check(first.gap>400 && zig.frames[fps/5+1].center.x>first.center.x,
                  "instantaneous about-turn at first reversal")
        let catchUp = run("plant after braking",fps,2.5) { t in
            CGPoint(x:364*min(1,max(0,(t-0.2)/0.18)),y:0)
        }
        catchUp.checkLimits()
        if let brake = catchUp.frames.firstIndex(where:{ $0.moment.pose == .brake }) {
            let tail = catchUp.frames[brake...]
            catchUp.check(tail.contains { $0.moment.pose == .idle } &&
                          !tail.contains { $0.moment.pose.isGait },
                          "took a stray step after braking")
        } else {
            catchUp.check(false,"fast chase never braked")
        }
        let jump = run("single frame jump",fps,3) { t in
            CGPoint(x:t<0.2 ? 0:900,y:0)
        }
        jump.checkLimits()
        jump.check(jump.frames.last!.gap<55,"did not catch the stationary cursor")
    }

    static func interactions(_ fps: Int) {
        let drag = run("drag",fps,3,buttons:{ t in t<1.1 ? 1:0 }) { t in
            CGPoint(x:min(1,t*3)*1000,y:min(1,t*3)*280)
        }
        drag.checkLimits()
        // Contact with an object in the play window uses an explicit target.
        // Swapping that target must still obey the same physical constraints.
        let play = run("play window target",fps,3,size:262,centerTarget:{ t in
            CGPoint(x:t<0.2 ? -250:250,y:10)
        }) { _ in .zero }
        play.checkLimits()
        play.check(abs(play.frames.last!.center.x-250)<1,"missed object in play window")
        let roll = run("roll",fps,3,events:{ t,cat in
            if t<1 { cat.scroll(delta:15,now:t) }
        }) { t in
            CGPoint(x:t<0.2 ? 0:960,y:0)
        }
        roll.checkLimits()
        let orbit = run("orbit lock and release",fps,8) { t in
            let a = t*2*Double.pi
            return t<3 ? CGPoint(x:135*cos(a),y:135*sin(a)) : CGPoint(x:900,y:0)
        }
        orbit.checkLimits()
        orbit.check(orbit.frames.contains { $0.moment.circling } &&
                    orbit.frames.contains { $0.moment.pose == .dizzy } &&
                    orbit.frames.last!.gap<55,"orbit never locked or failed to catch up")
        let wake = run("wake and chase",fps,8,napAfter:4.3) { t in
            CGPoint(x:t<4.6 ? 0:960,y:0)
        }
        wake.checkLimits()
        wake.check(wake.frames.contains { $0.moment.pose == .wake } && wake.frames.last!.gap<55,
                   "lost target after waking")
        let recover = run("recovery",fps,7,events:{ t,cat in
            if t==0 { cat.trigger(.dizzy,now:t,duration:3.6) }
        }) { t in
            CGPoint(x:t<0.2 ? 0:1000,y:0)
        }
        recover.checkLimits()
        recover.check(recover.frames.last!.gap<55,"lost target after getting up")
        let edge = run("screen edges",fps,5,screen:CGRect(x:0,y:0,width:1440,height:900)) { t in
            CGPoint(x:t<2.2 ? 0:1440,y:t<2.2 ? 900:0)
        }
        // Reaching the display edge can constrain the outward velocity.
        edge.checkLimits(accelerating:false)
    }

    /// Several display-link callbacks may be coalesced, repeated or delivered
    /// late. Even when the elapsed time is zero, there is no free displacement.
    static func unevenSampling() {
        var cat = Motion()
        let screen = CGRect(x:-2000,y:-2000,width:4000,height:4000)
        let intervals = [0.0,1.0/120,1.0/45,1.0/60,1.0/30,0.08,0.012,0.37]
        let cap = Motion.maxSpeed(for:78)
        var t = 0.0
        var p = cat.update(now:0,mouse:.zero,screen:screen,size:78,buttons:0).center
        for i in 0..<200 {
            let dt = intervals[i%intervals.count]
            t += dt
            let cursor = CGPoint(x:900*sin(Double(i)*0.31),y:600*cos(Double(i)*0.42))
            let q = cat.update(now:t,mouse:cursor,screen:screen,size:78,buttons:0).center
            let distance = hypot(p.x-q.x,p.y-q.y)
            if !distance.isFinite || distance>dt*cap+1e-5 {
                print("Pursuit failed at sample \(i), moved \(distance) pt in \(dt) s")
                exit(1)
            }
            p = q
        }
    }

    static func main() {
        for fps in [30,60,120] {
            tinyInputs(fps)
            slowMovement(fps)
            pursuit(fps)
            interactions(fps)
            print("Passed measured pursuit limits, tiny adjustments, slow walking, reversals and recovery at \(fps) Hz")
        }
        unevenSampling()
        print("Passed irregular and repeated sample timestamps")
    }
}
