import AppKit
import Metal

/// Run from the project root with Motion, SpriteBank, KittenGPU and LiveCat.
@main struct EdgeRigTests {
    typealias Vec = SIMD4<Float>

    static func main() throws {
        guard MTLCreateSystemDefaultDevice() != nil else {
            print("SKIP edge leap rendering and shadows: no Metal device")
            exit(77)
        }
        let path = URL(fileURLWithPath:"Renderer/Cat.metal").standardizedFileURL
        let gpu = try KittenGPU(source:String(contentsOf:path,encoding:.utf8))
        let side = 112
        let border = (0..<side).flatMap { [$0,side*side-1-$0,side*$0,side*$0+side-1] }
        let ticks = Array(Set(Array(stride(from:0,through:100,by:2)) + [65,67,71,73,75,99])).sorted()
        var count = 0
        for direction in -8..<8 {
            let yaw = Float(direction) * .pi/8
            func render(_ phase:Float,_ leap:Float) throws -> (CGImage,[Vec]) {
                let p = Vec(0,phase,yaw,2)
                return try gpu.image(p,motion:Vec(1,0,0,0),previous:Vec(-1,0,1,1),edgeLeap:leap,side:side)
            }
            let end = Float(Pose.idle.progress(0.53))
            let (_,idle) = try render(end,-1)
            for tick in ticks {
                try autoreleasepool {
                    let t = Float(tick)/100
                    let (image,joints) = try render(end*t,t)
                    let frame = "yaw \(yaw), leap \(t)"
                    guard let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else {
                        preconditionFailure("Missing image for \(frame)")
                    }
                    precondition(!border.contains { bytes[4*$0+3]>16 },"Clipped silhouette for \(frame)")
                    precondition(stride(from:3,to:side*side*4,by:92).contains { bytes[$0]>128 },"Empty \(frame)")
                    for j in joints {
                        precondition((0..<256).contains(j.x) && (0..<256).contains(j.y)
                                     && j.z.isFinite && j.w.isFinite,"Invalid joint at \(frame)")
                    }
                    if tick == 0 || tick == 34 {
                        for i in [13,17,21,25] { precondition(joints[i].z>0.20,"Paw on floor at \(frame)") }
                        let nose = joints[26]
                        if abs(sin(yaw))>0.99 {
                            let lead = [13,17].map { (joints[$0].x-nose.x)*sin(yaw) }.max()!
                            precondition(lead>1,"Paws hidden by face at \(frame)")
                        }
                    }
                    if tick == 66 {
                        for i in [21,25] { precondition(joints[i].z>0.18,"Early hind contact at \(frame)") }
                    }
                    // ScreenCrossing advances by this much after front contact.
                    // The ground projection is foreshortened along the depth axis.
                    let distance = 256*Float(0.09)*pow(max(0,(0.76-t)/0.10),2)
                    for i in [13,17,21,25] where tick >= (i<20 ? 66:73) {
                        let dx = joints[i].x-idle[i].x-distance*sin(yaw)
                        let dy = joints[i].y-idle[i].y-distance*cos(yaw)*0.37461
                        precondition(abs(joints[i].z-0.117)<0.001 && hypot(dx,dy)<0.01,
                                     "Slipping paw \(i) at \(frame)")
                    }
                    if tick == 76 {
                        precondition(joints[1].z < idle[1].z-0.19 && joints[2].z < idle[2].z-0.13)
                    }
                    if tick == 90 { precondition(joints[1].z > idle[1].z+0.03) }
                    if tick == 99 {
                        for (j,k) in zip(joints,idle) { precondition(hypot(j.x-k.x,j.y-k.y)<0.5) }
                    }
                    if tick == 100 { precondition(joints==idle,"Idle discontinuity at \(frame)") }
                    count += 1
                }
            }
        }
        print("Edge leap: \(count) frames at 16 headings, clear edges, planted paws, smooth idle")
        setenv("MONA_SHADER",path.path,1)
        precondition(LiveCat.shared.ready)
        // Translate the whole drawing box as the desktop does. The diffuse
        // shadow must stay at y=198+64, outside the raised 256-point box.
        for gap in [40.0,64.0] {
            let ctx = CGContext(data:nil,width:256,height:336,bitsPerComponent:8,bytesPerRow:1024,
                                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.translateBy(x:0,y:336)
            ctx.scaleBy(x:1,y:-1)
            var m = Moment(pose:.idle,time:0.18,facingLeft:false,yaw:.pi/2)
            m.edgeLeap=0.34
            m.edgeHeight=gap/256
            LiveCat.shared.draw(m,in:ctx,rect:CGRect(x:0,y:64-gap,width:256,height:256))
            let data = ctx.data!.assumingMemoryBound(to:UInt8.self)
            func alpha(_ y:Int) -> UInt8 { data[y*1024+128*4+3] }
            let peak = (236...288).max { alpha($0)<alpha($1) }!
            precondition(abs(peak-262)<=2 && alpha(peak)>12 && alpha(peak)<60,"Misplaced shadow at \(peak)")
        }
        print("Edge shadow stays on the ground at both sampled heights")
    }
}
