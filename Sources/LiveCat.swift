import AppKit
import CoreText

extension Pose {
    // Same order as Action in Cat.metal and the standalone atlas baker.
    var rigID: Float {
        switch self {
        case .idle: return 0
        case .walk: return 1
        case .run: return 2
        case .sniff: return 3
        case .left: return 4
        case .right: return 5
        case .both: return 6
        case .yarn: return 7
        case .roll: return 8
        case .sleep: return 9
        case .stretch: return 10
        case .meow: return 11
        case .dizzy: return 12
        case .sit: return 13
        case .purr: return 14
        case .lie: return 15
        case .creep: return 16
        case .trot: return 17
        case .sprint: return 18
        case .brake: return 19
        case .pivot: return 20
        case .groom: return 21
        case .loading: return 22
        case .wake: return 23
        }
    }
    func progress(_ seconds:Double) -> Double {
        let x = max(0,seconds)/clip.seconds
        return clip.loop ? x.truncatingRemainder(dividingBy:1) : min(1,x)
    }
}

extension Expression {
    var rig: KittenGPU.Channels { (face,body,detail) }
}

extension Moment {
    /// Nine vectors per outgoing body, in the order expected by poseRig.
    var rigSource: [SIMD4<Float>] {
        guard !source.isEmpty else { return [] }
        var vectors = [SIMD4<Float>]()
        vectors.reserveCapacity(source.count*KittenGPU.layerStride)
        for s in source {
            vectors.append(.init(s.pose.rigID, Float(s.pose.progress(s.time)), Float(s.yaw), Float(s.weight)))
            vectors.append(s.motion)
            vectors.append(s.look)
            vectors.append(s.action)
            vectors.append(.init(s.edge,Float(s.spin),0,0))
            vectors.append(s.scroll)
            vectors.append(s.expression.face)
            vectors.append(s.expression.body)
            vectors.append(s.expression.detail)
        }
        return vectors
    }
}

/// Something the cat wears. To add one, model it beside santaHat in Cat.metal
/// and give it the next rigID. Saved by raw value.
enum Accessory: String, CaseIterable {
    case none, santaHat
    var rigID: Float {
        switch self {
        case .none: return 0
        case .santaHat: return 1
        }
    }
    var title: String {
        switch self {
        case .none: return String(localized: "None")
        case .santaHat: return String(localized: "Santa Hat")
        }
    }
}

final class LiveCat {
    static let shared = LiveCat()
    /// Worn in every live view. Cached miniatures belong to the previous look.
    var accessory = Accessory.none { didSet { if accessory != oldValue { miniatures.removeAll() } } }
    typealias Vec = SIMD4<Float>
    private var gpu:KittenGPU?
    private struct Frame:Hashable { let pose,motion,previous,scroll:Vec; let expression:Expression; let turning:Float; let gaze:SIMD3<Float>; let pounce,edgeLeap:Float; let trick:SIMD3<Float>; let side:Int }
    private var miniatures: [Frame:(CGImage,[Vec])] = [:]
    var ready:Bool { gpu != nil }

    private init() {
        let local = ProcessInfo.processInfo.environment["TEEMO_SHADER"].map { URL(fileURLWithPath:$0) }
        if let url = local ?? Bundle.main.url(forResource:"Cat",withExtension:"metal") {
            do { gpu = try KittenGPU(source:String(contentsOf:url,encoding:.utf8)) }
            catch { NSLog("Teemo will use the frame atlas. %@", error.localizedDescription) }
        }
    }

