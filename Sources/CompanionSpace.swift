import CoreGraphics
import Foundation

/// A home beside the pointer, in AppKit coordinates. Only the goal is chosen
/// here. Motion still owns the cat's position, acceleration and arrival.
struct CompanionSpace {
    private var frame = CGRect.null
    private var heading: CGFloat = home
    private var anchor: CGPoint?
    private var control: CGRect?
    private var last: (point:CGPoint, size:CGFloat, goal:CGPoint)?
    private var corner: CGFloat?
    private static let home: CGFloat = -0.68

    /// Keep the side of the approach after a jump. A stationary cursor
    /// should not make the cat walk across it to regain her usual side.
    mutating func approach(from body:CGPoint, toward point:CGPoint) {
        heading = atan2(body.y-point.y,body.x-point.x)
        anchor = point
        last = nil
    }

    mutating func destination(mouse: CGPoint, screen: CGRect, size: CGFloat,
                              avoid: CGRect? = nil) -> CGPoint {
        let display = screen.standardized
        guard !display.isInfinite, !display.isNull, display.width.isFinite,
              display.height.isFinite else { return .zero }
        guard size.isFinite, size > 0, mouse.x.isFinite, mouse.y.isFinite else {
            return CGPoint(x:display.midX, y:display.midY)
        }
        let half = size/2
        let room = CGRect(x:display.minX + min(half,display.width/2),
                          y:display.minY + min(half,display.height/2),
                          width:max(0,display.width-size), height:max(0,display.height-size))
        // The system cursor has a physical footprint even on the smallest pet.
        let radius = max(0.76*size, 21 + 0.33*size)
        if frame != display {
            self = CompanionSpace()
            frame = display
        }
        // After a detour, return to the preferred side by distance travelled.
        // Jitter and repeated samples at rest must never rotate the target.
        // At a diagonal approach, the two edges can pinch a whole quadrant
        // off the circle. Turn inward ahead of it while both routes are open.
        let horizontal = min(mouse.x-room.minX,room.maxX-mouse.x)
        let vertical = min(mouse.y-room.minY,room.maxY-mouse.y)
        let near = max(horizontal,vertical)
        let zone = min(2.6*radius,0.49*min(room.width,room.height))
        if zone > 1.25*radius {
            if near < zone {
                corner = atan2(mouse.y < room.midY ? 1.0 : -1.0,mouse.x < room.midX ? 1.0 : -1.0)
            } else if near > zone + 0.3*radius { corner = nil }
        } else { corner = nil }
        let goal = corner ?? Self.home
        if let last = anchor {
            let travel = hypot(mouse.x-last.x, mouse.y-last.y)
            let deadBand = max(5,0.08*size)
            if travel>deadBand {
                let turn = atan2(sin(goal-heading),cos(goal-heading))
                let step = (corner == nil ? 0.7/radius:3.8/zone)*(travel-deadBand)
                heading += min(step,max(-step,turn))
                let k = deadBand/travel
                anchor = CGPoint(x:mouse.x+(last.x-mouse.x)*k,y:mouse.y+(last.y-mouse.y)*k)
            }
        } else { anchor = mouse; heading = goal }
        // Turn before hitting the tangent. Moving a circle by one point
        // very near tangency could otherwise displace the goal by ten.
        var ux = cos(heading), uy = sin(heading)
        let xr = (ux>0 ? room.maxX-mouse.x : mouse.x-room.minX)/radius
        let yr = (uy>0 ? room.maxY-mouse.y : mouse.y-room.minY)/radius
        let bendX = min(0.56,max(0,1.56-xr))
        let bendY = min(0.56,max(0,1.56-yr))
        if abs(uy) < bendX {
            uy = uy < 0 ? -bendX:bendX
            ux = (ux < 0 ? -1:1)*sqrt(1-uy*uy)
        } else if abs(ux) < bendY {
            ux = ux < 0 ? -bendY:bendY
            uy = (uy < 0 ? -1:1)*sqrt(1-ux*ux)
        }
        let desired = CGPoint(x:mouse.x+radius*ux, y:mouse.y+radius*uy)

        // An accessibility hit can alternate between a button and its label.
        // Keep its bounds until the pointer actually leaves the control.
        let old = control
        if let rect = avoid?.standardized, !rect.isEmpty, !rect.isInfinite,
           rect.height <= 164, rect.width * rect.height < 0.22*display.width*display.height,
           rect.width <= max(360,4*size) || rect.height <= 62,
           rect.insetBy(dx:-8,dy:-8).contains(mouse) {
            control = rect
        } else if control?.insetBy(dx:-8,dy:-8).contains(mouse) != true {
            control = nil
        }
        if let last, old == control, last.point == mouse, last.size == size { return last.goal }
        let clearance = half + 3
        let blocked = control?.insetBy(dx:-clearance,dy:-clearance)
        var best = desired
        var cost = CGFloat.infinity

        // On a straight edge, follow the intersection of the comfort circle
        // and the edge instead of jumping to the opposite side of the cursor.
        func search(_ l: CGFloat, _ r: CGFloat, _ b: CGFloat, _ t: CGFloat) {
            guard l<=r, b<=t else { return }
            func consider(_ x:CGFloat,_ y:CGFloat) {
                let p = CGPoint(x:min(r,max(l,x)), y:min(t,max(b,y)))
                let dx = p.x-mouse.x, dy = p.y-mouse.y
                let d = hypot(dx,dy)
                let alignment = (dx*ux+dy*uy)/max(d,0.0001)
                let value = 1-alignment + (d<radius ? 12:3)*abs(d-radius)/radius
                if value < cost { best = p; cost = value }
            }
            consider(desired.x,desired.y)
            if cost < 1e-7 { return }
            for x in [l,r] {
                let dx = x-mouse.x
                let y = sqrt(max(0,radius*radius-dx*dx))
                consider(x,mouse.y+y)
                consider(x,mouse.y-y)
            }
            for y in [b,t] {
                let dy = y-mouse.y
                let x = sqrt(max(0,radius*radius-dy*dy))
                consider(mouse.x+x,y)
                consider(mouse.x-x,y)
            }
        }
        let l = room.minX, r = room.maxX, b = room.minY, t = room.maxY
        if let obstacle = blocked, obstacle.intersects(room) {
            search(l,r,b,min(t,obstacle.minY))
            search(l,r,max(b,obstacle.maxY),t)
            search(l,min(r,obstacle.minX),b,t)
            search(max(l,obstacle.maxX),r,b,t)
        }
        // A narrow preview, or a control filling the available area, may
        // make full clearance impossible. The pointer mask still applies.
        if !cost.isFinite || hypot(best.x-mouse.x,best.y-mouse.y) > 2.2*radius {
            cost = .infinity
            search(l,r,b,t)
        }
        last = (mouse,size,best)
        heading = atan2(best.y-mouse.y,best.x-mouse.x)
        return best
    }

