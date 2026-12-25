import CoreGraphics
import Foundation

/// Replay in AppKit points without a GUI, system input or wall-clock delays.
@main struct MotionTests {
    typealias State = Motion.State
    static func expect(_ ok: Bool, _ info: @autoclosure () -> String = "", line: Int = #line) {
        if !ok {
            print("MotionTests failed at line \(line): \(info())")
            exit(1)
        }
    }

    struct Trace {
        var cat = Motion()
        var screen = CGRect(x:-50000,y:-50000,width:100000,height:100000)
        var size = 78.0
        var nap = 4.3
        var status: Motion.Snapshot { cat.snapshot }
        @discardableResult
        mutating func step(_ t: Double,_ x: Double = 0,_ y: Double = 0,buttons: Int = 0) -> Moment {
            let frame = cat.update(now:t,mouse:CGPoint(x:x,y:y),screen:screen,size:size,
                                   buttons:buttons,napAfter:nap)
            let s=status, m=frame.moment
            let b=screen.insetBy(dx:min(screen.width,size)/2,dy:min(screen.height,size)/2)
            expect(frame.center.x>=b.minX && frame.center.x<=b.maxX && frame.center.y>=b.minY && frame.center.y<=b.maxY)
            expect(s.position==frame.center && s.velocity.x.isFinite && s.velocity.y.isFinite)
            expect(s.yaw==m.yaw && abs(m.yaw)<=Double.pi && s.pose==m.pose)
            expect(m.time>=0 && m.time.isFinite && m.previousTime>=0 && m.previousTime.isFinite)
            expect(abs(m.bank)<=1 && m.strideScale>=0.70 && m.strideScale<=1.32)
            expect([s.attention,s.stamina,s.confusion,m.blend,m.lift].allSatisfy { $0>=0 && $0<=1 })
            expect(s.enteredAt<=t && s.cooldown>=0)
            expect(m.circling == (s.state == .circling))
            expect(s.turnPhase == m.turnPhase && m.turnPhase>=0 && m.turnPhase<1)
            expect(s.stepPhase>=0 && s.stepPhase<1 && abs(s.spin)<=17.001)
            expect(m.lift == s.lift && m.bank == s.bank && m.strideScale == s.strideScale)
            expect(s.gait == (m.pose.isGait ? m.pose : nil))
            return m
        }
    }

