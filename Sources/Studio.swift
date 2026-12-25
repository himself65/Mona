import SwiftUI

let graphite = Color(white:0.12)
let graphite2 = Color(white:0.36)
let yellow = Color(red:1,green:0.78,blue:0.23)
let paper = Color(red:0.917,green:0.914,blue:0.909)

private extension Pose {
    /// The one angle each sheet in Renderer/Bake.swift was drawn from, or nil
    /// if the sheet covers every heading.
    var sheetYaw: Double? {
        switch self {
        case .sniff: return 0.84
        case .left: return 0.36
        case .right: return -0.36
        case .both, .purr, .loading: return 0
        case .yarn: return 0.85
        case .roll: return 1.08
        case .sleep, .lie, .wake: return 0.6
        case .stretch: return 0.98
        case .meow: return 0.24
        case .dizzy: return 0.45
        case .sit: return 0.59
        case .groom: return Pose.groomYaw
        default: return nil
        }
    }
}

struct Kitten: View {
    var pose: Pose
    var time: Double
    var yaw: Double = -0.68
    var accessory = Accessory.none
    var body: some View {
        Canvas { context, size in
            context.withCGContext { g in
                let rect = CGRect(origin:.zero,size:size)
                func moment(_ yaw:Double) -> Moment { .init(pose:pose,time:time,facingLeft:yaw<0,yaw:yaw) }
                // The sprite sheets have no accessories. Draw those live, at
                // the angle the sheet would have used.
                if accessory == .none { SpriteBank.main.draw(moment(yaw),in:g,rect:rect) }
                else { LiveCat.shared.draw(moment(pose.sheetYaw.map { yaw<0 ? -$0 : $0 } ?? yaw),in:g,rect:rect) }
            }
        }.aspectRatio(1,contentMode:.fit)
    }
}

private struct Tabs: View {
    @Bindable var pet: Companion

    private static let pages: [(id:Int, title:String, width:CGFloat)] = [
        (0, String(localized: "Play"), 50),
        (1, String(localized: "Moves"), 60),
        (4, String(localized: "Tricks"), 57),
        (3, String(localized: "Reactions"), 77),
        (2, String(localized: "Settings"), 69)
    ]

    private var bedTitle: String {
        if !pet.relay.here { return String(localized: "Bring Here") }
        if !pet.enabled { return String(localized: "Show Cat") }
        return pet.resting ? String(localized: "Wake Up") : String(localized: "Go to Bed")
    }

    private var bedHelp: String {
        if !pet.relay.here { return String(localized: "Bring Teemo Here") }
        if !pet.enabled { return String(localized: "Show Desktop Cat") }
        return pet.resting ? String(localized: "Wake your desktop cat") : String(localized: "Send your desktop cat to bed")
    }

    var body: some View {
        HStack(spacing:5) {
            Kitten(pose:.idle,time:0.5,yaw:0,accessory:pet.accessory).frame(width:43,height:43)
            Text("Teemo").font(.system(size:21,weight:.heavy,design:.rounded)).tracking(-0.6)
            Spacer()
            if pet.enabled && pet.relay.here {
                Text(String(format: NSLocalizedString("Energy %ld%%", comment: ""), pet.energy)).font(.system(size:11,weight:.medium))
                    .monospacedDigit().foregroundStyle(graphite2)
            }
            Button {
                if !pet.relay.here { pet.relay.summon() }
                else if pet.enabled { pet.toggleBed() } else { pet.enabled = true }
            } label: {
                Label(bedTitle,
                      systemImage:!pet.relay.here ? "desktopcomputer" : pet.resting ? "sun.max.fill" : "moon.zzz.fill")
                    .font(.system(size:12,weight:.semibold))
                    .fixedSize(horizontal:true,vertical:false)
                    .padding(.horizontal,12).frame(height:30)
                    .background(pet.resting ? yellow : .white.opacity(0.87),in:Capsule())
            }.buttonStyle(.plain).padding(.leading,5).padding(.trailing,9)
                .help(bedHelp)
            HStack(spacing:0) {
                ForEach(Self.pages,id:\.id) { tab in
                    Button {
                        pet.page = tab.id
                    } label: {
                        Text(tab.title).font(.system(size:12,weight:pet.page == tab.id ? .semibold : .medium))
                            .foregroundStyle(pet.page == tab.id ? graphite : graphite2)
                            .frame(width:tab.width,height:29)
                            .background(pet.page == tab.id ? .white : .clear,in:Capsule())
                            .contentShape(Capsule())
                    }.buttonStyle(.plain).accessibilityAddTraits(pet.page == tab.id ? .isSelected : [])
                }
            }.padding(3).background(Color.black.opacity(0.055),in:Capsule())
        }
        .padding(.horizontal,28).frame(height:50)
    }
}

/// The yarn rolls on a flat play surface. Integrate drag analytically so that
/// throws travel the same distance on a slow display and a fast display.
struct YarnBall {
    var point = CGPoint(x:211,y:218)
    var rotation = -0.3
    private(set) var velocity = CGPoint.zero
    static let radius: CGFloat = 19
    private var sampled = CGPoint.zero
    private var lastSample = -1.0
    private var release = CGPoint.zero

