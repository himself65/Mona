import Foundation

@main struct SocialTests {
    static let screen = CGRect(x:0,y:0,width:1440,height:900)
    static let initial = CGPoint(x:460,y:460)
    static func check(_ ok: Bool, _ text:String, line:Int = #line) {
        if !ok { print("SocialTests failed on line \(line): \(text)"); exit(1) }
    }
    static func mix(_ a:CGPoint,_ b:CGPoint,_ x:Double) -> CGPoint {
        let u = min(1,max(0,x)), f = u*u*(3-2*u)
        return CGPoint(x:a.x+(b.x-a.x)*f,y:a.y+(b.y-a.y)*f)
    }
    static func replay(_ hz:Int, pursue:Bool, stopEarly:Bool = false) {
        let side = 78.0
        var cat = Motion(), space = CompanionSpace(), p = initial
        var path = [Intent](), first = CGPoint.zero, end = CGPoint.zero, rest = CGPoint.zero
        var stopped = false, time = Double.infinity
        var waved = false, pushed = false, ran = false, washed = false, returned = false
        var center = CGPoint.zero
        for tick in 0...(46*hz) {
            let t = Double(tick)/Double(hz), before = cat.snapshot.social
            if t < 0.55 { first = cat.snapshot.position }
            else if !stopped && before.intent != .sidestep && !(stopEarly && before.intent == .warn) {
                let aim = CGPoint(x:first.x-0.095*side+0.13*side*sin(max(0,t-1.2)*6.9),y:first.y+0.20*side)
                p = mix(initial,aim,(t-0.55)/0.65)
            } else {
                stopped = true
                if stopEarly { p = initial }
                if before.intent == .alone && !time.isFinite {
                    time = t; end = p; rest = cat.snapshot.position
                }
                if time.isFinite && pursue && before.retreats == 1 {
                    p = mix(end,CGPoint(x:rest.x-5,y:rest.y+8),(t-time-0.60)/1.08)
                }
            }
            if before.intent == .alone && before.seconds > 0.05 && before.seconds < 0.14 {
                cat.click(at:initial,now:t)
                cat.scroll(delta:20,now:t)
            }
            let next = space.destination(mouse:p,screen:screen,size:side)
            var copy = cat
            let frame = cat.update(now:t,mouse:p,screen:screen,size:side,buttons:0,companionTarget:next)
            let s = cat.snapshot.social
            if tick%41 == 0 {
                _ = copy.update(now:t,mouse:p,screen:screen,size:side,buttons:0,companionTarget:next)
                check(copy.snapshot.social.intent == s.intent && copy.snapshot.position == frame.center &&
                      copy.carry.mood == cat.carry.mood,"divergent copy")
            }
            if tick>0 {
                check(hypot(center.x-frame.center.x,center.y-frame.center.y) <= 601/Double(hz),"teleport")
            }
            center = frame.center
            if path.last != s.intent { path.append(s.intent) }
            check(s.levels.valid && s.touchSeconds <= 10.2,"unbounded history or mood")
            switch s.intent {
            case .enjoy:
                check(frame.center == first,"moved during contact")
            case .warn:
                waved = waved || abs(frame.moment.expression.body.w)>0.44
                pushed = pushed || abs(frame.moment.expression.detail.y)>0.45
            case .sidestep, .returnToOwner: check(frame.moment.pose == .walk,"rushed a walk")
            case .flee: ran = ran || frame.moment.pose == .run || frame.moment.pose == .sprint
            case .alone:
                check(frame.moment.pose == .sit || frame.moment.pose == .groom,"interaction stole quiet time")
                washed = washed || frame.moment.pose == .groom
            case .invite:
                check(!s.levels.wary && s.levels.irritation<0.33,"returned before ready")
                returned = true
            default: break
            }
            if stopEarly && t > 13 { break }
            if returned && s.intent == .follow { break }
        }
        if stopEarly {
            check(!path.contains(.sidestep) && path.contains(.warn) && cat.carry.mood!.irritation<0.35,
                  "stopping should de-escalate \(path)")
        } else {
            var expected:[Intent] = [.follow,.inspect,.enjoy,.warn,.sidestep,.alone]
            if pursue { expected += [.flee,.alone] }
            expected += [.watch,.returnToOwner,.invite,.follow]
            check(path == expected,"\(hz) Hz: \(path)")
            check(waved && pushed && washed && ran == pursue && returned,"missing gesture")
        }
    }

