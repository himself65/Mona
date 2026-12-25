import SwiftUI

private struct Lesson: Identifiable {
    let id: Trick
    let symbol: String
    let instruction: String
    let keys: [Int]

    init(_ id: Trick,_ symbol: String,_ instruction: String,_ keys: [Int]) {
        self.id = id
        self.symbol = symbol
        self.instruction = instruction
        self.keys = keys
    }

    static let all = [
        Lesson(.knead,"pawprint.fill",String(localized: "Left-click three times"),[1,1,1]),
        Lesson(.peek,"eye",String(localized: "Right-click three times"),[2,2,2]),
        Lesson(.catchAir,"wind",String(localized: "Left, left, right or right, right, left"),[1,1,2]),
        Lesson(.dance,"figure.dance",String(localized: "Left, right, left, right"),[1,2,1,2]),
        Lesson(.hug,"heart.fill",String(localized: "Hold both buttons briefly"),[3]),
        Lesson(.bounce,"arrow.up.to.line",String(localized: "Hold left for 0.75 s, then release"),[1]),
        Lesson(.flop,"arrow.uturn.backward.circle",String(localized: "Left-click six times quickly"),[1,1,1,1,1,1])
    ]

    var beat: Double { id == .flop ? 0.10 : 0.16 }
    var hold: Double { id == .bounce ? 0.75 : id == .hug ? 0.16 : 0.07 }
}

@MainActor @Observable private final class Practice {
    var demo: Lesson?
    var request = 0
    var pressed = 0
    var inputs: [Int] = []
    var action = Trick.none
    var learned: Set<Trick> = []
    var readyToRelease = false

    func play(_ item: Lesson) {
        pressed = 0
        inputs = []
        action = .none
        readyToRelease = false
        demo = item
        request += 1
    }

    var label: String {
        if let demo { return String(format: NSLocalizedString("Demo · %@", comment: ""), demo.id.title) }
        if action != .none { return String(format: NSLocalizedString("Nice! %@", comment: ""), action.title) }
        if readyToRelease { return String(localized: "Release the left button") }
        if !inputs.isEmpty { return String(localized: "Teemo is watching") }
        if learned.count == Lesson.all.count { return String(localized: "You learned all seven tricks!") }
        return String(localized: "Click here to practice")
    }

    var hint: String {
        if let next = Lesson.all.first(where: { !learned.contains($0.id) }) {
            return String(format: NSLocalizedString("Try this · %@", comment: ""), next.instruction)
        }
        return String(localized: "Try again and see how Teemo reacts")
    }
}

/// Use an independent Motion and consume both mouse buttons locally. Every
/// edge is sampled immediately, even if a tap fits between two screen paints.
private struct PracticeSurface: NSViewRepresentable {
    let practice: Practice

    final class Pad: NSView {
        let practice: Practice
        private var cat = Motion()
        private var moment = Moment(pose:.idle,time:0,facingLeft:true,yaw:-0.63)
        private var timer: Timer?
        private var lastInput = -100.0
        private var held = 0
        private var heldSince = 0.0
        private var request = 0
        private var started = 0.0
        private var performed = false
        private var clock: Double { ProcessInfo.processInfo.systemUptime }

        init(_ practice: Practice) {
            self.practice = practice
            super.init(frame:.zero)
            setAccessibilityElement(true)
            setAccessibilityRole(.group)
            setAccessibilityLabel(String(localized: "Practice tricks with Teemo"))
            setAccessibilityHelp(String(localized: "Click the left or right mouse button here, or hold both together."))
        }
        required init?(coder:NSCoder) { nil }
        override var isFlipped: Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
        override func menu(for event:NSEvent) -> NSMenu? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            timer?.invalidate()
            timer = nil
            guard window != nil else { return }
            let tick = Timer(timeInterval:1.0/60,repeats:true) { [weak self] _ in
                MainActor.assumeIsolated { self?.advance() }
            }
            timer = tick
            RunLoop.main.add(tick,forMode:.common)
        }

        override func mouseDown(with event:NSEvent) { input(1,down:true) }
        override func mouseUp(with event:NSEvent) { input(1,down:false) }
        override func rightMouseDown(with event:NSEvent) { input(2,down:true) }
        override func rightMouseUp(with event:NSEvent) { input(2,down:false) }
        override func mouseDragged(with event:NSEvent) {}
        override func rightMouseDragged(with event:NSEvent) {}