    var rolling: Bool { velocity != .zero }
    private func limit(_ point: CGPoint, in bounds: CGRect) -> CGPoint {
        let b = bounds.insetBy(dx:Self.radius,dy:Self.radius)
        return CGPoint(x:min(b.maxX,max(b.minX,point.x)),y:min(b.maxY,max(b.minY,point.y)))
    }
    mutating func grab(at now:Double) {
        velocity = .zero
        release = .zero
        sampled = point
        lastSample = now
    }
    mutating func drag(to destination: CGPoint, in bounds: CGRect, now:Double) {
        let next = limit(destination,in:bounds)
        rotation += (next.x-point.x)/17
        point = next
        let dt = now-lastSample
        guard dt >= 0.003 else { return }
        let amount = 1-exp(-dt/0.042)
        release.x += amount*((next.x-sampled.x)/dt-release.x)
        release.y += amount*((next.y-sampled.y)/dt-release.y)
        sampled = next
        lastSample = now
    }
    mutating func drop(at now:Double) {
        let decay = exp(-max(0,now-lastSample-0.024)/0.047)
        let gain = min(decay,1250/max(1,hypot(release.x,release.y)))
        velocity = CGPoint(x:release.x*gain,y:release.y*gain)
    }
    mutating func bat(from cat:CGPoint) {
        let dx = point.x-cat.x
        let dy = point.y-(cat.y+60)
        let distance = max(1,hypot(dx,dy))
        velocity.x = (dx < 0 ? -1 : 1) * (930+140*abs(dx)/distance)
        velocity.y = max(-570,min(570,dy/distance*770-220))
    }
    mutating func roll(dt:Double,in bounds:CGRect) {
        guard rolling && dt > 0 else { return }
        let b = bounds.insetBy(dx:Self.radius,dy:Self.radius)
        let damping = exp(-2.05*dt)
        let travel = (1-damping)/2.05
        let old = point
        point.x += velocity.x*travel
        point.y += velocity.y*travel
        velocity.x *= damping
        velocity.y *= damping
        // Reflect overshoot as well as velocity. Dropping the excess distance
        // makes rebounds look stuck to the edge for a whole redraw.
        if point.x < b.minX || point.x > b.maxX {
            let wall = point.x < b.minX ? b.minX : b.maxX
            point.x = wall - (point.x-wall)*0.74
            velocity.x *= -0.74
        }
        if point.y < b.minY || point.y > b.maxY {
            let wall = point.y < b.minY ? b.minY : b.maxY
            point.y = wall - (point.y-wall)*0.74
            velocity.y *= -0.74
        }
        point = limit(point,in:bounds)
        rotation += ((point.x-old.x)+0.24*(point.y-old.y))/17
        if hypot(velocity.x,velocity.y) < 7 { velocity = .zero }
    }
}

