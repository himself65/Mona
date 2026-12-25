import CoreGraphics
import Foundation

enum Pose: String, CaseIterable {
    case idle, walk, run, sniff, sit, left, right, both, yarn, roll, lie, sleep, stretch, meow, purr, dizzy
    case creep, trot, sprint, brake, pivot, groom, loading, wake

    static let groomYaw = 0.21

    var isGait: Bool { self == .creep || self == .walk || self == .trot || self == .run || self == .sprint }

    var clip: (frames: Int, seconds: Double, loop: Bool) {
        switch self {
        case .creep: return (24,1.32,true)
        case .trot: return (16,0.55,true)
        case .sprint: return (12,0.32,true)
        case .brake: return (12,0.32,false)
        case .pivot: return (12,0.27,false)
        case .groom: return (192,9.6,false)
        case .idle: return (32,4.0,true)
        case .loading: return (32,3.2,true)
        case .wake: return (42,2.8,false)
        case .walk: return (16,0.72,true)
        case .run: return (12,0.44,true)
        case .sniff: return (20,1.05,false)
        case .left,.right: return (16,0.42,false)
        case .both: return (20,0.52,false)
        case .yarn: return (16,0.72,true)
        case .roll: return (24,0.64,true)
        case .sleep: return (32,3.6,true)
        case .stretch: return (24,2.8,true)
        case .meow: return (28,1.1,false)
        case .dizzy: return (48,3.6,false)
        case .sit: return (32,4.0,true)
        case .purr: return (40,2.6,false)
        case .lie: return (32,2.1,false)
        }
    }
}

/// One observation per frame. The input never selects a pose directly.
enum Interest: String, CaseIterable {
    case plain, text, link, help, crosshair, palm, grab, resize, forbidden, copy
    case close, minimize, zoom, menu, dock, button, icon, app

    var quiet: Bool {
        switch self {
        case .text, .crosshair, .grab, .resize, .forbidden, .copy, .close, .minimize, .zoom, .menu:
            return true
        default: return false
        }
    }

    var pose: Pose {
        switch self {
        case .text, .menu, .help, .crosshair, .app: return .sit
        case .icon, .link: return .sniff
        case .palm: return .purr
        case .grab, .close, .forbidden: return .brake
        case .resize: return .stretch
        case .minimize: return .lie
        case .zoom, .copy: return .both
        case .button: return .right
        case .dock: return .left
        case .plain: return .idle
        }
    }

    var duration: Double {
        switch self {
        case .text, .crosshair, .menu: return 1.65
        case .help, .minimize: return 1.32
        case .app: return 0.90
        case .grab, .forbidden, .close: return 0.62
        default: return pose.clip.seconds
        }
    }
}

/// Raw values are the live rig's gesture channel. Ordinary single clicks
/// continue to play immediately, independently of this longer phrase.
enum Trick: Int, CaseIterable {
    case none = 0, knead, peek, catchAir, dance, hug, bounce, flop
    var title: String {
        switch self {
        case .none: return ""
        case .knead: return String(localized: "Knead")
        case .peek: return String(localized: "Peekaboo")
        case .catchAir: return String(localized: "Air Swat")
        case .dance: return String(localized: "Wiggle")
        case .hug: return String(localized: "Hug")
        case .bounce: return String(localized: "Bounce")
        case .flop: return String(localized: "Roll Over")
        }
    }
    var duration: Double {
        switch self {
        case .none: return 0
        case .knead, .flop: return 1.55
        case .peek: return 1.45
        case .catchAir: return 1.05
        case .dance: return 1.65
        case .hug: return 1.50
        case .bounce: return 0.78
        }
    }
    var base: Pose {
        switch self {
        case .peek, .catchAir, .hug, .flop: return .sit
        default: return .idle
        }
    }
}

/// One layer of the actual on-screen pose. Capturing the channels separately
/// lets an interruption continue a half-finished turn, blink, or paw stroke.
struct PoseSample: Hashable {
    let pose: Pose
    var time: Double
    let weight, yaw, spin: Double
    let motion, look, action, scroll: SIMD4<Float>
    let edge: Float
    let expression: Expression
    init(_ m: Moment) {
        pose = m.pose; time = m.time; weight = m.blend; yaw = m.yaw; spin = m.spinSign
        motion = .init(Float(m.strideScale),Float(m.lift),Float(m.bank),Float(m.confusion))
        look = .init(Float(m.turnPhase),m.gaze.x,m.gaze.y,m.gaze.z)
        action = .init(m.pounce,Float(m.trick.rawValue),Float(m.trickPhase),Float(m.trickSide))
        scroll = m.scroll
        edge = m.edgeLeap
        expression = m.expression
    }
}

struct Moment {
    var pose: Pose
    var time: Double
    var facingLeft: Bool
    /// Radians from front (down-screen). Positive turns toward screen right.
    var yaw: Double = 0
    var source: [PoseSample] = []
    var previous: Pose? = nil
    var previousTime: Double = 0
    var blend: Double = 1
    var strideScale: Double = 1
    var lift: Double = 0
    var bank: Double = 0
    var confusion: Double = 0
    var circling: Bool = false
    var spinSign: Double = 1
    var turnPhase: Double = 0
    var interest: Interest = .plain
    var emphasis: Double = 0
    /// Local head yaw, pitch and roll, in radians.
    var gaze = SIMD3<Float>.zero
    /// Signed horizontal and vertical attention, paw lift, and leading side.
    var scroll = SIMD4<Float>.zero
    var expression = Expression()
    var touchPresence = 0.0
    var treatPoint: CGPoint?
    var edgeLeap: Float = -1
    var edgeHeight: Double = 0
    var pounce: Float = -1
    var hunt = Motion.Hunt.tracking
    var huntTime = 0.0
    var trick = Trick.none
    var trickPhase = 0.0
    var trickSide = 1.0
}

/// Screen-space path and skeletal pose for a single crossing sample.
/// The panel is pinned to this display, even when the body is already outside.
struct EdgeFrame {
    let screen, visible: CGRect
    let center: CGPoint
    let moment: Moment
    let carry: Motion.Carry
}

private func bound(_ v: Double, _ a: Double = 0, _ b: Double = 1) -> Double { min(b, max(a, v)) }
private func smooth(_ t: Double) -> Double {
    let u = bound(t)
    return u*u*(3 - 2*u)
}
private func angle(_ a: Double) -> Double { atan2(sin(a), cos(a)) }
private func distance(_ p: CGPoint, _ q: CGPoint) -> Double { hypot(q.x - p.x, q.y - p.y) }
private extension Pose {
    var paw: Bool { self == .left || self == .right || self == .both }
    var atRest: Bool { self == .sit || self == .groom || self == .lie || self == .sleep }
}

/// Pointer coordinates are AppKit points, with the y axis up. All clocks run
/// on monotonic seconds. No system calls are needed to replay an input trace.
struct Motion {
    // Automatic counts grooming separately from the usual idle-to-nap delay.
    // Positive values are fixed deadlines. Zero disables idle naps.
    static let automaticNap = -1.0
    private static let usualNap = 4.3

    /// Only durable physical and emotional state crosses displays. Input history, windows,
    /// queued clicks and unfinished gestures belong to the source computer.
    struct Carry: Codable {
        let stamina, attention: Double
        var phase: Double
        let exhausted: Bool
        var mood: MoodCarry? = nil
        var valid: Bool { [stamina,attention,phase].allSatisfy { (0...1).contains($0) } && (mood?.valid ?? true) }
    }
    var carry: Carry { Carry(stamina:stamina,attention:attention,phase:phase,exhausted:exhausted,mood:social.carry) }
    mutating func adopt(_ value:Carry) {
        guard value.valid else { return }
        self = Motion()
        stamina = value.stamina
        attention = value.attention
        phase = value.phase
        exhausted = stamina<=0.18 || (value.exhausted && stamina<0.47)
        restArmed = !exhausted
        social.restore(value.mood)
    }

    var displayMoment: Moment { current }

    /// Run the crossing instead of ordinary pursuit. Seed pursuit at the
    /// current point, so a landing or an aborted run has no snap or stale aim.
    @discardableResult
    mutating func cross(_ sample:EdgeFrame, now:Double, mouse:CGPoint, screen:CGRect,
                        size:Double) -> (center:CGPoint, moment:Moment) {
        let old = center
        let delta = frame.map { $0.screen == screen ? now-$0.time : 0 } ?? 0
        adopt(sample.carry)
        social.restore(sample.carry.mood,elapsed:min(0.1,max(0,delta)))
        let pose = sample.moment
        center = sample.center
        yaw = pose.yaw; heading = yaw
        current = pose
        activity = now; began = now-pose.time; anchor = mouse
        frame = (now,mouse,screen)
        sight.reset(mouse,now)
        orbit.suppress(mouse,now)
        enter(pose.pose.isGait ? .locomotion:.interaction,now)
        if delta>0 && delta<=0.2 {
            bodyVelocity = CGPoint(x:(center.x-old.x)/delta,y:(center.y-old.y)/delta)
        }
        let room = screen.insetBy(dx:min(size,screen.width)/2,dy:min(size,screen.height)/2)
        pursuit.move(&center,target:sample.center,lock:nil,screen:room,now:now,dt:0,size:size,
                     snap:true,resetHistory:true,stamina:stamina,tired:exhausted,attention:attention,
                     hold:false,exact:true)
        // Pursuit normally confines the center to the work area. The edge
        // renderer instead clips exactly at the physical display boundary.
        center = sample.center
        return (center,current)
    }

    /// Independent from the locomotion state. A glance may finish before
    /// inertia is spent, and seeing the pointer again is not a teleport.
    enum Hunt: String, CaseIterable {
        case tracking, checking, searching, spotted, pouncing
        var looking: Bool { self == .checking || self == .searching }
    }

    private struct Sight {
        var phase = Hunt.tracking
        var since = 0.0
        var lastSeen: CGPoint?
        var aim: Double?
        var glance = SIMD3<Float>.zero
        var progress = 0.0
        var landing: CGPoint?
        var nextJump = -100.0
        private var heading = 0.0
        private var side = 1.0
        private var span = 1.0
        private var visibleSince: Double?
        private var rearm = -100.0
        private var samples: [(time:Double, point:CGPoint)] = []

        mutating func reset(_ point:CGPoint, _ now:Double) {
            phase = .tracking
            lastSeen = point
            samples.removeAll(keepingCapacity:true)
            aim = nil; landing = nil; glance = .zero
            visibleSince = nil; progress = 0
            rearm = now+0.18
        }

        mutating func leap(_ point:CGPoint, from body:CGPoint,
                           size:Double, now:Double) -> Bool {
            let d = distance(body,point)
            guard now >= nextJump, d>max(49,1.20*size) else { return false }
            reset(point,now)
            // Land on the near side, even when the usual perch is beyond
            // the click. The same acceleration limits apply during flight.
            let reach = d - max(0.76*size,21+0.33*size)
            let k = min(reach,size*1.68,Motion.maxSpeed(for:size)*0.22)/d
            landing = CGPoint(x:body.x+(point.x-body.x)*k,y:body.y+(point.y-body.y)*k)
            aim = atan2(point.x-body.x,body.y-point.y)
            phase = .pouncing; since = now; nextJump = now+0.78
            return true
        }