    static func circles() {
        var count=0
        for fps in [24,30,45,60,120] {
            for radius in [18.0,42,78,140,280] {
                for duration in [0.42,0.85,1.25,2.1,3.6] {
                    for direction in [-1.0,1.0] {
                        var trace=Trace()
                        trace.size=128
                        let mid=CGPoint(x:-823,y:457)
                        var locked=false, confused=false, dizzy=false
                        let info="fps \(fps), radius \(radius), period \(duration), sign \(direction)"
                        for i in 0...Int(2.5*duration*Double(fps)) {
                            let t=Double(i)/Double(fps), angle=direction*t*2*Double.pi/duration
                            let prev=trace.status
                            let m=trace.step(t,mid.x+radius*cos(angle),mid.y+radius*sin(angle))
                            let s=trace.status
                            if s.state == .circling {
                                expect(s.locked && !dizzy, info)
                                let turn=s.yaw-prev.yaw
                                let step=abs(atan2(sin(turn),cos(turn)))/(.pi/2)
                                let expected=(prev.turnPhase+step).truncatingRemainder(dividingBy:1)
                                expect(abs(m.turnPhase-expected)<1e-8,info)
                                locked = true
                                confused = confused || m.confusion>0.26
                                // Large or very fast circles leave the cat behind. It
                                // pivots within reach, with no jump to the fitted centre.
                                expect(hypot(s.velocity.x,s.velocity.y) <= Motion.maxSpeed(for:trace.size)+1e-6,info)
                                if t-s.enteredAt > 0.75 {
                                    expect(hypot(s.velocity.x,s.velocity.y)<8,info)
                                }
                            }
                            if s.state == .dizzy {
                                expect(s.locked && m.spinSign == direction, info)
                                dizzy=true
                            }
                        }
                        expect(locked && confused && dizzy, info + " \(trace.status)")
                        count += 1
                    }
                }
            }
        }
        // Imperfect ellipses and hand tremor must count too.
        var trace = Trace()
        for j in 0...180 {
            let a=Double(j)/60*2*Double.pi
            trace.step(Double(j)/60,104*cos(a)+2*cos(17*a),77*sin(a)+1.4*cos(11*a))
        }
        expect(trace.status.state == .dizzy, "ellipse \(trace.status)")
        let time=trace.status.enteredAt, center=trace.status.position
        // Cursor changes, clicks and volume events cannot interrupt a fall.
        for j in 181...Int((time+3.59)*60) {
            let t=Double(j)/60
            if j==192 { trace.cat.trigger(.meow,now:t,duration:1.1) }
            if j==203 { trace.cat.scroll(delta:11,now:t) }
            let m=trace.step(t,550,310,buttons:j%16==0 ? 1 : 0)
            expect(m.pose == .dizzy && trace.status.state == .dizzy && trace.status.enteredAt == time)
            expect(hypot(trace.status.position.x-center.x,trace.status.position.y-center.y)<2)
            expect(m.spinSign == 1)
        }
        trace.step(time+3.61,550,310)
        expect(trace.status.state == .recovering && !trace.status.locked && trace.status.cooldown>1)
        let first=trace.status.position
        for j in 1...15 { trace.step(time+3.61+Double(j)/60,550,310) }
        expect(trace.status.position.x > first.x+10 && trace.status.position.x < first.x+130)
        for j in 16...39 { trace.step(time+3.61+Double(j)/60,550,310) }
        expect(trace.status.state == .locomotion && trace.status.position.x<500)
        for j in 40...133 { trace.step(time+3.61+Double(j)/60,550,310) }
        expect(!trace.status.locked && abs(trace.status.position.x-550)<65)
        // Continued spinning is one gesture. It must stop before another fall.
        trace=Trace()
        var falls=0
        for j in 0...1140 {
            let t=Double(j)/60, a=t*2*Double.pi
            let state=trace.status.state
            if t>13 && t<14 {trace.step(t,90,0)}
            else {trace.step(t,90*cos(a),90*sin(a))}
            if state != .dizzy && trace.status.state == .dizzy {falls+=1}
            if t>2 && t<14 {expect(falls==1,"repeated fall at \(t)")}
        }
        expect(falls==2,"rearm count \(falls)")
        // A short lead-in across the centre must not look like an entire
        // first revolution or prevent a subsequent real circle.
        for hold in [0,6,16,42] {
            trace=Trace()
            trace.step(0)
            trace.cat.trigger(.loading,now:0,duration:0.19)
            for i in 1...12 { trace.step(Double(i)/60) }
            for i in 13...15 { trace.step(Double(i)/60,1,-16) }
            for i in 16...23 { trace.step(Double(i)/60) }
            for i in 0..<hold { trace.step(Double(i+24)/60,90) }
            for i in 0...140 {
                let a=Double(i)/60*2*Double.pi
                trace.step(Double(i+24+hold)/60,90*cos(a),-90*sin(a))
                if i<30 { expect(!trace.status.locked,"short entry arc \(hold) \(i)") }
            }
            expect(trace.status.state == .dizzy)
        }
        for dir in 0..<8 {
            trace=Trace()
            let a=Double(dir)*Double.pi/4
            for i in 0...720 {
                let t=Double(i)/60
                trace.step(t,t*910*cos(a)+sin(19*t),t*910*sin(a)+2*sin(31*t))
                expect(!trace.status.locked, "line \(dir), \(t)")
            }
        }
        print("Passed \(count) circle combinations, noisy ellipses, straight paths, locked fall and rearming")
    }