/// The playground uses local coordinates only. Mouse events never leave this view.
@MainActor
private final class Stage: NSView {
    let pet:Companion
    // The window server may occlude the offscreen self-check window.
    // Keep the live view clock running while it captures its own frames.
    private let checking = CommandLine.arguments.contains("--check")
    private var timer:Timer?
    private var center = CGPoint(x:376,y:161)
    private var yarn = YarnBall()
    private var ball: CGPoint { yarn.point }
    private var space = CompanionSpace()
    private var grabOrigin: CGPoint?
    private var strikeAt: Double?
    private var strikeOrigin: CGPoint?
    private var lead = 1.0
    private var cursor:CGPoint?
    private var target:CGPoint?
    private var landmarks:TouchLandmarks?
    private var lastDemo = -1.0
    private var lastTick: Double?
    private var lastReadout = -1.0
    private var lastDraw = -1.0
    private var previewing = false
    private var draggingBall = false
    private var chaseLeft = true
    private var moment = Moment(pose:.idle,time:0.4,facingLeft:true,yaw:-.pi/4)
    private var localButton = 0
    private let side = 262.0
    private var bedBox: CGRect {
        CGRect(x:pet.bedOnLeft ? 25 : bounds.width-side-25,y:bounds.height-side-5,width:side,height:side)
    }
    override var isFlipped:Bool { true }
    override var acceptsFirstResponder:Bool { true }
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
    init(_ pet:Companion) {
        self.pet = pet
        super.init(frame:.zero)
        setAccessibilityLabel(String(localized: "Click the yarn ball to make Teemo bat it, or drag it to play."))
        setAccessibilityHelp(SocialInspector.pettingTip)
        setAccessibilityRole(.group)
    }
    required init?(coder:NSCoder) { fatalError() }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        timer?.invalidate();timer=nil
        NotificationCenter.default.removeObserver(self,name:NSWindow.didResignKeyNotification,object:nil)
        guard let window else { return }
        NotificationCenter.default.addObserver(self,selector:#selector(endInteraction(_:)),
                                               name:NSWindow.didResignKeyNotification,object:window)
        let clock = Timer(timeInterval:1/60,repeats:true) { [weak self] _ in
            guard self != nil else { return }
            MainActor.assumeIsolated { self?.advance() }
        }
        RunLoop.main.add(clock,forMode:.common)
        timer = clock
    }
    @objc private func endInteraction(_ notification: Notification) {
        localButton = 0
        draggingBall = false
        grabOrigin = nil
        strikeAt = nil
        strikeOrigin = nil
        cursor = nil
        needsDisplay = true
    }
    override func draw(_ dirtyRect:NSRect) {
        guard let g=NSGraphicsContext.current?.cgContext else { return }
        // Keep only the visible rig. Bed and atlas frames have no hit map.
        landmarks = nil
        let rect = CGRect(x:center.x-side/2,y:center.y-side/2,width:side,height:side)
        let den = pet.playMotion.snapshot.den
        if den != .away {
            CatBed.draw(in:g,rect:bedBox,front:false)
            if den.occupied {
                LiveCat.shared.draw(moment,in:g,rect:bedBox)
                CatBed.draw(in:g,rect:bedBox,front:true)
                return
            }
            CatBed.draw(in:g,rect:bedBox,front:true)
        }
        if let treat = moment.treatPoint { drawTreat(at:appKit(treat),in:g) }
        let protect = cursor.map { CGPoint(x:$0.x-rect.minX,y:$0.y-rect.minY) }
        g.saveGState()
        if let protect {
            g.setAlpha(CompanionSpace.opacity(cursor:protect,side:side,petting:moment.touchPresence))
            g.beginTransparencyLayer(auxiliaryInfo:nil)
        }
        let attachment = LiveCat.shared.draw(moment,in:g,rect:rect,showYarn:!draggingBall,
                                              capture:{ self.landmarks = TouchLandmarks(joints:$0) })
        if let protect {
            g.saveGState()
            g.translateBy(x:rect.minX,y:rect.minY)
            CompanionSpace.protect(g,cursor:protect,side:side,petting:moment.touchPresence)
            g.restoreGState()
            g.endTransparencyLayer()
        }
        g.restoreGState()
        guard den == .away, draggingBall || moment.pose != .yarn else { return }
        // A grabbed ball stays under the pointer. Only the loose end follows Teemo.
        g.saveGState()
        defer { g.restoreGState() }
        g.setLineCap(.round)
        g.setStrokeColor(NSColor(srgbRed:0.925,green:0.669,blue:0.14,alpha:1).cgColor)
        g.setLineWidth(2)
        if draggingBall && moment.pose == .yarn {
            let joint = attachment ?? CGPoint(x:moment.facingLeft ? 87 : 169,y:190)
            let paw = CGPoint(x:rect.minX+joint.x*side/256,y:rect.minY+joint.y*side/256)
            let sag = min(bounds.maxY-4,max(paw.y,ball.y)+22)
            g.move(to:paw)
            g.addCurve(to:ball,control1:CGPoint(x:paw.x,y:sag),control2:CGPoint(x:ball.x,y:sag))
        } else {
            let sign:CGFloat = ball.x < 45 ? 1 : (ball.x > bounds.maxX-45 ? -1 : (yarn.velocity.x < -10 ? 1 : -1))
            let drop = min(20,bounds.maxY-ball.y-2)
            g.move(to:CGPoint(x:ball.x,y:ball.y+9))
            g.addCurve(to:CGPoint(x:ball.x+sign*41,y:ball.y+5),
                       control1:CGPoint(x:ball.x+sign*20,y:ball.y+drop),
                       control2:CGPoint(x:ball.x+sign*26,y:ball.y-5))
        }
        g.strokePath()
        g.translateBy(x:ball.x,y:ball.y);g.scaleBy(x:0.69,y:0.69)
        SpriteBank.ball(g,x:0,y:0,angle:yarn.rotation)
    }
    private func drawTreat(at point:CGPoint,in g:CGContext) {
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x:point.x,y:point.y)
        let scale = side*0.11/30
        g.scaleBy(x:scale,y:scale)
        g.setFillColor(CGColor(gray:0,alpha:0.12))
        g.fillEllipse(in:CGRect(x:-15,y:2,width:30,height:7))
        g.rotate(by:-0.10)
        let fish = CGMutablePath()
        fish.move(to:CGPoint(x:-8,y:-2))
        fish.addCurve(to:CGPoint(x:15,y:0),control1:CGPoint(x:0,y:-12),control2:CGPoint(x:12,y:-7))
        fish.addCurve(to:CGPoint(x:-8,y:2),control1:CGPoint(x:13,y:7),control2:CGPoint(x:0,y:11))
        fish.addLine(to:CGPoint(x:-15,y:6))
        fish.addQuadCurve(to:CGPoint(x:-15,y:-6),control:CGPoint(x:-12,y:0))
        fish.closeSubpath()
        g.setLineJoin(.round)
        g.setLineWidth(1.5)
        g.setStrokeColor(CGColor(srgbRed:0.53,green:0.28,blue:0.10,alpha:1))
        g.setFillColor(CGColor(srgbRed:0.86,green:0.56,blue:0.24,alpha:1))
        g.addPath(fish)
        g.drawPath(using:.fillStroke)
        g.setFillColor(CGColor(srgbRed:0.43,green:0.21,blue:0.07,alpha:1))
        g.fillEllipse(in:CGRect(x:7,y:-3,width:3,height:3))
        g.setFillColor(CGColor(srgbRed:1,green:0.78,blue:0.45,alpha:1))
        for x in [-4,0,4] { g.fillEllipse(in:CGRect(x:x,y:0,width:2,height:2)) }
    }

    private func offerTreat(now:Double,screen:CGRect) {
        guard !pet.playMotion.isFeeding,pet.playMotion.snapshot.den == .away,
              grabOrigin == nil,localButton == 0 else { return }
        cancelPreview()
        strikeAt = nil
        strikeOrigin = nil
        // Keep enough runway for the approach and leave the yarn in place.
        let margin = min(side*0.36,bounds.width/2)
        let y = min(bounds.maxY-side*0.10,center.y+0.26*side)
        let direction = center.x < bounds.midX ? 1.0 : -1.0
        let edge = direction > 0 ? bounds.maxX-margin : bounds.minX+margin
        var x = center.x + direction*min(2.7*side,abs(edge-center.x))
        if hypot(x-ball.x,y-ball.y) < side*0.25 { x -= direction*side*0.30 }
        pet.playMotion.offerTreat(at:appKit(CGPoint(x:x,y:y)),now:now,screen:screen,size:side)
    }

    private func cancelPreview() {
        guard previewing else { return }
        previewing = false
        // Interrupt only the sample. Keep the live cat's stamina and position.
        pet.playMotion.trigger(.idle,now:ProcessInfo.processInfo.systemUptime,duration:0)
    }
    /// Target the projected left paw at contact, leaving room for the tail.
    /// Clamp the destination, never the actual body; Motion owns all travel.
    private func contactPosition(_ point:CGPoint) -> CGPoint {
        let x = point.x + (chaseLeft ? 89.0 : -65.0)*side/262
        let y = point.y - (chaseLeft ? 88.0 : 97.0)*side/262
        return CGPoint(x:min(bounds.width-124,max(124,x)),y:min(bounds.height-112,max(126,y)))
    }
    private func appKit(_ point:CGPoint) -> CGPoint {
        CGPoint(x:point.x,y:bounds.height-point.y)
    }
    private func advance() {
        guard let window, window.isVisible, !bounds.isEmpty,
              checking || window.occlusionState.contains(.visible) else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let dt = min(0.1,max(0,now - (lastTick ?? now)))
        if lastTick == nil, pet.playMotion.snapshot.position != .zero {
            center = appKit(pet.playMotion.snapshot.position)
        }
        lastTick = now
        let stageDen = pet.playMotion.snapshot.den
        let atHome = stageDen != .away && stageDen != .emerging
        if pet.resting && !atHome {
            pet.playMotion.rest()
            strikeOrigin = nil; strikeAt = nil; grabOrigin = nil
            draggingBall = false; localButton = 0; previewing = false
        } else if !pet.resting && atHome { pet.playMotion.recall() }
        let point = checking ? CGPoint(x:-500,y:-500) : convert(window.mouseLocationOutsideOfEventStream,from:nil)
        if let previous = cursor, bounds.contains(point) && window.isKeyWindow && grabOrigin == nil {
            // Ignore hand tremor when the stage first opens or plays a sample.
            // Once acquired, send every point to Motion for ordinary tracking.
            let threshold: CGFloat = target == nil || previewing ? 7 : 0
            if hypot(point.x-previous.x,point.y-previous.y) > threshold {
                let waking = previewing && moment.pose == .sleep
                cancelPreview()
                if waking { pet.playMotion.trigger(.wake,now:now,duration:Pose.wake.clip.seconds) }
                target = point
                cursor = point
            }
        } else {
            cursor = point
        }
        if lastDemo != pet.started {
            lastDemo = pet.started
            if now-pet.started < pet.duration && pet.playMotion.snapshot.state != .dizzy && stageDen == .away {
                previewing = true
                pet.playMotion.trigger(pet.preview,now:now,duration:pet.duration)
                // Play samples in place, including when the pointer leaves the stage.
                if grabOrigin == nil { strikeOrigin = nil; strikeAt = nil }
            }
        }
        if now-pet.started >= pet.duration { previewing = false }
        // Keep gesture detection in real pointer coordinates. Contact and yarn
        // supply goals to the same constrained solver as ordinary tracking.
        var destination: CGPoint? = target == nil ? center : nil
        var facing: Double? = previewing ? -0.78 : nil
        var buttons = localButton
        if draggingBall {
            destination = CGPoint(x:ball.x+82*lead,y:ball.y-56)
            facing = -1.05*lead
        } else if let contact = strikeOrigin {
            let landing = contactPosition(contact)
            destination = landing
            let gap = hypot(center.x-landing.x,center.y-landing.y)
            if gap < 60 || strikeAt != nil { facing = chaseLeft ? -0.78 : 0.78 }
            if strikeAt == nil {
                if gap < 32 {
                    pet.playMotion.trigger(.left,now:now,duration:Pose.left.clip.seconds)
                    strikeAt = now + Pose.left.clip.seconds*0.47
                } else {
                    // A distant click starts the chase, not a remote hit.
                    buttons &= ~1
                }
            }
        }
        // Transparent margins of the 262-point rig give a wider range of
        // movement than a square footprint without clipping ears or feet.
        let stage = CGRect(x:-7,y:-19,width:bounds.width+14,height:bounds.height+24)
        if pet.treatRequested {
            pet.treatRequested = false
            offerTreat(now:now,screen:stage)
        }
        let pointOnStage = appKit(target ?? center)
        let perch = destination == nil ? space.destination(mouse:pointOnStage,screen:stage,size:side) : nil
        let canPet = !draggingBall && grabOrigin == nil && strikeOrigin == nil && !previewing &&
            target != nil && stageDen == .away && window.isKeyWindow && bounds.contains(point)
        let state = pet.playMotion.update(now:now,mouse:pointOnStage,screen:stage,
                                          size:side,buttons:buttons,napAfter:pet.nap,
                                          centerTarget:destination.map(appKit),facingTarget:facing,companionTarget:perch,
                                          bed:appKit(CGPoint(x:bedBox.midX,y:bedBox.midY)),autoRest:false,
                                          landmarks:landmarks,socialEnabled:canPet)
        if state.moment.hunt == .pouncing && moment.hunt != .pouncing {
            space.approach(from:appKit(center),toward:pet.playMotion.snapshot.lastSeen ?? pointOnStage)
        }
        center = appKit(state.center)
        let newMoment = state.moment
        if let due = strikeAt, now >= due, grabOrigin == nil {
            yarn.bat(from:center)
            strikeAt = nil
            strikeOrigin = nil
        }
        if grabOrigin == nil { yarn.roll(dt:dt,in:bounds) }
        let deepSleep = newMoment.pose == .sleep && moment.pose == .sleep &&
            newMoment.blend >= 1 && !yarn.rolling && !previewing
        moment = newMoment
        if !deepSleep || now-lastDraw > 1.0/12 {
            lastDraw = now
            needsDisplay = true
        }
        // Text and the stamina meter need fewer updates than the animated cat.
        if now-lastReadout >= 1.0/12.0 || pet.onStage != newMoment.pose {
            lastReadout = now
            pet.playStatus = (pet.playMotion.snapshot, newMoment.yaw, newMoment.time)
            if pet.onStage != newMoment.pose { pet.onStage = newMoment.pose }
        }
    }
    private func press(_ event:NSEvent,_ button:Int) {
        guard pet.playMotion.snapshot.state != .dizzy else { return }
        cancelPreview()
        let p = convert(event.locationInWindow,from:nil)
        if pet.playMotion.isFeeding && hypot(p.x-ball.x,p.y-ball.y) < 27 { return }
        if pet.playMotion.snapshot.den != .away {
            if button == 1 && pet.resting && bedBox.insetBy(dx:12,dy:12).contains(p) && p.y>bedBox.midY-16 {
                pet.toggleBed()
            }
            return
        }
        target = p; localButton |= button
        let now = ProcessInfo.processInfo.systemUptime
        strikeOrigin = nil
        strikeAt = nil
        if button == 1 && hypot(p.x-ball.x,p.y-ball.y) < 27 {
            chaseLeft = p.x < 190 || (p.x < center.x && p.x < bounds.width-190)
            strikeOrigin = ball
            grabOrigin = p
            lead = chaseLeft ? 1 : -1
            yarn.grab(at:now)
            // A click can arrive while asleep with no pointer movement.
            // Release the hold even though the paw waits for the approach.
            if moment.pose == .sleep || moment.pose == .lie || pet.playMotion.snapshot.state == .circling {
                pet.playMotion.trigger(.idle,now:now,duration:0.05)
            }
        }
        let pose: Pose = localButton == 1 ? .left : localButton == 2 ? .right : .both
        if grabOrigin == nil {
            if pose == .left { pet.playMotion.click(at:appKit(p),now:now) }
            else { pet.playMotion.trigger(pose,now:now,duration:pose.clip.seconds) }
        }
        advance()
    }
    override func mouseDown(with event:NSEvent) { press(event,1) }
    override func rightMouseDown(with event:NSEvent) { press(event,2) }
    override func otherMouseDown(with event:NSEvent) { press(event,4) }
    override func mouseDragged(with event:NSEvent) {
        guard localButton & 1 != 0 else { return }
        let p = convert(event.locationInWindow,from:nil)
        target = p
        guard let origin = grabOrigin else { return }
        if !draggingBall && hypot(origin.x-p.x,origin.y-p.y) < 4 { return }
        strikeOrigin = nil
        strikeAt = nil
        draggingBall = true
        let previous = ball.x
        yarn.drag(to:p,in:bounds,now:ProcessInfo.processInfo.systemUptime)
        // Change the lead with real drag travel, not the sign of a tiny tremor.
        lead = min(1,max(-1,lead-(ball.x-previous)/32))
        needsDisplay = true
    }
    override func mouseUp(with event:NSEvent) {
        localButton &= ~1
        if grabOrigin != nil {
            let now = ProcessInfo.processInfo.systemUptime
            if draggingBall {
                yarn.drop(at:now)
            } else {
                target = ball
            }
        }
        grabOrigin = nil
        draggingBall = false
        needsDisplay = true
    }
    override func rightMouseUp(with event:NSEvent) { localButton &= ~2 }
    override func otherMouseUp(with event:NSEvent) { localButton &= ~4 }
    override func scrollWheel(with event:NSEvent) {
        guard let d = event.contentTravel, localButton == 0 else { return }
        cancelPreview()
        pet.playMotion.scroll(delta:d.y,horizontal:d.x,now:ProcessInfo.processInfo.systemUptime)
    }
}

