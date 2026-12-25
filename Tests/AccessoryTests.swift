import AppKit
import Metal

/// The hat adds height above the head. Check it against the frame edge in
/// every pose, and check that wearing it never moves the cat underneath.
@main struct AccessoryTests {
    typealias Vec = SIMD4<Float>
    static func main() throws {
        precondition(Set(Accessory.allCases.map(\.rigID)).count == Accessory.allCases.count)
        precondition(Accessory(rawValue:"unknown") == nil && Accessory.none.rigID == 0)
        guard MTLCreateSystemDefaultDevice() != nil else {
            print("SKIP accessory rendering: no Metal device")
            exit(77)
        }
        let gpu = try KittenGPU(source:String(contentsOfFile:"Renderer/Cat.metal",encoding:.utf8))
        let side = 96
        let border = frameBorder(side:side)
        func bytes(_ image:CGImage) -> [UInt8] {
            guard let data = image.dataProvider?.data, let p = CFDataGetBytePtr(data) else { fatalError("No image") }
            return Array(UnsafeBufferPointer(start:p,count:side*side*4))
        }
        func red(_ p:[UInt8]) -> Int {
            stride(from:0,to:p.count,by:4).filter { p[$0+3] > 200 && p[$0] > 140 && p[$0+1] < 70 && p[$0+2] < 80 }.count
        }
        var count = 0
        func check(_ label:String,_ frame:Vec,pounce:Float = -1,trick:SIMD3<Float> = .zero,leap:Float = -1) throws {
            func render(_ item:Accessory) throws -> ([UInt8],[Vec]) {
                let (image,joints) = try gpu.image(frame,motion:Vec(1,0,0,0),previous:Vec(-1,0,1,1),pounce:pounce,
                                                   trick:trick,edgeLeap:leap,accessory:item.rigID,side:side)
                return (bytes(image),joints)
            }
            let (_,bare) = try render(.none)
            for item in Accessory.allCases where item != .none {
                let (pixels,joints) = try render(item)
                precondition(joints == bare,"\(item) moved the cat: \(label)")
                precondition(!border.contains { pixels[4*$0+3] > 16 },"\(item) is clipped: \(label)")
                count += 1
            }
        }
        for heading in 0..<8 {
            let yaw = Float(heading) * .pi / 4
            for pose in Pose.allCases {
                for t in 0..<6 { try check("\(pose) \(t) at \(heading)",Vec(pose.rigID,Float(t)/6,yaw,1)) }
            }
            for t in 0..<12 {
                let k = Float(t)/12, idle = Vec(Pose.idle.rigID,0,yaw,1)
                try check("pounce \(t) at \(heading)",idle,pounce:k)
                try check("edge leap \(t) at \(heading)",idle,leap:k)
                for id in 1...7 { try check("trick \(id) \(t) at \(heading)",idle,trick:.init(Float(id),k,1)) }
            }
        }
        for pose: Pose in [.idle,.walk,.sit,.sleep,.meow] {
            let frame = Vec(pose.rigID,0.33,0.3,1)
            func shot(_ item:Accessory) throws -> [UInt8] {
                bytes(try gpu.image(frame,motion:Vec(1,0,0,0),previous:Vec(-1,0,1,1),accessory:item.rigID,side:side).0)
            }
            let bare = try shot(.none), hat = try shot(.santaHat)
            precondition(red(bare) < 8 && red(hat) > 40,"No hat on \(pose): \(red(bare)), \(red(hat))")
        }
        print("Accessories: \(count) frames at eight headings, clear edges, unchanged joints, visible hat")
    }
}