    static func rest() {
        var p=Trace()
        p.step(0)
        expect(p.step(0.98).pose == .idle)
        expect(p.step(1.01).pose == .sit)
        expect(p.step(2.19).pose == .sit)
        let lie=p.step(2.20)
        expect(lie.pose == .lie && abs(lie.time-0.63)<0.001)
        expect(p.step(4.29).pose == .lie)
        expect(p.step(4.31).pose == .sleep && p.status.state == .sleeping)
        for i in 1...120 {
            expect(p.step(4.31+Double(i)/60,i.isMultiple(of:2) ? -2:3).pose == .sleep)
        }
        expect(p.step(6.35,7).pose == .wake)
        expect(p.step(7.35,7).pose == .wake)
        expect(p.step(9.17,7).pose == .idle)
        expect(p.step(14,7).pose == .sleep)
        expect(p.step(14.02,68).pose == .wake && p.status.state == .waking)
        expect(p.step(14.25,104).pose == .wake)
        expect(p.step(14.29,112).pose.isGait)
        p=Trace()
        p.nap=15
        p.step(0)
        expect(p.step(2.8).pose == .groom)
        expect(p.step(5.3).pose == .groom)
        expect(p.step(6.1).pose == .groom)
        expect(p.step(6.2,buttons:1).pose == .left)
        expect(p.step(6.3,35,buttons:1).pose == .yarn)
        p=Trace()
        p.nap=15
        p.step(0)
        // A late frame leaves no room for a full wash before the nap.
        expect(p.step(7.2).pose == .sit)
        expect(p.step(14.6).pose == .lie)
        expect(p.step(15).pose == .sleep)
        p=Trace()
        p.nap=0
        p.step(0)
        for i in 1...90 { expect(p.step(Double(i)).pose != .sleep) }
        print("Passed scheduled rest, grooming, jitter, no-nap, quick wake and slow wake")
    }

