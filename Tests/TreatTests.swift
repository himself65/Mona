import Foundation

@main struct TreatTests {
    static let screen = CGRect(x:-1460,y:-750,width:1280,height:900)

    static func replay(hz:Int, side:Double, size:Double) {
        var cat = CGPoint(x:screen.midX,y:screen.midY)
        var treat = Treat()
        let food = CGPoint(x:cat.x+side*2.5*size,y:cat.y-0.3*size)
        treat.offer(at:food,now:0,center:cat,size:size,screen:screen)
        var path = [Pose]()
        var rewards = 0, bites = 0
        var down = false
        var furthest = 0.0
        var arrived: CGPoint?
        var dinner: CGPoint?
        for tick in 0...(10*hz) {
            let now = Double(tick)/Double(hz)
            guard let frame = treat.step(now:now,center:cat,size:size) else {
                precondition(now > 6 && now < 9 && !treat.active)
                break
            }
            if path.last != frame.pose { path.append(frame.pose) }
            if now < 0.65 {
                precondition(frame.pose == .sit && frame.goal == nil && frame.point == food)
            }
            if let goal = frame.goal {
                precondition(frame.yaw == nil && frame.point == food && now >= 0.65)
                // Emulate a speed-limited catch-up without relying on a gait clock.
                let dx = goal.x-cat.x, dy = goal.y-cat.y
                let gain = min(1,5*size/Double(hz)/max(0.01,hypot(dx,dy)))
                cat.x += dx*gain
                cat.y += dy*gain
                furthest = max(furthest,side*(cat.x-screen.midX))
            } else if frame.pose == .sniff {
                guard let p = frame.point, let yaw = frame.yaw, let time = frame.time else {
                    fatalError("Missing contact pose")
                }
                precondition(yaw*side > 0 && time < Pose.sniff.clip.seconds)
                if arrived == nil {
                    arrived = cat
                    precondition(furthest > side*(cat.x-screen.midX)+0.04*size)
                }
                if path.count > 3 {
                    if dinner == nil { dinner = p }
                    precondition(dinner == p && arrived == cat)
                    precondition(abs((p.x-cat.x)*side/size-0.242)<0.015 && abs((p.y-cat.y)/size+0.289)<0.015)
                    if !down && frame.expression.face.z < -0.8 { bites += 1 }
                    down = frame.expression.face.z < -0.8
                }
            }
            if frame.finishedEating {
                precondition(frame.pose == .sit && frame.point == nil && rewards == 0)
                rewards += 1
            }
            precondition((frame.point == nil) == (rewards == 1))
        }
        precondition(path == [.sit,.run,.sniff,side>0 ? .left:.right,.sniff,.sit])
        precondition(bites >= 6 && rewards == 1 && !treat.active)
    }

    static func main() {
        for side in [-1.0,1.0] {
            for hz in [30,60,120] { replay(hz:hz,side:side,size:hz == 30 ? 42:78) }
        }
        var treat = Treat()
        let cat = CGPoint(x:screen.midX,y:screen.midY)
        for x in [screen.minX,screen.maxX] {
            for y in [screen.minY,screen.maxY] {
                treat.offer(at:CGPoint(x:x,y:y),now:0,center:cat,size:78,screen:screen)
                guard let frame = treat.step(now:7,center:cat,size:78), let p = frame.point, let g = frame.goal
                else { fatalError("Eating before arrival") }
                precondition(screen.contains(p) && screen.contains(CGRect(x:g.x-39,y:g.y-39,width:78,height:78)))
                precondition(!frame.finishedEating)
            }
        }
        precondition(treat.step(now:21,center:cat,size:78) == nil)
        print("Treat: watching, chase, curved stop, mirrored paw contact, bites and one reward at 30/60/120 Hz")
    }
}