        mutating func scan(_ point:CGPoint, from body:CGPoint, yaw:Double, gaze:Double,
                           now:Double, size:Double, enabled:Bool) {
            if phase == .pouncing {
                progress = bound((now-since)/0.55)
                if progress>=1 { reset(point,now) }
                return
            }
            guard enabled else { reset(point,now); return }
            let bearing = atan2(point.x-body.x,body.y-point.y)
            let offset = abs(angle(bearing-yaw-gaze))
            let range = distance(point,body)
            if phase == .spotted {
                progress = bound((now-since)/0.21)
                lastSeen = point
                if progress>=1 { reset(point,now); rearm = now+1.25 }
                return
            }
            if phase == .tracking {
                // Integrate a short arc of the mouse path, not just the last
                // event. This gives the same threshold on 30 and 120 Hz panels.
                samples.removeAll { now-$0.time > 0.145 }
                if let old = samples.first, now >= rearm, range > max(40,0.72*size),
                   offset > 2.05, distance(old.point,point)>max(56,0.71*size),
                   abs(angle(bearing-atan2(old.point.x-body.x,body.y-old.point.y))) > 1.20 {
                    phase = .checking
                    since = now; heading = yaw
                    lastSeen = old.point
                    samples.removeAll(keepingCapacity:true)
                    // Seed once at the loss, keeping replays deterministic.
                    // Subsequent looks do not depend on the hidden target.
                    side = sin(now*47.8+body.y*0.031) > 0 ? 1 : -1
                    span = 1+0.18*cos(now*25.7+body.x*0.06)
                } else {
                    lastSeen = point
                    samples.append((now,point))
                    if samples.count>48 { samples.removeFirst() }
                    return
                }
            }
            let t = now-since
            phase = t<0.17 ? .checking : .searching
            progress = bound(t/2.18)
            // A beat of uncertainty, a short glance, then a wide sweep and
            // a second look over the opposite shoulder. Eyes lead the feet.
            let a = smooth((t-0.14)/0.24)
            let b = smooth((t-0.50)/0.42)
            let c = smooth((t-1.13)/0.49)
            let d = smooth((t-1.78)/0.38)
            let look = side*(0.82*span*a-(0.82*span+1.72)*b+3.36*c-1.64*d)
            aim = angle(heading+look)
            let dart = side*(smooth((t-0.06)/0.15)-2*smooth((t-0.43)/0.17)+2*smooth((t-1.05)/0.16)-smooth((t-1.69)/0.21))
            glance = SIMD3(Float(0.46*dart),Float(0.11+0.14*cos(t*8)),Float(0.22*dart))
            let inView = offset < 1.14 || range < 0.4*size
            if !inView { visibleSince = nil }
            else if visibleSince == nil { visibleSince = now }
            // Bound the search if the mouse is deliberately kept behind her.
            if t>=2.18 || (t>=0.18 && now-(visibleSince ?? now)>0.045) {
                phase = .spotted
                since = now; progress = 0
                lastSeen = point
                aim = bearing; glance = SIMD3(0,0.24,0)
            }
        }
    }

    private var sight = Sight()
    private var clickPoint: (point:CGPoint, time:Double)?
    /// Capture clicks that begin and end between frames.
    mutating func click(at point:CGPoint, now:Double) {
        guard den == .away,point.x.isFinite,point.y.isFinite,now.isFinite,reaction?.pose != .dizzy else { return }
        rhythm.tap(.left,at:point,now:now)
        clickPoint = (point,now)
    }

    /// Bed rest is separate from a nap. Only a recall releases this pause.
    /// Both voluntary and requested trips use the same movement and stamina.
    enum Den: String {
        case away, returning, settling, asleep, emerging
        var title: String {
            switch self {
            case .away: return String(localized: "Following you")
            case .returning: return String(localized: "Going to bed")
            case .settling: return String(localized: "Settling in")
            case .asleep: return String(localized: "Asleep in bed")
            case .emerging: return String(localized: "Stretching")
            }
        }
        var occupied: Bool { self == .settling || self == .asleep || self == .emerging }
    }

    private var den = Den.away
    private var denSince = 0.0
    // Pick a pace once. Recovering a little energy on the way home
    // should never make the last few steps turn into a chase.
    private var wearyReturn = false
    private var restRequested = false
    private var recallRequested = false
    private var restArmed = true

    mutating func rest() {
        restRequested = true
        recallRequested = false
    }
    mutating func recall() {
        recallRequested = true
        restRequested = false
    }

    private mutating func visitBed(_ bed:CGPoint, now:Double, mouse:CGPoint, screen:CGRect, size:Double,
                                   dt:Double, elapsed:Double, snap:Bool, automatic:Bool) -> Bool {
        if stamina>=0.47 { restArmed = true }
        if recallRequested {
            recallRequested = false
            // A short nap need not have refilled the stamina bar. Do not send
            // her straight back until she has recovered and tired again.
            if exhausted { restArmed = false }
            if den == .returning { den = .away }
            else if den == .asleep || den == .settling {
                den = .emerging
                denSince = now
            }
        }
        let tired = automatic && restArmed && exhausted && reaction == nil && orbit.center == nil &&
            sight.phase != .pouncing && held == 0 && !quietPress && cue == nil && wake == nil && now>=recoveryEnd
        if (den == .away && (tired || restRequested)) || (restRequested && den == .emerging) {
            restRequested = false
            restArmed = false
            den = .returning
            wearyReturn = exhausted
            pursuit = Pursuit()
            lift = 0
            wash = nil
            denSince = now
            reaction = nil; wake = nil; cue = nil; paw = nil; clickPoint = nil
            taps.removeAll(keepingCapacity:true)
            dragOrigin = nil; dragging = false; quietPress = false; held = 0
            shake = Shake(); orbit.clear(); wheel = Wheel()
            notice = Notice(); sight.reset(mouse,now)
            rhythm.clear(); requestedTrick = nil
            pivot = -100; brake = -100; recoveryEnd = -100
            confusion = 0; gaze = .zero
        }
        guard den != .away else { return false }
        restRequested = false
        anchor = mouse; activity = now; velocity = .zero
        if den == .emerging && now-denSince>=1.12 {
            den = .away
            sight.reset(mouse,now)
            orbit.suppress(mouse,now)
            return false
        }
        let previous = center
        // Clamp the same way that pursue() clamps a live target. In particular
        // a large cat on a narrow display must still be able to reach its bed.
        let l = screen.insetBy(dx:min(size,screen.width)/2,dy:min(size,screen.height)/2)
        let goal = CGPoint(x:bound(bed.x,l.minX,l.maxX),y:bound(bed.y,l.minY,l.maxY))
        if den == .returning && !snap {
            pursuit.walkHome(&center, goal:goal, size:size, weary:wearyReturn, age:now-denSince, dt:dt)
            if let direction = pursuit.heading { heading = direction }
            lastTravel = now
        } else {
            center = goal
        }
        bodyVelocity = snap || elapsed<=0 ? .zero :
            CGPoint(x:(center.x-previous.x)/elapsed,y:(center.y-previous.y)/elapsed)
        if den == .returning && (snap || !pursuit.active) {
            den = .settling
            denSince = now
        }
        if den == .settling && now-denSince>=1.20 {
            den = .asleep
            denSince = now
        }
        let age = now-denSince
        let pose: Pose
        let clock: Double
        let facing = goal.x > screen.midX ? -0.45 : 0.45
        homeYaw = facing
        switch den {
        case .returning:
            enter(exhausted ? .fatigued : .locomotion,now)
            pose = .walk
            // Keep each planted paw fixed to the ground even in the final
            // half step. Use the rig's walking stride, never the chase clock.
            let pace = pursuit.speed/max(1,pursuit.limit)
            strideScale = 0.80 + (wearyReturn ? 0.20 : 0.35)*pace
            let stride = size*Self.walkLength/3.86*strideScale
            phase = (phase+distance(previous,center)/stride).truncatingRemainder(dividingBy:1)
            clock = phase * pose.clip.seconds
        case .settling:
            enter(.resting,now)
            pose = .lie
            clock = bound(age/1.20)*pose.clip.seconds
        case .asleep:
            enter(.sleeping,now)
            pose = .sleep
            clock = age
        case .emerging:
            enter(.waking,now)
            pose = .wake
            clock = bound(age/1.12)*pose.clip.seconds
        case .away: return false
        }
        if den.occupied { lift = 0; strideScale = 1 }
        orient(goal,now:now,dt:dt,next:pose,snap:snap,facingTarget:den.occupied ? facing:nil)
        current = present(pose,time:clock,now:now,snap:snap)
        if den == .returning {
            current.gaze.y = wearyReturn ? -0.17 : -0.08
        }
        return true
    }

    enum State: String, CaseIterable {
        case resting, locomotion, interaction, circling, dizzy, recovering, sleeping, waking, fatigued
        var title: String {
            switch self {
            case .resting: return String(localized: "Resting")
            case .locomotion: return String(localized: "Following")
            case .interaction: return String(localized: "Playing")
            case .circling: return String(localized: "Puzzled")
            case .dizzy: return String(localized: "Dizzy")
            case .recovering: return String(localized: "Recovering")
            case .sleeping: return String(localized: "Napping")
            case .waking: return String(localized: "Waking up")
            case .fatigued: return String(localized: "Tired")
            }
        }
    }
    struct Snapshot {
        let state: State
        let den: Den
        let trick: Trick
        let hunt: Hunt
        let lastSeen: CGPoint?
        let enteredAt: Double
        let position, velocity: CGPoint
        let yaw, stamina, attention, confusion, cooldown: Double
        let speedLimit:Double
        let target:CGPoint
        let heading, spin, stepPhase, strideScale, lift, bank, turnPhase: Double
        let exhausted: Bool
        let locked: Bool
        let pose: Pose
        let gait: Pose?
        let social: SocialStatus
    }
    private var social = SocialBrain()
    private var treat: Treat?
    private var wasFeeding = false
    var isFeeding: Bool { treat != nil }

    mutating func offerTreat(at point: CGPoint, now: Double, screen: CGRect, size: Double) {
        guard frame != nil, den == .away, !social.intent.reserved, reaction == nil,
              now.isFinite, point.x.isFinite, point.y.isFinite, size.isFinite, size > 0 else { return }
        cue = nil; wake = nil; rhythm.clear(); clickPoint = nil; paw = nil
        treat = Treat()
        treat?.offer(at:point,now:now,center:center,size:size,screen:screen)
        wasFeeding = false
    }

    private var state = State.resting
    private var enteredAt = 0.0
    private var stamina = 1.0
    private var exhausted = false
    private var attention = 1.0
    private var bodyVelocity = CGPoint.zero
    private var recoveryEnd = -100.0
    private var socialStatus: SocialStatus {
        var value = social.status(pose:current.pose,tired:exhausted,den:den)
        if let treat {
            value.snacking = true
            value.seconds = max(0,(frame?.time ?? treat.offered)-treat.offered)
            value.mood = current.pose == .sniff || current.treatPoint == nil ? .content : .curious
        }
        return value
    }

    var snapshot: Snapshot {
        Snapshot(state:state,den:den,trick:rhythm.active,hunt:sight.phase,lastSeen:sight.lastSeen,enteredAt:enteredAt,position:center,velocity:bodyVelocity,
                 yaw:yaw,stamina:stamina,attention:attention,confusion:confusion,
                 cooldown:max(0,cooldown-(frame?.time ?? 0)),
                 speedLimit:pursuit.limit,target:pursuit.goal,
                 heading:heading,spin:spin,stepPhase:phase,strideScale:strideScale,
                 lift:lift,bank:bank,turnPhase:turnPhase,exhausted:exhausted,
                 locked:state == .dizzy || state == .circling || reaction?.pose == .purr,
                 pose:current.pose,gait:current.pose.isGait ? current.pose : nil,
                 social:socialStatus)
    }

