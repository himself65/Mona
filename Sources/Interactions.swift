import SwiftUI
import ApplicationServices

/// The preview gets its own controller. Simulating a window control here
/// neither reads another app nor sends an action to the desktop cat.
private enum ChaseExample: CaseIterable {
    case search, leap

    var title: String { self == .search ? String(localized: "Search") : String(localized: "Leap") }

    var caption:String {
        self == .search ? String(localized: "Slip behind Teemo to start a search.") : String(localized: "Click far away and Teemo leaps toward you.")
    }
}

private struct ReactionPreview: NSViewRepresentable {
    let chase: ChaseExample?
    let example: Interest
    let replay: Int

    final class Display: NSView {
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        private var cat = Motion()
        private var space = CompanionSpace()
        private var mouse: CGPoint?
        private var pulse = -1.0
        private var scene: ChaseExample?
        private var timer: Timer?
        private var moment = Moment(pose:.idle,time:0,facingLeft:true)
        private var started = 0.0
        private var current = Interest.plain
        private var sequence = -1

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            timer?.invalidate()
            timer = nil
            guard window != nil else { return }
            let tick = Timer(timeInterval:1/45,repeats:true) { [weak self] _ in
                MainActor.assumeIsolated { self?.advance() }
            }
            RunLoop.main.add(tick,forMode:.common)
            timer = tick
        }

        func show(_ input: Interest, replay: Int, chase:ChaseExample?) {
            guard input != current || sequence != replay || chase != scene else { return }
            if chase != nil || scene != nil {
                cat = Motion(); space = CompanionSpace()
                mouse = nil
                scene = chase
                sequence = replay
                current = input
                started = ProcessInfo.processInfo.systemUptime
                advance()
                return
            }
            let first = sequence == -1
            let repeatSame = current == input
            current = input
            sequence = replay
            let now = ProcessInfo.processInfo.systemUptime
            started = repeatSame ? now+0.22 : now
            if first { _ = frame(at:now-0.18,input:input) }
            advance()
        }

        private func frame(at time: Double,input: Interest) -> Moment {
            let anchor = CGPoint(x:300,y:300)
            let pointer = CGPoint(x:260,y:input == .dock ? 245 : 354)
            return cat.update(now:time,mouse:pointer,
                              screen:CGRect(x:0,y:0,width:600,height:600),size:256,
                              buttons:0,napAfter:0,companionTarget:anchor,interest:input).moment
        }

        private func advance() {
            guard let window,window.isVisible,window.occlusionState.contains(.visible) else { return }
            let now = ProcessInfo.processInfo.systemUptime
            if let scene {
                play(scene,at:now)
                needsDisplay = true
                return
            }
            let age = now-started
            // Briefly return to neutral between examples so Motion can perform
            // the same response again even if the selected button stays put.
            let duration = current.duration+0.20
            let cycle = age.truncatingRemainder(dividingBy:duration+0.75)
            moment = frame(at:now,input:age>=0 && cycle<duration ? current : .plain)
            needsDisplay = true
        }

        private let side: CGFloat = 91
        private func play(_ scene:ChaseExample,at now:Double) {
            let jump = scene == .leap
            if now-started > (jump ? 2.25:4.0) {
                started = now
                cat = Motion()
                space = CompanionSpace()
            }
            let before = jump ? CGPoint(x:154,y:141) : CGPoint(x:43,y:125)
            let after = jump ? CGPoint(x:40,y:90) : CGPoint(x:215,y:157)
            let t = now-started-0.65
            let k = min(1,max(0,t/0.075))
            let p = CGPoint(x:before.x+(after.x-before.x)*k,y:before.y+(after.y-before.y)*k)
            mouse = CGPoint(x:p.x,y:bounds.height-p.y)
            pulse = jump ? (t-0.08)/0.36 : -1
            let target = space.destination(mouse:p,screen:bounds,size:side)
            let old = cat.snapshot
            moment = cat.update(now:now,mouse:p,screen:bounds,size:side,
                                buttons:jump && (0..<0.15).contains(pulse) ? 1:0,
                                napAfter:0,companionTarget:target).moment
            if moment.hunt == .pouncing && old.hunt != .pouncing {
                space.approach(from:old.position,toward:p)
            }
        }