    static func grooming() {
        let clip = Pose.groom.clip
        expect(clip.frames == 192 && clip.seconds == 9.6 && !clip.loop)
        for fps in [15,30,60,120] {
            var p = Trace()
            p.nap = 15
            var frames = Set<Int>()
            for i in 0...fps*15 {
                let t = Double(i)/Double(fps)
                let x = t > 3 ? (i.isMultiple(of:2) ? 2.0 : -2.0) : 0
                let m = p.step(t,x)
                if t < 2.8 { expect(m.pose != .groom) }
                else if t < 12.4 {
                    expect(m.pose == .groom && p.status.state == .resting, "wash cut short at \(t)")
                    expect(abs(m.time-(t-2.8)) < 1e-8)
                    if m.time > 0.55 { expect(abs(m.yaw+Pose.groomYaw) < 0.003) }
                    frames.insert(Int(m.time*Double(clip.frames)/clip.seconds))
                } else if t < 12.9 { expect(m.pose == .sit) }
                else if t < 15 { expect(m.pose == .lie) }
                else { expect(m.pose == .sleep) }
            }
            if fps >= 30 { expect(frames.count == clip.frames, "missed grooming frames at \(fps) Hz") }
        }

        var p = Trace()
        p.nap = 0
        p.step(0)
        p.step(3)
        expect(p.step(9.5).pose == .groom)
        expect(p.step(9.51,25).pose != .groom)
        for i in 1...534 {
            expect(p.step(9.51+Double(i)/10,25).pose != .groom, "resumed after interruption")
        }
        let repeatWash = p.step(63.1,25)
        expect(repeatWash.pose == .groom && repeatWash.time == 0, "\(p.status)")

        // The pointer and the Play preview can aim the face away from the paws.
        // Both yield to the grooming head motion, even when the pointer drifts.
        var stage = Motion()
        let perch = CGPoint(x:55,y:40)
        for i in 0..<720 {
            let t = Double(i)/60
            let pointer = CGPoint(x:sin(6*t),y:0)
            let m = stage.update(now:t,mouse:pointer,screen:p.screen,size:p.size,buttons:0,napAfter:30,
                                 facingTarget:-0.78,companionTarget:perch).moment
            if i == 120 { expect(m.gaze != .zero) }
            if t >= 3.4 {
                expect(m.pose == .groom && m.gaze == .zero && abs(m.yaw+Pose.groomYaw) < 0.003)
                expect(stage.snapshot.position == perch)
            }
        }

        // Motion and clicks leading up to a menu selection belong to that
        // selection. The next genuine click must still interrupt the wash.
        for gap in [0.016, 0.6] {
            var menu = Trace()
            menu.step(0)
            let selected = CGPoint(x:0,y:-86)
            menu.cat.click(at:selected,now:gap-0.004)
            menu.cat.trigger(.groom,now:gap,duration:clip.seconds,pointer:selected)
            expect(menu.step(gap+0.001,0,-86).pose == .groom)
            expect(menu.step(gap+0.020,0,-86).pose == .groom)
            menu.cat.click(at:selected,now:gap+0.10)
            expect(menu.step(gap+0.11,0,-86).pose == .left)
        }

        // Explicit grooming can finish even with the fixed 4.3 s nap delay.
        var demo = Trace()
        demo.step(0)
        demo.cat.trigger(.groom,now:1,duration:clip.seconds)
        for i in 0..<576 {
            let t = Double(i)/60
            let m = demo.step(1+t)
            expect(m.pose == .groom && abs(m.time-t) < 1e-8 && demo.status.state == .interaction)
        }
        expect(demo.step(10.6).pose == .sit)
        demo.cat.trigger(.groom,now:11,duration:clip.seconds)
        expect(demo.step(11).pose == .groom)
        var drag = demo, scroll = demo, home = demo
        for i in 1...7 { drag.step(11+Double(i)/60,Double(i)) }
        expect(drag.status.pose != .groom, "slow movement ignored")
        scroll.cat.scroll(delta:62,now:11.1)
        let watching = scroll.step(11.11)
        expect(watching.pose == .sit && scroll.status.state == .interaction && watching.scroll.y > 0,
               "scroll should interrupt the wash without standing up")
        home.cat.rest()
        let f = home.cat.update(now:11.1,mouse:.zero,screen:home.screen,size:home.size,buttons:0,
                                bed:CGPoint(x:400,y:350))
        expect(f.moment.pose != .groom && home.status.den == .returning)
        var hidden = Motion()
        for i in 0...120 {
            let t = Double(i)/60
            let sample = hidden.update(now:t, mouse:.zero, screen:p.screen, size:p.size,
                                       buttons:0, allowIdleWash:i==120)
            expect((sample.moment.pose == .groom) == (i==120), "hidden desktop spent its wash")
        }

        // A brief interruption before the first ear stroke should not
        // cost a whole cooldown. A completed wash should.
        var natural = Trace(nap: Motion.automaticNap)
        natural.step(0)
        for i in 1...120 { natural.step(Double(i)/60) }
        expect(natural.status.pose == .groom)
        expect(natural.step(2.02,10).pose != .groom)
        var attempts = 0
        for i in 122...1080 {
            let previous = natural.status.pose
            let current = natural.step(Double(i)/60,10)
            if current.pose == .groom && previous != .groom {
                attempts += 1
                expect(current.time == 0 && Double(i)/60 < 5)
            }
        }
        expect(attempts == 1 && natural.status.pose == .sleep)
        var starts: [Double] = []
        for i in 1081...60*148 {
            // Real travel wakes her after each rest. The first pause is
            // inside the cooldown, the later pauses alternate short washes.
            let t = Double(i)/60
            let x = [19,42,84,126].filter { t >= Double($0) }.count
            let previous = natural.status.pose
            let m = natural.step(t,10+Double(x)*80)
            if m.pose == .groom && previous != .groom { starts.append(m.time) }
        }
        expect(starts == [2.24,5.94,4.01], "Unexpected wash order: \(starts)")
        print("Passed complete grooming, nap timing, steady aim, retry, variation, cooldown and manual replay")
    }


