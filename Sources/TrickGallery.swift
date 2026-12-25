import SwiftUI

/// A trackpad sends a left or a right click, never both at once. Hug is a
/// pinch there. Every other trick uses the same clicks as a mouse.
enum TrickInput: String, CaseIterable {
    case trackpad, mouse
    var title: String {
        self == .trackpad ? String(localized: "Trackpad") : String(localized: "Mouse")
    }
}

private struct Lesson: Identifiable {
    let id: Trick
    let symbol: String
    let mouse, trackpad: String
    let keys: [Int]

    init(_ id: Trick,_ symbol: String,_ mouse: String,_ trackpad: String,_ keys: [Int]) {
        self.id = id
        self.symbol = symbol
        self.mouse = mouse
        self.trackpad = trackpad
        self.keys = keys
    }

    static let all = [
        Lesson(.knead,"pawprint.fill",String(localized: "Left-click three times"),
               String(localized: "Click three times"),[1,1,1]),
        Lesson(.peek,"eye",String(localized: "Right-click three times"),
               String(localized: "Two-finger click three times"),[2,2,2]),
        Lesson(.catchAir,"wind",String(localized: "Left, left, right or right, right, left"),
               String(localized: "Click with 1, 1, 2 fingers or 2, 2, 1"),[1,1,2]),
        Lesson(.dance,"figure.dance",String(localized: "Left, right, left, right"),
               String(localized: "Click with 1, 2, 1, 2 fingers"),[1,2,1,2]),
        Lesson(.hug,"heart.fill",String(localized: "Hold both buttons briefly"),
               String(localized: "Pinch two fingers together"),[3]),
        Lesson(.bounce,"arrow.up.to.line",String(localized: "Hold left for 0.75 s, then release"),
               String(localized: "Press for 0.75 s, then release"),[1]),
        Lesson(.flop,"arrow.uturn.backward.circle",String(localized: "Left-click six times quickly"),
               String(localized: "Click six times quickly"),[1,1,1,1,1,1])
    ]

    var beat: Double { id == .flop ? 0.10 : 0.16 }
    func instruction(_ input: TrickInput) -> String { input == .trackpad ? trackpad : mouse }
    func hold(_ input: TrickInput) -> Double {
        // A pinch takes longer to read than a click.
        id == .bounce ? 0.75 : id == .hug ? (input == .trackpad ? 0.45 : 0.16) : 0.07
    }
}

@MainActor @Observable private final class Practice {
    var input = TrickInput.trackpad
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
        if readyToRelease { return input == .trackpad ? String(localized: "Lift your finger") : String(localized: "Release the left button") }
        if !inputs.isEmpty { return String(localized: "Teemo is watching") }
        if learned.count == Lesson.all.count { return String(localized: "You learned all seven tricks!") }
        return String(localized: "Click here to practice")
    }

    var hint: String {
        if let next = Lesson.all.first(where: { !learned.contains($0.id) }) {
            return String(format: NSLocalizedString("Try this · %@", comment: ""), next.instruction(input))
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
        private var linger = 0.055
        private var pinch = 0.0
        private var pinched = false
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
            setAccessibilityHelp(String(localized: "Click the left or right mouse button here, or hold both together. On a trackpad, click with one or two fingers, or pinch."))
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

        // One hug per pinch. Spreading the fingers does nothing.
        override func magnify(with event:NSEvent) {
            if event.phase.contains(.began) { pinch = 0; pinched = false }
            pinch += event.magnification
            guard !pinched, pinch < -0.12 else { return }
            pinched = true
            if practice.demo != nil { stopDemo() }
            guard held == 0, practice.action == .none else { return }
            let now = clock
            practice.inputs = [3]
            practice.pressed = 3
            practice.readyToRelease = false
            heldSince = now
            lastInput = now
            linger = 0.45
            cat.perform(.hug,now:now)
            sample(now)
        }

        private func stopDemo() {
            practice.demo = nil
            performed = false
            cat = Motion()
            practice.inputs = []
            practice.action = .none
            held = 0
        }

        private func input(_ key:Int,down:Bool) {
            let now = clock
            if practice.demo != nil {
                guard down else { return }
                stopDemo()
            }
            linger = 0.055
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
            if held != 0 || now-heldSince >= linger { practice.pressed = held }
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
            let hold = item.hold(practice.input)
            let tap = item.keys.count == 1 ? 0 : Int(age/item.beat)
            let keys = Array(item.keys.prefix(tap+1))
            let pressed = tap < item.keys.count && age-Double(tap)*item.beat < hold ? item.keys[tap] : 0
            if practice.pressed != pressed { practice.pressed = pressed }
            if practice.inputs != keys { practice.inputs = keys }
            let end = Double(item.keys.count-1)*item.beat + hold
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
            } else if held == 0 && practice.pressed != 0 && now-heldSince >= linger {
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
                g.addArc(center:CGPoint(x:bounds.midX,y:375),radius:practice.input == .trackpad ? 43:36,
                         startAngle:-.pi/2,endAngle:-.pi/2+progress*2 * .pi,clockwise:false)
                g.strokePath()
            }
        }
    }

    func makeNSView(context: Context) -> Pad { Pad(practice) }
    func updateNSView(_ view:Pad,context:Context) {}
}

