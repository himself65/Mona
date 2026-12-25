import Foundation

/// Replays the desktop calls directly. Each Mac uses a different clock,
/// physical geometry and visible area. No display or network is opened.
@main struct ScreenCrossingTests {
    static func check(_ ok: Bool, _ message: @autoclosure () -> String, line: Int = #line) {
        if !ok {
            print("ScreenCrossingTests failed at \(line): \(message())")
            exit(1)
        }
    }
    static func gap(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(a.x-b.x,a.y-b.y) }

    enum Direction: CaseIterable {
        case left, right, up, down
        var opposite: Direction {
            switch self {
            case .left: return .right
            case .right: return .left
            case .up: return .down
            case .down: return .up
            }
        }
        func point(on r: CGRect, inset: Double) -> CGPoint {
            switch self {
            case .left: return CGPoint(x:r.minX+inset,y:r.midY)
            case .right: return CGPoint(x:r.maxX-inset,y:r.midY)
            case .up: return CGPoint(x:r.midX,y:r.maxY-inset)
            case .down: return CGPoint(x:r.midX,y:r.minY+inset)
            }
        }
        /// Positive outside the physical panel, not just behind a dock.
        func outside(_ p: CGPoint, _ r: CGRect) -> Double {
            switch self {
            case .left: return r.minX-p.x
            case .right: return p.x-r.maxX
            case .up: return p.y-r.maxY
            case .down: return r.minY-p.y
            }
        }
    }

    struct Display {
        let screen: CGRect
        var visible: CGRect {
            // Left-side dock and top menu bar, with a bottom safe margin.
            CGRect(x:screen.minX+52,y:screen.minY+33,width:screen.width-52,height:screen.height-62)
        }
        func neighbor(_ direction: Direction) -> Display {
            let anchor = direction.point(on:screen,inset:0)
            let other = CGRect(x:0,y:0,width:1680,height:1040)
            let edge = direction.opposite.point(on:other,inset:0)
            return Display(screen:other.offsetBy(dx:anchor.x-edge.x,dy:anchor.y-edge.y))
        }
    }

    static let mainDisplay = Display(screen:CGRect(x:-260,y:-120,width:1312,height:882))
    static let tired = Motion.Carry(stamina:0.36,attention:0.76,phase:0.41,exhausted:true,
                                    mood:MoodCarry(affection:0.77,curiosity:0.23,comfort:0.56))
    static let fresh = Motion.Carry(stamina:0.91,attention:0.76,phase:0.41,exhausted:false,
                                    mood:MoodCarry(affection:0.86,curiosity:0.79,comfort:0.93))

    struct Trip {
        let source, target: Display
        let direction: Direction
        let size, dt: Double
        var leaves: [EdgeFrame] = []
        var arrives: [EdgeFrame] = []
        var landed = false
        var label: String { "\(direction) \(Int((1/dt).rounded()))Hz \(size)pt" }

        mutating func show(_ frame: EdgeFrame, cat: inout Motion, mouse: CGPoint, now: Double) {
            let old = cat.carry
            let leap = frame.moment.edgeLeap
            check(frame.carry.mood != nil && frame.carry.mood == old.mood,
                  "\(label) mood was lost or rewound during flight")
            let display = leap < 0 ? source : target
            check(frame.screen == display.screen && frame.visible == display.visible,
                  "\(label) wrong clipping display \(frame.screen), phase \(leap)")
            check(frame.center.x.isFinite && frame.center.y.isFinite && frame.moment.edgeHeight.isFinite,
                  "\(label) nonfinite position")
            let view = EdgeViewport(frame:frame,size:size)
            let projected = CGPoint(x:view.panel.minX+view.artwork.midX,y:view.panel.maxY-view.artwork.midY)
            check(display.screen.insetBy(dx:-1e-6,dy:-1e-6).contains(view.panel) &&
                  gap(projected,frame.center)<1e-6,"\(label) panel straddled a screen or artwork was clamped")
            if leap < 0 {
                check(arrives.isEmpty,"\(label) exited again during arrival")
                let distance = gap(cat.snapshot.position,frame.center)
                let limit = Motion.maxSpeed(for:size)*(old.exhausted ? 0.25:1)
                check(distance <= limit*dt+0.01,"\(label) exit snapped \(distance)pt")
                leaves.append(frame)
            } else {
                check((0...1).contains(leap) && leap >= (arrives.last?.moment.edgeLeap ?? 0),
                      "\(label) discontinuous jump clock")
                arrives.append(frame)
            }
            cat.cross(frame,now:now,mouse:mouse,screen:frame.visible,size:size)
            check(cat.snapshot.position == frame.center && cat.displayMoment.edgeLeap == leap,
                  "\(label) display and motion diverged")
            check(cat.carry.stamina == old.stamina && cat.carry.exhausted == old.exhausted,
                  "\(label) changed fatigue in transit")
            check(cat.carry.mood?.valid == true && cat.carry.mood != MoodCarry(),
                  "\(label) lost mood at frame adoption")
        }