    static func gaits() {
        var combinations = 0
        for fps in [30,45,60,120] {
            let hz=Double(fps)
            for size in [48.0,78,128] {
                let cases: [(Double,Pose)] = [(12,.creep),(48,.walk),(80,.trot),(240,.run),(1150,.sprint)]
                for (base,expected) in cases {
                    let v=base*sqrt(size/78)
                    for dir in 0..<8 {
                        var p=Trace()
                        p.size=size
                        let yaw=Double(dir)*Double.pi/4
                        var cells=Set<Int>()
                        var lift=0.0
                        for j in 0...fps*3 {
                            let t=Double(j)/hz, x=v*t*sin(yaw), y = -v*t*cos(yaw)
                            let m=p.step(t,x,y)
                            if t<1.4 { continue }
                            expect(m.pose==expected,"\(m.pose) vs \(expected), \(fps), \(size), \(dir), \(t)")
                            expect(cos(m.yaw-yaw) > 0.99,"heading \(m.yaw) vs \(yaw)")
                            let lag=(x+0.29*size-p.status.position.x)*sin(yaw)-(y-0.30*size-p.status.position.y)*cos(yaw)
                            let ceiling=Motion.maxSpeed(for:size)
                            expect(hypot(p.status.velocity.x,p.status.velocity.y)<=ceiling+1e-5)
                            if v>ceiling {expect(lag>=(v-ceiling)*t-1e-6)}
                            else {expect(lag>0 && lag<v*0.7, "lag \(lag), \(p.status)")}
                            cells.insert(Int(Double(expected.clip.frames)*m.time/expected.clip.seconds))
                            lift=max(lift,m.lift)
                        }
                        expect(cells.count>=5,"pose \(expected), \(cells.count)")
                        if expected == .sprint {expect(lift>0.34)}
                        combinations+=1
                    }
                }
            }
            var p=Trace()
            // Leave time to inspect the settled heading before any wash.
            p.nap = 15
            for i in 0...fps {
                let t=Double(i)/hz
                p.step(t,-1100*t)
            }
            var sawFront=false, sawPivot=false, sawBrake=false
            var previous = p.status.yaw
            for i in 1...fps*5 {
                let t=Double(i)/hz
                let m=p.step(1+t,min(600,-1100+1700*t))
                let d=m.yaw-previous
                expect(abs(atan2(sin(d),cos(d)))<=17.01/hz, "turn speed")
                previous=m.yaw
                // Reversing the mouse while it's still ahead of Teemo must
                // not reverse the cat. Wait until the target actually passes.
                if t<0.20 {expect(m.pose == .sprint && m.facingLeft)}
                if m.pose == .pivot {sawPivot=true}
                if t<1 && cos(m.yaw)>0.92 {sawFront=true}
                if t>0.80 && t<2.4 {expect(m.pose == .sprint && !m.facingLeft)}
                if m.pose == .brake {
                    sawBrake=true
                    expect(abs(p.status.position.x-600)<60)
                }
                if t>4.65 {expect(m.pose == .sit && abs(m.yaw+0.68)<0.04)}
            }
            expect(sawFront && sawPivot && sawBrake)
            p=Trace()
            p.step(0)
            var x=0.0
            var prior:Moment?
            var blended=Set<Pose>()
            for i in 1...(fps*3) {
                let t=Double(i)/hz
                x += (10+t*310)/hz
                let m=p.step(t,x)
                if let prior, prior.pose.isGait && m.pose.isGait {
                    let delta = m.time/m.pose.clip.seconds - prior.time/prior.pose.clip.seconds
                    let progress = delta < 0 ? 1+delta : delta
                    expect(progress < 5.4/hz,"phase \(progress) at \(t)")
                }
                if m.previous != nil && m.blend<1 {blended.insert(m.pose)}
                prior=m
            }
            expect(blended.contains(.walk) && blended.contains(.run) && blended.contains(.sprint),"\(blended)")
        }
        // Compare slow, equal-distance strides. Advancing the wall clock alone
        // must never move paws a full cycle when the pointer travels a few points.
        var p=Trace()
        var phase=0.0, accum=0.0
        for i in 0...240 {
            let m=p.step(Double(i)/60,Double(i)/10)
            if i>120 {
                let phi=m.time/m.pose.clip.seconds
                if i>121 {accum += phi>=phase ? phi-phase : 1+phi-phase}
                phase=phi
            }
        }
        expect(accum > 0.8 && accum < 1.25, "slow step \(accum)")
        print("Passed \(combinations) speed/size/direction combinations, foot phase, braking, turns and timing")
    }