private struct Playfield:NSViewRepresentable {
    let pet: Companion
    func makeNSView(context:Context) -> Stage { Stage(pet) }
    func updateNSView(_ nsView:Stage,context:Context) {}
}

private struct TreatButton: View {
    let pet: Companion

    var body: some View {
        let state = pet.playStatus?.snapshot
        let waiting = state?.social.intent.reserved == true || state?.state == .dizzy
        Button(action:pet.offerTreat) {
            Label(String(localized: "Offer Treat"),systemImage:"fish.fill")
                .font(.system(size:12,weight:.medium))
                .padding(.horizontal,12).frame(height:29)
                .background(yellow,in:Capsule())
        }
        .buttonStyle(.plain).fixedSize()
        .disabled(state?.den != .away || pet.den != .away || waiting || pet.playMotion.isFeeding)
        .help(String(localized: "Leave a little fish cracker for Teemo to find."))
    }
}

/// Only the playground shows this readout. The desktop sprite stays clean.
private struct PlayStatus: View {
    let pet: Companion

    private func heading(_ yaw: Double) -> String {
        let eighth = Int((yaw * 4 / .pi).rounded())
        return [String(localized: "Down"),String(localized: "Down right"),String(localized: "Right"),String(localized: "Up right"),String(localized: "Up"),String(localized: "Up left"),String(localized: "Left"),String(localized: "Down left")][(eighth % 8 + 8) % 8]
    }