        mutating func land(_ cat: Motion) {
            guard !landed, let last = arrives.last else { return }
            let room = target.visible.insetBy(dx:size/2-0.001,dy:size/2-0.001)
            let step = gap(last.center,cat.snapshot.position)
            check(room.contains(cat.snapshot.position) && cat.displayMoment.edgeLeap < 0,
                  "\(label) did not return to ordinary pursuit")
            check(step <= Motion.maxSpeed(for:size)*dt+0.01,
                  "\(label) jumped \(step) pt at landing from \(last.center) to \(cat.snapshot.position)")
            check(cat.carry.mood?.valid == true && cat.carry.mood != MoodCarry(),
                  "\(label) reset mood on landing")
            landed = true
        }

        func verify() {
            guard let first = arrives.first, let last = arrives.last, let exit = leaves.last else {
                check(false,"\(label) missing exit or entry (\(leaves.count), \(arrives.count))")
                return
            }
            check(landed && leaves.count > 2 && arrives.count > 4,"\(label) incomplete crossing")
            check(direction.outside(exit.center,source.screen) > 0,
                  "\(label) never left source \(exit.center)")
            check(direction.opposite.outside(first.center,target.screen) > 0,
                  "\(label) not entering from outside \(first.center)")
            let viewport = EdgeViewport(frame:first,size:size)
            check(!CGRect(origin:.zero,size:viewport.panel.size).intersects(viewport.artwork),
                  "\(label) first incoming frame was already visible")
            check(leaves.contains { $0.moment.pose.isGait },"\(label) left without running")
            let altitude = arrives.map { $0.moment.edgeHeight }
            let peak = altitude.max()!
            check(peak > 0.05 && peak > altitude.first!+0.03 && peak > altitude.last!+0.03,
                  "\(label) incomplete arc: \(altitude.first!), \(peak), \(altitude.last!)")
            check(first.moment.edgeLeap < 0.15 && last.moment.edgeLeap > 0.88,
                  "\(label) partial leap")
            check(altitude.allSatisfy { $0 >= -1e-6 },"\(label) below ground")
            for f in arrives {
                let groundY = f.center.y-size*f.moment.edgeHeight
                if direction == .left || direction == .right {
                    check(abs(groundY-last.center.y)<1e-5,"\(label) arc was not applied to body position")
                }
            }
        }
    }

    static func local(_ direction: Direction, fps: Int, size: Double, carry: Motion.Carry) {
        var screens = LocalCrossing(), cat = Motion()
        cat.adopt(carry)
        var source = mainDisplay, target = source.neighbor(direction)
        var way = direction
        let dt = 1/Double(fps)
        var time = 0.0
        for _ in 0..<4 {
            var trip = Trip(source:source,target:target,direction:way,size:size,dt:dt)
            for i in 0..<fps*6 {
                let approach = i < fps/2
                let display = approach ? source : target
                let mouse = approach ? way.point(on:display.screen,inset:3) :
                    way.opposite.point(on:display.screen,inset:130)
                let frame = screens.step(now:time,mouse:mouse,screen:display.screen,visible:display.visible,
                                         size:size,position:cat.snapshot.position,
                                         moment:cat.displayMoment,carry:cat.carry)
                if let frame {
                    check(!approach,"\(trip.label) movement before pointer crossing")
                    trip.show(frame,cat:&cat,mouse:mouse,now:time)
                } else {
                    _ = cat.update(now:time,mouse:mouse,screen:display.visible,size:size,buttons:0,napAfter:0)
                    trip.land(cat)
                }
                time += dt
                if trip.landed { break }
            }
            trip.verify()
            swap(&source,&target)
            way = way.opposite
        }
    }

    struct Mac {
        let display: Display
        var route = RelayRoute()
        var cat = Motion()

        mutating func frame(_ time: Double, mouse: CGPoint, trip: inout Trip) -> RelayRoute.Output {
            let output = route.step(now:time,mouse:mouse,screen:display.screen,size:trip.size,
                                    position:cat.snapshot.position,resting:false,carry:cat.carry,
                                    moment:cat.displayMoment,visible:display.visible)
            if let value = output.arrival { cat.adopt(value) }
            if let f = output.frame {
                trip.show(f,cat:&cat,mouse:mouse,now:time)
            } else if output.visible {
                _ = cat.update(now:time,mouse:mouse,screen:display.visible,size:trip.size,buttons:0,napAfter:0)
                trip.land(cat)
            }
            return output
        }
    }