    static func scrolling() {
        for fps in [30,60,120] {
            let hz = Double(fps)
            for axis in 0...1 {
                for sign: Float in [-1,1] {
                    var peaks = [Float]()
                    for speed in [24.0,1800.0] {
                        var p = Trace()
                        p.step(0)
                        let origin = p.status.position
                        var peak: Float = 0
                        var reaches = 0, reaching = false
                        let delta = Double(sign)*speed/hz
                        for i in 1...Int(ceil(2.75*hz)) {
                            let t = Double(i)/hz
                            if i <= 2*fps {
                                p.cat.scroll(delta:axis == 1 ? delta:0, horizontal:axis == 0 ? delta:0, now:t)
                            }
                            let m = p.step(t)
                            let look = m.scroll[axis]*sign
                            expect(m.pose == .idle && p.status.position == origin, "scroll moved the body at \(t)")
                            expect(abs(m.scroll.x) <= 1 && abs(m.scroll.y) <= 1 && (0...1).contains(m.scroll.z))
                            if t > 0.3 && t <= 2 {
                                expect(p.status.state == .interaction && look > 0, "missing signed scroll at \(fps) Hz")
                            }
                            peak = max(peak,look)
                            let up = m.scroll.z > 0.1
                            if up && !reaching { reaches += 1 }
                            if up { expect(abs(m.scroll.w) > 0, "no paw selected") }
                            reaching = up
                        }
                        expect(reaches == (speed > 1000 ? 1:0), "\(reaches) reaches at \(speed) pt/s, \(fps) Hz")
                        expect(p.status.state == .resting && p.cat.displayMoment.scroll.z == 0)
                        expect(abs(p.cat.displayMoment.scroll[axis]) < 0.01, "scroll failed to settle")
                        peaks.append(peak)
                    }
                    expect(peaks[1] > peaks[0], "a slow scroll and a flick had the same response")
                }
            }

            // A single detent should only draw a glance. A flick can lift a paw.
            for delta in [1.0,100.0] {
                var tap = Trace()
                tap.step(0)
                tap.cat.scroll(delta:delta,now:1/hz)
                var peak: Float = 0
                for i in 1...fps {
                    let m = tap.step(Double(i)/hz)
                    expect(m.pose != .roll && m.scroll.y >= 0)
                    peak = max(peak,m.scroll.z)
                }
                expect((peak > 0.9) == (delta == 100), "unexpected reach for a \(delta) pt impulse")
            }

            var dozing = Trace()
            dozing.step(0)
            expect(dozing.step(5).pose == .sleep)
            dozing.cat.scroll(delta:125,now:5+1/hz)
            for i in 1...fps {
                let m = dozing.step(5+Double(i)/hz)
                expect(m.pose == .sleep && m.scroll.z == 0)
                if i == 2 { expect(m.scroll.y > 0) }
            }
            expect(dozing.cat.displayMoment.scroll == .zero)

            // Preserve both axes and their signs when several events arrive between frames.
            var p = Trace()
            p.step(0)
            p.cat.scroll(delta:120,horizontal:-90,now:0.5/hz)
            p.cat.scroll(delta:-120,horizontal:90,now:0.5/hz)
            for i in 1...fps {
                let m = p.step(Double(i)/hz)
                expect(p.status.state == .resting && m.scroll == .zero,
                       "opposite scroll deltas did not cancel")
            }
            p = Trace(nap:15)
            p.step(0)
            expect(p.step(1.4).pose == .sit)
            for i in 1...fps {
                let t = 1.4+Double(i)/hz
                let d = (i <= fps/2 ? 420.0 : -420.0)/hz
                p.cat.scroll(delta:d,horizontal:-d,now:t)
                let m = p.step(t)
                expect(m.pose == .sit)
                if i == fps/2 { expect(m.scroll.x < 0 && m.scroll.y > 0) }
                if i == fps { expect(m.scroll.x > 0 && m.scroll.y < 0) }
            }
            expect(p.step(2.45,buttons:1).pose == .left, "scroll stole a click")
        }
        print("Passed signed scrolling, single reaches, reversal, cancellation and release at 30/60/120 Hz")
    }

