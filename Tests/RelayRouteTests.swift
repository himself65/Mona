import Foundation

@main struct RelayRouteTests {
    static let outbound = MoodCarry(affection:0.81,curiosity:0.78,irritation:0.72,arousal:0.64,
                                    comfort:0.32,startle:0.18,spaceRemaining:6.25,wary:true)
    static let inbound = MoodCarry(affection:0.85,curiosity:0.66,comfort:0.92)

    struct Mac {
        var route = RelayRoute()
        var mouse: CGPoint
        var position: CGPoint
        var screen: CGRect
        var size: Double
        var sleeping = false
        var carry = Motion.Carry(stamina:0.31,attention:0.56,phase:0.66,exhausted:true,mood:outbound)

        init(host:Bool, vertical:Bool = false) {
            route.connect(host:host)
            screen = host ? CGRect(x:-1600,y:30,width:1600,height:900) : CGRect(x:70,y:-700,width:1200,height:680)
            size = host ? 80:100
            mouse = CGPoint(x:screen.midX,y:screen.midY)
            if vertical { mouse.y = host ? screen.maxY:screen.minY }
            else { mouse.x = host ? screen.maxX:screen.minX }
            position = mouse
        }
        mutating func frame(_ now:Double) -> RelayRoute.Output {
            let o = route.step(now:now,mouse:mouse,screen:screen,size:size,position:position,
                               resting:sleeping,carry:carry)
            precondition(o.visible == route.here && (0...1).contains(o.alpha))
            if let frame = o.frame { precondition(frame.carry.mood == (o.arrival ?? carry).mood) }
            if !o.visible { precondition(o.alpha == 0) }
            if let p = o.door {
                let safe = screen.insetBy(dx:size/2,dy:size/2)
                precondition((safe.minX...safe.maxX).contains(p.x) && (safe.minY...safe.maxY).contains(p.y))
                position = p
            }
            return o
        }
    }

    static func roundTrip(_ fps:Int, vertical:Bool) {
        var a = Mac(host:true,vertical:vertical), b = Mac(host:false,vertical:vertical)
        let dt = 1.0/Double(fps)
        var n = 0, passes = 0, inTransit = 0
        var stale: Data?
        var landing = Motion()
        var arrivalTime = 0.0
        b.carry = Motion().carry
        for tick in 0...fps*4 {
            let t = dt*Double(tick)
            if tick==1 || tick==2 {
                if vertical { b.mouse.y += 3 } else { b.mouse.x += 3 }
            }
            if tick==fps*2 {
                precondition(!a.route.here && b.route.here)
                b.carry = Motion.Carry(stamina:0.8,attention:0.2,phase:0.12,exhausted:false,mood:inbound)
                if vertical { a.mouse.y -= 60 } else { a.mouse.x -= 60 }
            }
            let x = a.frame(t), y = b.frame(t)
            precondition(!x.visible || !y.visible)
            if !x.visible && !y.visible { inTransit += 1 }
            if let payload = x.send {
                if !x.visible && !a.route.here && !b.route.here { stale = payload }
                b.route.receive(payload,now:t)
            }
            if let payload = y.send { a.route.receive(payload,now:t) }
            if let carry = y.arrival {
                precondition(y.alpha==0 && carry.stamina==0.31 && carry.attention==0.56 && carry.phase==0.66 && carry.exhausted)
                precondition(carry.mood == outbound)
                precondition(vertical ? y.door?.y == b.screen.minY+50:y.door?.x == b.screen.minX+50)
                var motion = Motion()
                motion.click(at:b.mouse,now:t)
                motion.scroll(delta:100,now:t)
                motion.adopt(carry)
                precondition(motion.carry.mood == outbound)
                let result = motion.update(now:t,mouse:b.mouse,screen:b.screen,size:b.size,buttons:0,centerTarget:y.door)
                precondition(result.center == y.door && motion.carry.exhausted && motion.carry.stamina==carry.stamina)
                precondition(result.moment.scroll == .zero && result.moment.trick == .none &&
                             result.moment.pose != .left && result.moment.pounce < 0)
                landing.adopt(carry)
                arrivalTime = t
                passes += 1
            }
            if let frame = y.frame, frame.moment.edgeLeap >= 0 {
                // A different clock on the second Mac must neither reset a
                // request for space nor immediately run down its duration.
                landing.cross(frame,now:901+t,mouse:b.mouse,screen:b.screen,size:b.size)
                b.carry = landing.carry
                let remaining = outbound.spaceRemaining - (t-arrivalTime)
                precondition(b.carry.mood?.wary == true && abs((b.carry.mood?.spaceRemaining ?? 0)-remaining) < 1e-6)
            }
            if let carry = x.arrival {
                precondition(vertical ? x.door?.y == a.screen.maxY-40:x.door?.x == a.screen.maxX-40)
                precondition(carry.stamina == 0.8 && !carry.exhausted && carry.mood == inbound)
                a.carry = carry
                passes += 1
            }
            if x.alpha==1 || y.alpha==1 { n += 1 }
        }
        precondition(n>fps*2 && passes==2 && inTransit==2 && a.route.here && !b.route.here)
        b.route.receive(stale!,now:4.2)
        precondition(!b.frame(4.25).visible)
        let raw = String(decoding:stale!,as:UTF8.self)
        for field in ["mouse","position","screen","application","title","window","click","coordinate"] {
            precondition(!raw.contains(field))
        }
    }