    /// Returns the right forepaw in the same 256-unit space as the decorations.
    @discardableResult
    func draw(_ m:Moment,in g:CGContext,rect:CGRect,showYarn:Bool = true,bones:Bool = false,
              capture: (([Vec]) -> Void)? = nil) -> CGPoint? {
        guard let renderer = gpu else { SpriteBank.main.draw(m,in:g,rect:rect,showYarn:showYarn); return nil }
        let t = m.pose.progress(m.time)
        let side = rect.width <= 72 ? 128 : rect.width < 130 ? 192 : rect.width < 216 ? 288 : rect.width < 350 ? 416 : 576
        let frame = Frame(pose:Vec(m.pose.rigID,Float(t),Float(m.yaw),side>=288 ? 4:2),
                          motion:Vec(Float(m.strideScale),Float(m.lift),Float(m.bank),Float(m.confusion)),
                          previous:Vec(m.previous?.rigID ?? -1,Float(m.previous?.progress(m.previousTime) ?? 0),
                                       Float(m.blend),Float(m.spinSign)),scroll:m.scroll,expression:m.expression,turning:Float(m.turnPhase),gaze:m.gaze,pounce:m.pounce,
                          edgeLeap:m.edgeLeap,trick:SIMD3(Float(m.trick.rawValue),Float(m.trickPhase),Float(m.trickSide)),side:side)
        let image:CGImage, joints:[Vec]
        do {
            if m.previous == nil, let pair = miniatures[frame] { (image,joints) = pair }
            else {
                (image,joints) = try renderer.image(frame.pose,motion:frame.motion,previous:frame.previous,turning:frame.turning,gaze:frame.gaze,pounce:frame.pounce,trick:frame.trick,edgeLeap:frame.edgeLeap,scroll:frame.scroll,expression:frame.expression.rig,source:m.rigSource,accessory:accessory.rigID,side:side)
                if rect.width <= 72 && m.previous == nil {
                    if miniatures.count >= 160 { miniatures.removeAll(keepingCapacity:true) }
                    miniatures[frame] = (image,joints)
                }
            }
        } catch {
            NSLog("Teemo dropped a GPU frame. %@",error.localizedDescription)
            SpriteBank.main.draw(m,in:g,rect:rect,showYarn:showYarn)
            return nil
        }

        capture?(joints)
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x:rect.minX,y:rect.minY)
        g.scaleBy(x:rect.width/256,y:rect.height/256)
        g.setLineCap(.round)
        g.setLineJoin(.round)
        g.interpolationQuality = .high
        let points = joints.map { CGPoint(x:Double($0.x),y:Double($0.y)) }
        let head = points[0]
        let cycle = t*2*Double.pi
        let charcoal = CGColor(red:0.20,green:0.15,blue:0.14,alpha:1)
        let gold = CGColor(red:1,green:0.74,blue:0.09,alpha:1)
        let milk = CGColor(gray:1,alpha:1)
        func at(_ x:Double,_ y:Double,_ angle:Double=0,_ scale:Double=1,_ body:()->Void) {
            guard scale>0.001 else { return }
            g.saveGState()
            g.translateBy(x:x,y:y); g.rotate(by:angle); g.scaleBy(x:scale,y:scale)
            body()
            g.restoreGState()
        }
        func ellipse(_ x:Double,_ y:Double,_ w:Double,_ h:Double) -> CGRect {
            CGRect(x:x-w/2,y:y-h/2,width:w,height:h)
        }
        func stroke(_ width:Double,_ color:CGColor,_ line:()->Void) {
            g.setLineWidth(width); g.setStrokeColor(color); line(); g.strokePath()
        }
        func label(_ text:String,_ size:Double,_ color:CGColor) {
            let descriptor = NSFont.systemFont(ofSize:size,weight:.heavy).fontDescriptor
            let font = NSFont(descriptor:descriptor.withDesign(.rounded) ?? descriptor,size:size)!
            let line = CTLineCreateWithAttributedString(NSAttributedString(string:text,attributes:[
                .font:font,.foregroundColor:NSColor(cgColor:color)!]))
            let bounds = CTLineGetBoundsWithOptions(line,.useGlyphPathBounds)
            g.saveGState()
            g.scaleBy(x:1,y:-1); g.textMatrix = .identity
            g.textPosition = .init(x:-bounds.midX,y:-bounds.midY)
            CTLineDraw(line,g)
            g.restoreGState()
        }
        func shadow(_ x:Double,_ y:Double,_ r:Double,_ h:Double,_ opacity:Double) {
            guard opacity > 0.001 else { return }
            at(x,y) {
                g.scaleBy(x:r,y:h)
                g.setAlpha(opacity)
                g.drawRadialGradient(Self.shadow,startCenter:.zero,startRadius:0,endCenter:.zero,endRadius:1,options:[])
            }
        }
        // The edge trajectory moves the whole sprite above the desktop. Put
        // its shadow back on the ground and diffuse it as the gap widens.
        let gap = m.edgeLeap >= 0 ? max(0,m.edgeHeight)*256 : 0
        let air = min(1,gap/64)
        shadow(128,198+gap,83+10*air,22+8*air,0.21-0.103*air)
        for i in [1,2,13,17,21,25] {
            let height = max(0,Double(joints[i].z))
            let center = points[i], limb = i>2
            shadow(center.x,center.y+height*61.49+gap,limb ? 18:44,limb ? 5.5:12,
                   max(0,(limb ? 0.26:0.13)-(height+gap/61.49)*(limb ? 0.71:0.10)))
        }
        if m.pose == .roll {
            at(128,198,0,sin(t*Double.pi)) {
                g.setFillColor(gold); g.fillEllipse(in:ellipse(0,0,115,14))
            }
        }
        if m.pose == .brake || m.pose == .sprint {
            let sign:Double = m.yaw<0 ? 1:-1
            for i in 0..<3 {
                let k = (t+Double(i)/3).truncatingRemainder(dividingBy:1)
                let x = 128+sign*(66+48*k)
                g.saveGState()
                g.setAlpha(sin(k*Double.pi)*abs(sin(m.yaw)))
                if m.pose == .sprint {
                    let y = 120+13*Double(i)
                    stroke(4,milk) { g.move(to:.init(x:x,y:y)); g.addLine(to:.init(x:x-sign*24,y:y+2)) }
                } else {
                    g.setFillColor(milk)
                    g.fillEllipse(in:ellipse(x,184-23*k,14-9*k,14-9*k))
                }
                g.restoreGState()
            }
        }
        g.saveGState()
        g.translateBy(x:0,y:256); g.scaleBy(x:1,y:-1)
        g.setShadow(offset:.init(width:0,height:-1),blur:3.2,color:CGColor(gray:0.06,alpha:0.18))
        g.draw(image,in:CGRect(x:0,y:0,width:256,height:256))
        g.restoreGState()