    static func interactions() {
        var p=Trace()
        p.step(0)
        p.cat.trigger(.left,now:0.01,duration:0.01)
        expect(p.step(0.35).pose == .left)
        expect(p.step(0.37).pose == .idle)
        expect(p.step(1,buttons:2).pose == .right)
        let held=p.step(2,buttons:2)
        expect(held.pose == .right && held.time>0.15 && held.time<0.26)
        expect(p.step(2.01).pose == .idle)
        expect(p.step(3,buttons:1).pose == .left)
        expect(p.step(3.03,2,buttons:1).pose == .left)
        expect(p.step(3.05,20,buttons:1).pose == .yarn)
        expect(p.step(3.18,48,buttons:1).pose == .yarn)
        expect(p.step(3.19,48,buttons:3).pose == .both)
        expect(p.step(3.38,48).pose == .both)
        expect(p.step(3.90,48,buttons:4).pose == .both)
        p=Trace()
        p.step(0)
        p.cat.trigger(.left,now:0.01,duration:0.42)
        p.step(0.02,buttons:1)
        p.cat.trigger(.right,now:0.06,duration:0.42)
        p.cat.trigger(.both,now:0.07,duration:0.52)
        expect(p.step(0.08).pose == .left)
        expect(p.step(0.15).pose == .right)
        expect(p.step(0.25).pose == .both)
        expect(p.step(0.85).pose == .idle)

        for fps in [30,60,120] {
            // A pair of short swipes cannot qualify as sustained shaking.
            var q=Trace()
            q.step(0)
            for j in 1...2 {q.step(Double(j)*0.055,j.isMultiple(of:2) ? 0:90)}
            expect(!q.status.locked)
            for hard in [true,false] {
                q=Trace()
                q.step(0)
                let width=hard ? 140.0 : 17
                let step=hard ? max(2,fps/12) : fps/5
                for i in 1...step*4 {
                    let x=width*Double(step-abs(i%(step*2)-step))/Double(step)
                    q.step(Double(i)/Double(fps),x)
                }
                expect(q.status.pose == (hard ? .dizzy : .purr), "shake \(hard) \(fps) \(q.status)")
            }
        }
        p=Trace()
        p.step(0)
        for j in 1...180 {p.step(Double(j)/60,j.isMultiple(of:2) ? -1:1);expect(!p.status.locked)}
        for pose in Pose.allCases {
            var q=Trace()
            q.step(0)
            q.cat.trigger(pose,now:0.8,duration:pose.clip.seconds)
            expect(q.step(0.81).pose==pose, "\(pose) \(q.status)")
            expect(q.step(0.8+pose.clip.seconds*0.9).pose==pose)
        }
        print("Passed click queue, holds, drag, chord, shaking and previews")
    }

    static func manualFall() {
        var q=Trace()
        q.cat.trigger(.dizzy,now:0,duration:0.1)
        q.step(0,500,190)
        let origin=q.status.position
        expect(q.status.state == .dizzy && q.status.locked && origin.x>490)
        // Explicit falls use the same uninterruptible timer as gesture falls.
        for i in 1...215 {
            let t=Double(i)/60
            q.cat.trigger(.left,now:t,duration:0.4)
            q.cat.scroll(delta:10,now:t)
            q.step(t,origin.x+31,origin.y,buttons:i%4)
            expect(q.status.state == .dizzy && q.status.position == origin)
        }
        q.step(3.61,origin.x+31,origin.y)
        expect(q.status.state == .recovering && q.status.position == origin)
        q.step(3.625,origin.x+31,origin.y)
        let d=hypot(q.status.position.x-origin.x,q.status.position.y-origin.y)
        expect(d<2,"nearby recovery jumped \(d)")
        q.step(3.67,origin.x+31,origin.y,buttons:2)
        expect(q.status.state == .interaction && q.status.pose == .right)
        print("Passed manual fall lock, nearby recovery easing and intentional interruption after release")
    }

