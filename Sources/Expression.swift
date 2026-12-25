import Foundation

/// Independent face, posture, and ear/paw controls. Zero leaves the rig at rest.
struct Expression: Hashable {
    var face = SIMD4<Float>.zero
    var body = SIMD4<Float>.zero
    var detail = SIMD4<Float>.zero
}

extension Expression {
    func approaching(_ other: Expression, dt: Double) -> Expression {
        let f = Float(1-exp(-dt/0.080))
        return Expression(face:face+(other.face-face)*f,
                          body:body+(other.body-body)*f,
                          detail:detail+(other.detail-detail)*f)
    }

    static func response(to mind: SocialBrain, yaw: Double) -> Expression {
        let t = mind.activeTime
        let side = Float(mind.side)
        let paw: Float = abs(sin(yaw)) > 0.44 ? (sin(yaw) < 0 ? 1 : -1) : side
        func ease(_ t: Double) -> Float {
            let n = min(1,max(0,t))
            return Float(n*n*(3-2*n))
        }
        func beat(_ delay:Double, _ duration:Double) -> Float {
            ease((t-delay)/(0.30*duration))*ease((delay+duration-t)/(0.42*duration))
        }
        let sway = Float(sin(t*4.25)), flick = Float(sin(t*11.3))
        var e = Expression()
        switch mind.intent {
        case .inspect:
            e.face.y = 0.24*side
            e.detail.x = side*beat(0,0.35)
        case .enjoy, .invite:
            let rub:Float = 0.65+0.34*sway
            e.face.x = 0.48+0.52*ease(0.48+0.56*sin(4.25*t-0.75))
            e.face.y = side*rub
            e.face.z = mind.zone == .chin ? 0.98 : 0.26+0.22*rub
            e.face.w = mind.intent == .invite || mind.zone == .cheek ? rub : 0.42*rub
            if mind.zone == .back { e.body.z = 0.65+0.24*sway }
            if mind.zone == .ears { e.detail.x = side*max(0,flick) }
            e.body.w = 0.26*Float(sin(t*2.6))
        case .warn:
            e.body.x = 0.58+0.34*ease(t-0.2)
            e.body.w = flick
            e.detail.x = side*max(0,-flick)
            e.detail.z = -side*(0.60+0.24*sway)
            e.detail.y = paw*beat(0.38,0.68)
        case .startle:
            e.body.y = beat(0,0.49)
            e.body.x = 0.61
            e.detail.x = -side*beat(0.07,0.35)
        case .flee, .sidestep:
            e.body.w = beat(0,0.55)*flick
            e.body.x = 0.74*beat(0,0.82)
        case .alone:
            e.body.w = 0.68*Float(sin(t*5.4))*ease(1-t/3)
            e.detail.x = side*(beat(0.2,0.32)+beat(1.56,0.44)+beat(6.4,0.45))
            e.face.x = beat(0.8,0.69)+beat(6.7,0.54)
        case .watch:
            e.detail.x = side*beat(0.22,0.45)
            e.face.z = 0.19
        case .ignore:
            e.detail.x = -side*beat(0.03,0.26)
            e.detail.z = -side*beat(0.09,0.7)
            e.face.x = beat(0.12,0.6)
        case .lounge:
            e.detail.w = ease((t-0.3)/0.58)*ease((3.0-t)/0.72)
            e.face.x = 0.74*e.detail.w
            e.body.w = 0.36*sway
        case .play:
            e.body.w = 0.74*flick
            e.detail.y = paw*beat(0.77,0.42)
        case .returnToOwner, .follow: break
        }
        if mind.reclining { e.detail.w = 1 }
        return e
    }
}