/// Touches light up where the fingers go. A pinch draws them together.
private struct TrackpadDiagram: View {
    let mask:Int

    var body: some View {
        HStack(spacing:14) {
            DiagramKey(title:String(localized: "One finger"),active:mask == 1)
            Canvas { context, size in
                let rect = CGRect(origin:.zero,size:size).insetBy(dx:1.5,dy:1.5)
                let outline = Path(roundedRect:rect,cornerRadius:9)
                context.fill(outline,with:.color(Color(white:0.97)))
                context.stroke(outline,with:.color(graphite2.opacity(0.52)),lineWidth:2.3)
                let middle = CGPoint(x:size.width/2,y:size.height/2)
                func finger(_ x:CGFloat,_ y:CGFloat) {
                    let dot = Path(ellipseIn:CGRect(x:middle.x+x-6.5,y:middle.y+y-6.5,width:13,height:13))
                    context.fill(dot,with:.color(mask == 0 ? Color(white:0.88):yellow))
                    if mask != 0 { context.stroke(dot,with:.color(graphite.opacity(0.55)),lineWidth:1.4) }
                }
                switch mask {
                case 2: finger(-10,0); finger(10,0)
                case 3:
                    for side:CGFloat in [-1,1] {
                        // Each arrow points from the edge towards its finger.
                        var arrow = Path()
                        arrow.move(to:CGPoint(x:middle.x+side*27,y:middle.y-side*15))
                        arrow.addLine(to:CGPoint(x:middle.x+side*18,y:middle.y-side*10))
                        arrow.move(to:CGPoint(x:middle.x+side*19,y:middle.y-side*15.5))
                        arrow.addLine(to:CGPoint(x:middle.x+side*18,y:middle.y-side*10))
                        arrow.addLine(to:CGPoint(x:middle.x+side*23.5,y:middle.y-side*7.5))
                        context.stroke(arrow,with:.color(graphite2),style:StrokeStyle(lineWidth:2,lineCap:.round,lineJoin:.round))
                        finger(side*8,-side*4.5)
                    }
                default: finger(0,0)
                }
            }
            .frame(width:64,height:46)
            DiagramKey(title:String(localized: "Two fingers"),active:mask > 1)
        }.frame(height:54)
    }
}

private struct DiagramKey: View {
    let title:String
    let active:Bool
    var body: some View {
        Text(title).font(.system(size:12,weight:.semibold))
            .foregroundStyle(active ? graphite:graphite2)
            .frame(width:92,height:26)
            .background(active ? yellow.opacity(0.52):.clear,in:Capsule())
    }
}

private struct ButtonDiagram: View {
    let mask:Int

    var body: some View {
        HStack(spacing:15) {
            DiagramKey(title:String(localized: "Left button"),active:mask & 1 != 0)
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
            DiagramKey(title:String(localized: "Right button"),active:mask & 2 != 0)
        }
    }
}

struct TrickGallery: View {
    @State private var practice = Practice()
    @State private var hovered = Trick.none
    @AppStorage("trickInput") private var input = TrickInput.trackpad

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
                    Picker(String(localized: "Input device"),selection:$input) {
                        ForEach(TrickInput.allCases,id:\.self) { Text($0.title).tag($0) }
                    }.labelsHidden().pickerStyle(.segmented).frame(width:160)
                }.padding(.horizontal,9).frame(height:37).offset(y:-5)
                ForEach(Lesson.all) { lesson in
                    row(lesson)
                }
                Text(input == .trackpad ? String(localized: "With Tap to Click on, you can tap. Press down for Bounce.") : " ")
                    .font(.system(size:11)).foregroundStyle(graphite2).lineLimit(1).frame(height:22)
            }
            .padding(.horizontal,12)
            .frame(width:334,height:470)
            .background(panel)
        }
        .foregroundStyle(graphite)
        .frame(width:720,height:528)
        .onChange(of:input,initial:true) { practice.input = input }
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
                Group {
                    if input == .trackpad { TrackpadDiagram(mask:practice.pressed) }
                    else { ButtonDiagram(mask:practice.pressed) }
                }.padding(.top,348)
                if practice.inputs.isEmpty {
                    Text(practice.hint).font(.system(size:12,weight:.medium)).foregroundStyle(graphite2)
                        .frame(height:24).padding(.top,423)
                } else {
                    HStack(spacing:5) {
                        ForEach(Array(practice.inputs.enumerated()),id:\.offset) { index, key in
                            Text(keyLabel(key))
                                .font(.system(size:12,weight:.semibold))
                                .frame(minWidth:25).padding(.horizontal,key == 3 ? 7:2).frame(height:24)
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

    private func keyLabel(_ key:Int) -> String {
        if input == .trackpad { return key == 3 ? String(localized: "Pinch"):String(key) }
        return key == 3 ? String(localized: "L+R"):key == 1 ? String(localized: "L"):String(localized: "R")
    }

    private func row(_ item:Lesson) -> some View {
        let instruction = item.instruction(input)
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
                    Text(instruction).font(.system(size:12)).foregroundStyle(graphite2).lineLimit(1)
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
        .accessibilityHint(instruction)
        .help(instruction)
    }
}