    static func bounds() {
        var p=Trace()
        p.screen=CGRect(x:0,y:0,width:1200,height:900)
        p.size=100
        let corner=p.step(0,1200,0)
        expect(p.status.position==CGPoint(x:1150,y:50) && !corner.facingLeft)
        expect(corner.yaw==0.68)
        p.step(0.1,1122,200)
        expect(p.step(1,1122,200).yaw.isFinite)
        var reachedLeftSide = false
        for i in 1...30 {
            let x: Double=i.isMultiple(of:2) ? 1120:1122
            p.step(1+Double(i)/60,x,200)
            // Starting in the extreme corner requires travelling to the
            // other side once. Small changes must not switch it back.
            if p.status.position.x<1120 { reachedLeftSide=true }
            if reachedLeftSide {expect(p.status.position.x<x)}
            expect(hypot(p.status.velocity.x,p.status.velocity.y)<=Motion.maxSpeed(for:p.size)+1e-6)
        }
        expect(reachedLeftSide)
        for i in 1...60 {p.step(1.5+Double(i)/60,1080,200)}
        expect(p.step(2.6,1080,200).facingLeft)
        p.screen=CGRect(x:-1900,y:-400,width:1900,height:1200)
        p.step(2.61,-1000,-200)
        expect(p.status.position==CGPoint(x:-971,y:-230))
        for i in 0..<120 {
            p.size=Double(40+i)
            p.step(2.62+Double(i)/60,i.isMultiple(of:2) ? -1900:0,-400)
        }
        p.screen=CGRect(x:0,y:0,width:24,height:40)
        p.step(6,0,1)
        expect(p.status.position==CGPoint(x:12,y:20))
        p.screen=CGRect(x:-2000,y:-2000,width:4000,height:4000)
        expect(p.step(0).pose == .idle)
        p.step(0.14,830,0)
        expect(p.status.position.x<100)
        p.step(0.29,830,0)
        expect(p.status.position.x>40 && p.status.position.x<165)
        p.step(0.46,830,0)
        expect(830-p.status.position.x>550)
        for i in 1...160 { p.step(0.46+Double(i)/60,830,0) }
        expect(abs(p.status.position.x-830)<65)
        p=Trace()
        p.step(0)
        for i in 1...36 {
            let x = i <= 18 ? i : 36-i
            let m=p.step(Double(i)/60,Double(x),Double(i)*9)
            if i>=17 {expect(abs(m.yaw)>2.8)}
        }
        let initialX = p.status.position.x
        p.step(0.62,800,295)
        expect(abs(p.status.position.x-initialX)<14)
        for j in 1...36 { p.step(0.62+Double(j)/60,800,295) }
        expect(p.status.pose == .sprint && p.status.position.x<450)
        print("Passed boundaries, multiscreen handoff, tiny displays, timing reset and jumps")
    }

    static func fatigue() {
        var p = Trace()
        p.step(0)
        var earlyLag=0.0
        for i in 1...480 {
            let t=Double(i)/60
            p.step(t,t*1200)
            if i == 180 {earlyLag=t*1200-p.status.position.x}
        }
        expect(p.status.state == .fatigued && p.status.stamina<0.30 && p.status.pose == .trot)
        expect(9600-p.status.position.x>earlyLag*2)
        var overnight = p
        overnight.step(8*3600,9600)
        expect(overnight.status.stamina==1 && !overnight.status.exhausted)
        var fresh = Trace()
        for i in 0...180 {fresh.step(Double(i)/60,Double(i)*20)}
        fresh.step(8*3600,3600)
        expect(fresh.status.stamina==1 && !fresh.status.exhausted)
        var turns:[Double]=[]
        for tired in [true,false] {
            var q=tired ? p:Trace()
            for i in 0...180 {
                let a=Double(i)/60*2*Double.pi
                q.step(8+Double(i)/60,9510+90*cos(a),90*sin(a))
                if q.status.state == .dizzy { turns.append(Double(i)/60); break }
            }
        }
        expect(turns.count==2 && turns[0]+0.08<turns[1],"fatigue changes threshold \(turns)")
        // Rest starts on arrival. The old target is several screens away.
        for i in 1...300 {p.step(8+Double(i)/60,9600)}
        expect(p.status.state == .fatigued && p.status.position.x < 9600)
        let resting = p.status.position
        for i in 1...420 {p.step(13+Double(i)/60,resting.x-22.62,resting.y+23.4)}
        expect(p.status.stamina>0.9 && p.status.state == .sleeping)
        print("Passed fatigue, reduced pursuit speed, earlier surrender and recovery")
    }
    static func main() {
        gaits()
        interactions()
        scrolling()
        manualFall()
        bounds()
        fatigue()
        circles()
        rest()
        grooming()
    }
}