    private mutating func energy(_ elapsed: Double) {
        // Charge for the behaviour actually played in the previous interval.
        // Use different exhaustion and recovery thresholds to avoid flicker.
        let perSecond: Double
        switch state {
        case .sleeping: perSecond = den == .asleep ? 0.10 : 0.35
        case .resting: perSecond = den == .settling ? 0.055 : 0.20
        case .dizzy: perSecond = 0.04
        case .recovering, .waking: perSecond = 0.10
        case .circling: perSecond = -0.09
        case .fatigued: perSecond = 0.028
        case .interaction:
            switch rhythm.active {
            case .dance, .bounce, .flop: perSecond = -0.074
            case .catchAir, .hug: perSecond = -0.032
            case .knead, .peek: perSecond = 0.05
            case .none: perSecond = 0.025
            }
        case .locomotion:
            switch current.pose {
            case .sprint: perSecond = -0.135
            case .run: perSecond = -0.058
            case .trot, .pivot: perSecond = -0.026
            default: perSecond = 0.018
            }
        }
        // A paused display link or a suspended machine is time off the chase.
        let active = elapsed > 0.30 ? 0.10 : elapsed
        stamina = bound(stamina + active*perSecond + (elapsed-active)*0.20)
        if stamina <= 0.18 { exhausted = true }
        if stamina >= 0.47 { exhausted = false }
    }

    private mutating func enter(_ next: State,_ now: Double) {
        guard state != next else { return }
        switch state {
        case .waking: wake = nil
        case .circling:
            // An unfinished, interrupted loop must be immediately retryable.
            if next == .dizzy { orbit.pause(now) } else { orbit.clear() }
        case .recovering: recoveryEnd = -100
        default: break
        }
        state = next; enteredAt = now
        switch next {
        case .dizzy, .circling:
            brake = -100; pivot = -100
            paw = nil; taps.removeAll(keepingCapacity:true)
            wheel = Wheel()
        case .sleeping:
            shake = Shake(); orbit.clear()
            velocity = .zero
        case .recovering: wake = nil
        default: break
        }
    }

    private var frame: (time: Double, mouse: CGPoint, screen: CGRect)?
    private var center = CGPoint.zero
    private var preferLeft = false
    private var pursuit = Pursuit()
    private var notice = Notice()
    private var gaze = SIMD3<Float>.zero
    private var homeYaw: Double?
    private var velocity = CGPoint.zero
    private var heading = -0.68
    private var yaw = -0.68
    private var spin = 0.0
    private var bank = 0.0
    private var turnSide = 0.0
    private var lastTravel = -100.0
    private var pivot = -100.0
    private var brake = -100.0
    private var phase = 0.0
    private var turnPhase = 0.0
    private var strideScale = 1.0
    private var lift = 0.0
    private var activity = 0.0
    // Each excerpt begins and ends near a seated pose. Play it at the
    // recorded speed even when there is only time to wash one ear.
    private enum Wash: CaseIterable {
        case full, rightEar, coat, leftEar

        var range: Range<Double> {
            switch self {
            case .full: return 0..<Pose.groom.clip.seconds
            case .rightEar: return 2.24..<3.96
            case .coat: return 5.94..<Pose.groom.clip.seconds
            case .leftEar: return 4.01..<5.93
            }
        }
        var duration: Double { range.upperBound - range.lowerBound }
    }
    private var wash: Wash?
    private var washYaw = Pose.groomYaw
    private var washIndex = 0
    private var groomReady = -Double.infinity

    private var anchor = CGPoint.zero
    private var wake: (start: Double, origin: CGPoint, quick: Bool, offset: Double)?
    /// Clicks cause an immediate paw tap. In parallel, keep a bounded history
    /// of recent down edges so a third click can change the ending of a phrase.
    private struct Rhythm {
        struct Beat {
            let time: Double
            let pose: Pose
        }
        var beats: [Beat] = []
        var anchor: CGPoint?
        var hold: Double?
        var chord: Double?
        var release: Trick = .none
        var active: Trick = .none
        var began = 0.0
        var side = 1.0
        var rearm = 0.0
        var progress = 0.0

        mutating func clear() {
            beats.removeAll(keepingCapacity:true)
            anchor = nil; hold = nil; chord = nil
            active = .none; release = .none; progress = 0
        }

        mutating func tap(_ pose:Pose, at point:CGPoint?, now:Double) {
            if active != .none { clear(); rearm = now+0.20 }
            guard now>=rearm else { return }
            if let last = beats.last, now-last.time>0.32 { clear() }
            if let anchor, let point, distance(anchor,point)>23 { clear() }
            if anchor == nil { anchor = point }
            if pose == .both { beats.removeAll(keepingCapacity:true); return }
            if beats.count == 6 { beats.removeFirst() }
            beats.append(Beat(time:now,pose:pose))
        }

        private func ending() -> Trick {
            if release != .none { return release }
            guard beats.count >= 3 else { return .none }
            // Six clicks in a second is quick, but still possible on a trackpad.
            if beats.count>=6, let last = beats.last, last.time-beats[0].time <= 1,
               beats.allSatisfy({ $0.pose == .left }) { return .flop }
            let final = beats.suffix(3).map { $0.pose }
            if final[0] == final[1] {
                if final[1] != final[2] { return .catchAir }
                return final[2] == .left ? .knead : .peek
            }
            if beats.count >= 4 && beats[beats.count-4].pose != final[0] && final[0] == final[2] {
                return .dance
            }
            return .none
        }

        mutating func tick(_ now:Double, point:CGPoint, mask:Int, blocked:Bool, demo:Trick?) {
            if blocked { clear(); return }
            if let anchor, distance(anchor,point)>23 { clear() }
            if active != .none {
                progress = bound((now-began)/active.duration)
                if progress >= 1 || mask != 0 { clear() }
                if demo == nil { return }
            }
            if demo == nil && now < rearm { return }
            if mask == 3 {
                if chord == nil { chord = now }
                hold = nil; release = .none
            } else if mask == 1 && chord == nil {
                if hold == nil { hold = now }
            } else if mask == 0 {
                if let chord, now-chord >= 0.065 { release = .hug }
                else if let hold, now-hold>=0.62 && now-hold<3.0 { release = .bounce }
                hold = nil; chord = nil
            } else { hold = nil }
            let silence = now-(beats.last?.time ?? now)
            guard demo != nil || (mask == 0 && (release != .none || silence>=0.235)) else { return }
            let next = demo ?? ending()
            if next == .none {
                if silence>0.32 { clear() }
                return
            }
            let last = beats.last?.pose
            clear()
            side = last == .left ? -1:1
            active = next
            began = now; anchor = point
            rearm = now+next.duration+0.25
        }
    }
    private var rhythm = Rhythm()
    private var requestedTrick: Trick?

    /// An explicit demonstration does not manufacture mouse events.
    mutating func perform(_ trick:Trick, now:Double) {
        guard den == .away, now.isFinite, reaction == nil, trick != .none else { return }
        requestedTrick = trick
        activity = now
    }

    private var held = 0
    private var quietPress = false
    private var draggedThisPress = false
    private var dragOrigin: CGPoint?
    private var dragging = false
    private var paw: (pose: Pose, start: Double, length: Double)?
    private var taps: [Pose] = []
    private var lastPress: (pose: Pose, time: Double)?
    private var cue: (pose: Pose, start: Double, end: Double)?
    private var wheel = Wheel()
    private var shake = Shake()
    private var orbit = Orbit()
    private var spinSign = 1.0
    private var confusion = 0.0
    private var reaction: (pose: Pose, start: Double, at: CGPoint, radius: Double)?
    private var cooldown = -100.0
    private var awaySince: Double?
    private var current = Moment(pose:.idle, time:0, facingLeft:true, yaw:-0.68)
    private var began = 0.0
    private var transition: (source: [PoseSample], start: Double, duration: Double)?

    init() {}

    /// Signed scroll distance, in points. Keep several deltas between refreshes.
    mutating func scroll(delta: Double, horizontal: Double = 0, now: Double) {
        guard den == .away, delta.isFinite, horizontal.isFinite, now.isFinite,
              max(abs(delta),abs(horizontal)) > 0.01, reaction?.pose != .dizzy else { return }
        wheel.add(.init(horizontal,delta), now, pose:current.pose)
    }

    mutating func trigger(_ pose: Pose, now: Double, duration: Double, pointer: CGPoint? = nil) {
        guard den == .away, now.isFinite, duration.isFinite, reaction?.pose != .dizzy else { return }
        treat = nil
        if pose.paw {
            press(pose, now, duration)
        } else {
            rhythm.clear()
            paw = nil
            taps.removeAll(keepingCapacity:true)
            wheel = Wheel()
            wake = nil
            if pose == .dizzy {
                cue = nil
                spinSign = sin(yaw)<0 ? -1 : 1
                reaction = (.dizzy,now,center,40)
                awaySince = nil
                orbit.pause(now)
            } else {
                reaction = nil
                if pose == .groom {
                    // Menu selection can move the pointer and queue a click
                    // between timer ticks. Only subsequent input cancels.
                    clickPoint = nil
                    anchor = pointer ?? frame?.mouse ?? anchor
                }
                cue = (pose, now, now + max(0, duration))
            }
        }
        activity = now
    }

    private mutating func press(_ pose: Pose, _ now: Double, _ duration: Double, record: Bool = true) {
        guard reaction?.pose != .dizzy else { return }
        if record { rhythm.tap(pose,at:frame?.mouse,now:now) }
        lastPress = (pose, now)
        cue = nil
        reaction = nil
        wake = nil
        wheel = Wheel()
        if let paw, now < paw.start + paw.length {
            if taps.count < 3 { taps.append(pose) }
            else { taps[2] = pose }
        } else {
            taps.removeAll(keepingCapacity:true)
            paw = (pose, now, max(0.35,duration))
        }
    }

    private mutating func buttons(_ mask: Int, _ mouse: CGPoint, _ now: Double) -> (Pose,Double)? {
        if reaction?.pose == .dizzy {
            held = mask; dragOrigin = nil; dragging = false
            return nil
        }
        let side: Pose = mask == 1 ? .left : mask == 2 ? .right : .both
        if mask & ~held != 0 {
            if lastPress?.pose != side || now - (lastPress?.time ?? -1) > 0.055 {
                press(side, now, side.clip.seconds)
            }
        }
        held = mask
        if mask == 1 {
            if let origin = dragOrigin {
                if distance(origin,mouse) >= 6 { dragging = true }
            } else { dragOrigin = mouse }
        } else { dragOrigin = nil; dragging = false }
        if dragging {
            paw = nil; taps.removeAll(keepingCapacity:true)
            return nil
        }
        // Give every tap a contact frame, then accelerate recovery for a burst.
        if let hit = paw, !taps.isEmpty, now - hit.start >= hit.pose.clip.seconds * 0.48 / 1.7 {
            let next = taps.removeFirst()
            paw = (next, now - 0.10 * next.clip.seconds, next.clip.seconds)
        }
        if let hit = paw {
            let age = max(0, now-hit.start)
            if age < hit.length || (mask != 0 && hit.pose == side) {
                let raised = hit.pose.clip.seconds * 0.49
                return (hit.pose, min(age * (taps.isEmpty ? 1 : 1.7),
                                      mask != 0 && hit.pose == side ? raised : hit.pose.clip.seconds))
            }
            paw = nil
        }
        return mask == 0 ? nil : (side,side.clip.seconds * 0.49)
    }