    var body: some View {
        let status = pet.playStatus
        let state = status?.snapshot
        let yaw = status?.yaw ?? -0.78
        let stamina = min(1,max(0,state?.stamina ?? 1))
        let confusion = min(1,max(0,state?.confusion ?? 0))
        let color = stamina < 0.25 ? Color(red:0.92,green:0.38,blue:0.25) : yellow
        HStack(spacing:8) {
            Image(systemName:"arrow.down")
                .font(.system(size:12,weight:.bold))
                .rotationEffect(.radians(-yaw))
                .foregroundStyle(graphite)
                .frame(width:23,height:23)
                .background(.white.opacity(0.85),in:Circle())
                .accessibilityLabel(String(format: NSLocalizedString("Facing %@", comment: ""), heading(yaw)))
                .help(String(format: NSLocalizedString("Facing %@", comment: ""), heading(yaw)))
            Text(pet.onStage.title).foregroundStyle(graphite).fontWeight(.semibold)
            if let state {
                if state.den != .away {
                    Label(state.den.title,systemImage:"moon.zzz.fill")
                } else if pet.playMotion.isFeeding {
                    Label(String(localized: "Snack time"),systemImage:"fish.fill")
                } else if state.trick != .none {
                    Label(state.trick.title,systemImage:"pawprint.fill")
                } else if state.hunt.looking {
                    Label(String(localized: "Searching"),systemImage:"questionmark.circle")
                } else if state.hunt == .spotted {
                    Label(String(localized: "Found you"),systemImage:"sparkles")
                } else if state.hunt == .pouncing {
                    Label(String(localized: "Leaping"),systemImage:"scope")
                } else if state.state == .dizzy {
                    let remaining = max(0,Pose.dizzy.clip.seconds - (status?.time ?? 0))
                    Label(String(format: NSLocalizedString("Dizzy for %.1f s", comment: ""), remaining),systemImage:"sparkles")
                        .monospacedDigit()
                } else if state.state == .recovering {
                    Label(String(localized: "Recovering…"), systemImage:"arrow.counterclockwise")
                } else if state.state == .circling || confusion > 0.1 {
                    Label(String(format: NSLocalizedString("Puzzled %ld%%", comment: ""), Int((confusion*100).rounded())),systemImage:"questionmark.circle")
                        .monospacedDigit().labelStyle(.titleAndIcon)
                } else if state.social.intent != .follow || state.social.mood == .annoyed {
                    Label(state.social.mood.title,systemImage:state.social.mood.symbol)
                } else if state.state.title != pet.onStage.title {
                    Text(state.state.title)
                }
            }
            Spacer(minLength:8)
            Text(String(localized: "Play energy"))
            Capsule()
                .fill(.black.opacity(0.09))
                .frame(width:74,height:7)
                .overlay(alignment:.leading) {
                    Capsule().fill(color).frame(width:stamina*74,height:7)
                        .animation(.linear(duration:0.1),value:stamina)
                }
                .accessibilityHidden(true)
            Text("\(Int((stamina*100).rounded()))%")
                .monospacedDigit().frame(width:35,alignment:.trailing)
        }
        .font(.system(size:12,weight:.medium))
        .foregroundStyle(graphite2)
        .frame(width:636,height:32)
    }
}

