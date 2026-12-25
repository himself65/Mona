import Foundation

/// Paired instances pass one ownership token over an ordered connection.
/// Coordinates, screen contents, app identities and raw inputs stay local.
struct RelayRoute {
    private static let messageLimit = 2048
    private typealias Edge = DisplayEdge
    private enum Message: Codable {
        case request(epoch:UInt32,edge:Edge?,manual:Bool)
        case pass(epoch:UInt32,edge:Edge,carry:Motion.Carry)
    }
    struct Output {
        var visible = true
        var alpha = 1.0
        var frame: EdgeFrame?
        var door: CGPoint?
        var arrival: Motion.Carry?
        var send: Data?
    }
    private var epoch: UInt32 = 0
    private(set) var here = true
    private var last: CGPoint?
    private var lastInput = -Double.infinity
    private var lastRequest = -Double.infinity
    private var lastEdge: (edge:Edge,time:Double)?
    private var startPoint: CGPoint?
    private var samples = 0
    private var request: (time:Double,edge:Edge?,manual:Bool)?
    private var leaving: (start:Double,edge:Edge,door:CGPoint,manual:Bool)?
    private var arrival: (edge:Edge,carry:Motion.Carry)?
    private var path: EdgePath?
    private var entryPoint: CGPoint?
    private var requestPoint: CGPoint?
    private var until = -Double.infinity
    private var summonRequested = false

    mutating func connect(host:Bool) {
        self = RelayRoute()
        here = host
    }
    mutating func summon() { if !here { summonRequested = true } }

    mutating func receive(_ data:Data, now:Double) {
        guard data.count <= Self.messageLimit, let message = try? JSONDecoder().decode(Message.self,from:data) else { return }
        switch message {
        case let .request(number,edge,manual):
            guard here, number == epoch, leaving == nil else { return }
            if request?.manual != true { request = (now,edge,manual) }
        case let .pass(number,edge,state):
            guard !here, number == epoch &+ 1, state.valid else { return }
            epoch = number; here = true
            arrival = (edge,state)
            request = nil; summonRequested = false
            startPoint = nil; samples = 0
        }
    }

    mutating func step(now:Double,mouse:CGPoint,screen:CGRect,size:Double,position:CGPoint,
                       resting:Bool,carry:Motion.Carry,moment:Moment? = nil,visible:CGRect? = nil) -> Output {
        let work = visible ?? screen
        let hit = Edge.closest(mouse,screen)
        let travel = last.map { hypot(mouse.x-$0.x,mouse.y-$0.y) } ?? 0
        if travel>0.4 {
            if now-lastInput>0.30 {
                samples = 0; startPoint = nil
                if !here { lastEdge = nil; entryPoint = nil }
            }
            if !here, samples==0, let last {
                startPoint = last
                let earlier = Edge.closest(last,screen)
                if hit.distance<27 { lastEdge = (hit.edge,now); entryPoint = mouse }
                else if earlier.distance<27 { lastEdge = (earlier.edge,now); entryPoint = mouse }
            }
            if hit.distance<27 && (here || lastEdge == nil) {
                lastEdge = (hit.edge,now)
                if !here { entryPoint = mouse }
            }
            lastInput = now
            samples += 1
        }
        last = mouse
        if !here {
            var output = Output(visible:false,alpha:0)
            // Use displacement, not total path length. A jittery pointer at
            // the boundary must never drag her back and forth.
            let recentMotion = startPoint.map { hypot(mouse.x-$0.x,mouse.y-$0.y) } ?? 0
            let moved = now>=until && now-lastRequest>0.27 && now-lastInput<0.20 &&
                (recentMotion>=16 || (recentMotion>=5 && samples>=2 && lastEdge != nil))
            if summonRequested || moved {
                let edge = lastEdge.flatMap { now-$0.time<0.85 ? $0.edge:nil }
                output.send = try? JSONEncoder().encode(Message.request(epoch:epoch,edge:edge,manual:summonRequested))
                // Save this locally. While Teemo runs to the seam the pointer
                // may have moved all the way across the receiving display.
                if now-lastRequest>0.9 || summonRequested { requestPoint = entryPoint ?? mouse }
                lastRequest = now
                startPoint = nil; samples = 0
                summonRequested = false
            }
            return output
        }

        var output = Output()
        if let arrival {
            self.arrival = nil
            output.arrival = arrival.carry
            path = EdgePath(into:screen,visible:work,edge:arrival.edge,at:requestPoint ?? mouse,
                            now:now,size:size,carry:arrival.carry)
            entryPoint = nil; requestPoint = nil
        }
        if let current = path, current.incoming {
            // The local Motion still belongs to the previous visit on the
            // arrival frame. Adopt the sender first, then use live updates.
            let f = current.sample(now,mood:(output.arrival ?? carry).mood)
            output.frame = f
            output.door = current.edge.point(mouse,screen,size)
            output.alpha = now == current.start ? 0:1
            if now-current.start>=current.duration { path = nil }
            return output
        }
        if let r = request {
            let edge = lastEdge.flatMap { now-$0.time<1.4 ? $0.edge:nil }
            let nearEdge = edge != nil || r.edge != nil || hit.distance<27
            let busy = resting && !r.manual
            if busy || now-r.time>0.80 || (!r.manual && lastInput>r.time+0.08) {
                request = nil
            } else if r.manual || now-lastInput >= (nearEdge ? 0.085:0.38) {
                let exit = edge ?? r.edge?.opposite ?? hit.edge
                leaving = (now,exit,exit.point(mouse,screen,size),r.manual)
                request = nil
            }
        }
        if let trip = leaving {
            guard carry.valid else { return output }
            let pulledBack = now-lastInput<0.04 && hit.distance>32 && travel>3
            if !trip.manual && (resting || pulledBack) {
                leaving = nil
                if let path, path.needsReentry(at:position) {
                    // Complete the clipped portion before reacting to a
                    // reversal. Never clamp a half-visible cat back inside.
                    let reentry = EdgePath(into:screen,visible:work,edge:trip.edge,at:trip.door,
                                           now:now,size:size,carry:carry,from:position)
                    self.path = reentry
                    output.frame = reentry.sample(now)
                    output.door = trip.door
                } else { path = nil }
                return output
            }
            output.door = trip.door
            if path == nil {
                if trip.manual && resting && now-trip.start<1.22 { return output }
                path = EdgePath(outOf:screen,visible:work,edge:trip.edge,at:trip.door,now:now,size:size,
                                position:position,moment:moment ?? Moment(pose:.idle,time:0,facingLeft:false),
                                carry:carry)
            }
            guard let path else { return output }
            if now-path.start<path.duration {
                output.frame = path.sample(now,mood:carry.mood)
            } else {
                // Retain ownership until a complete, acceptable token exists.
                let next = epoch &+ 1
                let token = Message.pass(epoch:next,edge:trip.edge.opposite,carry:carry)
                guard let packet = try? JSONEncoder().encode(token), packet.count <= Self.messageLimit else { return output }
                epoch = next
                output.send = packet
                here = false; leaving = nil; lastEdge = nil; self.path = nil
                samples = 0; startPoint = nil
                until = now+0.18
                output.visible = false; output.alpha = 0
            }
        }
        return output
    }
}