    /// The cursor is a hotspot relative to the sprite's top-left corner.
    static func opacity(cursor: CGPoint, side: CGFloat, petting: Double = 0) -> CGFloat {
        guard side>0 else { return 1 }
        let d = hypot(cursor.x-side/2,cursor.y-side/2)/side
        let t = min(1,max(0,(d-0.12)/0.52))
        let cleared = 0.24 + 0.76*t*t*(3-2*t)
        return cleared+(1-cleared)*0.96*min(1,max(0,petting))
    }

    /// Call after drawing into the transparent sprite, in flipped local points.
    /// Clear the hotspot and feather the outer ring with destination-out.
    static func protect(_ g: CGContext, cursor: CGPoint, side: CGFloat, petting: Double = 0) {
        let depth = min(1,max(0,petting))
        let inner = 20-16*depth
        let outer = inner + min(16,max(6,side*0.13))*(1-0.48*depth)
        guard side>0, cursor.x >= -outer, cursor.y >= -outer,
              cursor.x <= side+outer, cursor.y <= side+outer else { return }
        g.saveGState()
        g.clip(to:CGRect(x:0,y:0,width:side,height:side))
        g.setAlpha(1)
        g.setBlendMode(.destinationOut)
        g.drawRadialGradient(erase, startCenter:cursor,startRadius:inner,
                             endCenter:cursor,endRadius:outer,options:.drawsBeforeStartLocation)
        g.restoreGState()
    }

    private static let erase = CGGradient(colorSpace:CGColorSpaceCreateDeviceGray(),
        colorComponents:[0,1, 0,0.84, 0,0.5, 0,0.16, 0,0],
        locations:[0,0.25,0.5,0.75,1],count:5)!
}
