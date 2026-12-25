import AppKit

@main struct FrameTests {
    static func main() {
        let root = URL(fileURLWithPath:"Resources")
        let bank = SpriteBank(directory:root)
        var count=0, clipped=0
        let context = CGContext(data:nil,width:256,height:256,bitsPerComponent:8,bytesPerRow:1024,
                                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        let bytes=context.data!.assumingMemoryBound(to:UInt8.self)
        let edge=(0..<256).flatMap { [$0,65535-$0,$0*256,255+$0*256] }
        for pose in Pose.allCases {
            for view in 0...(pose.directional ? 8 : 0) {
                for i in 0..<pose.clip.frames {
                    autoreleasepool {
                        let t = pose.clip.seconds * (Double(i)+0.01)/Double(pose.clip.frames)
                        let m = Moment(pose:pose,time:t,facingLeft:false,yaw:Double(view)*Double.pi/8)
                        let key=FrameKey(m)
                        precondition(key.index==i && key.view==view)
                        guard let image=bank.frame(key) else { fatalError("Missing \(key)") }
                        precondition(image.width==256 && image.height==256)
                        let rect=CGRect(x:0,y:0,width:256,height:256)
                        context.clear(rect)
                        context.draw(image,in:rect)
                        precondition(stride(from:3,to:262144,by:148).contains { bytes[$0]>128 })
                        if edge.contains(where:{ bytes[$0*4+3]>6 }) {print("Clipped",key);clipped+=1}
                        count+=1
                    }
                }
            }
        }
        print("Verified \(count) frames in \(Pose.allCases.count) animations. Clipped frames: \(clipped)")
        if clipped != 0 || count != 1682 { exit(1) }

        // Exercise the actual fallback drawing path on every host. These
        // poses reuse the atlas and have no dedicated sheets to enumerate.
        let box = CGRect(x:0,y:0,width:256,height:256)
        context.translateBy(x:0,y:256)
        context.scaleBy(x:1,y:-1)
        func silhouette(_ m:Moment) -> [Bool] {
            context.clear(box)
            bank.draw(m,in:context,rect:box)
            let mask = stride(from:3,to:262144,by:4).map { bytes[$0]>128 }
            precondition(mask.filter { $0 }.count>1000,"Empty fallback: \(m)")
            return mask
        }
        for trick in Trick.allCases where trick != .none {
            var m = Moment(pose:trick.base,time:0,facingLeft:false,trick:trick)
            let first = silhouette(m)
            m.trickPhase = 0.35
            precondition(silhouette(m) != first,"Static fallback for \(trick)")
        }
        for yaw in [-Double.pi/2, Double.pi/2] {
            var m = Moment(pose:.idle,time:0,facingLeft:yaw<0,yaw:yaw)
            let idle = silhouette(m)
            m.edgeLeap = 0.34
            let airborne = silhouette(m)
            m.edgeLeap = 0.76
            let landing = silhouette(m)
            m.edgeLeap = 1
            precondition(airborne != idle && airborne != landing && landing != idle && silhouette(m)==idle,
                         "Missing fallback leap, braking or return to idle at yaw \(yaw)")
        }
        print("PASS software rendering of all gestures and both horizontal leap directions")
    }
}