private struct ActionButton: View {
    let pet:Companion
    let pose:Pose
    let active:Bool
    let width:CGFloat
    var action: (() -> Void)?
    @State private var hover = false
    private var sampleTime: Double {
        switch pose {
        case .groom: return 3.12 // Raised paw at the ear.
        case .purr: return pose.clip.seconds * 0.16
        case .roll: return pose.clip.seconds * 0.60
        case .left,.right,.both: return pose.clip.seconds * 0.49
        default: return pose.clip.seconds * 0.39
        }
    }
    var body: some View {
        Button {
            if let action { action() } else { pet.demo(pose) }
        } label: {
            VStack(spacing:1) {
                ZStack(alignment:.bottom) {
                    Ellipse().fill(active ? yellow : (hover ? .white : .clear))
                        .frame(width:width*0.67,height:width*0.153)
                        .offset(y:-width*0.071)
                    Kitten(pose:pose,time:sampleTime,yaw:pose == .groom ? Pose.groomYaw : -0.9,accessory:pet.accessory)
                        .frame(width:width*0.79,height:width*0.79)
                }
                Text(pose.title).font(.system(size:12,weight:active ? .semibold : .medium))
                    .foregroundStyle(active ? graphite : graphite2)
            }.frame(width:width).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover = $0 }.accessibilityLabel(pose.title)
    }
}