        override func draw(_ dirtyRect: NSRect) {
            guard let g = NSGraphicsContext.current?.cgContext else { return }
            if let mouse {
                let body = cat.snapshot.position
                let box = CGRect(x:body.x-side/2,y:bounds.height-body.y-side/2,width:side,height:side)
                LiveCat.shared.draw(moment,in:g,rect:box)
                if (0...1).contains(pulse) {
                    let radius = 8+18*pulse
                    g.setLineWidth(3)
                    g.setStrokeColor(NSColor.systemOrange.withAlphaComponent(1-pulse).cgColor)
                    g.strokeEllipse(in:CGRect(x:mouse.x-radius,y:mouse.y-radius,width:2*radius,height:2*radius))
                }
                let arrow = NSCursor.arrow
                arrow.image.draw(in:CGRect(origin:CGPoint(x:mouse.x-arrow.hotSpot.x,y:mouse.y-arrow.hotSpot.y),
                                           size:arrow.image.size),from:.zero,operation:.sourceOver,
                                 fraction:1,respectFlipped:true,hints:nil)
            } else {
                LiveCat.shared.draw(moment,in:g,rect:bounds.insetBy(dx:16,dy:0))
            }
        }
    }

    func makeNSView(context: Context) -> Display { Display(frame:.zero) }
    func updateNSView(_ view: Display, context: Context) { view.show(example,replay:replay,chase:chase) }
}

private struct Example: Identifiable {
    let id: Interest
    let name, symbol, caption: String
    var color: Color?
    init(_ id: Interest, _ name: String, _ symbol: String, _ caption: String, _ color: Color? = nil) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.caption = caption
        self.color = color
    }

    static let items = [
        Example(.text,String(localized: "Text"),"text.cursor",String(localized: "Teemo sits and watches the text.")),
        Example(.link,String(localized: "Link"),"link",String(localized: "Teemo leans in for a sniff.")),
        Example(.help,String(localized: "Help"),"questionmark.circle",String(localized: "Teemo gives a puzzled head tilt.")),
        Example(.close,String(localized: "Close"),"xmark",String(localized: "Teemo backs away from the red button."),Color(red:1,green:0.36,blue:0.34)),
        Example(.minimize,String(localized: "Minimize"),"minus",String(localized: "Teemo lies down as the window shrinks."),Color(red:1,green:0.73,blue:0.13)),
        Example(.zoom,String(localized: "Zoom"),"plus",String(localized: "Teemo reaches for the green button."),Color(red:0.17,green:0.77,blue:0.25)),
        Example(.menu,String(localized: "Menu"),"menubar.rectangle",String(localized: "Teemo looks up at the menu.")),
        Example(.dock,"Dock","dock.rectangle",String(localized: "Teemo taps the icon with a paw.")),
        Example(.app,String(localized: "Apps"),"macwindow.on.rectangle",String(localized: "Teemo looks around when you switch apps."))
    ]
}

struct Interactions: View {
    @Bindable var pet: Companion
    @State private var selected = Interest.help
    @State private var chase: ChaseExample?
    @State private var replay = 0
    @State private var trusted = false
    @State private var learned = false
    @State private var failed = false
    @State private var countdown = 0
    @State private var learning: Task<Void,Never>?

    private var panel: some View {
        RoundedRectangle(cornerRadius:23,style:.continuous).fill(.white.opacity(0.86))
    }

