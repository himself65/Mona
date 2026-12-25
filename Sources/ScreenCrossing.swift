import Foundation

enum DisplayEdge: Int, Codable {
    case left, right, bottom, top
    var opposite: Self {
        switch self {
        case .left: .right
        case .right: .left
        case .bottom: .top
        case .top: .bottom
        }
    }
    var horizontal: Bool { self == .left || self == .right }
    var normal: CGPoint {
        switch self {
        case .left: CGPoint(x:-1,y:0)
        case .right: CGPoint(x:1,y:0)
        case .bottom: CGPoint(x:0,y:-1)
        case .top: CGPoint(x:0,y:1)
        }
    }
    static func closest(_ p:CGPoint,_ r:CGRect) -> (edge:Self,distance:Double) {
        let options: [(Self,Double)] = [(.left,p.x-r.minX),(.right,r.maxX-p.x),
                                       (.bottom,p.y-r.minY),(.top,r.maxY-p.y)]
        return options.min { $0.1 < $1.1 }!
    }
    /// For adjacent displays, use their actual common side. For a diagonal
    /// gap choose the dominant axis between the closest edges.
    static func between(_ a:CGRect,_ b:CGRect) -> Self {
        let gapX = max(a.minX-b.maxX,b.minX-a.maxX)
        let gapY = max(a.minY-b.maxY,b.minY-a.maxY)
        if gapX >= gapY { return b.midX > a.midX ? .right:.left }
        return b.midY > a.midY ? .top:.bottom
    }
    func point(_ mouse:CGPoint,_ screen:CGRect,_ size:Double) -> CGPoint {
        let r = screen.insetBy(dx:min(size,screen.width)/2,dy:min(size,screen.height)/2)
        let x = min(r.maxX,max(r.minX,mouse.x)), y = min(r.maxY,max(r.minY,mouse.y))
        switch self {
        case .left: return CGPoint(x:r.minX,y:y)
        case .right: return CGPoint(x:r.maxX,y:y)
        case .bottom: return CGPoint(x:x,y:r.minY)
        case .top: return CGPoint(x:x,y:r.maxY)
        }
    }
    func inset(_ p:CGPoint,_ screen:CGRect) -> Double {
        let boundary = point(p,screen,0)
        return (boundary.x-p.x)*normal.x + (boundary.y-p.y)*normal.y
    }
}

/// A fixed physical seam and a separate usable landing area. Only one side
/// of the seam renders at a time. Neither the route nor the rig uses a fade.
struct EdgePath {
    let screen, visible: CGRect
    let edge: DisplayEdge
    let start: Double
    let size: Double
    let origin, end: CGPoint
    let duration: Double
    let incoming: Bool
    let source: Moment
    let carry: Motion.Carry

    private static func ease(_ x:Double) -> Double {
        let k = min(1,max(0,x))
        return k*k*(3-2*k)
    }

    /// Pursuit clamps both axes. Near a corner the body can already be
    /// over a side dock before it reaches the edge it is running toward.
    func needsReentry(at position:CGPoint) -> Bool {
        let room = visible.insetBy(dx:min(size,visible.width)/2,dy:min(size,visible.height)/2)
        return !room.insetBy(dx:-0.001,dy:-0.001).contains(position)
    }

    init(outOf screen:CGRect,visible:CGRect,edge:DisplayEdge,at seam:CGPoint,now:Double,
         size:Double,position:CGPoint,moment:Moment,carry:Motion.Carry) {
        self.screen = screen; self.visible = visible; self.edge = edge
        start = now; self.size = size; self.carry = carry; self.source = moment
        incoming = false; origin = position
        let border = edge.point(seam,screen,size)
        let n = edge.normal
        end = CGPoint(x:border.x+n.x*size*1.02,y:border.y+n.y*size*1.02)
        let distance = hypot(end.x-position.x,end.y-position.y)
        let limit = Motion.maxSpeed(for:size) * (carry.exhausted ? 0.25:0.98)
        let speed = min(limit,size*(4.35+3.55*Self.ease(distance/size-1.7)))
        // Ramp from rest, then keep running through the edge. No braking
        // at a clamped center (the last half stride is beyond the display).
        duration = max(0.23,distance/speed + (moment.pose.isGait ? 0.018:0.068))
    }

