import Foundation
import CoreGraphics

/// Long-running mixed inputs and deterministic replay from an in-memory copy.
/// Exercises state carried across gestures, including detector history, clock
/// offsets, queued paw taps, spin direction and exhaustion hysteresis.
@main struct Replay {
    struct Input {
        var time: Double
        var point: CGPoint
        var screen: CGRect
        var size: Double
        var buttons: Int = 0
        var event: Pose? = nil
        var scroll = 0.0
        func step(_ cat:inout Motion) -> Moment {
            if let event { cat.trigger(event,now:time,duration:event.clip.seconds) }
            if scroll != 0 { cat.scroll(delta:scroll,now:time) }
            return cat.update(now:time,mouse:point,screen:screen,size:size,buttons:buttons,napAfter:4.3).moment
        }
    }
    static func check(_ valid:Bool,_ s:Motion.Snapshot,_ t:Double,line:Int = #line) {
        guard valid else {
            print("Replay failed at line \(line), t=\(t): \(s)")
            exit(1)
        }
    }
    static func main() {
        var rng: UInt64 = 135472
        func sample(_ max:Int) -> Int {
            rng = rng &* 6364136223846793005 &+ 1442695040888963407
            return Int(rng >> 32) % max
        }
        var cat = Motion()
        var t = 0.0
        var visited = Set<Motion.State>()
        var edges = Set<String>()
        let wide = CGRect(x:-18000,y:-500,width:36000,height:1000)
        var previous = cat.snapshot
        var count = 0
        // Copy the state in the middle of a transition and replay a block
        // twice, once from each independent copy. Use monotonically advancing
        // time with dropped frames and monitor coordinate changes.
        for block in 0..<960 {
            let start = cat
            var sequence = [Input]()
            let screen = block%47 == 1 ? CGRect(x:-1500,y:110,width:1440,height:900) : wide
            let size = [42.0,78,128][sample(3)]
            let mode = (block/8)%10
            let center = screen.midX
            for j in 0..<150 {
                let dt = 1.0 / Double([24,30,60,60,90,120][sample(6)])
                t += dt
                let a = t*5.27
                var input = Input(time:t,point:CGPoint(x:center,y:0),screen:screen,size:size)
                switch mode {
                case 0: input.point.x += cos(a)*81; input.point.y = sin(a)*86
                case 1: break
                case 2: input.point.x += 1600*(t.truncatingRemainder(dividingBy:17)-8.5)
                case 3:
                    input.point.x += 75*sin(14*t)
                    input.buttons = sample(8)
                    if j%17==0 { input.event = [.left,.right,.both,.meow][sample(4)] }
                case 4:
                    if j<65 { input.scroll = Double(sample(401)-200) }
                    input.point.y = 130*cos(t)
                case 5:
                    if j==22 { input.event = .dizzy }
                    if j>30 { input.buttons = j%8; input.scroll = 8 }
                    input.point.x += Double(sample(600)-300)
                case 6: input.point.x += cos(-a)*152; input.point.y = sin(-a)*152
                case 7: input.point.y = Double(sample(5)-2)
                case 8:
                    input.point.x += 117*sin(23*t)
                    input.point.y = 16*cos(t)
                default:
                    if j==40 { input.event = .loading }
                    if j==66 { input.event = .meow }
                    input.point.y = 190*sin(t)
                }
                sequence.append(input)
                let m = input.step(&cat)
                let s = cat.snapshot
                check(s.pose==m.pose && s.yaw==m.yaw,s,t)
                check(s.position.x.isFinite && s.position.y.isFinite && s.velocity.x.isFinite && s.velocity.y.isFinite,s,t)
                check([s.stamina,s.confusion,s.attention,m.blend].allSatisfy { (0...1).contains($0) },s,t)
                check(abs(previous.stamina-s.stamina)<=0.35*dt+1e-8,s,t)
                check(s.state == previous.state ? s.enteredAt == previous.enteredAt || count==0 : s.enteredAt==t,s,t)
                if previous.state == .dizzy && t-previous.enteredAt < Pose.dizzy.clip.seconds-1e-8 {
                    check(s.state == .dizzy && s.locked && m.pose == .dizzy,s,t)
                }
                if s.state == .sleeping { check(m.pose == .sleep,s,t) }
                if s.state == .circling { check(s.locked && m.circling,s,t) }
                if s.state == .fatigued { check(m.pose != .sprint && m.pose != .run,s,t) }
                if s.state == .waking { check(m.pose == .wake,s,t) }
                if s.state != previous.state { edges.insert(previous.state.rawValue+" > "+s.state.rawValue) }
                visited.insert(s.state)
                count+=1
                previous = s
            }
            var copy = start
            for input in sequence { _ = input.step(&copy) }
            let q = copy.snapshot
            check(q.position==previous.position && q.velocity==previous.velocity && q.yaw==previous.yaw &&
                  q.stamina==previous.stamina && q.attention==previous.attention && q.confusion==previous.confusion &&
                  q.state==previous.state && q.enteredAt==previous.enteredAt && q.pose==previous.pose,q,t)
            check(q.heading==previous.heading && q.spin==previous.spin && q.stepPhase==previous.stepPhase &&
                  q.turnPhase==previous.turnPhase && q.exhausted==previous.exhausted && q.lift==previous.lift &&
                  q.strideScale==previous.strideScale && q.bank==previous.bank && q.cooldown==previous.cooldown,q,t)
        }
        print("Replayed \(count) mixed samples across \(visited.count) states, \(edges.count) distinct transitions")
        check(visited==Set(Motion.State.allCases),previous,t)
    }
}