    var body: some View {
        HStack(spacing:16) {
            preview
            VStack(spacing:14) {
                cursorOptions
                controlOptions
            }.frame(width:334)
        }
        .frame(width:720,height:528)
        .onAppear {
            learned = pet.cursors.hasLearnedHelp
            trusted = AXIsProcessTrusted()
        }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in
            trusted = AXIsProcessTrusted()
        }
        .onChange(of:pet.cursorReactions) { _, active in if !active { cancelLearning() } }
        .onDisappear { cancelLearning() }
    }

    private var preview: some View {
        VStack(spacing:0) {
            HStack {
                Text(String(localized: "Preview")).font(.system(size:17,weight:.bold))
                Spacer()
                Button { replay += 1 } label: {
                    Image(systemName:"arrow.clockwise")
                        .font(.system(size:12,weight:.semibold))
                        .frame(width:27,height:27)
                        .background(.black.opacity(0.05),in:Circle())
                }.buttonStyle(.plain).accessibilityLabel(String(localized: "Replay")).help(String(localized: "Replay"))
            }
            ReactionPreview(chase:chase,example:selected,replay:replay)
                .frame(width:252,height:220).allowsHitTesting(false)
            Text(chase?.caption ?? Example.items.first(where:{ $0.id == selected })?.caption ?? "")
                .font(.system(size:13,weight:.medium))
                .frame(height:20).padding(.bottom,11)
            HStack(spacing:6) {
                ForEach(ChaseExample.allCases,id:\.self) { item in
                    Button {
                        chase = item
                        replay += 1
                    } label: {
                        Label(item.title,systemImage:item == .search ? "eye" : "scope")
                            .frame(maxWidth:.infinity).frame(height:32)
                            .background(chase == item ? yellow : .black.opacity(0.047),in:Capsule())
                            .contentShape(Capsule())
                    }
                    .font(.system(size:12,weight:.medium))
                    .buttonStyle(.plain).onHover { if $0 { chase=item } }
                    .accessibilityAddTraits(chase == item ? .isSelected : [])
                }
            }.padding(.bottom,7)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:6),count:3),spacing:7) {
                ForEach(Example.items) { item in
                    let active = chase == nil && selected == item.id
                    Button {
                        if active { replay += 1 }
                        chase = nil; selected = item.id
                    } label: {
                        HStack(spacing:5) {
                            if let color = item.color {
                                Image(systemName:item.symbol)
                                    .font(.system(size:7,weight:.heavy))
                                    .frame(width:12,height:12).background(color,in:Circle())
                            } else {
                                Image(systemName:item.symbol).font(.system(size:12,weight:.medium))
                            }
                            Text(item.name).font(.system(size:12,weight:active ? .semibold : .medium))
                        }
                        .foregroundStyle(active ? graphite : graphite2)
                        .frame(maxWidth:.infinity).frame(height:32)
                        .background(active ? yellow : .black.opacity(0.047),in:Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .onHover { if $0 { chase = nil; selected = item.id } }
                    .accessibilityAddTraits(active ? .isSelected : [])
                    .help(item.caption)
                }
            }
        }
        .padding(.horizontal,18).frame(width:314,height:470)
        .background(panel)
    }

    private var cursorOptions: some View {
        VStack(alignment:.leading,spacing:0) {
            option(String(localized: "Pointer and app changes"),isOn:$pet.cursorReactions)
            detail(String(localized: "Teemo watches text, sniffs links, and looks around when you switch apps."))
                .padding(.top,7)
            Divider().padding(.vertical,16)
            HStack {
                Text(String(localized: "Help pointer")).font(.system(size:14,weight:.semibold))
                Spacer()
                if countdown>0 {
                    Text(String(format: NSLocalizedString("%ld s left", comment: ""), countdown)).monospacedDigit().foregroundStyle(graphite2)
                } else if learned {
                    Label(String(localized: "Learned"),systemImage:"checkmark.circle.fill")
                        .foregroundStyle(graphite2)
                }
            }.font(.system(size:12)).frame(height:19)
            detail(helpMessage).padding(.top,5).frame(height:43,alignment:.top)
            HStack(spacing:12) {
                if countdown>0 {
                    pill(String(localized: "Cancel"),icon:"xmark",accent:false) { cancelLearning() }
                } else {
                    pill(learned ? String(localized: "Learn Again") : String(localized: "Start Learning"),icon:"timer",accent:true) { startLearning() }
                        .disabled(!pet.cursorReactions)
                    if learned {
                        Button(String(localized: "Forget")) {
                            pet.cursors.forgetHelp()
                            learned = false
                            failed = false
                        }.buttonStyle(.plain).foregroundStyle(graphite2)
                    }
                }
            }.font(.system(size:12,weight:.medium))
        }
        .padding(.horizontal,22).frame(width:334,height:253,alignment:.leading)
        .background(panel)
    }

    private var helpMessage: String {
        if !pet.cursorReactions { return String(localized: "Turn on pointer reactions to teach Teemo the help pointer.") }
        if countdown>0 { return String(localized: "Keep the question mark visible until the timer ends.") }
        if failed { return String(localized: "No new pointer detected. Try again when you see the question mark.") }
        if learned { return String(localized: "Teemo recognizes this pointer by its signature. No image is saved.") }
        return String(localized: "Click Start Learning. Within 5 seconds, find a question mark pointer and hold it still.")
    }

    private func startLearning() {
        cancelLearning()
        failed = false
        countdown = 5
        learning = Task { @MainActor in
            for next in (0...4).reversed() {
                do { try await Task.sleep(for:.seconds(1)) } catch { return }
                guard !Task.isCancelled else { return }
                countdown = next
            }
            failed = !pet.cursors.learnHelp()
            learned = pet.cursors.hasLearnedHelp
            learning = nil
        }
    }

    private func cancelLearning() {
        learning?.cancel()
        learning = nil
        countdown = 0
    }

    private var controlOptions: some View {
        VStack(alignment:.leading,spacing:0) {
            option(String(localized: "Windows, menus, and Dock"),isOn:Binding(get:{ pet.controlReactions }, set:{ active in
                pet.controlReactions = active
                trusted = AXIsProcessTrusted()
                if active && !trusted {
                    let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                    trusted = AXIsProcessTrustedWithOptions([prompt:true] as CFDictionary)
                }
            }))
            detail(String(localized: "Teemo reacts to window buttons, menus, and Dock icons. Teemo reads control types and positions only and never clicks for you."))
                .padding(.top,8)
            Divider().padding(.vertical,15)
            HStack {
                Label(trusted ? String(localized: "Accessibility enabled") : String(localized: "Accessibility required"),
                      systemImage:trusted ? "checkmark.shield" : "lock")
                    .font(.system(size:12,weight:.medium))
                    .foregroundStyle(graphite2)
                Spacer(minLength:4)
                if !trusted {
                    pill(String(localized: "Open Settings"),icon:"arrow.up.right",accent:false) {
                        if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            }.frame(height:30)
        }
        .padding(.horizontal,22).frame(width:334,height:203,alignment:.leading)
        .background(panel)
    }

    private func detail(_ text: String) -> some View {
        Text(text).font(.system(size:12)).lineSpacing(3)
            .foregroundStyle(graphite2).fixedSize(horizontal:false,vertical:true)
    }
    private func option(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title).font(.system(size:15,weight:.semibold))
            Spacer()
            Toggle(title,isOn:isOn).toggleStyle(.switch).controlSize(.small).labelsHidden()
        }.frame(height:24)
    }
    private func pill(_ title: String,icon: String,accent: Bool, action: @escaping () -> Void) -> some View {
        Button(action:action) {
            Label(title,systemImage:icon).font(.system(size:12,weight:.semibold))
                .padding(.horizontal,13).frame(height:30)
                .background(accent ? yellow : .black.opacity(0.06),in:Capsule())
        }.buttonStyle(.plain)
    }
}
