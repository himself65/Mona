import AppKit
import CoreText

extension Pose {
    var directional:Bool { isGait || self == .idle || self == .brake || self == .pivot }
    var title: String {
        switch self {
        case .creep: return String(localized: "Sneak")
        case .trot: return String(localized: "Trot")
        case .sprint: return String(localized: "Sprint")
        case .brake: return String(localized: "Brake")
        case .pivot: return String(localized: "Turn")
        case .groom: return String(localized: "Groom")
        case .idle: return String(localized: "Look")
        case .walk: return String(localized: "Walk")
        case .run: return String(localized: "Run")
        case .sniff: return String(localized: "Sniff")
        case .left: return String(localized: "Left paw")
        case .right: return String(localized: "Right paw")
        case .both: return String(localized: "Pounce")
        case .loading: return String(localized: "Wait")
        case .wake: return String(localized: "Wake")
        case .yarn: return String(localized: "Yarn")
        case .roll: return String(localized: "Roll")
        case .sleep: return String(localized: "Nap")
        case .stretch: return String(localized: "Stretch")
        case .meow: return String(localized: "Meow")
        case .dizzy: return String(localized: "Spin")
        case .sit: return String(localized: "Sit")
        case .purr: return String(localized: "Purr")
        case .lie: return String(localized: "Lie down")
        }
    }
}

struct FrameKey: Equatable {
    let pose:Pose
    let view:Int
    let index:Int
    let flipped:Bool

    init(_ m:Moment) {
        pose = m.pose
        let clip = m.pose.clip
        let progress = max(0,m.time)/clip.seconds
        let t = clip.loop ? progress.truncatingRemainder(dividingBy:1) : min(1,progress)
        index = min(clip.frames-1, Int(t * Double(clip.frames)))
        if m.pose.directional {
            view = min(8, Int((abs(m.yaw)*8/Double.pi).rounded()))
            flipped = m.yaw < 0
        } else {
            view = 0
            flipped = ![.left,.right,.both,.meow].contains(m.pose) && m.facingLeft
        }
    }
}