    static func boundaries(_ hz:Int) {
        let side = 78.0
        var cat = Motion(), space = CompanionSpace()
        for tick in 0...(8*hz) {
            let t = Double(tick)/Double(hz)
            let p = CGPoint(x:460+sin(t*31)*1.7,y:460+cos(t*33)*1.2)
            _ = cat.update(now:t,mouse:p,screen:screen,size:side,buttons:0,
                           companionTarget:space.destination(mouse:p,screen:screen,size:side))
            check(cat.snapshot.social.intent == .follow && cat.snapshot.social.levels.irritation == 0,"jitter")
        }
        cat = Motion()
        var mood = MoodCarry()
        mood.wary = true; mood.spaceRemaining = 6; mood.irritation = 0.82
        cat.adopt(.init(stamina:0.76,attention:1,phase:0,exhausted:false,mood:mood))
        let p = initial, perch = CGPoint(x:506,y:423)
        for i in 0...hz {
            _ = cat.update(now:Double(i)/Double(hz),mouse:p,screen:screen,size:side,buttons:0,companionTarget:perch)
        }
        check(cat.snapshot.social.intent == .alone,"lost handoff")
        cat.offerTreat(at:p,now:1,screen:screen,size:side)
        check(!cat.isFeeding,"bribe overrode space")
        cat.rest()
        for i in 1...hz*6 {
            let r = cat.update(now:1+Double(i)/Double(hz),mouse:p,screen:screen,size:side,
                               buttons:0,companionTarget:perch,bed:CGPoint(x:430,y:420))
            if cat.snapshot.den == .returning { check(r.moment.pose == .walk,"bed priority") }
        }
        check(cat.snapshot.den == .asleep && !cat.snapshot.social.levels.wary,"bed reset")
    }

    static func snack(_ hz:Int) {
        let side = 262.0, area = CGRect(x:-7,y:-19,width:680,height:346)
        let center = CGPoint(x:376,y:161)
        var cat = Motion(), sawPaw = false, ate = false
        for i in 0...10*hz {
            let t = Double(i)/Double(hz)
            if i == 1 { cat.offerTreat(at:CGPoint(x:94,y:93),now:t,screen:area,size:side) }
            let r = cat.update(now:t,mouse:center,screen:area,size:side,buttons:0,centerTarget:center)
            if cat.isFeeding {
                if r.moment.pose == .left || r.moment.pose == .right { sawPaw = true }
                if r.moment.pose == .sniff && sawPaw {
                    check(r.moment.yaw < -0.75 && r.moment.treatPoint != nil,"food alignment")
                    ate = true
                }
                check(r.moment.pose != .groom,"wash stole snack")
            }
        }
        check(ate && !cat.isFeeding && cat.snapshot.social.levels.affection > 0.65,"missing snack")
    }

