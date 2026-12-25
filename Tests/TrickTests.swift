import Foundation

@main struct TrickTests {
    static let home = CGPoint(x:400,y:400)
    static let target = CGPoint(x:449,y:358)
    static let bounds = CGRect(x:0,y:0,width:930,height:820)
    enum Source: CaseIterable { case sample, monitor, both }
    static func check(_ ok:Bool,_ note:@autoclosure ()->String,line:Int = #line) {
        if !ok { print("Rhythm test failure at \(line) \(note())"); exit(1) }
    }
    static func play(_ buttons:[Int],expect:Trick,fps:Int = 60,spacing:Double = 0.16,
                     hold:Double = 0.071,source:Source = .sample,interest:Interest = .plain,
                     drift:Double = 0) {
        var motion = Motion()
        var starts = 0
        var previous = Trick.none
        var high = 0.0
        var firstTap = Pose.idle
        let elapsed = Double(buttons.count)*spacing+hold+3.4
        let rate = Double(fps)
        for frame in 0..<Int(elapsed*rate) {
            let now = Double(frame)/rate
            var mask=0
            let mouse = CGPoint(x:home.x+drift*min(1,max(0,now-0.4)*3.5),y:home.y)
            for (i,b) in buttons.enumerated() {
                let start = Int(((0.40+Double(i)*spacing)*rate).rounded())
                if frame==start && source != .sample {
                    if b==1 { motion.click(at:mouse,now:now) }
                    else { motion.trigger(.right,now:now,duration:0.42) }
                }
                if source != .monitor && frame>=start && frame<start+Int((hold*rate).rounded()) { mask=b }
            }
            let f = motion.update(now:now,mouse:mouse,screen:bounds,size:78,buttons:mask,napAfter:0,
                                  companionTarget:target,interest:interest).moment
            if frame==Int((rate*0.4).rounded()) { firstTap=f.pose }
            check(motion.snapshot.trick == f.trick,"snapshot mismatch")
            if f.trick != .none {
                check(f.trick == expect,"\(buttons) \(source) produced \(f.trick), expected \(expect) at \(now)")
                check(f.trickPhase>=high && f.trickPhase<=1,"restarted \(buttons)")
                check(motion.snapshot.state == .interaction && f.interest == .plain,"hover took over")
                if previous == .none { starts += 1 }
                high = f.trickPhase
            }
            previous=f.trick
        }
        if !interest.quiet && buttons.first==1 { check(firstTap == .left,"single click was delayed") }
        check(starts == (expect == .none ? 0:1) && previous == .none,"\(buttons) \(source) had \(starts) starts at \(fps) Hz, expected \(expect)")
        check(expect == .none || high>0.91,"incomplete phase \(high)")
    }
    static func interruptions() {
        var motion = Motion()
        func update(_ now:Double, _ mouse:CGPoint = home, _ bed:CGPoint? = nil)->Moment {
            motion.update(now:now,mouse:mouse,screen:bounds,size:78,buttons:0,
                          napAfter:0,companionTarget:target,bed:bed).moment
        }
        _ = update(0)
        motion.perform(.dance,now:0.01)
        check(update(0.01).trick == .dance,"explicit preview missed")
        let energy = motion.snapshot.stamina
        for i in 1...14 { _ = update(0.01+Double(i)/60) }
        check(motion.snapshot.stamina < energy,"dancing cost no stamina")
        check(update(0.26,CGPoint(x:443,y:400)).trick == .none,"did not interrupt on travel")
        motion.perform(.hug,now:0.30)
        check(update(0.30).trick == .hug,"preview after cancellation")
        motion.rest()
        let bed = CGPoint(x:805,y:90)
        check(update(0.32,home,bed).trick == .none && motion.snapshot.den == .returning,"return did not take priority")
        let trip = motion.snapshot
        let length = hypot(bed.x-trip.position.x,bed.y-trip.position.y)
        let frames = Int(ceil(60*(length/trip.speedLimit+4)))
        for i in 1...frames {
            let t=0.32+Double(i)/60
            if i%8==0 { motion.click(at:home,now:t) }
            check(update(t,home,bed).trick == .none,"sleep interrupted")
        }
        check(motion.snapshot.den == .asleep,"did not go to bed")
    }
    static func main() {
        for fps in [30,60,120] {
            for source in Source.allCases {
                play([1],expect:.none,fps:fps,source:source)
                play([1,1],expect:.none,fps:fps,source:source)
                play([1,1,1],expect:.knead,fps:fps,source:source)
                play([2,2,2],expect:.peek,fps:fps,source:source)
                play([1,1,1,2],expect:.catchAir,fps:fps,source:source)
                play([2,2,1],expect:.catchAir,fps:fps,source:source)
                play([1,2,1],expect:.none,fps:fps,source:source)
                play([1,2,1,2],expect:.dance,fps:fps,source:source)
                play([1,1,1,1,1,1],expect:.flop,fps:fps,spacing:0.10,hold:0.045,source:source)
                play([1,1,1,1,1,1],expect:.flop,fps:fps,spacing:0.18,hold:0.045,source:source)
                play([1,1,1,1,1,1],expect:.knead,fps:fps,spacing:0.22,hold:0.045,source:source)
                play([2,2,2],expect:.none,fps:fps,spacing:0.48,source:source)
            }
            play([1],expect:.bounce,fps:fps,hold:0.76)
            play([3],expect:.hug,fps:fps,hold:0.14)
            play([1],expect:.none,fps:fps,hold:0.84,drift:55)
            for kind in Interest.allCases where kind.quiet {
                play([1,1,1],expect:.none,fps:fps,source:.both,interest:kind)
            }
        }
        interruptions()
        print("PASS seven gestures, monitor/poll deduplication, double-click, text, drag, energy and rest")
    }
}
