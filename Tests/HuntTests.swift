import Foundation

@main struct HuntTests {
    static let home = CGPoint(x:550,y:450)
    static let behind = CGPoint(x:975,y:620)
    static let front = CGPoint(x:265,y:325)
    static let screen = CGRect(x:0,y:0,width:1400,height:970)
    static func gap(_ a:CGPoint,_ b:CGPoint) -> Double { hypot(b.x-a.x,b.y-a.y) }
    static func check(_ ok:Bool,_ message:String,line:Int = #line) {
        if !ok { print("Hunt test failure line \(line) \(message)"); exit(1) }
    }
    struct Track {
        var cat = Motion()
        var space = CompanionSpace()
        var time = 0.0
        let hz, size:Double
        var position:CGPoint { cat.snapshot.position }
        @discardableResult mutating func go(_ p:CGPoint,buttons:Int=0,interest:Interest = .plain)->Moment {
            let point = space.destination(mouse:p,screen:screen,size:size)
            let old = cat.snapshot
            let frame = cat.update(now:time,mouse:p,screen:screen,size:size,buttons:buttons,
                                   napAfter:0,companionTarget:point,interest:interest)
            if frame.moment.hunt == .pouncing && old.hunt != .pouncing {
                space.approach(from:old.position,toward:cat.snapshot.lastSeen ?? p)
            }
            if old.position != .zero {
                let v = cat.snapshot.velocity
                check(hypot(v.x,v.y)<=Motion.maxSpeed(for:size)+0.001,"speed \(time)")
                check(gap(v,old.velocity)*hz<=Motion.maxAcceleration(for:size)+1,"acceleration \(time)")
            }
            time += 1/hz
            return frame.moment
        }
    }
    static func ready(_ fps:Int,_ size:Double, at:Double=0)->Track {
        var t = Track(time:at,hz:Double(fps),size:size)
        for _ in 0..<fps { t.go(home) }
        return t
    }
    static func sight(_ fps:Int,_ size:Double) {
        var t = ready(fps,size)
        let before = t.position
        var other = t
        var states = Set<Motion.Hunt>()
        var foundAt = 0.0
        var yaw = [Double]()
        for i in 0..<fps*6 {
            let m = t.go(behind)
            if i<fps/3 {
                let extra = other.go(CGPoint(x:1130,y:720))
                check(abs(extra.yaw-m.yaw)<0.0001 && extra.gaze==m.gaze && other.position==t.position,
                      "hidden position leaked into gaze")
            }
            if m.hunt.looking {
                check(t.position == before && t.cat.snapshot.lastSeen == home,"moved while looking")
                yaw.append(m.yaw)
            }
            if m.hunt == .spotted && foundAt == 0 { foundAt=t.time }
            states.insert(m.hunt)
        }
        check(states == [.tracking,.checking,.searching,.spotted],"missed search cycle \(states)")
        check(foundAt>1.35 && foundAt<3.3 && yaw.max()!-yaw.min()!>0.36,"no actual search")
        check(gap(t.position,behind)<size+4,"did not resume")
        var slow = ready(fps,size)
        for i in 0..<fps*5 {
            let a = Double(i)/Double(fps*5)
            let point = CGPoint(x:home.x+(behind.x-home.x)*a,y:home.y+(behind.y-home.y)*a)
            check(slow.go(point).hunt == .tracking,"a slow drift triggered loss")
        }
        var back = ready(fps,size)
        for _ in 0..<fps/4 { back.go(behind) }
        for _ in 0..<fps/2 { back.go(front) }
        check(!back.cat.snapshot.hunt.looking && back.position.x<before.x,"did not see returning pointer")
    }
    static func leap(_ fps:Int,_ size:Double) {
        for brief in [true,false] {
            var t = ready(fps,size)
            let before = t.position
            for _ in 0..<fps/4 { t.go(behind) }
            if brief { t.cat.click(at:front,now:t.time) }
            var peak:Float = -1
            for i in 0..<fps*3 {
                let m = t.go(front,buttons:(!brief && i<2) ? 1:0)
                if i==0 { check(m.hunt == .pouncing && m.pounce == 0, "missed click") }
                if m.hunt == .pouncing {
                    check(m.pounce>peak && m.pose == .both && m.interest == .plain,"jump restarted")
                    peak=m.pounce
                    if m.pounce<0.14 { check(t.position==before,"no anticipation") }
                    if m.pounce>0.70 { check(t.position.x<before.x-size*0.3,"no forward travel") }
                }
            }
            check(peak>0.90 && t.cat.snapshot.hunt == .tracking,"did not land")
        }
        for x in [-1.0,1.0] {
            var close = ready(fps,size)
            let click = CGPoint(x:close.position.x+1.38*size*x,y:close.position.y)
            for i in 0..<fps*2 {
                let m = close.go(click,buttons:i == 0 ? 1:0)
                if i==0 { check(m.hunt == .pouncing,"short leap") }
                check((click.x-close.position.x)*x>size*0.66,"walked through click after landing")
            }
        }
        var selected = ready(fps,size)
        selected.cat.click(at:front,now:selected.time)
        check(selected.go(front,buttons:1,interest:.text).pounce<0,"pounced at text")
        var near = ready(fps,size)
        near.cat.click(at:home,now:near.time)
        let tap = near.go(home)
        check(tap.pose == .left && tap.pounce<0,"near click not a paw")
        var drag = ready(fps,size)
        drag.go(front,buttons:1)
        let m = drag.go(CGPoint(x:front.x+15,y:front.y),buttons:1)
        check(m.pose == .yarn && m.pounce<0,"drag did not cancel windup")
    }
    static func main() {
        for fps in [30,60,120] {
            for size in [42.0,78,128] { sight(fps,size); leap(fps,size) }
        }
        var signs = Set<Bool>()
        for j in 0..<12 {
            var t = ready(60,78,at:Double(j)*0.19)
            for _ in 0..<21 { t.go(behind) }
            signs.insert(t.cat.snapshot.yaw > -0.84)
        }
        check(signs.count==2,"always looked the same way")
        print("PASS independent sight, variable scan, rediscovery, click, landing and drag at 30/60/120 Hz")
    }
}