    static func remote(_ way: Direction, fps: Int, size: Double, carry: Motion.Carry) {
        var a = Mac(display:mainDisplay)
        var b = Mac(display:Display(screen:CGRect(x:-1870,y:-1100,width:1280,height:800)))
        a.route.connect(host:true)
        b.route.connect(host:false)
        a.cat.adopt(carry)
        let dt = 1/Double(fps)
        var trip = Trip(source:a.display,target:b.display,direction:way,size:size,dt:dt)
        var transfer: Motion.Carry?
        var accepted = 0
        for i in 0..<fps*6 {
            let t = Double(i)*dt
            let from = way.point(on:a.display.screen,inset:2)
            let to = way.opposite.point(on:b.display.screen,inset:i < fps/4 ? 2 : 102)
            let x = a.frame(t,mouse:from,trip:&trip)
            let y = b.frame(913+t,mouse:to,trip:&trip)
            check(!(x.visible && y.visible),"\(trip.label) duplicate render")
            if let packet = x.send {
                check(transfer == nil && !x.visible,"\(trip.label) repeated pass")
                transfer = a.cat.carry
                b.route.receive(packet,now:913+t)
            }
            if let packet = y.send { a.route.receive(packet,now:t) }
            if let value = y.arrival {
                check(value.stamina == transfer?.stamina && value.exhausted == transfer?.exhausted,
                      "\(trip.label) energy lost at handoff")
                check(value.mood != nil && value.mood == transfer?.mood,
                      "\(trip.label) mood changed between machines")
                accepted += 1
            }
            if trip.landed { break }
        }
        trip.verify()
        check(accepted == 1 && !a.route.here && b.route.here,"\(trip.label) invalid ownership")
    }

    /// Reverse behind a side dock, after the bezel clips the body, and on a
    /// diagonal where she reaches the dock before approaching the top edge.
    static func reverse(paired: Bool, inset: Double, corner: Bool = false) {
        let size = 78.0, hz = 60.0
        let home = mainDisplay, other = mainDisplay.neighbor(corner ? .up:.left)
        var local = LocalCrossing(), a = RelayRoute(), b = RelayRoute(), cat = Motion()
        a.connect(host:true)
        b.connect(host:false)
        var canceled = false, jumping = false
        for i in 0..<200 {
            let now = Double(i)/hz
            let previous = cat.snapshot.position
            if !canceled && i>20 && previous.x-home.screen.minX < inset {
                if corner {
                    check(previous.y+size/2 < home.visible.maxY && previous.x-size/2 < home.visible.minX,
                          "corner reversal did not isolate the side dock")
                }
                canceled = true
            }
            let go = !canceled && i>20
            let display = go && !paired ? other : home
            let p: CGPoint
            if corner {
                p = CGPoint(x:home.screen.minX+(canceled ? 140:3),y:home.screen.maxY+(go && !paired ? 105:-171))
            } else {
                p = Direction.left.point(on:home.screen,inset:canceled ? 140 : go && !paired ? -105 : 3)
            }
            let f: EdgeFrame?
            if paired {
                let guest = (corner ? Direction.down:.right).point(on:other.screen,inset:i>20 ? 105 : 3)
                let request = b.step(now:now,mouse:guest,screen:other.screen,size:size,
                                     position:.zero,resting:false,carry:cat.carry)
                if let data = request.send { a.receive(data,now:now) }
                let result = a.step(now:now,mouse:p,screen:home.screen,size:size,
                                    position:previous,resting:false,carry:cat.carry,
                                    moment:cat.displayMoment,visible:home.visible)
                check(result.send == nil && a.here,"passed ownership after reversal")
                f = result.frame
            } else {
                f = local.step(now:now,mouse:p,screen:display.screen,visible:display.visible,
                               size:size,position:previous,moment:cat.displayMoment,carry:cat.carry)
            }
            if let f {
                check(f.carry.mood == cat.carry.mood,"mood lost on reversal, paired=\(paired)")
                if canceled && !jumping {
                    check(f.screen == home.screen && f.moment.edgeLeap >= 0 && gap(f.center,previous)<1e-6,
                          "reversal restarted from another position")
                    jumping = true
                }
                cat.cross(f,now:now,mouse:p,screen:f.visible,size:size)
            } else {
                _ = cat.update(now:now,mouse:p,screen:display.visible,size:size,buttons:0,napAfter:0)
                if canceled {
                    check(gap(previous,cat.snapshot.position) <= Motion.maxSpeed(for:size)/hz+0.01,
                          "snap behind dock on reversal, paired=\(paired)")
                    check(jumping && home.visible.contains(cat.snapshot.position),"no reentry")
                    return
                }
            }
        }
        check(false,"incomplete reversal, paired=\(paired), inset=\(inset)")
    }

    static func main() {
        for hz in [30,60,120] {
            for size in [48.0,78,144] {
                for direction in Direction.allCases {
                    for carry in [fresh,tired] {
                        local(direction,fps:hz,size:size,carry:carry)
                        remote(direction,fps:hz,size:size,carry:carry)
                    }
                }
            }
        }
        for paired in [false,true] {
            reverse(paired:paired,inset:51)
            reverse(paired:paired,inset:12)
            reverse(paired:paired,inset:76,corner:true)
        }
        print("PASS 288 local and 72 paired crossings, six reversals, four edges, landing, mood and stamina at 30/60/120 Hz")
    }
}
