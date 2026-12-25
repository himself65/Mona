import Foundation

/// Social choices do not replace the locomotion, sleep, hunt or den clocks.
enum Intent: String, CaseIterable {
    case follow, inspect, enjoy, warn, sidestep, flee, alone, watch, returnToOwner
    case invite, startle, play, lounge, ignore

    var traveling: Bool { self == .sidestep || self == .flee || self == .returnToOwner }
    var reserved: Bool { self == .sidestep || self == .flee || self == .alone || self == .watch }
    var receptive: Bool { self == .inspect || self == .enjoy || self == .warn || self == .invite }
}

struct SocialStatus {
    var intent = Intent.follow
    var mood = Mood.relaxed
    var levels = MoodCarry()
    var zone: TouchZone?
    var seconds = 0.0
    var touchSeconds = 0.0
    var retreats = 0
    var snacking = false
}

struct SocialBrain {
    private(set) var emotion = Emotion()
    private(set) var memory = SocialMemory()
    private(set) var intent = Intent.follow
    private(set) var since = 0.0
    private(set) var target: CGPoint?
    private(set) var side = 1.0
    private(set) var facing = 0.0
    private(set) var zone: TouchZone?
    private(set) var activeTime = 0.0
    private var sense = TouchSense()
    private var releaseAt = -Double.infinity
    private var lastApproach = -Double.infinity
    private var lastMove = -Double.infinity
    private var lastChoice: Double?
    private var choices = 0
    private var crowded = false
    private var lastPlay = -Double.infinity
    private var chased = false
    private var resumed = false
    private var isReclining = false
    private(set) var rousing = false
    private var lastAttention = -Double.infinity
    private var lastTurn = -Double.infinity
    private var warnedAt = -Double.infinity
    private var anchor = CGPoint.zero

    var carry: MoodCarry { emotion.levels }
    var holds: Bool { intent != .follow }
    var reclining: Bool { isReclining && intent.receptive && intent != .warn }

    func status(pose: Pose, tired: Bool, den: Motion.Den) -> SocialStatus {
        let mood: Mood
        if pose == .sleep { mood = .sleeping }
        else if den != .away { mood = .sleepy }
        else {
            switch intent {
            case .inspect, .watch: mood = .curious
            case .enjoy: mood = .content
            case .warn: mood = .annoyed
            case .flee: mood = .fleeing
            case .sidestep: mood = .avoiding
            case .alone, .ignore: mood = .distant
            case .returnToOwner, .invite: mood = .affectionate
            case .startle: mood = .startled
            case .play: mood = .playful
            case .lounge: mood = .relaxed
            case .follow:
                if pose == .lie || tired { mood = .sleepy }
                else if carry.irritation > 0.48 { mood = .annoyed }
                else if carry.arousal > 0.64 { mood = .playful }
                else if pose.isGait || pose == .sniff { mood = .curious }
                else { mood = .relaxed }
            }
        }
        return SocialStatus(intent:intent,mood:mood,levels:carry,zone:zone,seconds:activeTime,
                            touchSeconds:memory.touchSeconds,retreats:memory.retreatCount)
    }

    mutating func restore(_ carried: MoodCarry?, elapsed: Double = 0) {
        if let carried, carried.valid {
            emotion.levels = carried
            emotion.settle(elapsed,quiet:true,asleep:false)
            resumed = carried.wary
        }
    }

    mutating func rewarded() {
        emotion.levels.comfort = min(1,carry.comfort+0.16)
        emotion.levels.affection = min(1,carry.affection+0.09)
    }

    mutating func rest(_ dt: Double, asleep: Bool) {
        sense.reset()
        isReclining = false; rousing = false
        activeTime = 0; lastChoice = nil; warnedAt = -.infinity
        intent = .follow; target = nil; zone = nil; resumed = false
        emotion.levels.wary = false
        emotion.levels.spaceRemaining = 0
        emotion.settle(dt,quiet:true,asleep:asleep)
        if asleep { memory = SocialMemory() }
    }

    private mutating func choose(_ next: Intent, now: Double, point: CGPoint, goal: CGPoint? = nil) {
        let prior = intent
        intent = next; since = now; activeTime = 0
        if next != .inspect { rousing = false }
        target = goal; anchor = point
        if next == .follow || next.traveling || next == .alone { zone = nil }
        if next == .lounge { isReclining = true }
        if next == .follow || next.traveling || next == .alone || next == .invite { isReclining = false }
        if next == .follow {
            // A full withdrawal can outlast the inspect clip. Keep the
            // local contact sample until its 2.2 s re-entry window expires.
            if !prior.receptive { sense.reset() }
            emotion.levels.wary = false
            emotion.levels.spaceRemaining = 0
        }
        if next == .invite {
            memory.offer(at:now)
            lastChoice = now
        }
        if next == .alone { crowded = false; lastTurn = now }
    }