        private func input(_ key:Int,down:Bool) {
            let now = clock
            if practice.demo != nil {
                guard down else { return }
                practice.demo = nil
                performed = false
                cat = Motion()
                practice.inputs = []
                practice.action = .none
                held = 0
            }
            let previous = held
            held = down ? held | key : held & ~key
            guard previous != held else { return }
            if down {
                if now-lastInput > 0.44 || practice.action != .none { practice.inputs = [] }
                if held == 3, !practice.inputs.isEmpty { practice.inputs.removeLast() }
                practice.inputs = Array((practice.inputs + [held]).suffix(6))
                heldSince = now
            }
            lastInput = now
            // Keep a very short tap visible across at least one display refresh.
            // Only the diagram is extended. Motion receives the real release.
            if held != 0 || now-heldSince >= 0.055 { practice.pressed = held }
            practice.readyToRelease = false
            sample(now)
        }

        // The diagram teaches the rhythm, then the real rig plays the action.
        // Demonstrations do not contribute to the player's practice progress.
        private func demonstrate(_ item:Lesson,_ now:Double) {
            if request != practice.request {
                request = practice.request
                started = now
                performed = false
                held = 0
                cat = Motion()
            }
            let age = now-started
            let tap = item.keys.count == 1 ? 0 : Int(age/item.beat)
            let keys = Array(item.keys.prefix(tap+1))
            let pressed = tap < item.keys.count && age-Double(tap)*item.beat < item.hold ? item.keys[tap] : 0
            if practice.pressed != pressed { practice.pressed = pressed }
            if practice.inputs != keys { practice.inputs = keys }
            let end = Double(item.keys.count-1)*item.beat + item.hold
            if !performed && age >= end + (item.keys.count==1 ? 0:0.18) {
                cat.perform(item.id,now:now)
                performed = true
            }
        }

        private func advance() {
            guard let window,window.isVisible,window.occlusionState.contains(.visible) else { return }
            let now = clock
            if let demo = practice.demo {
                demonstrate(demo,now)
            } else if held != 0 && !window.isKeyWindow {
                held = 0
                cat = Motion()
                practice.pressed = 0
                practice.readyToRelease = false
            } else if held == 0 && practice.pressed != 0 && now-heldSince >= 0.055 {
                practice.pressed = 0
            } else if held == 1 && now-heldSince >= 0.75 && !practice.readyToRelease {
                practice.readyToRelease = true
            } else if held == 0 && now-lastInput > 0.66 && practice.action == .none && !practice.inputs.isEmpty {
                practice.inputs = []
            }
            sample(now)
        }

        private func sample(_ now:Double) {
            let center = CGPoint(x:400,y:400)
            moment = cat.update(now:now,mouse:CGPoint(x:216,y:424),
                screen:CGRect(x:0,y:0,width:800,height:800),size:256,
                buttons:held,napAfter:0,companionTarget:center,interest:.plain).moment
            if practice.action != moment.trick {
                practice.action = moment.trick
                if moment.trick != .none {
                    if practice.demo == nil { practice.learned.insert(moment.trick) }
                } else if performed {
                    practice.demo = nil
                    practice.inputs = []
                    performed = false
                }
            }
            needsDisplay = true
        }

        override func draw(_ dirtyRect:NSRect) {
            guard let g = NSGraphicsContext.current?.cgContext else { return }
            let rect = CGRect(x:bounds.midX-151,y:20,width:302,height:302)
            LiveCat.shared.draw(moment,in:g,rect:rect)
            if moment.trick != .none {
                let progress = CGFloat(moment.trickPhase)
                let fade = min(1, min(progress,1-progress)*8)
                g.setStrokeColor(NSColor.systemOrange.withAlphaComponent(0.72*fade).cgColor)
                g.setLineWidth(2.8)
                g.setLineCap(.round)
                g.addArc(center:CGPoint(x:bounds.midX,y:375),radius:36,
                         startAngle:-.pi/2,endAngle:-.pi/2+progress*2 * .pi,clockwise:false)
                g.strokePath()
            }
        }
    }

    func makeNSView(context: Context) -> Pad { Pad(practice) }
    func updateNSView(_ view:Pad,context:Context) {}
}

private struct ButtonDiagram: View {
    let mask:Int

    var body: some View {
        HStack(spacing:15) {
            key(1,String(localized: "Left button"))
            Canvas { context, size in
                let rect = CGRect(origin:.zero,size:size).insetBy(dx:1,dy:1)
                let outline = Path(CGPath(roundedRect:rect,cornerWidth:18,cornerHeight:18,transform:nil))
                context.fill(outline,with:.color(Color(white:0.97)))
                context.clip(to:outline)
                for side in [1,2] {
                    let fill = mask & side != 0 ? yellow:Color(white:0.91)
                    let key = CGRect(x:side == 1 ? 0:20,y:0,width:19,height:25)
                    context.fill(Path(key),with:.color(fill))
                }
                let wheel = Path(roundedRect:CGRect(x:17.5,y:9,width:4,height:10),cornerRadius:2)
                context.fill(wheel,with:.color(graphite2.opacity(0.87)))
                context.stroke(outline,with:.color(graphite2.opacity(0.52)),lineWidth:2.3)
            }
            .frame(width:39,height:54)
            key(2,String(localized: "Right button"))
        }
    }

