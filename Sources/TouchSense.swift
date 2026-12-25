import Foundation

enum TouchZone: String, CaseIterable {
    case forehead, cheek, chin, ears, back, belly, tail, feet
}

struct TouchInput {
    var zone: TouchZone? = nil
    var approaching = false
    var stroking = false
    var rough = false
    var intrusion = false
    var startled = false
    var side = 1.0
}

private typealias Point = SIMD2<Double>

private func length(_ p: Point) -> Double { hypot(p.x, p.y) }
private func dot(_ a: Point, _ b: Point) -> Double { a.x*b.x + a.y*b.y }
private func near(_ point: Point, segment a: Point, _ b: Point, radius: Double) -> Bool {
    let v = b-a
    let t = min(1, max(0, dot(point-a, v) / max(0.000001, dot(v, v))))
    return length(point - (a + v*t)) < radius
}

/// Rig samples are in a flipped 256-unit square. Keep the hit regions in
/// fractions of the desktop sprite, with positive y pointing up.
struct TouchLandmarks {
    private let points: [Point]

    init?(joints: [SIMD4<Float>]) {
        guard joints.count >= 30 else { return nil }
        let p = joints.prefix(30).map { Point(Double($0.x)-128, 128-Double($0.y)) / 256 }
        guard p.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
              length(p[0]-p[26]) > 0.01 || length(p[0]-p[28]) > 0.02 else { return nil }
        points = p
    }

    fileprivate func zone(_ p: Point) -> TouchZone? {
        let j = points
        if let face = Self.face(p, head:j[0], nose:j[26], left:j[28], right:j[29]) { return face }
        for i in [13,17,21,25] where length(p-j[i]) < 0.075 { return .feet }
        let torso = near(p, segment:j[1], j[2], radius:0.15)
        if !torso || p.y < min(j[1].y,j[2].y)-0.06 {
            for i in 4...9 where near(p, segment:j[i-1], j[i], radius:0.066) { return .tail }
        }
        if torso { return p.y < (j[1].y+j[2].y)*0.5 ? .belly : .back }
        return nil
    }

    private static func face(_ p: Point, head: Point, nose: Point,
                             left: Point, right: Point) -> TouchZone? {
        let d = p-head
        if min(length(p-left),length(p-right)) < 0.075 { return .ears }
        guard length((d-Point(0,0.032)) / Point(0.19,0.207)) <= 1 else { return nil }
        if d.y > 0.052 { return .forehead }
        if p.y < nose.y-0.028 && d.y < -0.065 { return .chin }
        return .cheek
    }

    // Atlas rendering and the first desktop frame have no GPU landmarks.
    fileprivate static func estimate(_ p: Point, yaw: Double) -> TouchZone? {
        let s = sin(yaw)
        let head = Point(0.14*s,0.045)
        let ear = Point(0.10*s,0.255)
        let spread = Point(0.04 + 0.06*abs(cos(yaw)),0)
        if let face = face(p, head:head, nose:head+Point(0.09*s,-0.04),
                           left:ear-spread, right:ear+spread) { return face }
        if abs(p.x) < 0.10+0.10*abs(s) && abs(p.y+0.26) < 0.066 { return .feet }
        let hip = Point(-0.11*s,-0.085)
        if near(p, segment:Point(s*0.08,-0.10), hip, radius:0.16) {
            return p.y < -0.09 ? .belly : .back
        }
        let bend = Point(s > 0 ? -0.26 : 0.26,0.09)
        if near(p, segment:hip, bend, radius:0.066) ||
            near(p, segment:bend, bend+Point(0,0.15), radius:0.066) { return .tail }
        return nil
    }
}

/// Use the pointer's path in screen space for intent. Body motion and the
/// movement of the animated landmarks can change the zone but cannot pet Teemo.
struct TouchSense {
    private struct Sample {
        let point: Point
        let time: Double
    }
    private var last: Sample?
    private var approachAnchor: Sample?
    private var approachUntil = -Double.infinity
    private var lastContact = -Double.infinity
    private var lastMotion = -Double.infinity
    private var contact: Sample?
    private var away: Sample?
    private var rush: Sample?
    private var lastSurprise = -Double.infinity

    private var pivot: Sample?
    private var extreme: Sample?
    private var strokeUntil = -Double.infinity
    private var roughUntil = -Double.infinity
    private var lastTurn = -Double.infinity

    mutating func reset() { self = TouchSense() }