    mutating func update(now: Double, mouse: CGPoint, screen: CGRect, size: CGFloat,
                         buttons mask: Int, napAfter: Double = Motion.automaticNap,
                         centerTarget: CGPoint? = nil, facingTarget: Double? = nil,
                         companionTarget: CGPoint? = nil, interest: Interest = .plain,
                         bed: CGPoint? = nil, autoRest: Bool = true, allowIdleWash: Bool = true,
                         landmarks: TouchLandmarks? = nil, avoidControl: CGRect? = nil,
                         socialEnabled: Bool = true) -> (center: CGPoint, moment: Moment) {
        guard now.isFinite, mouse.x.isFinite, mouse.y.isFinite, size.isFinite else { return (center,current) }
        if let frame, frame.time > now { self = Motion() }
        let bounds = screen.standardized
        let width = max(1,size)
        let rawDt = now - (frame?.time ?? now)
        let dt = min(rawDt, 0.10)
        energy(rawDt)
        let initial = frame == nil
        let changedScreen = frame?.screen != bounds
        let previous = frame?.mouse ?? mouse
        let travel = CGPoint(x:mouse.x-previous.x,y:mouse.y-previous.y)
        let gap = rawDt > 0.30
        if changedScreen || gap {
            rhythm.clear()
            sight.reset(mouse,now)
            velocity = .zero
            shake = Shake()
            lastTravel = -100; pivot = -100; brake = -100
        }
        if changedScreen {
            preferLeft = false
            notice = Notice()
            gaze = .zero
            anchor = mouse; activity = now
            wake = nil; orbit = Orbit()
            if reaction?.pose == .dizzy {
                if initial {
                    center = CGPoint(x:mouse.x+0.29*width,y:mouse.y-0.30*width)
                    reaction?.at = center
                }
            } else { reaction = nil }
            if initial { began = now; enteredAt = now }
        }
        frame = (now,mouse,bounds)
        if let bed, bed.x.isFinite, bed.y.isFinite {
            if visitBed(bed,now:now,mouse:mouse,screen:bounds,size:width,dt:dt,elapsed:rawDt,
                        snap:changedScreen,automatic:autoRest && mask == 0) {
                social.rest(rawDt,asleep:den == .asleep)
                treat = nil; wasFeeding = false
                return (center,current)
            }
        } else if den != .away { den = .away; activity = now }
        let wasSocial = social.holds
        let click = clickPoint != nil || paw != nil || (mask & 7) != 0
        let input = click || wheel.hasInput || requestedTrick != nil
        if changedScreen || gap || input { treat = nil }
        let feeding = treat?.step(now:now,center:center,size:width)
        if feeding == nil { treat = nil }
        let socialAvailable = (socialEnabled || social.intent.reserved) && companionTarget != nil && centerTarget == nil &&
            !changedScreen && reaction == nil && orbit.center == nil && now >= recoveryEnd &&
            wake == nil && cue == nil && sight.phase == .tracking && rhythm.active == .none
        social.step(now:now,elapsed:rawDt,pointer:mouse,travel:hypot(travel.x,travel.y),
                    center:center,perch:companionTarget,size:width,yaw:yaw,screen:bounds,
                    avoid:avoidControl,landmarks:landmarks,pose:current.pose,stamina:stamina,
                    tired:exhausted,engaged:current.pose == .run || current.pose == .sprint ||
                    current.pose.paw || current.trick != .none,available:socialAvailable && feeding == nil,
                    canTouch:socialEnabled && interest == .plain && !quietPress && current.scroll == .zero && !dragging,
                    settled:!pursuit.active || pursuit.speed < 9,input:input,
                    canChoose:napAfter == Self.automaticNap || napAfter == 0,click:click)
        if (social.holds && socialAvailable) || feeding != nil {
            return socialFrame(now:now,dt:dt,mouse:mouse,size:width,screen:bounds,
                               reset:!wasSocial || social.activeTime == 0,feeding:feeding)
        }
        if (wasSocial && !social.holds) || wasFeeding {
            activity = now; anchor = mouse; wasFeeding = false
            pursuit.move(&center,target:center,lock:nil,screen:bounds,now:now,dt:0,size:width,
                         snap:false,resetHistory:true,stamina:stamina,tired:exhausted,
                         attention:attention,hold:true,exact:true)
        }
        let dist = distance(mouse,anchor)
        // Until the chin is down, an interrupted descent reverses from
        // the current height. Wake starts fully curled and would pull her down.
        let descending = current.pose == .lie && notice.active != .minimize
        let sleeping = current.pose == .sleep || descending
        let earlyDescent = descending && current.time < 0.73*Pose.lie.clip.seconds
        let threshold = bound(width*0.07,5,7)
        let moved = dist > threshold
        if moved {
            // A seated cat waits for the delayed destination to leave its
            // resting radius before it starts to get up.
            activity = current.pose == .sit || earlyDescent ? now-1.001 : now
            anchor = mouse
        } else if napAfter != Self.automaticNap && current.pose == .sit && dist>2.25 && hypot(travel.x,travel.y)>0.4 {
            // Watch small adjustments without standing up or starting a nap
            // midway through the gesture.
            activity = max(activity,now-1.001)
        }
        if wheel.hasInput {
            if cue?.pose == .groom { cue = nil }
            rhythm.clear()
        }
        if let cue {
            if cue.pose == .groom && (moved || mask & 7 != 0 || (changedScreen && !initial)) {
                self.cue = nil
            } else if now >= cue.end {
                // The wash finishes sitting. Do not stand up just to sit down again.
                if cue.pose == .groom { activity = now-1 }
                self.cue = nil
            }
        }
        quietPress = mask & 7 != 0 && (quietPress || interest.quiet)
        if quietPress {
            paw = nil; taps.removeAll(keepingCapacity:true)
            // Text selection and precise drags are work, not a yarn game.
            activity = now
        }
        let pending = clickPoint.flatMap { now-$0.time <= 0.30 ? $0.point : nil }
        clickPoint = nil
        let leftDown = mask & 7 == 1 && held & 1 == 0
        if (leftDown || pending != nil) && !quietPress && !interest.quiet && sight.phase != .pouncing {
            let at = pending ?? mouse
            var jumping = false
            if !changedScreen && !gap && !exhausted && reaction?.pose != .dizzy,
               companionTarget != nil, centerTarget == nil {
                jumping = sight.leap(at,from:center,size:width,now:now)
            }
            if jumping {
                cue = nil; paw = nil; taps.removeAll(keepingCapacity:true)
                wheel = Wheel(); stamina = max(0,stamina-0.04)
            } else if pending != nil { press(.left,now,Pose.left.clip.seconds,record:false) }
        }
        if sight.phase == .pouncing {
            held = mask & 7
            // Dragging takes over from an unlaunched click.
            if quietPress || cue != nil || reaction?.pose == .dizzy || (mask & 6 != 0) ||
                (mask == 1 && distance(mouse,sight.lastSeen ?? mouse)>8 && now-sight.since<0.12) {
                sight.reset(mouse,now)
            }
        }
        let hit = buttons(quietPress ? 0 : mask & 7,mouse,now)
        // Adding another button at the end of a drag is still part of
        // that drag. It cannot be the start of a new two-paw embrace.
        draggedThisPress = mask & 7 != 0 && (draggedThisPress || dragging)
        let preventTrick = draggedThisPress || quietPress || interest.quiet || exhausted || reaction != nil ||
            cue != nil || sight.phase == .pouncing || now < recoveryEnd || centerTarget != nil
        rhythm.tick(now,point:mouse,mask:mask & 7,blocked:preventTrick,demo:requestedTrick)
        requestedTrick = nil
        let playing = rhythm.active != .none
        if playing { paw = nil; taps.removeAll(keepingCapacity:true) }
        let userAction = hit != nil || dragging || cue != nil || sight.phase == .pouncing || playing
        let scrollPose = wheel.tick(now, dt, yaw:yaw, blocked:userAction || moved ||
                                    quietPress || reaction?.pose == .dizzy)
        let busy = (userAction || scrollPose != nil) && reaction?.pose != .dizzy
        // The pointer is an input to gesture detection and waking. Its
        // speed is never used as Teemo's own speed or stride clock.
        if !changedScreen && !gap && dt > 0 {
            let rate = (1-exp(-dt/0.045))
            velocity.x += (travel.x/dt-velocity.x)*rate
            velocity.y += (travel.y/dt-velocity.y)*rate
        }
        let speed = hypot(velocity.x,velocity.y)
        if busy {
            if scrollPose != .sleep { activity = scrollPose == .sit ? now-1.001 : now }
            // Measure cumulative movement from the start of the demonstration.
            if cue?.pose != .groom { anchor = mouse }
            wake = nil; reaction = nil; shake = Shake(); orbit.clear()
            pivot = -100; brake = -100
        } else if !changedScreen {
            if sleeping && !earlyDescent && moved && wake == nil && reaction == nil {
                wake = (now,previous,dist > 26 || (dist > 8 && speed > 260),0)
            }
            if quietPress {
                shake = Shake(); orbit.clear()
            } else if wake == nil {
                gestures(previous,mouse,now,rawDt)
            }
        }
        let waking = wakeTime(now,mouse,speed)
        if waking != nil || reaction != nil || orbit.center != nil { activity = now; anchor = mouse }
        let canSee = companionTarget != nil && !changedScreen && !gap && !busy && !quietPress &&
            !sleeping && waking == nil && reaction == nil && orbit.center == nil && now >= recoveryEnd
        sight.scan(mouse,from:center,yaw:yaw,gaze:Double(gaze.x),now:now,size:width,enabled:canSee)
        let searching = sight.phase.looking
        if sight.phase != .tracking {
            activity = now; pivot = -100; brake = -100
        }
        let oldCenter = center
        let oldYaw = yaw
        let restingStill = (sleeping || wash != nil) && !moved && !busy && !changedScreen
        let freeze = restingStill || waking != nil || cue?.pose == .groom
        let waiting = searching || (sight.phase == .pouncing && sight.progress<0.16)
        let remembered = searching ? sight.lastSeen ?? center : mouse
        let exact = waiting ? nil : sight.landing ?? centerTarget
        pursue(remembered,in:bounds,size:width,now:now,dt:dt,snap:changedScreen,gap:gap,
               hold:freeze || waiting,busy:busy || searching,centerTarget:exact,
               companionTarget:waiting ? center : companionTarget)
        var decision = resolve(now:now,size:width,napAfter:napAfter,allowIdleWash:allowIdleWash,
                               hit:hit,scrollPose:scrollPose,waking:waking)
        if sight.phase == .pouncing {
            decision = Transition(.interaction,.both,sight.progress*Pose.both.clip.seconds)
        } else if searching {
            decision = Transition(.interaction,.idle,now-sight.since)
        } else if playing {
            decision = Transition(.interaction,rhythm.active.base,now-rhythm.began)
        }
        // An observation is allowed to decorate a settled cat, never to
        // interrupt a chase, sleep, an explicit click, or an unfinished fall.
        let available = sight.phase == .tracking && decision.state == .resting && decision.pose != .lie && decision.pose != .groom && !exhausted &&
            (companionTarget.map { distance(center,$0) < max(13,width*0.2) } ?? true)
        if let response = notice.observe(searching ? .plain : interest, now:now, available:available) {
            decision = Transition(.interaction,response.pose,response.clock)
        }
        if companionTarget != nil {
            let offset = (remembered.x-center.x)/max(width*0.52,1)
            homeYaw = 0.84 * bound(offset,-1,1)
        } else { homeYaw = nil }
        enter(decision.state,now)
        let next = decision.pose
        var clock = decision.clock
        let focusTarget = state == .sleeping ? 0.0 : state == .dizzy ? 0.08 :
            state == .circling ? 0.68 : state == .resting ? 0.52 : 1.0
        attention += (focusTarget-attention)*(1-exp(-rawDt/0.34))
        let look = playing ? 0.32*(homeYaw ?? 0) : sight.aim ?? facingTarget
        orient(remembered,now:now,dt:dt,next:next,snap:changedScreen,facingTarget:look)
        if state == .circling || searching {
            let fraction = abs(angle(yaw-oldYaw))/(Double.pi/2)
            turnPhase = (turnPhase + fraction).truncatingRemainder(dividingBy:1)
        }
        if !changedScreen && rawDt > 0 {
            bodyVelocity = CGPoint(x:(center.x-oldCenter.x)/rawDt,y:(center.y-oldCenter.y)/rawDt)
        } else { bodyVelocity = .zero }
        if next.isGait && clock == nil {
            advance(next,distance:distance(center,oldCenter),size:width,dt:dt)
            clock = phase * next.clip.seconds
        } else {
            lift *= exp(-dt/0.045)
            strideScale += (1-strideScale)*(1-exp(-dt/0.075))
        }
        let doubt = orbit.center == nil ? 0.0 : (0.48 + 0.52*smooth((orbit.progress-4.3)/4))
        confusion += (doubt-confusion)*(1-exp(-dt/0.09))
        if confusion < 0.005 { confusion = 0 }
        // Hover changes cannot steal a wash. Clicks, scrolling and real
        // travel still take priority. If interrupted before the first ear
        // stroke, offer another chance soon instead of wasting a full minute.
        if let wash, decision.wash == nil {
            let elapsed = now-began
            let visible = wash == .full ? 3.32 : wash.duration*0.75
            if elapsed < visible {
                groomReady = now + 1.5
            } else if napAfter == Self.automaticNap || (napAfter > 0 && napAfter < 15) {
                washIndex = (washIndex+1) % Wash.allCases.count
            }
        }
        if decision.wash != nil && wash == nil {
            groomReady = now + (napAfter == Self.automaticNap ? 36 : 60)
        }
        wash = decision.wash
        // Hold the natural nap clock at the start of the seated rest. Only
        // fixed nap settings count the time spent grooming towards sleep.
        if wash != nil && napAfter == Self.automaticNap { activity = now-1.001 }
        if next == .groom, let cue { groomReady = cue.start + 60 }
        let outgoing = current
        current = present(next, time:clock, now:now, snap:changedScreen)
        if !changedScreen && outgoing.pose == next {
            current.expression = outgoing.expression.approaching(Expression(),dt:dt)
        }
        current.touchPresence = outgoing.touchPresence*exp(-dt/0.11)
        let engaged = (state == .resting || (scrollPose != nil && scrollPose != .sleep) || notice.active != .plain) && next != .lie && next != .groom
        var wanted = SIMD3<Float>.zero
        if engaged, companionTarget != nil {
            // The head follows movements smaller than the first step. Keep a
            // three-quarter view of the face, even when the pointer is above.
            wanted.x = Float(0.19 * bound((mouse.x-center.x)/width,-1,1))
            wanted.y = Float(0.27 * bound((mouse.y-center.y)/width,-1,1))
        }
        if scrollPose != nil { current.scroll = wheel.response }
        current.hunt = sight.phase
        current.huntTime = sight.progress
        current.trick = rhythm.active
        current.trickPhase = rhythm.progress
        current.trickSide = rhythm.side
        if sight.phase == .pouncing { current.pounce = Float(sight.progress) }
        if searching {
            current.confusion = 0.44*smooth((now-sight.since)/0.17)
            current.spinSign = spin<0 ? -1 : 1
        }
        wanted += sight.glance
        current.interest = notice.active
        current.emphasis = notice.emphasis
        wanted += notice.expression
        gaze += (wanted-gaze)*Float(1-exp(-dt/0.078))
        // Fade out the pointer look with the incoming pose. Paw and tongue
        // placement need the rig's exact head transform throughout the wash.
        current.gaze = next == .groom ? gaze*Float(1-current.blend) : gaze
        return (center,current)
    }