    /// Perception precedes target selection. An ordinary swipe is allowed
    /// to pass without any pressure or lasting social consequence.
    mutating func step(now: Double, elapsed: Double, pointer: CGPoint, travel: CGFloat,
                       center: CGPoint, perch: CGPoint?, size: Double, yaw: Double,
                       screen: CGRect, avoid: CGRect?, landmarks: TouchLandmarks?,
                       pose: Pose, stamina: Double, tired: Bool, engaged: Bool,
                       available: Bool, canTouch: Bool, settled: Bool, input: Bool,
                       canChoose: Bool, click: Bool = false) {
        let dt = min(0.10,max(0,elapsed))
        if lastChoice == nil { lastChoice = now; since = now }
        memory.age(at:now)
        let d = hypot(pointer.x-center.x,pointer.y-center.y)/size
        let sleeping = pose == .sleep || pose == .lie
        if travel > max(0.01,dt*size*0.10) { lastMove = now }
        activeTime = max(0,now-since)
        let contactAllowed = available && canTouch && !input && elapsed <= 0.28
        let touch = sense.sample(now:now,pointer:pointer,center:center,size:size,yaw:yaw,
                                 enabled:contactAllowed,resting:settled || holds,landmarks:landmarks)
        let stroking = touch.stroking || touch.rough
        emotion.settle(elapsed,quiet:!stroking && now-memory.lastContact > 0.34,asleep:sleeping,playing:engaged)
        if resumed && available {
            resumed = false
            choose(.alone,now:now,point:pointer)
            facing = yaw
        }
        if !available {
            if intent.reserved { resumed = true }
            else if holds { choose(.follow,now:now,point:pointer) }
            return
        }
        let exhausted = tired || stamina <= 0.23
        let from = hypot(pointer.x-anchor.x,pointer.y-anchor.y)/size
        if click && intent == .follow && settled && !sleeping && !engaged &&
            (carry.irritation > 0.43 || (exhausted && carry.comfort > 0.81)) {
            facing = yaw; side = pointer.x < center.x ? -1 : 1
            choose(.ignore,now:now,point:pointer)
            return
        }
        if input && !intent.reserved && intent != .ignore {
            if holds { choose(.follow,now:now,point:pointer) }
            return
        }
        if touch.approaching { lastApproach = now }
        if touch.intrusion { memory.intrusion(at:now) }

        if intent.reserved {
            // A renewed approach must be made by the pointer. Teemo walking
            // past a parked cursor cannot cause a second flight.
            if d > 0.76 { crowded = true }
            if crowded && d < 0.52 && from > 0.46 && now-lastMove < 0.12 &&
                (touch.approaching || touch.zone != nil) && contactAllowed {
                chased = true
            }
            if intent.traveling {
                if intent == .flee && activeTime < 0.40 { chased = false }
                if let target, hypot(center.x-target.x,center.y-target.y)<0.7 || activeTime > 8 {
                    choose(.alone,now:now,point:pointer)
                    facing = center.x > pointer.x ? 1.23 : -1.23
                }
                return
            }
            if chased && now-lastTurn > 0.26 {
                chased = false
                leave(now:now,from:center,pointer:pointer,screen:screen,size:size,yaw:yaw,
                      avoid:avoid,fast:!exhausted,chased:true)
                return
            }
            if intent == .alone {
                if carry.spaceRemaining <= 0 && carry.irritation < 0.33 {
                    choose(.watch,now:now,point:pointer)
                }
                return
            }
            if activeTime > 1.22 {
                // Stop at the owner's side. A moving pointer cannot keep
                // dragging the end point of this walk around the screen.
                if now-lastMove > 0.48, let perch, !exhausted,
                   carry.affection+carry.curiosity > 0.75, d < 9 && d > 0.95 {
                    // Approach a little closer than the usual following
                    // distance. Leave room for the pointer and nearby UI.
                    let reach = CGPoint(x:perch.x*0.78+pointer.x*0.22,y:perch.y*0.78+pointer.y*0.22)
                    let safe = screen.insetBy(dx:size/2,dy:size/2).contains(reach) &&
                        avoid?.insetBy(dx:-size/2,dy:-size/2).contains(reach) != true
                    choose(.returnToOwner,now:now,point:pointer,goal:safe ? reach : perch)
                } else if activeTime > 3.2 {
                    lastChoice = now
                    choose(.follow,now:now,point:pointer)
                }
            }
            return
        }
        if intent == .returnToOwner {
            if from > 0.9 || activeTime > 16 {
                lastChoice = now
                choose(.follow,now:now,point:pointer)
            } else if let target, hypot(center.x-target.x,center.y-target.y)<0.7 {
                emotion.levels.wary = false
                side = pointer.x < center.x ? -1 : 1
                facing = side*0.36
                choose(.invite,now:now,point:pointer)
            }
            return
        }
        if intent == .startle {
            if activeTime > 0.54 {
                if stroking || touch.intrusion {
                    leave(now:now,from:center,pointer:pointer,screen:screen,size:size,yaw:yaw,
                          avoid:avoid,fast:false,chased:false)
                } else { choose(.follow,now:now,point:pointer) }
            }
            return
        }
        if intent == .play || intent == .ignore {
            if from > 0.95 || activeTime > (intent == .play ? 1.32 : 0.82) {
                choose(.follow,now:now,point:pointer)
            }
            return
        }
        if !contactAllowed {
            if holds { choose(.follow,now:now,point:pointer) }
            return
        }
        if touch.startled && settled && (!intent.receptive || intent == .inspect) && !sleeping {
            emotion.surprise()
            side = touch.side; facing = yaw
            choose(.startle,now:now,point:pointer)
            return
        }
        if intent == .lounge && (from > 0.75 || activeTime > 3.1) {
            choose(.follow,now:now,point:pointer)
        }
        if (intent == .follow || intent == .lounge) && settled &&
            (touch.approaching || touch.intrusion) {
            if pose == .groom || sleeping { lastAttention = now }
            rousing = sleeping
            side = touch.side
            if !isReclining { facing = min(0.38,max(-0.38,yaw)) }
            releaseAt = now+0.36
            choose(.inspect,now:now,point:pointer)
        }
        if intent.receptive || intent == .lounge {
            if let hit = touch.zone {
                zone = hit
                if travel > max(0.02,0.08*size*dt) && (now-lastApproach < 0.9 || d < 0.38) { releaseAt = max(releaseAt,now+0.42) }
            }
            if stroking {
                var stroke = touch
                stroke.zone = stroke.zone ?? zone
                if isReclining && (zone == .belly || zone == .back) { stroke.zone = .belly; zone = .belly }
                let interrupted = pose == .groom || sleeping || now-lastAttention < 1.8
                memory.touch(dt,at:now,interrupted:interrupted)
                emotion.contact(stroke,seconds:dt,stamina:stamina,memory:memory)
                releaseAt = now+0.68
                if intent != .warn && intent != .enjoy { choose(.enjoy,now:now,point:pointer) }
            }
            if touch.intrusion && memory.approaches > 1 {
                emotion.levels.irritation = min(1,carry.irritation+0.21)
                releaseAt = now+0.68
            }
            if intent != .warn && carry.irritation >= 0.55 && (stroking || touch.intrusion) {
                if now-warnedAt > 4.0 { warnedAt = now }
                choose(.warn,now:now,point:pointer)
                releaseAt = now+0.94
            }
            // Repeated withdrawals must not restart the entire warning.
            if intent == .warn && now-warnedAt > 0.82 &&
                (stroking || touch.intrusion) && carry.irritation > 0.78 {
                leave(now:now,from:center,pointer:pointer,screen:screen,size:size,yaw:yaw,
                      avoid:avoid,fast:false,chased:false)
                return
            }
            if intent == .invite {
                if activeTime > 2.9 || d > 1.30 { choose(.follow,now:now,point:pointer) }
            } else if intent != .lounge && !stroking && (d > 0.91 || now > max(releaseAt,lastApproach+0.24)) {
                choose(.follow,now:now,point:pointer)
            }
            return
        }
        if pose == .groom || sleeping { lastAttention = now }
        guard canChoose, settled, !sleeping, pose != .groom, !exhausted,
              now-lastMove > 0.56, d > 0.52, d < 1.20 else { return }
        // Scores are stable for one decision window. Variations are
        // deterministic so a trace can be replayed at any refresh rate.
        let p = emotion.character
        if carry.arousal > 0.71-0.20*p.playfulness && stamina > 0.65 && now-lastPlay > 34 && now-memory.lastContact > 6 {
            lastPlay = now
            facing = yaw; side = touch.side
            choose(.play,now:now,point:pointer)
        } else if now-(lastChoice ?? now) > 31+11*p.independence && carry.irritation < 0.20 {
            lastChoice = now
            choices += 1
            side = touch.side; facing = side*0.54
            let seek = carry.affection+0.52*carry.curiosity+0.12*cos(Double(choices)*2.9)
            let rest = p.laziness*carry.comfort+0.26
            choose(seek >= rest ? .invite : .lounge,now:now,point:pointer)
        }
    }

    private mutating func leave(now: Double, from center: CGPoint, pointer: CGPoint, screen: CGRect,
                                size: Double, yaw: Double, avoid: CGRect?, fast: Bool, chased: Bool) {
        let distance = size*(fast ? 4.25+min(1,emotion.levels.arousal) : 1.94)
        let goal = PersonalSpace.refuge(from:center,pointer:pointer,screen:screen,size:size,
                                        distance:distance,yaw:yaw,avoid:avoid)
        memory.retreat(at:now,chased:chased)
        emotion.separate(chased:chased,repeats:memory.retreatCount)
        self.chased = false; crowded = false; warnedAt = -.infinity
        choose(fast ? .flee : .sidestep,now:now,point:pointer,goal:goal)
    }
}