private struct Playground: View {
    let pet:Companion
    private let strip:[Pose] = [.walk,.left,.right,.both,.yarn,.roll,.meow,.purr,.groom,.sleep]
    private var movement:Pose {
        let pose = pet.onStage
        return pose.isGait || pose == .pivot || pose == .brake ? pose : .walk
    }
    var body: some View {
        VStack(spacing:0) {
            PlayStatus(pet:pet)
            if SocialInspector.enabled {
                SocialInspector(status:pet.playStatus?.snapshot.social ?? SocialStatus())
            }
            Playfield(pet:pet).frame(height:SocialInspector.enabled ? 280 : 322)
            HStack(spacing:0) {
                ForEach(strip,id:\.self) { item in
                    let pose = item == .walk ? movement : item
                    ActionButton(pet:pet,pose:pose,
                                 active:pet.onStage == pose || (pose == .walk && pet.onStage == .idle),
                                 width:666 / CGFloat(strip.count))
                }
            }.padding(.top,4).disabled(pet.den != .away)
            Spacer(minLength:8)
            HStack(spacing:10) {
                VStack(alignment:.leading,spacing:3) {
                    if pet.resting {
                        Text(String(localized: "Teemo is resting. Click the bed or choose Wake Up to play again."))
                    } else {
                        Text(SocialInspector.pettingTip).foregroundStyle(graphite)
                        Text(String(localized: "Click the yarn, drag to toss it, or circle Teemo twice."))
                    }
                }.font(.system(size:12)).foregroundStyle(graphite2)
                Spacer(minLength:0)
                TreatButton(pet:pet)
                Button { pet.demo(.loading,audible:false) } label: {
                    Label(String(localized: "Show Spinner"),systemImage:"hourglass")
                        .font(.system(size:12,weight:.medium))
                        .padding(.horizontal,13).frame(height:29)
                        .background(pet.onStage == .loading ? yellow : .white,in:Capsule())
                }
                .buttonStyle(.plain).fixedSize()
                .disabled(pet.den != .away).help(String(localized: "Preview the waiting animation on Teemo’s forehead"))
            }.frame(width:636).padding(.bottom,SocialInspector.enabled ? 12 : 26)
        }
    }
}