    static func disposition(_ hz:Int) {
        // A large monotonic time origin must never leak into an action age.
        let origin = 620_000.0
        var mind = SocialBrain()
        let body = CGPoint(x:506,y:422)
        func sample(_ i:Int, p:CGPoint = initial, travel:Double = 0, click:Bool = false,
                    canTouch:Bool = true, yaw:Double = 0) {
            let tick = 1/Double(hz)
            mind.step(now:origin+tick*Double(i),elapsed:tick,pointer:p,travel:travel,
                      center:body,perch:body,size:78,yaw:yaw,screen:screen,avoid:nil,
                      landmarks:nil,pose:.sit,stamina:1,tired:false,engaged:false,
                      available:true,canTouch:canTouch,settled:true,input:click,canChoose:true,click:click)
        }
        var choices = Set<Intent>()
        for i in 0...85*hz {
            sample(i)
            if i == 0 { check(mind.activeTime == 0,"uptime leaked into inspector") }
            choices.insert(mind.intent)
        }
        check(choices.contains(.invite) && choices.contains(.lounge),"independent idle choices")
        mind = SocialBrain()
        mind.restore(MoodCarry(arousal:0.87))
        sample(0)
        check(mind.intent == .play,"spontaneous play")
        mind = SocialBrain()
        mind.restore(MoodCarry(irritation:0.69))
        sample(0,click:true)
        check(mind.intent == .ignore,"can decline a click")
        mind = SocialBrain()
        var last = CGPoint(x:body.x,y:body.y+70)
        var flinched = false
        for i in 0...hz {
            let t = Double(i)/Double(hz)
            let point = CGPoint(x:body.x,y:body.y+max(5,70-900*max(0,t-0.1)))
            sample(i,p:point,travel:abs(last.y-point.y))
            last = point
            if mind.intent == .startle { flinched = true }
        }
        check(flinched && mind.carry.startle < 0.55,"rear surprise and recovery \(hz) \(flinched) \(mind.carry.startle)")
        for mode in ["repeated", "rough", "slow", "selection"] {
            mind = SocialBrain()
            var close = false
            var left = false
            var last = initial
            for i in 0...18*hz {
                let t = max(0,Double(i)/Double(hz)-0.55)
                let freq = mode == "slow" ? 2.21 : 26.91
                let aim = CGPoint(x:body.x-3.5+10.14*sin(max(0,t-0.65)*freq),y:body.y+14.04)
                let point:CGPoint
                if mode == "repeated" {
                    let f = 1-abs((t/1.9).truncatingRemainder(dividingBy:1)-0.5)*2
                    point = CGPoint(x:initial.x+f*(body.x-6-initial.x),y:initial.y+f*(body.y+8-initial.y))
                } else { point = mix(initial,aim,t/0.65) }
                sample(i,p:point,travel:hypot(point.x-last.x,point.y-last.y),canTouch:mode != "selection",yaw:-0.38)
                last = point
                close = close || mind.intent == .enjoy
                if mind.intent == .sidestep {
                    left = true
                    if mode == "rough" { check(t < 5.0,"rough contact tolerated too long") }
                    break
                }
            }
            if mode == "selection" { check(!close && !left && mind.carry.irritation == 0,"selection") }
            else if mode == "slow" { check(close,"slow petting") }
            else { check(left,"missing retreat after " + mode) }
        }
        var invited = SocialMemory()
        invited.offer(at:origin)
        func pressure(_ zone:TouchZone, stamina:Double = 1, memory:SocialMemory = .init()) -> Double {
            var mood = Emotion()
            mood.contact(TouchInput(zone:zone,stroking:true),seconds:0.1,stamina:stamina,memory:memory)
            return mood.levels.irritation
        }
        let typical = pressure(.cheek)
        check(pressure(.tail)>typical && pressure(.feet)>typical && pressure(.cheek,stamina:0.1)>typical &&
              pressure(.cheek,memory:invited)<typical,"preferences, energy and invitation")
    }

    static func main() {
        for rate in [30,60,120] {
            replay(rate,pursue:false); replay(rate,pursue:true); replay(rate,pursue:false,stopEarly:true)
            boundaries(rate); snack(rate); disposition(rate)
        }
        for x in [39.0,720,1401] {
            for y in [39.0,450,861] {
                let p = CGPoint(x:x,y:y)
                let goal = PersonalSpace.refuge(from:p,pointer:p,screen:screen,size:78,distance:350,yaw:1.2)
                check(screen.insetBy(dx:39,dy:39).contains(goal) && hypot(goal.x-x,goal.y-y)>300,"cornered")
            }
        }
        print("PASS social approach, warning, consent, retreat, chase, return, replay, small movements, sleep, handoff and feeding at 30/60/120 Hz")
    }
}
