import AppKit
import Metal

/// Exercise the actual runtime projection at intermediate phases, not just
/// the fallback sheets. The normal desktop render always uses MSAA.
@main struct RigTests {
    // Sample the actual licks between atlas frames. Use the same joints as
    // the inspector and verify the tongue renders on the mouth side of the fur.
    static func grooming(_ gpu: KittenGPU) throws {
        func sample(_ seconds: Double, tongue: Bool = false, yaw: Double = Pose.groomYaw) throws -> [SIMD4<Float>] {
            let frame = SIMD4<Float>(Pose.groom.rigID, Float(seconds/Pose.groom.clip.seconds),
                                     Float(yaw), 2)
            let (image, joints) = try gpu.image(frame, motion: .init(1,0,0,0),
                                               previous: .init(-1,0,1,1), side: 256)
            guard let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data)
            else { fatalError("Missing grooming frame") }
            var pink = 0
            for i in stride(from: 0, to: 256*256*4, by: 4) {
                if bytes[i+3] > 240 && bytes[i] > 161 && bytes[i+1] < 128 && bytes[i+2] > bytes[i+1]+5 {
                    pink += 1
                }
            }
            precondition((pink > 8) == tongue, "Unexpected tongue coverage at \(seconds) s: \(pink)")
            return joints
        }
        let low = try sample(0.67, tongue: true)
        let high = try sample(1.79, tongue: true)
        let rightEar = try sample(3.05)
        let pause = try sample(4.0)
        let other = try sample(4.45, tongue: true)
        let leftEar = try sample(5.22)
        let flank = try sample(6.65, tongue: true)
        let rear = try sample(7.81, tongue: true)
        let opposite = try sample(7.81, tongue: true, yaw: -Pose.groomYaw)
        precondition(abs(rear[26].x-opposite[26].x)<0.1)
        let end = try sample(Pose.groom.clip.seconds)
        precondition(high[13].z > low[13].z + 0.24 && high[17].z < 0.14)
        precondition(rightEar[13].z > rightEar[0].z && rightEar[17].z < 0.14)
        precondition(pause[13].z < 0.14 && pause[17].z < 0.14)
        precondition(other[17].z > 0.48 && other[13].z < 0.14)
        precondition(leftEar[17].z > leftEar[0].z && leftEar[13].z < 0.14)
        precondition(flank[1].z < 0.45 && rear[1].z < 0.45 && rear[26].x < flank[26].x-7)
        precondition(end[1].z > 0.84 && end[13].z < 0.14 && end[17].z < 0.14)
        print("Grooming: paw licks, both ear strokes, weight transfer, flank, haunch and seated finish")
    }

    static func main() throws {
        precondition(Set(Pose.allCases.map(\.rigID)) == Set((0..<24).map(Float.init)))
        let source = try String(contentsOfFile:"Renderer/Cat.metal",encoding:.utf8)
        guard let device = MTLCreateSystemDefaultDevice() else {
            print("SKIP live rig rendering: no Metal device")
            exit(77)
        }
        print("Metal device: \(device.name)")
        let gpu = try KittenGPU(source:source)
        try grooming(gpu)
        let side=96
        var pixels = [UInt8](repeating:0,count:side*side*4)
        let edge = frameBorder(side: side)
        var count=0, bad=0
        for pose in Pose.allCases {
            for dir in 0..<8 {
                for step in 0..<12 {
                    let p=Float(step)/12
                    let yaw=Float(dir)*Float.pi/4
                    let orbit = pose == .idle && step%2==0
                    let params=SIMD4<Float>(pose.rigID,p,yaw,1)
                    let motion=SIMD4<Float>(1.08,0.58,0.25,orbit ? 1:0)
                    try autoreleasepool {
                        try pixels.withUnsafeMutableBytes { ptr in
                            try gpu.render(params,motion:motion,turning:p,side:side,into:ptr.baseAddress!,rowBytes:side*4)
                        }
                    }
                    if !stride(from:3,to:pixels.count,by:92).contains(where:{ pixels[$0]>128 }) ||
                       edge.contains(where:{ pixels[$0*4+3]>16 }) {
                        if bad<12 {print("Empty or clipped",pose,dir,step)}
                        bad+=1
                    }
                    count+=1
                }
            }
        }
        print("Live rig: \(count) frames at eight headings. Empty or clipped: \(bad)")
        precondition(bad==0)
        for heading in 0..<16 {
            for i in 0...32 {
                let p=Float(i)/32
                let frame=SIMD4<Float>(Pose.both.rigID,p,Float(heading)*Float.pi/8,1)
                try autoreleasepool {
                    try pixels.withUnsafeMutableBytes { ptr in
                        try gpu.render(frame,pounce:p,side:side,into:ptr.baseAddress!,rowBytes:4*side)
                    }
                    precondition(stride(from:3,to:pixels.count,by:92).contains { pixels[$0]>128 })
                    precondition(!edge.contains { pixels[$0*4+3]>16 })
                    guard i==16 || i==25 || i==32 else { return }
                    let (_,joints)=try gpu.image(frame,motion:.init(1,0,0,0),previous:.init(-1,0,1,1),
                                                  pounce:p,side:side)
                    if i==16 { for joint in [13,17,21,25] { precondition(joints[joint].z>0.36) } }
                    if i==25 { precondition(joints[13].z<0.16 && joints[21].z>0.16) }
                    if i==32 { for joint in [13,17,21,25] { precondition(joints[joint].z<0.13) } }
                }
            }
        }
        print("Pounce: 528 frames, 16 headings, clear edges, forepaws land first")
        for trick in Trick.allCases where trick != .none {
            for direction in [-1.0,1.0] {
                let facing = Float(0.30*direction)
                var first: [UInt8]?
                var changed = false
                for i in 0...20 {
                    let phase = Float(i)/20
                    let base = SIMD4<Float>(trick.base.rigID,phase*Float(trick.duration/4),facing,1)
                    let detail = SIMD3<Float>(Float(trick.rawValue),phase,Float(direction))
                    try autoreleasepool {
                        try pixels.withUnsafeMutableBytes { ptr in
                            try gpu.render(base,trick:detail,side:side,into:ptr.baseAddress!,rowBytes:4*side)
                        }
                    }
                    precondition(!edge.contains { pixels[$0*4+3]>16 })
                    precondition(stride(from:3,to:pixels.count,by:92).contains { pixels[$0]>128 })
                    if let first {
                        let delta = stride(from:3,to:pixels.count,by:4).filter {
                            abs(Int(first[$0])-Int(pixels[$0]))>110
                        }.count
                        if delta>120 { changed = true }
                    } else { first = pixels }
                }
                precondition(changed,"No visible change for \(trick)")
            }
        }
        print("Seven gestures: 294 live frames, left and right leads, no empty or clipped poses")
        // A planted paw remains fixed in world space while the body pivots.
        var planted:SIMD4<Float>?
        for j in 1...4 {
            let phase=Float(j)*0.075
            let yaw=phase*Float.pi/2
            let params=SIMD4<Float>(Pose.idle.rigID,0.10,yaw,1)
            let (_,joints)=try gpu.image(params,motion:.init(1,0,0,1),previous:.init(-1,0,1,1),
                                         turning:phase,side:side)
            let tip=joints[17]
            if let q=planted {
                precondition(abs(tip.x-q.x)<0.02 && abs(tip.y-q.y)<0.02)
            }
            planted=tip
        }
        print("Projected front paw stayed fixed throughout the turning stance")
    }
}