    static func moodValidation() {
        let levels: [WritableKeyPath<MoodCarry,Double>] = [
            \.affection, \.curiosity, \.irritation, \.arousal, \.comfort, \.startle, \.spaceRemaining
        ]
        for key in levels {
            let maximum = key == \MoodCarry.spaceRemaining ? 30.0 : 1.0
            for value in [0,maximum,-0.01,maximum+0.01,.nan,.infinity,-.infinity] {
                var mood = outbound
                mood[keyPath:key] = value
                let valid = value == 0 || value == maximum
                let state = Motion.Carry(stamina:0.5,attention:0.5,phase:0,exhausted:false,mood:mood)
                precondition(mood.valid == valid && state.valid == valid)
                var cat = Motion()
                let before = cat.carry
                cat.adopt(state)
                precondition(cat.carry.mood == (valid ? mood : before.mood))
            }
        }
    }

    static func compatibility(_ transfer: Data) throws {
        // Only bounded aggregates belong in the token, even after new features land.
        var packet = try JSONSerialization.jsonObject(with:transfer) as! [String:Any]
        var pass = packet["pass"] as! [String:Any]
        var carry = pass["carry"] as! [String:Any]
        let mood = carry["mood"] as! [String:Any]
        precondition(Set(pass.keys) == ["epoch","edge","carry"])
        precondition(Set(carry.keys) == ["stamina","attention","phase","exhausted","mood"])
        precondition(Set(mood.keys) == ["affection","curiosity","irritation","arousal",
                                        "comfort","startle","spaceRemaining","wary"])
        // The original four-field decoder must also accept a new sender's carry.
        struct Legacy: Decodable {
            let stamina, attention, phase: Double
            let exhausted: Bool
        }
        let bytes = try JSONSerialization.data(withJSONObject:carry)
        let old = try JSONDecoder().decode(Legacy.self,from:bytes)
        precondition(old.stamina == 0.31 && old.attention == 0.56 && old.phase == 0.66 && old.exhausted)
        var receiver = Mac(host:false)
        func send(_ replacement: [String:Any]?) throws {
            carry["mood"] = replacement
            pass["carry"] = carry
            packet["pass"] = pass
            receiver.route.receive(try JSONSerialization.data(withJSONObject:packet),now:41)
        }
        for (key, value) in [("comfort", -1.0), ("startle", 1.1), ("spaceRemaining", 31.0)] {
            var invalid = mood
            invalid[key] = value
            try send(invalid)
            precondition(!receiver.route.here)
        }
        try send(["wary":true])
        precondition(!receiver.route.here)
        // A legacy sender omits the entire mood field. Earlier malformed
        // requests cannot consume the epoch and block a valid arrival.
        try send(nil)
        guard let state = receiver.frame(41.1).arrival else { preconditionFailure("Missing legacy arrival") }
        precondition(state.valid && state.mood == nil)
        var cat = Motion()
        cat.adopt(state)
        precondition(cat.carry.mood == MoodCarry())
        print("PASS bounded mood, aggregate-only transfer, legacy peers and malformed payload rejection")
    }

    static func main() throws {
        moodValidation()
        for rate in [30,60,120] {
            roundTrip(rate,vertical:false)
            roundTrip(rate,vertical:true)
        }
        print("PASS left/right, top/bottom, different displays, 30-120 Hz, single ownership, energy, arrival and stale messages")
        var a = Mac(host:true), b = Mac(host:false)
        _ = a.frame(0); _ = b.frame(0)
        for tick in 1...160 {
            b.mouse.x = b.screen.minX + Double(tick % 3)
            precondition(b.frame(Double(tick)/100).send == nil)
        }
        b.mouse.x += 100
        let request = b.frame(2).send!
        a.route.receive(request,now:2)
        precondition(a.frame(2.02).door != nil)
        a.mouse.x -= 80
        precondition(a.frame(2.1).door == nil && a.frame(3.5).visible)
        a.sleeping = true
        a.route.receive(request,now:4)
        precondition(a.frame(4).door == nil && a.frame(6).visible)
        b.route.summon()
        a.route.receive(b.frame(6.02).send!,now:6.03)
        precondition(a.frame(6.04).door != nil)
        // A manual call first allows her to stretch and leave the bed.
        precondition(a.frame(6.22).send == nil)
        a.sleeping = false
        precondition(a.frame(6.25).frame != nil)
        a.carry.mood?.arousal = .nan
        precondition(a.frame(7.24).send == nil && a.route.here)
        a.carry.mood = outbound
        let transfer = a.frame(7.25).send!
        try compatibility(transfer)
        b.route.receive(Data(repeating:0,count:2049),now:7.25)
        b.route.receive(Data("{}".utf8),now:7.25)
        let invalid = String(decoding:transfer,as:UTF8.self).replacingOccurrences(of:"0.31",with:"1.31")
        b.route.receive(Data(invalid.utf8),now:7.25)
        precondition(!b.route.here)
        b.route.receive(transfer,now:7.26)
        precondition(b.frame(7.3).arrival != nil)
        b.route.receive(transfer,now:7.35)
        precondition(b.frame(7.36).arrival == nil)
        a.route.connect(host:true); b.route.connect(host:false)
        precondition(a.frame(8).visible && !b.frame(8).visible)
        print("PASS jitter, aborted exit, bed priority, explicit summon, bad messages, no repeat and reconnect")
    }
}