    /// Latch a meaningful dwell once per change. A single lost AX result
    /// must not restart a gesture. Leaving cancels it, and the clip is not
    /// replayed when pursuit ends unless this was a new, unseen observation.
    private struct Notice {
        var candidate = Interest.plain
        var consumed = Interest.plain
        var active = Interest.plain
        var since = 0.0
        var start = -100.0
        var emphasis = 0.0
        var expression = SIMD3<Float>.zero
        mutating func observe(_ input:Interest, now:Double, available:Bool) -> (pose:Pose,clock:Double)? {
            if candidate != input { candidate = input; since = now }
            let stable = now-since >= (input == .app ? 0.08 : 0.16)
            if stable && candidate == .plain { consumed = .plain }
            if !available || (stable && active != candidate) || now-start >= active.duration {
                active = .plain
            }
            if available && stable && candidate != consumed && candidate != .plain && now-start >= 0.38 {
                active = candidate
                consumed = candidate
                start = now
            }
            expression = .zero
            emphasis = 0
            guard active != .plain else { return nil }
            let age = now-start
            let p = bound(age/active.duration)
            emphasis = smooth(p*5)*smooth((1-p)*5)
            let pulse = Float(emphasis)
            let sweep = Float(sin(p * .pi * 2))
            switch active {
            case .text: expression = SIMD3(0.16*sweep,0.03,0.04)
            case .help: expression = SIMD3(0.04,0.13,0.44+0.09*sweep)
            case .menu: expression = SIMD3(-0.24*sweep,0.32,-0.12)
            case .app: expression = SIMD3(0.51*sweep,0.18,0.13*sweep)
            case .crosshair: expression = SIMD3(0,-0.22,-0.18)
            case .forbidden: expression = SIMD3(0.45*sin(Float(p)*12.57),0.06,0)
            case .close: expression = SIMD3(0.21,0.22,-0.27)
            case .dock, .icon: expression = SIMD3(0,-0.10,0.23)
            case .zoom, .copy: expression = SIMD3(0,0.26,0.10)
            case .grab: expression = SIMD3(0,-0.16,0.13)
            default: break
            }
            expression *= pulse
            let clock: Double
            switch active {
            case .minimize: clock = (0.12+0.64*sin(p * .pi))*Pose.lie.clip.seconds
            case .grab, .forbidden, .close: clock = p*Pose.brake.clip.seconds
            default: clock = age
            }
            return (active.pose,clock)
        }
    }

    /// One outcome per frame. A nil clip clock uses distance (gaits) or time
    /// since entry (other clips). No input handler can write to state directly.
    private struct Transition {
        let state: State
        let pose: Pose
        let clock: Double?
        let wash: Wash?
        init(_ state: State, _ pose: Pose, _ time: Double? = nil) {
            wash = nil
            self.state = state
            self.pose = pose
            clock = time
        }
        init(_ section: Wash, elapsed: Double) {
            state = .resting
            pose = .groom
            wash = section
            clock = section.range.lowerBound + elapsed
        }
    }

    /// Resolve from the previous state and the current observations without
    /// side effects. Only enter() commits the result and releases old locks.
    private func resolve(now: Double, size: Double, napAfter: Double, allowIdleWash: Bool,
                         hit: (Pose,Double)?, scrollPose: Pose?,
                         waking: Double?) -> Transition {
        if let r = reaction {
            return Transition(r.pose == .dizzy ? .dizzy : .interaction, r.pose, now-r.start)
        }
        if dragging { return Transition(.interaction,.yarn) }
        if let hit { return Transition(.interaction,hit.0,hit.1) }
        if let cue { return Transition(.interaction,cue.pose,now-cue.start) }
        if let scrollPose { return Transition(scrollPose == .sleep ? .sleeping : .interaction,scrollPose) }
        if now < recoveryEnd {
            return Transition(.recovering,pace(size))
        }
        if let waking { return Transition(.waking,.wake,waking) }
        if orbit.center != nil { return Transition(.circling,.idle) }

        let chasing: State = exhausted ? .fatigued : .locomotion
        let quiet = max(0,now-activity)
        if now-pivot < Pose.pivot.clip.seconds { return Transition(chasing,.pivot) }
        if now-brake < Pose.brake.clip.seconds { return Transition(chasing,.brake) }
        if pursuit.active { return Transition(chasing,pace(size)) }
        let automatic = napAfter == Self.automaticNap
        let deadline = automatic ? Self.usualNap : napAfter
        if deadline > 0 && quiet >= deadline { return Transition(.sleeping,.sleep) }
        if quiet < 1 { return Transition(.resting,.idle) }

        let short = !automatic && deadline > 0 && deadline < 15
        let lying = max(1.0,deadline-Pose.lie.clip.seconds)
        let left = deadline > 0 ? lying-quiet : Double.infinity
        // Fixed short timers can fit one lick and ear sweep, then the
        // seated part of Lie. A late frame never starts halfway into a wash.
        if let wash, now-began < wash.duration {
            return Transition(wash,elapsed:now-began)
        }
        // Wait for a stationary palm or resize reaction to finish. The
        // desktop should never spend its next wash hidden behind Studio.
        let ready = allowIdleWash && wash == nil && now >= groomReady && !exhausted
        if ready && automatic && quiet >= 1.6 && quiet < deadline-0.45 &&
            !(current.pose == .lie && state == .resting) {
            if notice.active != .plain { return Transition(.resting,.sit) }
            return Transition(Wash.allCases[washIndex],elapsed:0)
        }
        if ready && notice.active == .plain {
            if short && quiet >= 1.20 && quiet < lying {
                let ear: Wash = washIndex.isMultiple(of:2) ? .rightEar : .leftEar
                if deadline-quiet >= ear.duration+1.10 {
                    return Transition(ear,elapsed:0)
                }
            }
            if !automatic && !short && quiet >= 2.8 && left >= Wash.full.duration+0.2 {
                return Transition(.full,elapsed:0)
            }
        }
        if deadline > 1 && quiet+1e-9 >= lying {
            // Ease down from the actual end of a short wash, without
            // skipping straight into the middle of the lying-down pose.
            var start = lying
            if short && wash != nil { start = quiet }
            if short && current.pose == .lie && state == .resting { start = max(lying,began-activity) }
            let progress = bound((quiet-start)/max(0.001,deadline-start))
            return Transition(.resting,.lie,(0.30+0.70*progress)*Pose.lie.clip.seconds)
        }
        let sniff = (quiet-1).truncatingRemainder(dividingBy:15)-8
        if sniff >= 0 && sniff < Pose.sniff.clip.seconds && left >= Pose.sniff.clip.seconds-sniff {
            return Transition(.resting,.sniff,sniff)
        }
        return Transition(.resting,.sit)
    }

    private mutating func wakeTime(_ now: Double,_ mouse: CGPoint,_ speed: Double) -> Double? {
        guard var w = wake else { return nil }
        let moved = distance(w.origin,mouse)
        if !w.quick && (moved > 26 || (moved > 8 && speed > 260)) {
            w.offset = now-w.start; w.start = now; w.quick = true
            wake = w
        }
        let full = Pose.wake.clip.seconds
        let age = now-w.start
        if (w.quick && (age >= 0.26 || w.offset >= full*0.35)) || age >= full {
            wake = nil
            activity = now
            return nil
        }
        return w.quick ? w.offset + (full*0.35-w.offset)*(age/0.26) : age
    }

    // Select from actual ground speed, with separate entry/exit thresholds.
    // Stay on the same gait across pauses between quantized pointer events.
    private func pace(_ width: Double) -> Pose {
        guard pursuit.active else { return .idle }
        let scale = sqrt(width/78)
        let speed = pursuit.speed/scale
        let p = current.pose
        let falling = p == .sprint || p == .run
        if !exhausted {
            if speed >= (p == .sprint ? 324:403) { return .sprint }
            if speed >= (falling ? 86:107) { return .run }
        }
        if speed >= (falling || p == .trot ? 56:68) { return .trot }
        if speed >= (p == .walk || p == .trot || falling ? 21:28) { return .walk }
        return .creep
    }

    private static let walkLength = 1.16

