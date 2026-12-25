import AppKit
import Metal

/// Exercise the same projected joints used for touch hit testing, including
/// the captured pose left behind when a gesture interrupts another.
@main struct ExpressionTests {
    typealias Vec = SIMD4<Float>
    static func main() throws {
        guard MTLCreateSystemDefaultDevice() != nil else {
            print("SKIP expression rendering: no Metal device")
            exit(77)
        }
        let gpu = try KittenGPU(source:String(contentsOfFile:"Renderer/Cat.metal",encoding:.utf8))
        let side = 96
        let border = frameBorder(side:side)
        func sample(_ expression:Expression, _ yaw:Float = 0, _ pose:Pose = .sit,
                    from:[Vec] = [], weight:Float = 1) throws -> ([Vec], Int) {
            let frame = Vec(pose.rigID,0,yaw,1)
            let (image,joints) = try gpu.image(frame,motion:Vec(1,0,0,0),previous:Vec(-1,0,weight,1),
                                               expression:expression.rig,source:from,side:side)
            guard let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data)
            else { fatalError("No expression image") }
            precondition(!border.contains { bytes[4*$0+3] > 16 }, "Clipped \(pose) at \(yaw): \(expression)")
            precondition(joints.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
            // Count blue iris pixels. The dark mask rules out a plain brightness check.
            let iris = stride(from:0,to:side*side*4,by:4).filter { bytes[$0+3] > 200 && Int(bytes[$0+2]) > Int(bytes[$0]) + 45 }
            return (joints,iris.count)
        }
        let (neutral,open) = try sample(.init())
        let (closed,blink) = try sample(.init(face:Vec(1,0,0,0)))
        precondition(open > 20 && closed == neutral && blink < open / 2)
        let nuzzle = Expression(face:Vec(0.86,0.63,0.87,1),body:Vec(0,0,0.45,0.64),detail:Vec(0.2,0,0,0))
        let upset = Expression(body:Vec(0.78,0,0,-1),detail:Vec(-0.53,1,-0.6,0))
        let rub = try sample(nuzzle).0
        let recoil = try sample(.init(body:Vec(0,1,0,0))).0
        precondition(rub[26].y < neutral[26].y-12 && rub[0].x > neutral[0].x+4)
        precondition(rub[2].z > neutral[2].z && rub[9].y < neutral[9].y)
        precondition(recoil[0].z > neutral[0].z && recoil[0].w < neutral[0].w)
        for s: Float in [-1,1] {
            let turn = try sample(.init(detail:Vec(0,0,s,0))).0
            let ear = try sample(.init(detail:Vec(s,0,0,0))).0
            let push = try sample(.init(detail:Vec(0,s,0,0))).0
            let tip = s < 0 ? 28:29
            precondition((turn[26].x-neutral[26].x)*s > 20 && ear[tip].z < neutral[tip].z)
            for foot in [13,17,21,25] {
                if foot == (s < 0 ? 13:17) { precondition(push[foot].z > 0.8) }
                else { precondition(push[foot] == neutral[foot]) }
            }
        }
        var a = Moment(pose:.sit,time:0,facingLeft:false)
        a.expression = nuzzle
        var b = a
        b.expression = upset
        b.blend = 0.34
        b.source = [PoseSample(a)]
        let before = try sample(upset,from:b.rigSource,weight:Float(b.blend)).0
        b.source.append(PoseSample(b))
        let after = try sample(.init(),0,.walk,from:b.rigSource,weight:0).0
        for (p,q) in zip(before,after) {
            precondition(hypot(p.x-q.x,p.y-q.y) < 0.02)
        }
        for heading in 0..<8 {
            let yaw = Float(heading) * .pi / 4
            for pose: Pose in [.sit,.idle] {
                for e in [nuzzle,upset,Expression(body:Vec(0,1,0,1)),Expression(body:Vec(0,0,1,-1))] {
                    _ = try sample(e,yaw,pose)
                }
                for t in 1...12 {
                    _ = try sample(.init(detail:Vec(0,0,0,Float(t)/12)),yaw,pose)
                }
            }
        }
        print("Expressions: blink, nuzzle, recoil, ears, paws, interrupted blends and belly rolls at eight headings")
    }
}
