import Foundation
import CoreGraphics

@main struct SpaceTests {
    static func distance(_ p:CGPoint,_ q:CGPoint) -> CGFloat { hypot(p.x-q.x,p.y-q.y) }

    static func mask(_ scale:Int) {
        let extent = 128*scale
        let g = CGContext(data:nil,width:extent,height:extent,bitsPerComponent:8,
                          bytesPerRow:extent*4,space:CGColorSpaceCreateDeviceRGB(),
                          bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        g.translateBy(x:0,y:CGFloat(extent))
        g.scaleBy(x:CGFloat(scale),y:-CGFloat(scale))
        g.setFillColor(gray:1,alpha:1)
        g.fill(CGRect(x:0,y:0,width:128,height:128))
        let cursor = CGPoint(x:51,y:39)
        CompanionSpace.protect(g,cursor:cursor,side:128)
        let data = g.data!.assumingMemoryBound(to:UInt8.self)
        func alpha(_ x:Int,_ y:Int)->UInt8 { data[4*(extent*scale*y+x*scale)+3] }
        for y in 0..<128 {
            for x in 0..<128 {
                let p = CGPoint(x:CGFloat(x)+0.5/CGFloat(scale),y:CGFloat(y)+0.5/CGFloat(scale))
                let d = distance(cursor,p)
                if d<19.9 { precondition(alpha(x,y)==0) }
                if d>36.1 { precondition(alpha(x,y)==255) }
            }
        }
        precondition((10...240).contains(alpha(79,39)))
        precondition(CompanionSpace.opacity(cursor:CGPoint(x:64,y:64),side:128)<0.4)
        precondition(CompanionSpace.opacity(cursor:CGPoint(x:-40,y:64),side:128)==1)
    }

    static func main() {
        var checks = 0
        var space = CompanionSpace()
        let monitors = [CGRect(x:-1432,y:52,width:1432,height:899),
                        CGRect(x:0,y:-1047,width:1680,height:1024)]
        for side:CGFloat in [42,78,128] {
            for display in monitors {
                let mid = CGPoint(x:display.midX,y:display.midY)
                let p = space.destination(mouse:mid,screen:display,size:side)
                precondition(p.x>mid.x && p.y<mid.y)
                let text = display.insetBy(dx:40,dy:60)
                precondition(space.destination(mouse:mid,screen:display,size:side,avoid:text)==p)
                for x in [display.minX,display.midX,display.maxX] {
                    for y in [display.minY,display.midY,display.maxY] {
                        let point = CGPoint(x:x,y:y)
                        var trial = CompanionSpace()
                        let button = CGRect(x:x-35,y:y-12,width:70,height:24)
                        let goal = trial.destination(mouse:point,screen:display,size:side,avoid:button)
                        let panel = CGRect(x:goal.x-side/2,y:goal.y-side/2,width:side,height:side)
                        precondition(!panel.intersects(button))
                        precondition(trial.destination(mouse:point,screen:display,size:side)==goal)
                    }
                }
                for i in 0..<80 {
                    var trial = CompanionSpace()
                    let angle = Double(i)*Double.pi/40
                    let u = cos(angle), v = sin(angle)
                    let range = min(abs(display.width/2/u),abs(display.height/2/v))
                    var prior = mid
                    for j in 0...Int(range.rounded(.up)) {
                        let d = min(range,CGFloat(j))
                        let point = CGPoint(x:mid.x+u*d,y:mid.y+v*d)
                        let goal = trial.destination(mouse:point,screen:display,size:side)
                        precondition((0.65...0.84).contains(distance(point,goal)/side))
                        precondition(display.insetBy(dx:side/2-0.001,dy:side/2-0.001).contains(goal))
                        precondition(trial.destination(mouse:point,screen:display,size:side)==goal)
                        if j>0 { precondition(distance(goal,prior)<3.5) }
                        prior=goal
                        checks+=1
                    }
                }
            }
        }
        let small = CGRect(x:20,y:90,width:175,height:82)
        let goal = space.destination(mouse:small.origin,screen:small,size:262)
        precondition(goal == CGPoint(x:small.midX,y:small.midY))
        mask(1); mask(2)
        print("Companion space passed \(checks) samples, two displays, 1x and 2x masks.")
    }
}