    private mutating func advance(_ pose: Pose, distance: Double, size: Double, dt: Double) {
        guard dt > 0 else { return }
        let length: Double, reachRate: Double, maxRate: Double
        switch pose {
        case .creep: (length,reachRate,maxRate) = (0.80,0.95,2.15)
        case .walk: (length,reachRate,maxRate) = (Self.walkLength,2.4,3.5)
        case .trot: (length,reachRate,maxRate) = (1.88,2.65,3.85)
        case .run: (length,reachRate,maxRate) = (2.76,2.9,4.6)
        default: (length,reachRate,maxRate) = (3.45,3.1,4.6)
        }
        let natural = size * length / 3.86
        let cycles = distance / natural
        let reach = bound(cycles/(dt*reachRate),0.70,1.32)
        strideScale += (reach-strideScale)*(1-exp(-dt/0.060))
        let desired = cycles/(strideScale*dt)
        let bounding = pose == .sprint || pose == .run
        let ratio = pursuit.speed/Self.maxSpeed(for:size)
        let excess = bounding ? smooth((ratio-0.66)/0.34) : 0
        // At extreme speed allocate more of each cycle to the two flight
        // phases. This leaves the foot contacts readable even during a flick.
        let steps = max(1,Int(ceil(dt*180)))
        for _ in 0..<steps {
            let air = pow(cos(phase*2*Double.pi),2)
            let cap = state == .fatigued ? 2.2 : maxRate + excess*(0.7-1.10*air)
            phase = (phase+min(desired,cap)*dt/Double(steps)).truncatingRemainder(dividingBy:1)
        }
        let airborne = excess * pow(cos(phase*2*Double.pi),2)
        lift += (airborne-lift)*(1-exp(-dt/0.024))
    }

    /// Points per second, in the same coordinate space as the pointer. A
    /// double-size cat can take longer strides without doubling its speed.
    static func maxSpeed(for size: CGFloat) -> Double {
        bound(600*sqrt(max(1,size)/78),360,1050)
    }
    static func maxAcceleration(for size: CGFloat) -> Double {
        maxSpeed(for:size)*5
    }

    /// Observe, then steer. Keep a short, time-based sample history so the
    /// reaction delay is independent of frame rate. The direction of the head
    /// never changes the position the cat is chasing.
    private struct Pursuit {
        private var samples: [(time:Double, point:CGPoint)] = []
        private var perceived = CGPoint.zero
        private var evidence = CGPoint.zero
        private var mean = CGPoint.zero
        private var courseOrigin = CGPoint.zero
        private var course:Double?
        private var lastEvidence = -100.0
        private var bearing = CGPoint.zero
        private var lockedPoint: CGPoint?
        private(set) var speed = 0.0
        private(set) var limit = 0.0
        private(set) var active = false
        private(set) var gap = 0.0
        private(set) var velocity = CGPoint.zero
        private(set) var goal = CGPoint.zero
        private(set) var reversing = false
        private(set) var braking = false
        private(set) var heading: Double?
        private var peak = 0.0
        private var lastBrake = -100.0

        /// The bed is a known destination. Face it first, accelerate into
        /// a four-beat walk, then shorten the stride as the pillow approaches.
        mutating func walkHome(_ center: inout CGPoint, goal: CGPoint, size: Double,
                               weary: Bool, age: Double, dt: Double) {
            self.goal = goal
            let dx = goal.x-center.x, dy = goal.y-center.y
            gap = hypot(dx,dy)
            limit = size*(weary ? 0.59 : 0.76)
            let departure = smooth((age-0.12)/0.32)
            let arrival = sqrt(min(1,gap/(0.36*size)))
            let step = min(gap, limit*departure*arrival*dt)
            let fraction = step/max(1e-8,gap)
            center.x += dx*fraction
            center.y += dy*fraction
            gap -= step
            active = gap > 0.0001
            if active { heading = atan2(dx,-dy) }
            speed = active && dt>0 ? step/dt : 0
            velocity = .zero
            if !active { center = goal }
            // Seed a fresh pursuit at this point if the trip is cancelled.
            mean = center; evidence = center; courseOrigin = center; perceived = center
        }

        private mutating func delayed(_ time:Double) -> CGPoint {
            while samples.count >= 2 && samples[1].time <= time { samples.removeFirst() }
            guard let a = samples.first else { return perceived }
            guard samples.count>1, time>a.time else { return a.point }
            let b = samples[1]
            let w = bound((time-a.time)/max(1e-8,b.time-a.time))
            return CGPoint(x:a.point.x+(b.point.x-a.point.x)*w, y:a.point.y+(b.point.y-a.point.y)*w)
        }

        mutating func move(_ center:inout CGPoint, target:CGPoint, lock:CGPoint?, screen:CGRect,
                           now:Double, dt:Double, size:Double, snap:Bool, resetHistory:Bool,
                           stamina:Double, tired:Bool, attention:Double, hold:Bool, exact:Bool) {
            let top = Motion.maxSpeed(for:size)
            let accel = Motion.maxAcceleration(for:size)
            limit = top * (tired ? 0.25 : 0.82+0.18*smooth((stamina-0.18)/0.34))
            braking = false
            reversing = false
            heading = nil
            if snap || resetHistory {
                let currentLimit = limit
                self = Pursuit()
                limit = currentLimit
                if snap { center = lock ?? target }
                perceived = center
                evidence = center; mean = center; courseOrigin = center
                samples = [(now-dt-0.2,center)]
            }
            // Stop within reach of the fitted circle. If the cursor has
            // already crossed the screen, turn here instead of warping to it.
            if let lock {
                if lockedPoint == nil {
                    let v = hypot(velocity.x,velocity.y)
                    let stop = CGPoint(x:center.x+velocity.x*v/(2*accel),y:center.y+velocity.y*v/(2*accel))
                    let k = min(1,0.15*top/max(0.01,distance(lock,stop)))
                    lockedPoint = CGPoint(x:stop.x+(lock.x-stop.x)*k,y:stop.y+(lock.y-stop.y)*k)
                }
            } else if lockedPoint != nil {
                lockedPoint = nil
                perceived = center
                samples = [(now-0.3,center),(now-1e-6,center)]
                peak = 0
            }
            if let last = samples.last, last.time == now { samples.removeLast() }
            samples.append((now,target))
            if samples.count > 96 { samples.removeFirst(samples.count-96) }
            let delay = 0.060 + 0.034*(1-attention)
            let steps = max(1,Int(ceil(dt*180)))
            let h = dt/Double(steps)
            let startGate = bound(0.07*size,5,7)
            for j in 1...steps {
                let clock = now-dt+h*Double(j)
                let point = delayed(clock-delay)
                let filter = 1-exp(-h/0.046)
                perceived.x += (point.x-perceived.x)*filter
                perceived.y += (point.y-perceived.y)*filter
                goal = lockedPoint ?? (hold ? center : exact ? target : perceived)
                goal.x = bound(goal.x,screen.minX,screen.maxX)
                goal.y = bound(goal.y,screen.minY,screen.maxY)
                let dx = goal.x-center.x, dy = goal.y-center.y
                gap = hypot(dx,dy)
                // A noisy hand can keep reporting motion after a stop. Only
                // coherent travel of the local mean renews the chase. Estimate
                // heading over several points rather than a single pixel.
                let smoothing = 1-exp(-h/0.155)
                mean.x += (goal.x-mean.x)*smoothing
                mean.y += (goal.y-mean.y)*smoothing
                if distance(mean,evidence)>2.05 {
                    evidence = mean
                    lastEvidence = clock
                }
                let chord = distance(mean,courseOrigin)
                if chord>3.5 {
                    course = atan2(mean.x-courseOrigin.x,courseOrigin.y-mean.y)
                    courseOrigin = mean
                }
                let direct = exact || lockedPoint != nil
                let settled = !direct && gap<startGate && clock-lastEvidence>0.54
                let acquired = gap>startGate && (distance(mean,center)>2.7 || gap>startGate*2)
                if !active && (direct ? gap>0.25 : acquired) {
                    active = true
                    lastEvidence = clock
                    peak = 0
                    bearing = .zero
                }
                guard active else { continue }
                let v = hypot(velocity.x,velocity.y)
                let far = gap>max(26,0.3*size)
                if v>95 && far && (dx*velocity.x+dy*velocity.y) < -0.74*v*gap {
                    reversing = true
                }
                // A distance-dependent arrival speed leaves room to stop. The
                // vector acceleration budget also covers braking and turning.
                let response = direct ? 15.0 : 3.35+(4.65+2.5*attention)*smooth((gap-5)/12)
                let arrival = settled ? 0 : min(limit,gap*response,sqrt(1.31*accel*gap))
                let gain = arrival/max(1e-8,gap)
                let dvx = dx*gain-velocity.x, dvy = dy*gain-velocity.y
                let amount = min(1-exp(-h*(direct ? 58:39)),accel*h/max(1e-8,hypot(dvx,dvy)))
                let old = velocity
                velocity.x += dvx*amount
                velocity.y += dvy*amount
                center.x += (old.x+velocity.x)*h/2
                center.y += (old.y+velocity.y)*h/2
                let magnitude = hypot(velocity.x,velocity.y)
                let tau = 0.15-0.11*smooth((magnitude-18)/108)
                let alpha = 1-exp(-h/tau)
                bearing.x += (velocity.x-bearing.x)*alpha
                bearing.y += (velocity.y-bearing.y)*alpha
                speed += (magnitude-speed)*(1-exp(-h/0.055))
                peak = max(peak,magnitude)
                if peak>min(228,0.45*top) && magnitude<peak*0.54 && gap<0.40*size && !reversing {
                    braking = true
                    lastBrake = clock
                    peak = 0
                }
                // Once the brake has absorbed the run, don't start a new
                // creep cycle just to cover a leftover point or two.
                let planted = !direct && clock-lastBrake<0.45 && gap<2.6 && magnitude<11
                let quiet = settled || (direct && gap<0.09) || (!direct && gap<0.91 && clock-lastEvidence>0.27)
                if planted || (magnitude<3.5 && quiet) {
                    active = false
                    velocity = .zero
                    speed = 0
                    peak = 0
                    bearing = .zero
                }
            }
            if active {
                let b = hypot(bearing.x,bearing.y)
                if reversing {
                    heading = atan2(goal.x-center.x,center.y-goal.y)
                } else if speed<60 && gap<18 {
                    if let course, now-lastEvidence<0.5 {
                        heading = course
                    } else if gap>startGate && b>0.1 {
                        heading = atan2(bearing.x,-bearing.y)
                    }
                } else if b>2.2 || (b>0.1 && gap>startGate) {
                    heading = atan2(bearing.x,-bearing.y)
                }
            }
            // A monitor edge is a physical stop, not a second target offset.
            if center.x<screen.minX || center.x>screen.maxX { velocity.x = 0 }
            if center.y<screen.minY || center.y>screen.maxY { velocity.y = 0 }
            center.x = bound(center.x,screen.minX,screen.maxX)
            center.y = bound(center.y,screen.minY,screen.maxY)
        }
    }