final class SpriteBank {
    static let main = SpriteBank(directory:Bundle.main.resourceURL!)
    let directory:URL
    private let sheets = NSCache<NSString,CGImage>()
    init(directory:URL) {
        self.directory = directory
        sheets.totalCostLimit = 52 * 1024 * 1024
    }
    func frame(_ key:FrameKey) -> CGImage? {
        let name = "\(key.pose.rawValue)-\(key.view)"
        let image: CGImage
        if let cached = sheets.object(forKey:name as NSString) { image = cached }
        else {
            let url = directory.appendingPathComponent(name+".png")
            guard let source = CGImageSourceCreateWithURL(url as CFURL,nil),
                  let sheet = CGImageSourceCreateImageAtIndex(source,0,[kCGImageSourceShouldCacheImmediately:true] as CFDictionary)
            else { return nil }
            image = sheet
            sheets.setObject(sheet,forKey:name as NSString,cost:sheet.width*sheet.height*4)
        }
        let side = image.width/4
        return image.cropping(to:CGRect(x:(key.index%4)*side,y:(key.index/4)*side,width:side,height:side))
    }
    func draw(_ m:Moment,in g:CGContext,rect:CGRect,showYarn: Bool = true) {
        // The original sheets have no secondary rig. Approximate each
        // phrase with an existing gesture so it still responds without Metal.
        var m = m
        if m.edgeLeap >= 0 {
            // The atlas has no leap clip. Use directional suspended and
            // planted frames along the same path as the live skeleton.
            let phase = Double(m.edgeLeap)
            if phase < 0.66 {
                m.pose = .run
                m.time = (0.32+0.42*phase)*Pose.run.clip.seconds
            } else if phase < 0.93 {
                m.pose = .brake
                m.time = (phase-0.66)/0.27*Pose.brake.clip.seconds
            }
        } else if m.trick != .none {
            let u = m.trickPhase
            switch m.trick {
            case .knead, .dance:
                let beats = u * (m.trick == .knead ? 4.0:5.0)
                m.pose = Int(beats)%2 == 0 ? .left:.right
                m.time = beats.truncatingRemainder(dividingBy:1)*m.pose.clip.seconds
            case .peek:
                // Only borrow the first cheek sweep for Peekaboo.
                m.pose = .groom
                m.time = 2.65 + 0.93*u
            case .hug: m.pose = .purr
            case .flop: m.pose = .roll
            default: m.pose = .both
            }
            if ![.knead,.dance,.peek].contains(m.trick) { m.time = u*m.pose.clip.seconds }
        } else if m.pose == .idle || m.pose == .sit {
            // Borrow the wind-up, never the impact, for a gentle push.
            // Keep quiet blinks in the current atlas and avoid replaying
            // a full spin or a meow just to show a moment of contact.
            let e = m.expression
            if abs(e.detail.y) > 0.15 {
                m.pose = e.detail.y < 0 ? .left : .right
                m.time = 0.21 * Double(abs(e.detail.y)) * m.pose.clip.seconds
            } else if e.detail.w > 0.18 {
                m.pose = .lie
                m.time = Double(e.detail.w) * m.pose.clip.seconds
            } else if abs(e.detail.z) > 0.18 || e.body.y > 0.44 {
                m.pose = .idle
                m.yaw += 1.28 * Double(e.detail.z)
                m.yaw = atan2(sin(m.yaw),cos(m.yaw))
                if e.body.y > 0.44 { m.time = 0 }
            } else if e.face.x > 0.42 || e.face.w > 0.58 {
                m.time = 0.69 * m.pose.clip.seconds
            } else if abs(e.detail.x) > 0.42 {
                m.time = (e.detail.x > 0 ? 0.25 : 0.33) * m.pose.clip.seconds
            }
        }
        let key = FrameKey(m)
        guard let image = frame(key) else { return }
        let t = Double(key.index)/Double(key.pose.clip.frames)
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x:rect.minX,y:rect.minY)
        g.scaleBy(x:rect.width/256,y:rect.height/256)
        g.interpolationQuality = .high
        g.setLineCap(.round)
        if m.pose == .sprint || m.pose == .brake {
            // Confine short streaks or kicked-up dust to the space behind the cat.
            let lateral=abs(sin(m.yaw))
            let direction:Double = m.yaw < 0 ? -1 : 1
            if lateral > 0.48 {
                g.saveGState()
                g.translateBy(x:128,y:134)
                g.scaleBy(x:direction,y:1)
                if m.pose == .sprint {
                    for i in 0..<3 {
                        let k=(t+Double(i)/3).truncatingRemainder(dividingBy:1)
                        let x = -69.0 - 53*k
                        let y = 9.0 + 13*Double(i)
                        g.setStrokeColor(CGColor(gray:1,alpha:0.9*sin(k*Double.pi)*lateral))
                        g.setLineWidth(4.5)
                        g.move(to:CGPoint(x:x,y:y));g.addLine(to:CGPoint(x:x+30,y:y-2));g.strokePath()
                    }
                } else {
                    for i in 0..<3 {
                        let k=Double(i)
                        let x = -40 - (24+12*k)*t
                        let y = 63 - (17+10*k)*sin(t*Double.pi)
                        let r = (8-2*k)*sin(t*Double.pi)
                        g.setFillColor(CGColor(gray:1,alpha:0.84*(1-t)*lateral))
                        g.fillEllipse(in:CGRect(x:x-r,y:y-r,width:2*r,height:2*r))
                    }
                }
                g.restoreGState()
            }
        }
        let shadow = CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:[
            CGColor(gray:0.15,alpha:0.19),CGColor(gray:0.22,alpha:0)
        ] as CFArray,locations:[0,1])!
        g.saveGState()
        let resting = m.pose == .sleep || m.pose == .lie || m.pose == .sit || m.pose == .groom
        g.translateBy(x:128,y:resting ? 204 : 201+256*m.edgeHeight)
        g.scaleBy(x:resting ? 89 : 78,y:16)
        g.drawRadialGradient(shadow,startCenter:.zero,startRadius:0,endCenter:.zero,endRadius:1,options:[])
        g.restoreGState()
        g.saveGState()
        g.translateBy(x:key.flipped ? 256 : 0,y:256)
        g.scaleBy(x:key.flipped ? -1 : 1,y:-1)
        g.setShadow(offset:.init(width:0,height:-1),blur:3.2,color:CGColor(gray:0.06,alpha:0.19))
        g.draw(image,in:CGRect(x:0,y:0,width:256,height:256))
        g.restoreGState()
        switch m.pose {
        case .groom where m.trick == .none:
            if key.flipped { g.translateBy(x:256,y:0); g.scaleBy(x:-1,y:1) }
            // The atlas has one camera. Use the projected head at each ear
            // contact and the near hip during the final coat stroke.
            Self.groomAccent(g,time:m.time,head:CGPoint(x:m.time < 4 ? 128:143,y:135),
                             hip:CGPoint(x:103,y:167),yaw:Pose.groomYaw)
        case .yarn:
            guard showYarn else { return }
            if key.flipped { g.translateBy(x:256,y:0); g.scaleBy(x:-1,y:1) }
            let y = 194+sin(t*Double.pi*2)*4
            g.setStrokeColor(NSColor(srgbRed:0.87,green:0.58,blue:0.08,alpha:1).cgColor)
            g.setLineWidth(2.8)
            g.move(to:.init(x:179,y:138))
            g.addCurve(to:.init(x:213,y:y),control1:.init(x:175,y:178),control2:.init(x:233,y:145))
            g.strokePath()
            Self.ball(g,x:211,y:y,angle:t*2*Double.pi)
        case .meow:
            guard t < 0.92 else { return }
            g.translateBy(x:170,y:29-min(1,t*6)*5)
            let s = min(1,0.7+t*3.3)
            g.scaleBy(x:s,y:s)
            g.addPath(CGPath(roundedRect:CGRect(x:-53,y:-18,width:106,height:37),cornerWidth:18,cornerHeight:18,transform:nil))
            g.setFillColor(gray:1,alpha:1)
            g.setStrokeColor(gray:0.18,alpha:1); g.setLineWidth(2.6); g.drawPath(using:.fillStroke)
            g.fillEllipse(in:CGRect(x:-12,y:22,width:9,height:9))
            let line = CTLineCreateWithAttributedString(NSAttributedString(string:String(localized: "MEOW!"),attributes:[
                .font:NSFont.systemFont(ofSize:25,weight:.heavy),.foregroundColor:NSColor(white:0.14,alpha:1)]))
            let bounds = CTLineGetBoundsWithOptions(line,.useGlyphPathBounds)
            g.scaleBy(x:1,y:-1);g.textMatrix = .identity
            g.textPosition = .init(x:-bounds.midX,y:-bounds.midY)
            CTLineDraw(line,g)
        case .sleep:
            g.setStrokeColor(gray:0.18,alpha:0.88); g.setLineWidth(4.5)
            for i in 0..<3 {
                let k=Double(i), x=(key.flipped ? 85.0 : 143.0)+k*10, y=117-k*23+sin(t*6.28+k)*3, d=8+3*k
                g.move(to:.init(x:x,y:y));g.addLine(to:.init(x:x+d,y:y))
                g.addLine(to:.init(x:x,y:y+d));g.addLine(to:.init(x:x+d,y:y+d));g.strokePath()
            }
        case .purr:
            g.setFillColor(NSColor(srgbRed:1,green:0.47,blue:0.4,alpha:1).cgColor)
            for i in [-1.0,1.0] {
                g.saveGState()
                g.translateBy(x:128+i*57,y:54+sin(t*6.28+i)*9)
                g.rotate(by:i*0.26)
                g.move(to:CGPoint(x:0,y:9))
                g.addCurve(to:.zero,control1:CGPoint(x:-22,y:-4),control2:CGPoint(x:-7,y:-15))
                g.addCurve(to:CGPoint(x:0,y:9),control1:CGPoint(x:7,y:-15),control2:CGPoint(x:22,y:-4))
                g.fillPath()
                g.restoreGState()
            }
        default: break
        }
    }

    /// A short trail curves down outside each ear as the paw sweeps the
    /// cheek. Fade at oblique angles where the near paw can hide the face.
    static func groomAccent(_ g:CGContext,time:Double,head:CGPoint,hip:CGPoint,yaw:Double) {
        let finish = time > 8
        let right = time < 4
        let phase = (time - (finish ? 8.29 : right ? 3.0 : 5.16)) / (finish ? 0.48:0.42)
        guard phase > 0 && phase < 1 else { return }
        let visible = min(1, max(0, (cos(yaw)-0.42)*3))
        guard visible > 0 else { return }
        g.saveGState()
        defer { g.restoreGState() }
        g.setAlpha(visible * min(1, 5*phase, 4*(1-phase)))
        g.setFillColor(red:0.99,green:0.68,blue:0.075,alpha:1)
        g.setStrokeColor(gray:1,alpha:1)
        g.setLineWidth(3)
        g.setLineJoin(.round)
        if finish {
            g.translateBy(x:hip.x-30,y:hip.y-32-20*phase)
            g.rotate(by:0.55*phase-0.1)
            let size = 14*sin(.pi*phase)
            g.scaleBy(x:size,y:size)
            g.setLineWidth(0.21)
            g.move(to:CGPoint(x:0,y:-1))
            for _ in 0..<4 {
                g.addQuadCurve(to:CGPoint(x:1,y:0),control:CGPoint(x:0.14,y:-0.14))
                g.rotate(by:.pi/2)
            }
            g.closePath()
            g.drawPath(using:.fillStroke)
        } else {
            g.translateBy(x:head.x,y:head.y)
            g.scaleBy(x:right ? -1:1,y:1)
            let y = -32 + 43*phase
            for i in 0...1 {
                let x = 66.0 - 15*phase + 12*Double(i)
                let mid = y - 7*Double(i)
                let half = (18.0-6*Double(i))*sin(.pi*phase)
                g.move(to:CGPoint(x:x,y:mid-half))
                g.addQuadCurve(to:CGPoint(x:x-4,y:mid+half),control:CGPoint(x:x+11,y:mid))
                g.addQuadCurve(to:CGPoint(x:x,y:mid-half),control:CGPoint(x:x-1,y:mid))
                g.closePath()
                g.drawPath(using:.fillStroke)
            }
        }
    }

    static func ball(_ g:CGContext,x:CGFloat,y:CGFloat,angle:CGFloat) {
        g.saveGState()
        g.translateBy(x:x,y:y);g.rotate(by:angle)
        let ball = CGRect(x:-25,y:-25,width:50,height:50)
        g.setFillColor(NSColor(srgbRed:1,green:0.76,blue:0.19,alpha:1).cgColor)
        g.setStrokeColor(NSColor.white.cgColor)
        g.setLineWidth(3); g.addEllipse(in:ball);g.drawPath(using:.fillStroke)
        g.addEllipse(in:ball.insetBy(dx:2,dy:2));g.clip()
        g.setStrokeColor(NSColor(srgbRed:0.84,green:0.53,blue:0.08,alpha:0.74).cgColor)
        g.setLineWidth(2.1)
        for i in [-14.0,-7.0,0.0,7.0,14.0,21.0] {
            g.move(to:.init(x:i-18,y:25))
            g.addQuadCurve(to:.init(x:i+17,y:-26),control:.init(x:i-19,y:-11))
            g.strokePath()
        }
        for i in [0.0,7.0,14.0] {
            g.move(to:.init(x:-25,y:-9+i))
            g.addQuadCurve(to:.init(x:26,y:11+i),control:.init(x:-12,y:16+i))
            g.strokePath()
        }
        g.restoreGState()
    }
}