private struct Settings: View {
    @Bindable var pet: Companion
    var body: some View {
        HStack(spacing:24) {
            VStack(spacing:3) {
                Kitten(pose:.sit,time:0.6,yaw:0.54,accessory:pet.accessory).frame(width:202,height:202)
                Text(pet.displayName).font(.system(size:17,weight:.semibold)).lineLimit(1).frame(maxWidth:202)
                Text(!pet.relay.here ? String(localized: "On the other Mac") : pet.enabled ? pet.den.title : String(localized: "Hidden")).font(.caption).foregroundStyle(graphite2)
            }
            VStack(spacing:15) {
                HStack {
                    Text(String(localized: "Name"))
                    Spacer()
                    TextField("Teemo",text:$pet.title).textFieldStyle(.roundedBorder).frame(width:163)
                }
                HStack {
                    Text(String(localized: "Accessory"))
                    Spacer()
                    Picker(String(localized: "Accessory"),selection:$pet.accessory) {
                        ForEach(Accessory.allCases,id:\.self) { Text($0.title).tag($0) }
                    }.labelsHidden().frame(width:142).disabled(!LiveCat.shared.ready)
                }
                HStack {
                    Text(String(localized: "Show Desktop Cat"))
                    Spacer()
                    Toggle(String(localized: "Show Desktop Cat"),isOn:$pet.enabled).toggleStyle(.switch).labelsHidden()
                }
                HStack {
                    Text(String(localized: "Go to bed at 18% energy"))
                    Spacer()
                    Toggle(String(localized: "Automatically go to bed"),isOn:$pet.autoRest).toggleStyle(.switch).labelsHidden()
                }.help(String(localized: "Click the bed to wake Teemo."))
                Button { pet.showRelay = true } label: {
                    HStack {
                        Text(String(localized: "Teemo Across Macs"))
                        Spacer()
                        Text(pet.relay.statusText).foregroundStyle(graphite2).lineLimit(1)
                        Image(systemName:"chevron.right").font(.caption).foregroundStyle(graphite2)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                HStack {
                    Text(String(localized: "Bed position"))
                    Spacer()
                    Picker(String(localized: "Bed position"),selection:$pet.bedOnLeft) {
                        Text(String(localized: "Bottom left")).tag(true)
                        Text(String(localized: "Bottom right")).tag(false)
                    }.labelsHidden().pickerStyle(.segmented).frame(width:196)
                }
                HStack(spacing:12) {
                    Text(String(localized: "Size"))
                    Slider(value:$pet.size,in:42...128).controlSize(.small).accessibilityLabel(String(localized: "Desktop cat size"))
                    Text("\(Int(pet.size)) pt").monospacedDigit().foregroundStyle(graphite2).frame(width:48,alignment:.trailing)
                }
                HStack {
                    Text(String(localized: "Nap after inactivity"))
                    Spacer()
                    Picker(String(localized: "Nap after inactivity"),selection:$pet.nap) {
                        Text(String(localized: "Automatic")).tag(Motion.automaticNap)
                        Text(String(localized: "4.3 seconds")).tag(4.3)
                        Text(String(localized: "5 seconds")).tag(5.0);Text(String(localized: "15 seconds")).tag(15.0);Text(String(localized: "30 seconds")).tag(30.0)
                        Text(String(localized: "1 minute")).tag(60.0);Text(String(localized: "Never")).tag(0.0)
                    }.labelsHidden().frame(width:142)
                        .help(String(localized: "Automatic lets Teemo groom before a nap."))
                }
                Divider()
                HStack {
                    Text(String(localized: "Meow on volume change"))
                    Spacer()
                    Menu(pet.recorded ? String(localized: "My recording") : String(localized: "Default meow")) {
                        Button(String(localized: "Choose Meow Recording…")) { pet.chooseSound() }
                        if pet.recorded { Button(String(localized: "Restore Default Meow")) { pet.resetSound() } }
                    }.menuStyle(.borderlessButton).fixedSize().font(.callout)
                        .help(String(localized: "Plays the first two seconds of a WAV, MP3, M4A, or AIFF file."))
                    Toggle(String(localized: "Enable meow sound"),isOn:$pet.voice).toggleStyle(.switch).labelsHidden()
                }
                HStack {
                    Label {
                        Text(String(localized: "Click the cat in the menu bar to reopen"))
                    } icon: {
                        Image(nsImage: MenuIcon.image()).resizable().frame(width: 14, height: 14)
                    }.font(.caption)
                    Spacer()
                    Button(String(localized: "Quit Teemo")) { NSApp.terminate(nil) }.buttonStyle(.plain).font(.callout)
                }.foregroundStyle(graphite2)
            }.font(.system(size:13,weight:.medium)).frame(width:360)
                .padding(26).background(.white.opacity(0.8),in:RoundedRectangle(cornerRadius:23))
        }.frame(maxHeight:.infinity).padding(.bottom,20)
    }
}

struct Studio: View {
    let pet:Companion
    var body: some View {
        VStack(spacing:0) {
            Tabs(pet:pet).padding(.top,26)
            switch pet.page {
            case 1: Gallery(pet:pet)
            case 2: Settings(pet:pet)
            case 3: Interactions(pet:pet)
            case 4: TrickGallery()
            default: Playground(pet:pet)
            }
        }.frame(width:720,height:604)
            .background(paper).foregroundStyle(graphite).tint(.orange)
            .preferredColorScheme(.light).ignoresSafeArea()
            .sheet(isPresented:Binding(get:{pet.showRelay},set:{pet.showRelay=$0})) {
                RelayPanel(relay:pet.relay)
            }
            .alert("Teemo",isPresented:Binding(get:{pet.errorMessage != nil},set:{ if !$0 { pet.errorMessage=nil }})) {
                Button(String(localized: "OK")) { pet.errorMessage = nil }
            } message: { Text(pet.errorMessage ?? "") }
    }
}