    private func key(_ side:Int,_ title:String) -> some View {
        Text(title).font(.system(size:12,weight:.semibold))
            .foregroundStyle(mask & side != 0 ? graphite:graphite2)
            .frame(width:92,height:26)
            .background(mask & side != 0 ? yellow.opacity(0.52):.clear,in:Capsule())
    }
}

struct TrickGallery: View {
    @State private var practice = Practice()
    @State private var hovered = Trick.none

    private var panel: some View {
        RoundedRectangle(cornerRadius:23,style:.continuous).fill(.white.opacity(0.86))
    }

    var body: some View {
        HStack(spacing:16) {
            arena
            VStack(spacing:0) {
                HStack {
                    Text(String(localized: "Trick demos")).font(.system(size:17,weight:.bold))
                    Spacer()
                    Text(String(localized: "Click to play")).font(.system(size:12,weight:.medium)).foregroundStyle(graphite2)
                }.padding(.horizontal,9).frame(height:37).offset(y:-5)
                ForEach(Lesson.all) { lesson in
                    row(lesson)
                }
            }
            .padding(.horizontal,12)
            .frame(width:334,height:470)
            .background(panel)
        }
        .foregroundStyle(graphite)
        .frame(width:720,height:528)
    }

    private var arena: some View {
        ZStack(alignment:.top) {
            PracticeSurface(practice:practice)
            Group {
                HStack {
                    Text(String(localized: "Practice")).font(.system(size:17,weight:.bold))
                    Spacer()
                    Label(String(format: NSLocalizedString("%ld / %ld learned", comment: ""), practice.learned.count, Lesson.all.count),systemImage:"pawprint.fill")
                        .font(.system(size:12,weight:.semibold)).monospacedDigit()
                        .foregroundStyle(graphite2).accessibilityLabel(String(format: NSLocalizedString("Tricks learned, %ld", comment: ""), practice.learned.count))
                }.padding(.horizontal,19).padding(.top,23)
                Text(practice.label).font(.system(size:15,weight:.semibold))
                    .frame(height:25).padding(.top,292)
                ButtonDiagram(mask:practice.pressed).padding(.top,348)
                if practice.inputs.isEmpty {
                    Text(practice.hint).font(.system(size:12,weight:.medium)).foregroundStyle(graphite2)
                        .frame(height:24).padding(.top,423)
                } else {
                    HStack(spacing:5) {
                        ForEach(Array(practice.inputs.enumerated()),id:\.offset) { index, key in
                            Text(key == 3 ? String(localized: "L+R"):key == 1 ? String(localized: "L"):String(localized: "R"))
                                .font(.system(size:12,weight:.semibold))
                                .frame(minWidth:25).padding(.horizontal,2).frame(height:24)
                                .background(index == practice.inputs.count-1 && practice.pressed != 0 ?
                                            yellow:Color.black.opacity(0.055),in:Capsule())
                        }
                    }.padding(.top,423)
                }
            }.allowsHitTesting(false)
        }
        .frame(width:314,height:470)
        .background(panel)
    }

    private func row(_ item:Lesson) -> some View {
        let playing = (practice.demo?.id ?? practice.action) == item.id
        let learned = practice.learned.contains(item.id)
        let hot = hovered == item.id
        return Button { practice.play(item) } label: {
            HStack(spacing:11) {
                Image(systemName:item.symbol)
                    .font(.system(size:15,weight:.medium))
                    .frame(width:34,height:34)
                    .background(playing ? yellow.opacity(0.37):.black.opacity(0.045),in:Circle())
                VStack(alignment:.leading,spacing:4) {
                    Text(item.id.title).font(.system(size:14,weight:.semibold))
                    Text(item.instruction).font(.system(size:12)).foregroundStyle(graphite2).lineLimit(1)
                }
                Spacer(minLength:0)
                Image(systemName:playing ? "arrow.clockwise":learned && !hot ? "checkmark.circle.fill":"play.fill")
                    .font(.system(size:learned || playing ? 14:10,weight:.semibold))
                    .foregroundStyle(learned && !playing && !hot ? Color.green:graphite2)
                    .frame(width:20,height:24)
            }
            .padding(.horizontal,10)
            .frame(width:310,height:56)
            .background(playing ? yellow.opacity(0.16):hot ? .black.opacity(0.04):.clear,
                        in:RoundedRectangle(cornerRadius:15,style:.continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { hovered = item.id }
            else if hovered == item.id { hovered = .none }
        }
        .accessibilityLabel(String(format: NSLocalizedString("Preview %@", comment: ""), item.id.title))
        .accessibilityHint(item.instruction)
        .help(item.instruction)
    }
}