    private mutating func pursue(_ mouse:CGPoint, in screen:CGRect, size:Double, now:Double,
                                 dt:Double, snap:Bool, gap:Bool, hold:Bool, busy:Bool,
                                 centerTarget:CGPoint?, companionTarget:CGPoint?) {
        let limits = screen.insetBy(dx:min(size,screen.width)/2,dy:min(size,screen.height)/2)
        let edge = (limits.maxX-mouse.x)/size
        preferLeft = edge < (preferLeft ? 0.65:0.33)
        // This continuous offset is stationary when the mouse is still.
        // Only the screen boundary can move it to the other side.
        let offset = 2*smooth((edge-0.19)/1.06)-1
        var target = centerTarget ?? companionTarget ?? CGPoint(x:mouse.x+size*0.29*offset, y:mouse.y-size*0.30)
        target.x = bound(target.x,limits.minX,limits.maxX)
        target.y = bound(target.y,limits.minY,limits.maxY)
        let lock = reaction?.pose == .purr ? companionTarget ?? reaction?.at : reaction?.at ?? orbit.center
        pursuit.move(&center,target:target,lock:lock,screen:limits,now:now,dt:dt,size:size,
                     snap:snap,resetHistory:gap,stamina:stamina,tired:exhausted,
                     attention:attention,hold:hold,exact:centerTarget != nil)
        guard lock == nil else { return }
        if pursuit.active {
            lastTravel = now
            if now-pivot < 0.24 && pursuit.gap > 22 {
                heading = atan2(pursuit.goal.x-center.x,center.y-pursuit.goal.y)
            } else if let direction = pursuit.heading {
                let tolerance = 0.21*(1-smooth((pursuit.speed-24)/48))
                let quarter = Double.pi/2
                let axis = (direction/quarter).rounded()*quarter
                let aim = abs(direction-axis)<tolerance ? axis : direction
                if abs(angle(aim-heading))>tolerance { heading = angle(aim) }
            }
            if pursuit.speed>110 && pursuit.gap>size*0.65 { brake = -100 }
            // A long run must not turn into a nap while still chasing.
            if pursuit.speed>2.5 || pursuit.gap>size*0.35 { activity = now }
        }
        if !busy && wake == nil {
            if pursuit.reversing && now-pivot>0.33 {
                pivot = now
                brake = -100
            } else if pursuit.braking && now-pivot>0.30 && now-brake>0.35 {
                brake = now
            }
        }
    }


    private mutating func orient(_ mouse: CGPoint, now: Double, dt: Double,
                                 next: Pose, snap: Bool, facingTarget: Double?) {
        let home = homeYaw ?? (preferLeft ? 0.68 : -0.68)
        let lock = reaction?.at ?? orbit.center
        let idle = now-lastTravel
        var aim = idle > 0.5 ? home : heading
        if let r = reaction {
            aim = r.pose == .dizzy ? -0.45*spinSign : home
        } else if let pivotPoint = orbit.center {
            aim = atan2(mouse.x-pivotPoint.x,pivotPoint.y-mouse.y)
        } else if next == .groom {
            // Keep the face visible without flipping across the pointer.
            // Hold this heading even if the resting pointer drifts.
            if current.pose != .groom || snap {
                washYaw = (home < 0 ? -1 : 1) * Pose.groomYaw
            }
            aim = washYaw
        } else if let facingTarget, facingTarget.isFinite {
            aim = facingTarget
        } else if notice.active != .plain || next.paw || next.atRest || next == .meow || next == .wake {
            aim = home
        } else if next == .roll { aim = (sin(yaw)<0 ? -1 : 1) * 1.13 }
        // Keep the selected turn direction through 180 degrees. Prefer the
        // camera-facing arc on an about-turn, with the tail trailing the chest.
        let orbiting = orbit.center != nil && reaction == nil
        if snap && lock == nil {
            yaw = next == .groom ? aim : home
            spin = 0; bank = 0; turnSide = 0
        } else {
            let steps = max(1,Int(ceil(dt*160)))
            let h = dt/Double(steps)
            let settling = idle > 0.5 && next == .idle && !pursuit.active && sight.phase == .tracking
            let maxSpin = den.occupied ? 3.8 : den == .returning ? 8.0 :
                orbiting ? min(7.0,orbit.rate*0.77) : (settling ? 5.8 : 17.0)
            for _ in 0..<steps {
                var diff = angle(aim-yaw)
                if orbiting {
                    let side = orbit.side
                    if diff*side < -0.26 { diff += 2*Double.pi*side }
                    turnSide = 0
                } else {
                    if abs(diff)>2.60 && turnSide == 0 { turnSide = sin(yaw)>0 ? -1 : 1 }
                    if abs(diff)<1.5 { turnSide = 0 }
                    if turnSide*diff<0 { diff += 2*Double.pi*turnSide }
                }
                let response = next == .dizzy ? 8.5 : 21*(0.65+0.35*attention)
                spin = bound(spin + (response*response*diff - 2*response*spin)*h,-maxSpin,maxSpin)
                yaw = angle(yaw+spin*h)
            }
            bank += (spin/17-bank)*(1-exp(-dt/0.046))
        }
    }

    private mutating func present(_ next: Pose, time: Double?, now: Double, snap: Bool) -> Moment {
        // A queued tap, or selecting Groom twice, can rewind the same
        // non-looping clip. The pose identifier alone misses that boundary.
        let replay = next == current.pose && (next.paw || next == .groom)
            && (time.map { $0 + 0.01 < current.time } ?? false)
        if next != current.pose || replay || snap {
            let old = current.pose
            let leavingWash = current.source.contains { $0.pose == .groom }
            let duration: Double
            if den == .returning && next == .walk { duration = old.atRest ? 0.30 : 0.18 }
            else if old == .groom {
                duration = next.paw ? 0.18 : 0.24
            } else if next == .groom {
                duration = old == .sit ? 0.22 : 0.30
            } else if next.paw {
                duration = old.atRest ? 0.145 : (old.paw ? 0.09 : 0.075)
            } else if next == .pivot || next == .brake { duration = 0.12 }
            else if next == .wake { duration = old == .lie ? 0.16 : 0.080 }
            else if old == .lie && next == .sleep { duration = 0.10 }
            else if next == .sit { duration = old == .idle ? 0.34 : 0.20 }
            else if next.isGait { duration = leavingWash ? 0.21 : (old.isGait ? 0.11 : 0.13) }
            else if next == .dizzy || next == .purr { duration = 0.10 }
            else { duration = 0.17 }
            // An accelerating cat can pass through four gaits while
            // getting up. Do not restart that rise at each speed threshold.
            if snap { transition = nil }
            else if !(leavingWash && old.isGait && next.isGait) {
                // Carry the pose that was actually visible instead of
                // picking the nearest clip during rapid changes of direction.
                var layers = current.source
                if layers.isEmpty || current.blend > 0.001 { layers.append(PoseSample(current)) }
                // Keep input bursts bounded even if a new cue arrives every frame.
                if layers.count > 6 {
                    var least = 0, remaining = 1.0, minimum = 1.0
                    for i in layers.indices.reversed() {
                        let share = remaining * (i == 0 ? 1 : layers[i].weight)
                        if share < minimum { minimum = share; least = i }
                        remaining -= share
                    }
                    layers.remove(at:least)
                }
                transition = (layers,now,duration)
            }
            began = now
        }
        let age = max(0,now-began)
        var result = Moment(pose:next,time:max(0,time ?? age),facingLeft:sin(yaw)<0,yaw:yaw)
        if let t = transition, now-t.start < t.duration, let previous = t.source.last {
            result.source = t.source
            result.previous = previous.pose
            result.previousTime = previous.time
            result.blend = smooth((now-t.start)/t.duration)
            // Keep feet on the same distance clock when changing gaits.
            // For a cut-off gesture preserve the exact pose at release.
            if previous.pose.isGait && next.isGait && age > 0 {
                result.previousTime = previous.pose.clip.seconds * result.time / next.clip.seconds
                result.source[result.source.count-1].time = result.previousTime
            }
        } else { transition = nil }
        result.strideScale = strideScale
        result.lift = lift
        result.bank = bank
        result.confusion = confusion
        result.circling = orbit.center != nil && reaction == nil
        result.spinSign = spinSign
        result.turnPhase = turnPhase
        return result
    }

    private mutating func gestures(_ previous: CGPoint,_ point: CGPoint,_ now: Double,_ dt: Double) {
        if let r = reaction {
            let gone = distance(point,r.at) > r.radius
            if !gone { awaySince = nil }
            else if awaySince == nil { awaySince = now }
            let escaped = r.pose == .purr && now - (awaySince ?? now) >= 0.14
            if now-r.start >= r.pose.clip.seconds || escaped {
                reaction = nil; awaySince = nil; cooldown = now+1.2
                brake = -100; pivot = -100
                if r.pose == .dizzy { recoveryEnd = now+0.5 }
                shake = Shake()
                orbit.pause(now)
                activity = now
                return
            }
            if r.pose == .dizzy { return }
        }
        if now < cooldown { orbit.suppress(point,now); return }
        if reaction == nil {
            if orbit.tick(point, now, stamina) {
                spinSign = orbit.side
                reaction = (.dizzy,now,orbit.center ?? center,40)
                orbit.pause(now)
                shake = Shake()
                return
            }
            if orbit.center != nil {
                spinSign = orbit.side
                shake = Shake()
                return
            }
        }
        if let gesture = shake.tick(previous,point,now,dt),
           reaction == nil || gesture.pose == .dizzy {
            awaySince = nil
            reaction = (gesture.pose,now,gesture.at,gesture.radius)
            spinSign = point.x < previous.x ? -1 : 1
            orbit.pause(now)
        }
    }

    /// An orbit has coherent angular travel about a stable, fitted centre.
    /// Fit short windows first so tiny fast circles and slow wide ones both
    /// work. A near-line has a singular fit or insufficient angular travel.
    private struct Orbit {
        var center: CGPoint?
        var radius = 0.0
        var progress = 0.0
        var side = 1.0
        var rate = 0.0
        private var samples: [(t: Double,p: CGPoint)] = []
        private var last: CGPoint?
        private var changed = -100.0
        private var examined = -100.0
        private var waiting = false

        mutating func clear() { self = Orbit() }
        mutating func pause(_ t: Double) {
            clear(); waiting = true; changed = t
        }
        mutating func suppress(_ p: CGPoint,_ t: Double) {
            if last == nil || distance(last!,p)>0.65 { changed=t; last=p }
        }
        mutating func tick(_ p: CGPoint,_ t: Double,_ stamina: Double) -> Bool {
            let previous = last ?? p
            let moved = distance(previous,p) > 0.65
            let rest = t-changed
            if waiting && rest > 0.45 { waiting = false }
            if moved || last == nil {
                last = p; changed = t
            }
            guard !waiting else { return false }
            if rest > 0.32 {
                center = nil; samples.removeAll(keepingCapacity:true); progress = 0
            }
            if let c = center {
                if !moved { return false }
                let extent = distance(p,c)
                let a = angle(atan2(p.y-c.y,p.x-c.x)-atan2(previous.y-c.y,previous.x-c.x))
                if extent < radius*0.38 || extent > radius*1.7 || abs(a)>1.6 {
                    clear()
                    return false
                }
                progress += side*a
                if progress < 3.1 { clear() }
                return progress >= (1.28 + 0.54*stamina)*2*Double.pi
            }
            if !moved && !samples.isEmpty { return false }
            if let q = samples.last, distance(q.p,p)<2 && t-q.t<0.04 { return false }
            samples.append((t,p))
            while samples.count>660 || t-samples[0].t>5.0 { samples.removeFirst() }
            guard samples.count >= 8, t-examined > 0.045 else { return false }
            examined = t
            for duration in [0.33,0.51,0.78,1.13,1.69,2.52,3.78,5.0] {
                let start = samples.lastIndex { t-$0.t>duration }.map { $0+1 } ?? 0
                let path = samples[start...]
                guard path.count>=8, let first=path.first else { continue }
                // A centered least-squares circle is insensitive to the screen
                // origin, including monitors left of the primary display.
                var mean = CGPoint.zero
                let n = Double(path.count)
                for s in path { mean.x += s.p.x/n; mean.y += s.p.y/n }
                var xx=0.0, yy=0.0, xy=0.0, rx=0.0, ry=0.0
                for s in path {
                    let x=s.p.x-mean.x, y=s.p.y-mean.y, r=x*x+y*y
                    xx += x*x; yy += y*y; xy += x*y; rx += x*r; ry += y*r
                }
                let det = xx*yy-xy*xy
                if det < 0.025*(xx+yy)*(xx+yy) || det <= 0 { continue }
                let c=CGPoint(x:mean.x+0.5*(yy*rx-xy*ry)/det,y:mean.y+0.5*(xx*ry-xy*rx)/det)
                var travel=0.0, turns=0.0, r=0.0, r2=0.0
                var shortest=Double.infinity, longest=0.0, widestStep=0.0
                var before=atan2(first.p.y-c.y,first.p.x-c.x)
                for s in path {
                    let d=distance(s.p,c)
                    r += d/n; r2 += d*d/n
                    shortest=min(shortest,d); longest=max(longest,d)
                    let next=atan2(s.p.y-c.y,s.p.x-c.x)
                    let step=angle(next-before)
                    widestStep=max(widestStep,abs(step))
                    travel += abs(step); turns += step
                    before=next
                }
                let speed=abs(turns)/max(0.001,t-first.t)
                if r >= 15 && r2-r*r < 0.065*r*r && shortest >= 0.58*longest && widestStep < 1.45 &&
                   abs(turns) >= 3.25 + 1.10*stamina && abs(turns) >= 0.86*travel && speed >= 1.1 {
                    center=c; radius=r; progress=abs(turns)
                    side=turns>0 ? 1 : -1
                    rate=speed
                    return false
                }
            }
            return false
        }
    }