    mutating func sample(now: Double, pointer: CGPoint, center: CGPoint, size: Double,
                         yaw: Double, enabled: Bool, resting: Bool,
                         landmarks: TouchLandmarks? = nil) -> TouchInput {
        guard enabled, now.isFinite, size.isFinite, size > 0, yaw.isFinite,
              pointer.x.isFinite, pointer.y.isFinite, center.x.isFinite, center.y.isFinite else {
            reset()
            return TouchInput()
        }
        let cursor = Sample(point:Point(pointer.x,pointer.y), time:now)
        let body = Point(center.x,center.y)
        let local = (cursor.point-body)/size
        let radius = length(local)
        var input = TouchInput()
        input.side = local.x < 0 ? -1 : 1
        if let landmarks { input.zone = landmarks.zone(local) }
        else { input.zone = TouchLandmarks.estimate(local,yaw:yaw) }

        if let last, now < last.time || now-last.time > 0.25 { reset() }
        defer { last = cursor }
        guard let last, now > last.time else {
            approachAnchor = cursor
            if input.zone != nil { contact = cursor; pivot = cursor; extreme = cursor }
            return input
        }
        let delta = (cursor.point-last.point)/size
        let speed = length(delta)/(now-last.time)
        // Slow strokes pause at a reversal. Amplitude, not peak speed,
        // rejects hand tremor in turn(_:size:).
        if speed > 0.032 { lastMotion = now }
        let old = (last.point-body)/size
        let closing = length(old)-radius
        let touching = input.zone != nil

        // Reserve a short pause before contact, inside the normal 0.76
        // companion radius. Accumulate slow approaches over multiple frames.
        let anchor = approachAnchor ?? last
        let travel = length(cursor.point-anchor.point)/size
        let inward = length(anchor.point-body)/size-radius
        if closing > 0 && inward >= max(0.055,5/size) && inward > 0.55*travel &&
            radius < (resting ? 0.716 : 0.59) && speed < 5.5 {
            approachUntil = now + 0.23
            approachAnchor = cursor
        } else if now-anchor.time > 0.35 || inward < -0.018 || speed > 5.5 {
            approachAnchor = cursor
            if !touching && inward < -0.018 { approachUntil = now }
        }
        if radius > 0.76 || closing < -0.06 { approachUntil = now }

        // A fast pass through the sprite must finish nearby before it
        // counts as a surprise. A single crossing from the front is harmless.
        let front = Point(sin(yaw),-cos(yaw))
        if speed > 7.5 && closing > 0.55*length(delta) && length(old) > 0.29 &&
            dot(old,front) < -0.55*length(old) && radius < 0.5 && length(delta) < 2.5 {
            rush = cursor
        }
        if let rush, now-rush.time > 0.18 || radius > 0.52 { self.rush = nil }
        if let rush, touching && now-rush.time >= 0.065 && speed < 2.0 &&
            now-lastSurprise > 1.2 {
            input.startled = true
            lastSurprise = now
            self.rush = nil
        }

        // Rearm a crowding event only on real withdrawal of the cursor.
        if let contact, radius > 0.46 && now-contact.time < 0.65 &&
            length(cursor.point-contact.point) > size*0.20 && closing < 0 {
            away = cursor
            self.contact = nil
        }
        if let away, now-away.time > 2.2 { self.away = nil }
        if touching {
            if let away, closing > 0 && length(cursor.point-away.point) > size*0.17 &&
                now-away.time >= 0.05 {
                input.intrusion = true
                self.away = nil
            }
            lastContact = now
            contact = cursor
            turn(cursor, size:size)
        }
        // Between the ear tips the fur can briefly leave the projected
        // face ellipse, particularly as she leans into the hand. Continue
        // a short sweep locally, but never synthesize a turn off the body.
        let grace = radius < 0.35 ? 0.24 : 0.10
        if now-lastContact > grace || now-lastMotion > 0.18 || radius > 0.48 {
            pivot = nil
            extreme = nil
            strokeUntil = now
            roughUntil = now
            lastTurn = -Double.infinity
        }
        input.rough = now < roughUntil
        input.stroking = !input.rough && now < strokeUntil
        input.approaching = now < approachUntil || input.stroking || input.rough
        return input
    }

    /// Require an out-and-back stroke of meaningful width. Measure each
    /// sweep between turning points rather than summing sensor jitter.
    private mutating func turn(_ cursor: Sample, size: Double) {
        guard let pivot, let extreme else {
            self.pivot = cursor
            self.extreme = cursor
            return
        }
        let axis = extreme.point-pivot.point
        let span = length(axis)
        let width = max(7.0,0.105*size)
        let reversed = dot(extreme.point-cursor.point,axis)
        if span >= width*0.45 && reversed > span*width*0.70 {
            // Starting halfway along the forehead gives us only half a
            // sweep. Save that first extremum without counting it as a pet.
            if span >= width {
                let speed = span/size/max(0.001,extreme.time-pivot.time)
                if speed > 4.0 || cursor.time-lastTurn < 0.145 {
                    roughUntil = cursor.time+0.32
                }
                strokeUntil = cursor.time+0.45
                lastTurn = cursor.time
            }
            self.pivot = extreme
            self.extreme = cursor
        } else if length(cursor.point-pivot.point) > span {
            self.extreme = cursor
        }
    }
}
