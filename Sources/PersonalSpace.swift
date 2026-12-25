import Foundation

/// Commit to one destination, including when the pointer changes sides.
/// A diagonal exit is preferable to a head-on path through the cursor.
enum PersonalSpace {
    static func refuge(from body: CGPoint, pointer: CGPoint, screen: CGRect,
                       size: Double, distance: Double, yaw: Double, avoid: CGRect? = nil) -> CGPoint {
        let room = screen.insetBy(dx:min(size*0.55,screen.width/2),dy:min(size*0.55,screen.height/2))
        let away = hypot(pointer.x-body.x,pointer.y-body.y) > 1
            ? atan2(body.y-pointer.y,body.x-pointer.x) : yaw + .pi/2
        var best = body, bestScore = -Double.infinity
        for i in 0..<24 {
            let theta = away + Double(i)*Double.pi/12
            let p = CGPoint(x:min(room.maxX,max(room.minX,body.x+cos(theta)*distance)),
                            y:min(room.maxY,max(room.minY,body.y+sin(theta)*distance)))
            let dx = p.x-body.x, dy = p.y-body.y
            let path = hypot(dx,dy)
            guard path > 1 else { continue }
            let clearance = hypot(p.x-pointer.x,p.y-pointer.y)
            let alignment = ((body.x-pointer.x)*dx+(body.y-pointer.y)*dy)/path
            let margin = min(room.maxX-p.x,p.x-room.minX,room.maxY-p.y,p.y-room.minY)
            let obstacle = avoid?.insetBy(dx:-size/2,dy:-size/2).contains(p) == true
            let score = 0.58*clearance+0.42*path + 0.72*alignment + 0.12*min(size,margin)
                - (obstacle ? 3*size : 0) - (alignment < -0.12*size ? 1.4*size : 0)
            if score > bestScore { bestScore = score; best = p }
        }
        return best
    }
}
