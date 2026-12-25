import Foundation

@main struct TouchTests {
    static func check(_ value: Bool, _ description: String, line: Int = #line) {
        if !value {
            print("TouchTests failed at \(line): \(description)")
            exit(1)
        }
    }

    static func trace(_ fps: Int, seconds: Double = 1, enabled: Bool = true,
                      center: (Double) -> CGPoint = { _ in CGPoint(x:0,y:0) },
                      _ point: (Double) -> CGPoint) -> [TouchInput] {
        var sensor = TouchSense()
        return (0...Int(Double(fps)*seconds)).map { frame in
            let t = Double(frame)/Double(fps)
            return sensor.sample(now:t, pointer:point(t), center:center(t), size:78,
                                 yaw:0, enabled:enabled, resting:true)
        }
    }

    static func passive(_ input: TouchInput) -> Bool {
        !input.stroking && !input.rough && !input.intrusion && !input.startled
    }

    static func paths(_ fps: Int) {
        let pet = trace(fps, seconds:2) { t in
            CGPoint(x:12*sin(2*Double.pi*1.35*t),y:18)
        }
        check(pet.filter(\.stroking).count > fps, "no gentle stroke at \(fps) Hz")
        check(!pet.contains { $0.rough || $0.intrusion || $0.startled }, "gentle stroke misread")
        let short = trace(fps, seconds:2) { t in
            CGPoint(x:6*sin(2*Double.pi*1.6*t),y:15)
        }
        check(short.contains(where: \.stroking), "short stroke from the middle of the forehead")
        let rub = trace(fps) { CGPoint(x:13*sin(2*Double.pi*5*$0),y:8) }
        check(rub.filter(\.rough).count > fps/2, "rapid strokes missed at \(fps) Hz")
        let drag = trace(fps, enabled:false) { CGPoint(x:13*sin(2*Double.pi*5*$0),y:8) }
        check(drag.allSatisfy { passive($0) && !$0.approaching && $0.zone == nil }, "drag")
        let tremor = trace(fps) { CGPoint(x:2*sin(33*$0),y:8+2*cos(29*$0)) }
        check(tremor.allSatisfy { passive($0) && !$0.approaching }, "jitter")
        let moving = trace(fps, center:{ CGPoint(x:85*sin(10*$0),y:0) }) { _ in CGPoint(x:0,y:0) }
        check(moving.allSatisfy { passive($0) && !$0.approaching }, "cat motion alone")
        for duration in [0.14,0.4,1.25] {
            let pass = trace(fps, seconds:duration+0.25) { t in
                CGPoint(x:0, y:80-160*min(1,t/duration))
            }
            check(pass.allSatisfy(passive), "pass at \(fps) Hz in \(duration) s")
            check(pass.last?.approaching == false, "lingering approach")
        }

        let approach = trace(fps) { t in
            let radius = 0.76-max(0,t-0.12)*0.82
            return CGPoint(x:-60*radius,y:50*radius)
        }
        let first = approach.firstIndex(where: \.approaching) ?? fps
        check(Double(first)/Double(fps) < 0.28 && approach[first].zone == nil, "late approach")
        let retreat = trace(fps) { t in CGPoint(x:59+90*t,y:0) }
        check(!retreat.contains(where: \.approaching), "blocked pursuit")
        let stationary = trace(fps) { t in
            CGPoint(x:t < 0.6 ? 11*sin(2*Double.pi*2*t) : 5,y:10)
        }
        check(stationary.contains(where: \.stroking) && stationary.suffix(fps/6).allSatisfy(passive),
              "parked cursor kept petting")
        let release = trace(fps) { t in
            CGPoint(x:t < 0.7 ? 12*sin(2*Double.pi*2*t) : 110,y:8)
        }
        check(release.contains(where: \.stroking) && release.suffix(fps/4).allSatisfy(passive),
              "stroke followed the pointer off the sprite")

        let poke = trace(fps, seconds:2) { t in
            CGPoint(x:0,y:6-48*abs(cos(Double.pi*t)))
        }
        check(poke.filter(\.intrusion).count == 1, "return should pulse once at \(fps) Hz")
        let leave = trace(fps) { t in
            CGPoint(x:t < 0.2 || t >= 0.5 ? 2 : 52, y:8)
        }
        check(leave.filter(\.intrusion).count == 1, "one discrete withdrawal and return")
        for direction in [-1.0,1.0] {
            let sudden = trace(fps) { t in
                CGPoint(x:0,y:direction*max(5,70-900*max(0,t-0.1)))
            }
            check(sudden.filter(\.startled).count == (direction > 0 ? 1 : 0), "surprise at \(fps) Hz")
        }
    }

    static func projection() {
        // A side view in AppKit coordinates. The texture stores y downwards.
        var rig = Array(repeating: SIMD4<Float>(128,128,0,0), count:30)
        func set(_ i: Int, _ x: Float, _ y: Float) { rig[i] = .init(128+x,128-y,0,0) }
        set(0,-43,19); set(1,-19,-18); set(2,35,-18)
        for i in 3...9 { set(i,50+Float(i-3)*5,Float(i-4)*12) }
        for i in [13,17,21,25] { set(i,-36,-70) }
        set(26,-74,10); set(28,-69,79); set(29,-25,79)
        let map = TouchLandmarks(joints:rig)
        check(map != nil && TouchLandmarks(joints:Array(rig.dropLast())) == nil, "rig count")
        let cases: [TouchZone:CGPoint] = [
            .forehead:.init(x:-47,y:51), .cheek:.init(x:-57,y:18),
            .ears:.init(x:-69,y:79), .chin:.init(x:-50,y:-14),
            .back:.init(x:31,y:4), .belly:.init(x:25,y:-40),
            .tail:.init(x:80,y:60), .feet:.init(x:-36,y:-70)
        ]
        for size in [55.0,78,156] {
            for (expected,p) in cases {
                var sense = TouchSense()
                let cursor = CGPoint(x:300+p.x*size/256,y:250+p.y*size/256)
                let input = sense.sample(now:1, pointer:cursor, center:.init(x:300,y:250),
                                         size:size, yaw:0, enabled:true, resting:true, landmarks:map)
                check(input.zone == expected, "expected \(expected), got \(String(describing:input.zone))")
                check(input.side == (p.x < 0 ? -1 : 1), "touch side")
            }
        }
        rig[0].x = .nan
        check(TouchLandmarks(joints:rig) == nil, "invalid rig")
    }

    static func main() {
        projection()
        for fps in [30,60,120] { paths(fps) }
        print("PASS touch regions, strokes, approaches, interruptions and false positives at 30/60/120 Hz")
    }
}