    init(into screen:CGRect,visible:CGRect,edge:DisplayEdge,at seam:CGPoint,now:Double,
         size:Double,carry:Motion.Carry,from:CGPoint? = nil) {
        self.screen = screen; self.visible = visible; self.edge = edge
        start = now; self.size = size; self.carry = carry; incoming = true
        source = Moment(pose:.idle,time:0,facingLeft:false)
        let r = visible.insetBy(dx:min(size,visible.width)/2,dy:min(size,visible.height)/2)
        var border = edge.point(seam,screen,size)
        if edge.horizontal {
            border.y = max(r.minY,min(max(r.minY,r.maxY-size*0.28),border.y))
        } else {
            border.x = max(r.minX,min(r.maxX,border.x))
        }
        let n = edge.normal
        origin = from ?? CGPoint(x:border.x+n.x*size*1.02,y:border.y+n.y*size*1.02)
        let reach = (carry.exhausted ? 1.10:1.39)*size
        end = CGPoint(x:min(r.maxX,max(r.minX,origin.x-n.x*(reach+size*0.52))),
                      y:min(r.maxY,max(r.minY,origin.y-n.y*(reach+size*0.52))))
        duration = carry.exhausted ? 0.63:0.53
    }

    func sample(_ now:Double, mood:MoodCarry? = nil) -> EdgeFrame {
        let elapsed = max(0,now-start)
        let u = min(1,elapsed/duration)
        let d = hypot(end.x-origin.x,end.y-origin.y)
        let n = edge.normal
        var part: Double
        var m: Moment
        var state = carry
        // Flight geometry uses the takeoff snapshot. Carry forward any
        // change in mood since the previous frame, including time to cool off.
        if let mood { state.mood = mood }
        if incoming {
            // Ballistic travel up to forepaw contact, then the feet absorb
            // the remaining 0.09 body lengths in sync with the skeleton.
            let flight = min(1,u/0.66)
            let residual = min((edge.horizontal ? 0.09:0.09*0.37461)*size/max(1,d),0.12)
            if u < 0.66 {
                let slope = min(1,13.2*residual/max(0.01,1-residual))
                part = (1-residual)*flight*(1+(1-slope)*(1-flight))
            } else {
                part = 1-residual*pow(max(0,(0.76-u)/0.10),2)
            }
            let yaw = atan2(-n.x,n.y)
            m = Moment(pose:.idle,time:elapsed,facingLeft:yaw<0,yaw:yaw)
            m.edgeLeap = Float(u)
            let height = (carry.exhausted ? 0.15:0.25)*(edge.horizontal ? 1:0.52)
            m.edgeHeight = height*4*flight*(1-flight)
        } else {
            let ramp = min(duration*0.65,source.pose.isGait ? 0.036:0.136)
            let travel = elapsed<ramp ? 0.5*elapsed*elapsed/ramp : elapsed-ramp*0.5
            part = min(1,travel/(duration-0.5*ramp))
            let bearing = atan2(end.x-origin.x,origin.y-end.y)
            let turn = Self.ease(elapsed/0.112)
            let straighten = Self.ease(1-max(0,d*(1-part)-size*0.5)/(1.48*size))
            func angle(_ a:Double,_ b:Double,_ x:Double) -> Double {
                let result = a+atan2(sin(b-a),cos(b-a))*x
                return atan2(sin(result),cos(result))
            }
            let target = angle(bearing,atan2(n.x,-n.y),straighten)
            let yaw = angle(source.yaw,target,turn)
            let gait: Pose = carry.exhausted ? .trot : d>size*2.15 ? .sprint:.run
            let cycles = min(d/size/(gait == .trot ? 0.58:0.94),4.55*duration)
            let phase = (carry.phase+cycles*part).truncatingRemainder(dividingBy:1)
            m = Moment(pose:gait,time:gait.clip.seconds*phase,facingLeft:yaw<0,yaw:yaw)
            m.previous = source.pose; m.previousTime = source.time; m.blend = turn
            m.strideScale = 1.10
            state.phase = phase
        }
        let center = CGPoint(x:origin.x+(end.x-origin.x)*part,
                             y:origin.y+(end.y-origin.y)*part+size*m.edgeHeight)
        return EdgeFrame(screen:screen,visible:visible,center:center,moment:m,carry:state)
    }
}

