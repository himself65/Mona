import Foundation

struct TreatFrame {
    let point: CGPoint?
    let goal: CGPoint?
    let yaw: Double?
    let pose: Pose
    let time: Double?
    let expression: Expression
    let gaze: SIMD3<Float>
    let finishedEating: Bool
}

/// The snack has its own clock, but the run still uses ordinary pursuit.
/// Contact starts on arrival, so a tired cat never eats from across the room.
struct Treat {
    private var food: CGPoint?
    private var stop = CGPoint.zero
    private var approach = CGPoint.zero
    private var side = 1.0
    private var bearing = 0.0
    private(set) var offered = 0.0
    private var turning: Double?
    private var arrived: Double?
    private var swallowed = false

    var active: Bool { food != nil }

    mutating func offer(at point: CGPoint, now: Double, center: CGPoint, size: Double, screen: CGRect) {
        self = Treat()
        guard size.isFinite, size > 0, now.isFinite, point.x.isFinite, point.y.isFinite,
              center.x.isFinite, center.y.isFinite, !screen.isEmpty else { return }
        offered = now
        // At a screen edge, choose the side that lets the paw reach the
        // food without pushing the cat's window outside the display.
        let room = screen.insetBy(dx:min(screen.width,size)/2,dy:min(screen.height,size)/2)
        func fit(_ p: CGPoint) -> CGPoint {
            CGPoint(x:max(room.minX,min(room.maxX,p.x)),y:max(room.minY,min(room.maxY,p.y)))
        }
        side = point.x < center.x ? -1 : 1
        if point.x < room.minX+0.35*size { side = -1 }
        if point.x > room.maxX-0.35*size { side = 1 }
        // Projected near toe at contact, in fractions of the 256-unit rig.
        stop = fit(CGPoint(x:point.x-side*0.35*size,y:point.y+0.33*size))
        let snack = CGPoint(x:stop.x+side*0.35*size,y:stop.y-0.33*size)
        food = snack
        bearing = atan2(snack.x-center.x,center.y-snack.y)
        let dx = stop.x-center.x, dy = stop.y-center.y
        let d = hypot(dx,dy)
        // Run a little wide and turn back over the near shoulder.
        let k = min(size,d*0.82)/max(d,1)
        approach = fit(CGPoint(x:stop.x+k*(0.068*dx-0.096*side*dy),
                               y:stop.y+k*(0.068*dy+0.096*side*dx)))
    }

    mutating func step(now: Double, center: CGPoint, size: Double) -> TreatFrame? {
        guard let food else { return nil }
        let age = now-offered
        guard age >= 0, age < 20, size.isFinite, size > 0 else { self = Treat(); return nil }
        let s = Float(side)
        let yaw = 1.13*side
        var e = Expression()
        func ease(_ x: Double) -> Double {
            let u = min(1,max(0,x))
            return u*u*(3-2*u)
        }
        func frame(_ pose: Pose, _ time: Double?, _ facing: Double?, _ gaze: SIMD3<Float>,
                   goal: CGPoint? = nil, point: CGPoint? = food, reward: Bool = false) -> TreatFrame {
            TreatFrame(point:point,goal:goal,yaw:facing,pose:pose,time:time,
                       expression:e,gaze:gaze,finishedEating:reward)
        }

        // Watch the hand, tip an ear, then track the drop with the eyes.
        if age < 0.65 {
            let drop = Float(ease((age-0.29)/0.32))
            e.detail.x = s*Float(0.56*sin(age*9.6))
            e.body.w = s*Float(0.24*sin(age*5))
            return frame(.sit,age,bearing,.init(0,0.21-0.52*drop,0.095*s))
        }

        if arrived == nil {
            if turning == nil && hypot(approach.x-center.x,approach.y-center.y) < 0.085*size {
                turning = now
            }
            let curve = turning.map { ease((now-$0)/0.32) } ?? 0
            if curve < 1 || hypot(stop.x-center.x,stop.y-center.y) > max(0.3,0.009*size) {
                let goal = CGPoint(x:approach.x+(stop.x-approach.x)*curve,
                                   y:approach.y+(stop.y-approach.y)*curve)
                return frame(.run,nil,nil,.init(0,-0.11-0.12*Float(curve),0),goal:goal)
            }
            arrived = now
        }
        let t = now-(arrived ?? now)
        let near = -s
        if t < 0.42 {
            let lower = Float(ease(t/0.42))
            e.face.z = -0.36*lower
            e.body.w = near*0.38*lower
            return frame(.sniff,0.17*t/0.42,yaw,.init(0,-0.13*lower,0))
        }

        // Tap with the wrist nearest the camera. The morsel follows the
        // retreating toe for one short pull, then stays put under the nose.
        let drag = ease((t-0.78)/0.23)
        let morsel = CGPoint(x:food.x-side*0.108*size*drag,y:food.y+0.041*size*drag)
        if t < 1.01 {
            let phase = 0.04+(t-0.42)*1.24
            e.face.z = -0.68
            e.body.w = near*Float(0.36*cos((t-0.42)*6.1))
            return frame(side > 0 ? .left:.right,phase*Pose.left.clip.seconds,yaw,
                         .init(0,-0.21,0),point:morsel)
        }

        let chew = t-1.01
        if chew < 3.28 {
            // Keep the sniff clip inside its low hold. Short groups of
            // bites, a pause and a final swallow move the chin independently.
            let pause = ease((chew-1.15)/0.17)*(1-ease((chew-1.54)/0.16))
            let beat = chew*18.6 + 0.61*sin(chew*4.2)
            let bite = Float((1-pause)*(0.5-0.5*cos(beat)))
            let phase = 0.491 + 0.031*sin(chew*3.2)
            e.face.x = Float(0.68*pause + 0.88*ease((chew-2.92)/0.31))
            e.face.z = -0.54-0.34*bite+0.12*Float(pause)
            e.body.z = 0.06
            e.body.w = s*Float(0.33*sin(chew*3.2)-0.23*cos(chew*5.4))
            e.detail.x = near*Float(0.51*pause)
            return frame(.sniff,phase*Pose.sniff.clip.seconds,yaw,
                         .init(0,-0.14-0.055*bite,0.042*Float(sin(chew*5.5))),point:morsel)
        }

        let look = chew-3.28
        guard look < 1.24 else { self = Treat(); return nil }
        let first = !swallowed
        swallowed = true
        let rise = ease(look/0.45)
        e.face.x = Float(0.89*(1-ease(look/0.29)))
        e.face.z = Float(0.36*rise)
        e.detail.x = near*Float(0.39*sin(look*7)*rise)
        return frame(.sit,look,yaw-side*0.56*rise,
                     .init(0,Float(0.19*rise),0.12*s),point:nil,reward:first)
    }
}