        if m.pose == .groom && m.trick == .none && !bones {
            SpriteBank.groomAccent(g,time:m.time,head:head,hip:points[2],yaw:m.yaw)
        }
        if m.trick != .none {
            let u = m.trickPhase
            let amount = min(1,6*u,6*(1-u))
            func glint(_ x:Double,_ y:Double,_ theta:Double,_ r:Double,_ color:CGColor) {
                at(min(234,max(22,x)),max(22,min(231,y)),theta,r) {
                    for j in 0..<8 {
                        let a = Double(j) * .pi/4, len = j%2==0 ? 14.0:5.1
                        let p = CGPoint(x:len*sin(a),y:len*cos(a))
                        if j == 0 { g.move(to:p) } else { g.addLine(to:p) }
                    }
                    g.closePath()
                    g.setStrokeColor(milk); g.setFillColor(color); g.setLineWidth(2.8)
                    g.drawPath(using:.fillStroke)
                }
            }
            switch m.trick {
            case .knead, .hug:
                let rose = CGColor(red:1,green:0.38,blue:0.46,alpha:1)
                for sign in [-1.0,1.0] {
                    let phase = (u*1.8+(sign>0 ? 0.5:0)).truncatingRemainder(dividingBy:1)
                    let x = head.x+sign*(52+19*phase), y = head.y-6-60*phase
                    at(min(232,max(24,x)),max(19,y),sign*0.28,amount*sin(.pi*phase)*(m.trick == .hug ? 1.18:0.9)) {
                        g.move(to:CGPoint(x:0,y:12))
                        g.addCurve(to:.zero,control1:CGPoint(x:-28,y:-5),control2:CGPoint(x:-8,y:-19))
                        g.addCurve(to:CGPoint(x:0,y:12),control1:CGPoint(x:8,y:-19),control2:CGPoint(x:28,y:-5))
                        g.setFillColor(rose); g.setStrokeColor(milk); g.setLineWidth(2.9)
                        g.drawPath(using:.fillStroke)
                    }
                }
            case .catchAir, .peek:
                let k = (u-(m.trick == .peek ? 0.53:0.31))/0.42
                if k>0 && k<1 {
                    glint(head.x+58*m.trickSide,head.y-8-41*k,k*1.2,1.09*sin(k * .pi),gold)
                }
            case .dance, .flop:
                for sign in [-1.0,1.0] {
                    let phase = u*5*Double.pi+sign*1.57
                    let x = 128+sign*(85+6*sin(phase)), y = 92+29*cos(phase)
                    glint(x,y,sign*u*3,amount*(0.76+0.29*cos(phase)),gold)
                }
            case .bounce:
                for j in [13,17] {
                    let k = (u-0.69)/0.29, paw = points[j]
                    if k>0 && k<1 {
                        glint(paw.x+(j==13 ? -1.0:1.0)*(21+17*k),paw.y-8*k,0.06,0.67*sin(k * .pi),gold)
                    }
                }
            case .none: break
            }
        }
        if m.hunt == .spotted {
            let k = sin(m.huntTime * .pi)
            for sign in [-1.0,1.0] {
                at(head.x+sign*51,max(18,head.y-48-12*k),sign*0.2,k) {
                    for j in 0..<8 {
                        let a = Double(j) * .pi/4, radius = j%2==0 ? 17.0 : 6.0
                        let point = CGPoint(x:sin(a)*radius,y:cos(a)*radius)
                        if j==0 { g.move(to:point) } else { g.addLine(to:point) }
                    }
                    g.closePath()
                    g.setFillColor(gold); g.setStrokeColor(milk); g.setLineWidth(3)
                    g.drawPath(using:.fillStroke)
                }
            }
        }
        if m.emphasis > 0.01 {
            let side:Double = head.x>128 ? -1:1
            let strength = m.emphasis
            let x = min(228,max(28,head.x+side*55)), y = max(26,head.y-61-6*strength)
            at(x,y,side*0.12,0.6+0.49*strength) {
                g.setAlpha(strength)
                switch m.interest {
                case .close, .minimize, .zoom:
                    let shade:CGColor = m.interest == .close ? .init(red:1,green:0.33,blue:0.30,alpha:1) :
                        m.interest == .zoom ? .init(red:0.18,green:0.77,blue:0.31,alpha:1) : gold
                    g.setFillColor(shade); g.setStrokeColor(milk); g.setLineWidth(3.5)
                    g.addEllipse(in:ellipse(0,0,31,31)); g.drawPath(using:.fillStroke)
                    label(m.interest == .close ? "×" : m.interest == .zoom ? "+" : "−",23,charcoal)
                case .forbidden:
                    g.setFillColor(milk); g.fillEllipse(in:ellipse(0,0,36,36))
                    label("!",31,charcoal)
                default: break
                }
            }
        }
        let doubt = m.interest == .help ? m.emphasis : m.confusion
        if doubt > 0.03 && m.pose != .dizzy {
            let side:Double = head.x>128 ? -1:1
            at(head.x+side*46,max(24,head.y-57-6*doubt),side*0.19,0.75+doubt*0.39) {
                g.setAlpha(min(1,2.5*doubt))
                g.setFillColor(milk)
                g.fillEllipse(in:ellipse(0,0,38,42))
                label("?",37,charcoal)
            }
        }
        switch m.pose {
        case .dizzy:
            let appear = max(0,min(1,(t-0.338)/0.11,(0.927-t)/0.12))
            for j in 0..<4 {
                let theta = cycle*2.83*m.spinSign+Double(j)*Double.pi/2
                let x = head.x+cos(theta)*51, y = max(31,head.y-62)+sin(theta)*12
                at(x,y,theta*0.67,appear*(1+0.18*sin(theta))) {
                    for i in 0..<10 {
                        let a = Double(i)*Double.pi/5, r:Double = i%2==0 ? 12:5.8
                        let p = CGPoint(x:r*sin(a),y:-r*cos(a))
                        if i==0 { g.move(to:p) } else { g.addLine(to:p) }
                    }
                    g.closePath()
                    g.setStrokeColor(milk); g.setLineWidth(2.7); g.setFillColor(gold)
                    g.drawPath(using:.fillStroke)
                }
            }
        case .left,.right,.both:
            let k = m.pounce >= 0 ? (Double(m.pounce)-0.71)/0.24 : (t-0.351)/0.293
            if k>0 && k<1 {
                for i in (m.pose == .both ? [13,17]:[m.pose == .left ? 13:17]) {
                    let paw = points[i]
                    for a in [-1.2,-0.53,0.27,1.13] {
                        let angle = a + (i==13 ? 0.24:-0.24)
                        at(paw.x,paw.y,angle) {
                            let start = 11+k*13, length = 13*sin(k*Double.pi)
                            for (width,col) in [(6.4,milk),(3.5,charcoal)] {
                                stroke(width,col) {
                                    g.move(to:.init(x:0,y:start)); g.addLine(to:.init(x:0,y:start+length))
                                }
                            }
                        }
                    }
                }
            }
        case .loading:
            let center = points[27]
            at(center.x,center.y,cycle*3) {
                for i in 0..<10 {
                    let angle = Double(i)*Double.pi/5
                    let x = 10.5*cos(angle), y = 10.5*sin(angle)
                    // White dots with a dark edge read on both the mask and the brow.
                    g.setAlpha(0.15+0.089*Double(i))
                    g.setFillColor(charcoal); g.fillEllipse(in:ellipse(x,y,6.4,6.4))
                    g.setFillColor(milk); g.fillEllipse(in:ellipse(x,y,4.4,4.4))
                }
            }
        case .meow:
            let k = max(0,min(1,t*7,(0.94-t)*7))
            let side:Double = head.x>128 ? -1:1
            at(128+side*52,31+4*cos(cycle),side*0.091,k*(1+0.047*sin(cycle*2))) {
                g.setFillColor(milk); g.setStrokeColor(charcoal); g.setLineWidth(2.5)
                for r in [ellipse(0,0,119,49),ellipse(-side*19,29,10,8),ellipse(-side*26,40,5.8,5.3)] {
                    g.addEllipse(in:r); g.drawPath(using:.fillStroke)
                }
                label(String(localized: "MEOW!"),27,charcoal)
            }
        case .sleep,.lie:
            let amount = m.pose == .lie ? max(0,(t-0.82)/0.18) : max(0,1-1.8*Double(hypot(m.scroll.x,m.scroll.y)))
            for j in 0..<3 {
                let k = (t+Double(j)/3).truncatingRemainder(dividingBy:1)
                at(head.x+12+25*k+6*sin(k*6.28),head.y-49-77*k,0.12*sin(k*6.28),amount*(0.52+0.77*k)) {
                    g.setAlpha(min(1,4*k,4*(1-k)))
                    label("Z",25,charcoal)
                }
            }
        case .purr:
            let amount = max(0,min(1,t*8,(1-t)*8))
            for side in [-1.0,1.0] {
                for i in 0..<2 {
                    at(head.x+side*(49+Double(i)*8+2*sin(cycle*12)),head.y,0,amount) {
                        stroke(3.4,CGColor(gray:0.24,alpha:0.68)) {
                            g.move(to:.init(x:0,y:-9))
                            g.addQuadCurve(to:.init(x:0,y:9),control:.init(x:side*5,y:0))
                        }
                    }
                }
                let k = (t*2+(side>0 ? 0.46:0)).truncatingRemainder(dividingBy:1)
                at(head.x+side*(35+15*k),max(16,head.y-41-41*k),side*0.28,amount*sin(k*Double.pi)) {
                    g.move(to:CGPoint(x:0,y:10))
                    g.addCurve(to:.zero,control1:CGPoint(x:-26,y:-5),control2:CGPoint(x:-8,y:-17))
                    g.addCurve(to:CGPoint(x:0,y:10),control1:CGPoint(x:8,y:-17),control2:CGPoint(x:26,y:-5))
                    g.setFillColor(gold);g.setStrokeColor(milk);g.setLineWidth(2.1);g.drawPath(using:.fillStroke)
                }
            }
        case .yarn where showYarn:
            let y = 194+4*sin(cycle), x:Double = m.facingLeft ? 45:211
            stroke(2.8,gold) {
                g.move(to:points[17]); g.addQuadCurve(to:.init(x:x,y:y),control:.init(x:128,y:221))
            }
            SpriteBank.ball(g,x:x,y:y,angle:cycle)
        default: break
        }
        if bones {
            let paths = [[26,0,1,2,3,4,5,6,7,8,9],[28,0,29],[1,10,11,12,13],[1,14,15,16,17],[2,18,19,20,21],[2,22,23,24,25]]
            let ink = CGColor(red:0.31,green:0.21,blue:0.54,alpha:0.93)
            for (width,color) in [(3.6,milk),(1.6,ink)] {
                stroke(width,color) { for path in paths { g.addLines(between:path.map { points[$0] }) } }
            }
            for i in 0..<points.count where i != 27 {
                let p = points[i]
                g.setFillColor([13,17,21,25].contains(i) ? gold:milk)
                g.setStrokeColor(ink); g.setLineWidth(1.5)
                g.addEllipse(in:ellipse(p.x,p.y,5.4,5.4)); g.drawPath(using:.fillStroke)
            }
        }
        return points[17]
    }
    private static let shadow = CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:[
        CGColor(gray:0.14,alpha:1),CGColor(gray:0.21,alpha:0)
    ] as CFArray,locations:[0,1])!
}