/// Same Mac, separate physical displays. The pointer can already be on a
/// different display while the cat is still running across the first one.
struct LocalCrossing {
    private var home: (screen:CGRect,visible:CGRect)?
    private var lastMouse: CGPoint?
    private var path: EdgePath?
    private var destination: (screen:CGRect,visible:CGRect)?
    private var seam = CGPoint.zero
    var active:Bool { path != nil }

    mutating func step(now:Double,mouse:CGPoint,screen:CGRect,visible:CGRect,size:Double,
                       position:CGPoint,moment:Moment,carry:Motion.Carry) -> EdgeFrame? {
        let pointer = (screen:screen,visible:visible)
        defer { lastMouse = mouse }
        guard let home else { self.home = pointer; return nil }
        if let trip = path {
            if trip.incoming {
                // Finish the landing before responding to another crossing.
                // No queue: only the latest pointer display matters.
                if now-trip.start>=trip.duration { path = nil }
                return trip.sample(now,mood:carry.mood)
            }
            if screen == home.screen {
                path = nil; destination = nil
                // Pulling back mid-run simply releases normal pursuit. If a
                // paw has crossed the bezel, jump back from that exact spot.
                guard trip.needsReentry(at:position) else { return nil }
                let back = EdgePath(into:screen,visible:visible,edge:trip.edge,at:seam,
                                    now:now,size:size,carry:carry,from:position)
                path = back
                return back.sample(now)
            }
            if now-trip.start<trip.duration { return trip.sample(now,mood:carry.mood) }
            let target = destination ?? pointer
            let arrival = EdgePath(into:target.screen,visible:target.visible,edge:trip.edge.opposite,
                                   at:seam,now:now,size:size,carry:carry)
            self.home = target; destination = nil; path = arrival
            return arrival.sample(now)
        }
        guard screen != home.screen else { self.home = pointer; return nil }
        let edge = DisplayEdge.between(home.screen,screen)
        // Intersect the last pointer segment with the boundary. Keep this
        // tangent coordinate on both displays, including offset arrangements.
        let previous = lastMouse ?? position
        let before = edge.inset(previous,home.screen)
        let after = edge.inset(mouse,home.screen)
        let t = before>after ? min(1,max(0,before/(before-after))) : 1
        seam = CGPoint(x:previous.x+(mouse.x-previous.x)*t,y:previous.y+(mouse.y-previous.y)*t)
        let run = EdgePath(outOf:home.screen,visible:home.visible,edge:edge,at:seam,now:now,
                           size:size,position:position,moment:moment,carry:carry)
        destination = pointer; path = run
        return run.sample(now)
    }
}

/// Keep AppKit's window wholly inside a single physical display. Translate
/// the artwork *within* the panel to clip the silhouette at the real bezel.
/// This also works with separate Spaces or two abutting screens.
struct EdgeViewport {
    let panel: CGRect
    let artwork: CGRect
    init(frame:EdgeFrame,size:Double) {
        let screen = frame.screen
        let w = min(size,screen.width)
        let h = min(screen.height,size+(frame.moment.edgeLeap>=0 ? ceil(size*0.32):0))
        let x = frame.center.x-size/2, top = frame.center.y+size/2
        panel = CGRect(x:min(screen.maxX-w,max(screen.minX,round(x))),
                       y:min(screen.maxY-h,max(screen.minY,round(top)-h)),
                       width:w,height:h)
        artwork = CGRect(x:x-panel.minX,y:panel.maxY-top,width:size,height:size)
    }
}