    /// Follow the content with the head and ears. One deliberate flick
    /// can lift a paw. A long scroll never turns into a string of swats.
    private struct Wheel {
        private var last = -Double.infinity
        private var pending = SIMD2<Double>.zero
        private var velocity = SIMD2<Double>.zero
        private var look = SIMD2<Double>.zero
        private var posture = Pose.idle
        var hasInput: Bool { pending != .zero }
        private var reach: (start: Double, side: Float)?
        private(set) var response = SIMD4<Float>.zero

        mutating func add(_ delta: SIMD2<Double>, _ now: Double, pose: Pose) {
            if now-last > 0.62 {
                self = Wheel()
                posture = pose == .sleep ? .sleep : (pose.atRest ? .sit : .idle)
            }
            if now-last > 0.32, let reach, now-reach.start > 0.72 { self.reach = nil }
            last = now
            pending += delta.clamped(lowerBound:.init(repeating:-600), upperBound:.init(repeating:600))
        }

        mutating func tick(_ now: Double, _ dt: Double, yaw: Double, blocked: Bool) -> Pose? {
            guard last.isFinite else { return nil }
            let quiet = now-last
            if blocked || quiet > 0.62 || (!hasInput && velocity == .zero && look == .zero) {
                self = Wheel()
                return nil
            }
            // Signed samples cancel before filtering. Short impulses decay
            // without a forced final turn when the user lifts a finger.
            let h = max(dt,1.0/240)
            let retain = exp(-h/0.105)
            velocity = velocity*retain + pending*((1-retain)/h)
            pending = .zero
            let speed = hypot(velocity.x,velocity.y)
            let target = velocity / (280+speed)
            look += (target-look)*(1-exp(-h/0.069))
            if posture != .sleep && reach == nil && speed > 660 && quiet < 0.10 {
                // Choose the near foreleg once, even if the gesture reverses.
                reach = (now, sin(yaw) < 0 ? 1 : -1)
            }
            let age = now-(reach?.start ?? now)
            let lift = smooth((age-0.045)/0.18)*(1-smooth((age-0.25)/0.26))
            let settle = 1-smooth((quiet-0.34)/0.28)
            response = .init(Float(look.x*settle),Float(look.y*settle),Float(lift),reach?.side ?? 0)
            return posture
        }
    }

    /// Judge entire straight strokes, not the number of mouse events.
    private struct Shake {
        struct Stroke {
            var from: CGPoint
            var to: CGPoint
            var duration: Double
            var path: Double
            var length: Double { distance(from,to) }
            var middle: CGPoint { CGPoint(x:(from.x+to.x)/2,y:(from.y+to.y)/2) }
        }
        private var history: [Stroke] = []
        private var stroke: Stroke?
        private var last = -100.0
        private var gentle = false
        mutating func tick(_ previous: CGPoint,_ p: CGPoint,_ t: Double,_ dt: Double)
            -> (pose: Pose, at: CGPoint, radius: Double)? {
            if t-last > 0.35 { self = Shake() }
            guard dt>0 && dt<0.32 && distance(previous,p)>0 else { return nil }
            var s = stroke ?? Stroke(from:previous,to:previous,duration:0,path:0)
            if stroke == nil { stroke = s; last = t-dt }
            let d = distance(s.to,p)
            guard d >= 2.5 else { return nil }
            let diff = (s.to.x-s.from.x)*(p.x-s.to.x) + (s.to.y-s.from.y)*(p.y-s.to.y)
            if s.length >= 7 && diff < -0.78*s.length*d {
                if history.count==3 { history.removeFirst() }
                history.append(s)
                s = Stroke(from:s.to,to:s.to,duration:0,path:0)
            }
            s.duration += (last < 0 ? dt : t-last)
            s.path += d
            s.to = p
            stroke = s; last = t
            guard history.count>=2 && s.length>=7 else { return nil }
            let sequence = history+[s]
            let lengths = sequence.map { $0.length }
            let path = lengths.reduce(0,+)
            let elapsed = sequence.reduce(0) { $0+$1.duration }
            let longest = lengths.max()!
            guard (lengths.min() ?? 0) >= longest*0.36,
                  sequence.allSatisfy({$0.path < $0.length*1.31+2}),
                  distance(sequence[0].middle,s.middle)<longest*0.40 else { return nil }
            if sequence.count==4 && path >= 220 && elapsed<1 && path/elapsed>=1100 &&
                sequence.allSatisfy({$0.length/$0.duration >= 420}) {
                return (.dizzy,sequence[1].middle,longest)
            }
            if !gentle && elapsed >= 0.45 && elapsed <= 2.6 && path/elapsed >= 40 && path/elapsed < 1100 &&
                longest <= 200 && sequence.allSatisfy({ $0.duration >= 0.06 && $0.duration <= 0.36 }) {
                gentle = true
                return (.purr,sequence[0].middle,max(55,longest*1.2))
            }
            return nil
        }
    }
}

extension Motion {
    /// One owner for the feet. Social decisions hold a destination for a
    /// whole action and use the same gait, steering and blend as pursuit.
    private mutating func socialFrame(now: Double, dt: Double, mouse: CGPoint,
                                      size: Double, screen: CGRect, reset: Bool,
                                      feeding: TreatFrame?) -> (CGPoint,Moment) {
        let old = center
        let intent = social.intent, age = social.activeTime
        if wash != nil { wash = nil; groomReady = now+1.5 }
        anchor = mouse; activity = now
        velocity = .zero; pivot = -100; brake = -100
        sight.reset(mouse,now); orbit.suppress(mouse,now)
        rhythm.clear(); notice = Notice(); shake = Shake()
        wheel = Wheel(); paw = nil; taps.removeAll(keepingCapacity:true)
        requestedTrick = nil; clickPoint = nil; lastPress = nil
        held = 0; quietPress = false; dragOrigin = nil; dragging = false
        let starting = feeding == nil ? reset : !wasFeeding
        wasFeeding = feeding != nil
        if starting {
            pursuit.move(&center,target:center,lock:nil,screen:screen,now:now,dt:0,size:size,
                         snap:false,resetHistory:true,stamina:stamina,tired:exhausted,
                         attention:attention,hold:true,exact:true)
        }
        var goal = social.target
        var desired = social.facing
        var clock: Double?
        var pose = Pose.sit
        var look = SIMD3<Float>.zero
        var expression = Expression.response(to:social,yaw:yaw)
        let direction = mouse.x < center.x ? -1.0 : 1.0
        if let feeding {
            pose = feeding.pose; goal = feeding.goal
            desired = feeding.yaw ?? yaw; clock = feeding.time
            expression = feeding.expression; look = feeding.gaze
            if feeding.finishedEating { social.rewarded() }
        } else {
            switch intent {
            case .inspect, .enjoy:
                if social.zone == .back || (intent == .inspect && current.pose == .idle) { pose = .idle }
                if intent == .inspect {
                    look = SIMD3(Float(social.side)*0.16,0.11,0.06)
                    if social.rousing && age < 0.54 {
                        pose = .wake
                        clock = age*1.72
                    }
                }
            case .watch:
                desired = direction*0.78
                look = SIMD3(Float(direction)*0.21,0.12,0.08)
            case .alone:
                if age >= 2.0 && age < 5.62 {
                    pose = .groom; clock = 5.94+age-2.0
                    homeYaw = direction
                } else {
                    let glance = smooth((age-0.48)/0.4)*smooth((1.65-age)/0.36)
                    look = SIMD3(Float(direction*glance*0.53),0.04,0.0)
                    if age >= 5.62 { desired = -direction*0.67 }
                }
            case .play:
                pose = age < 0.42 ? .creep : .idle
                desired = social.side*0.62
                look = SIMD3(Float(social.side)*0.14,0.16,0.08)
            case .startle: pose = .idle
            case .flee, .returnToOwner, .sidestep, .follow, .invite, .ignore, .lounge, .warn: break
            }
        }
        if let goal {
            let bearing = atan2(goal.x-center.x,center.y-goal.y)
            desired = bearing
            if feeding == nil && intent != .flee {
                pursuit.walkHome(&center,goal:goal,size:size,weary:exhausted,age:age,dt:dt)
                pose = .walk
            } else if feeding == nil && age < 0.15 {
                pose = .creep
            } else {
                pursue(mouse,in:screen,size:size,now:now,dt:dt,snap:false,gap:false,hold:false,
                       busy:true,centerTarget:goal,companionTarget:nil)
                pose = pursuit.active ? pace(size) : (distance(center,goal)>1 ? .creep : .idle)
            }
            if distance(old,goal) < 2 { desired = heading }
            // The center curves past the cracker. Keep eyes and chest on
            // the food rather than swiveling toward the last tiny correction.
            if let food = feeding?.point, distance(old,goal) < 0.45*size {
                desired = atan2(food.x-old.x,old.y-food.y)
            }
            heading = desired; lastTravel = now
        }
        let moving = pose.isGait && goal != nil
        enter(moving ? (exhausted ? .fatigued : .locomotion) :
                (intent == .alone || intent == .lounge ? .resting : .interaction),now)
        attention += ((intent == .alone ? 0.30 : 0.94)-attention)*(1-exp(-dt/0.33))
        orient(mouse,now:now,dt:dt,next:pose,snap:false,facingTarget:desired)
        bodyVelocity = dt > 0 ? CGPoint(x:(center.x-old.x)/dt,y:(center.y-old.y)/dt) : .zero
        if pose.isGait {
            advance(pose,distance:distance(old,center),size:size,dt:dt)
            clock = phase*pose.clip.seconds
        } else {
            lift *= exp(-dt/0.055)
            strideScale += (1-strideScale)*(1-exp(-dt/0.075))
        }
        let previous = current
        current = present(pose,time:clock,now:now,snap:false)
        current.expression = previous.expression.approaching(expression,dt:dt)
        gaze += (look-gaze)*Float(1-exp(-dt/0.09))
        current.gaze = pose == .groom ? .zero : gaze
        let touching = intent.receptive || intent == .lounge || intent == .startle
        current.touchPresence = previous.touchPresence+((touching ? 1.0 : 0.0)-previous.touchPresence)*(1-exp(-dt/0.09))
        if intent == .play && (0.43...1.03).contains(age) { current.pounce = Float((age-0.43)/0.60) }
        current.treatPoint = feeding?.point
        return (center,current)
    }
}
