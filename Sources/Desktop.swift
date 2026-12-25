import SwiftUI
import AVFAudio

extension NSEvent {
    /// Trackpad deltas are in points. Convert a wheel detent to roughly
    /// one line. AppKit has already applied the user's scrolling preference.
    var contentTravel: CGPoint? {
        guard type == .scrollWheel, momentumPhase.isEmpty, phase != .cancelled else { return nil }
        let unit: CGFloat = hasPreciseScrollingDeltas ? 1 : 12
        let motion = CGPoint(x:scrollingDeltaX*unit,y:-scrollingDeltaY*unit)
        return max(abs(motion.x),abs(motion.y)) > 0.01 ? motion : nil
    }
}

@MainActor
final class Sprite: NSView {
    let pet: Companion
    var cursor = CGPoint(x:-100,y:-100)
    var artwork: CGRect?
    var landmarks: TouchLandmarks?
    var moment = Moment(pose:.idle,time:0,facingLeft:false)
    init(pet: Companion) {
        self.pet = pet
        super.init(frame:.zero)
    }
    required init?(coder:NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func draw(_ rect: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.clear(bounds)
        g.saveGState()
        defer { g.restoreGState() }
        g.clip(to:bounds)
        let rect = artwork ?? bounds
        LiveCat.shared.draw(moment,in:g,rect:rect,capture:{ self.landmarks = TouchLandmarks(joints:$0) })
        g.translateBy(x:rect.minX,y:rect.minY)
        CompanionSpace.protect(g,cursor:cursor,side:rect.width,petting:moment.touchPresence)
    }
}

@MainActor
final class Desktop {
    let pet: Companion
    let window: NSPanel
    let sprite: Sprite
    var screens: [NSScreen] = [] {
        didSet { local = LocalCrossing() }
    }
    private var local = LocalCrossing()
    private var crossingEdge = false
    private var restAfterLanding = false
    var motion = Motion()
    private var space = CompanionSpace()
    private var context = PointerContext()
    private let elements = ElementSense()
    private var activationToken: NSObjectProtocol?
    private var checkingControls = false
    private var onOtherMac = false
    private var bedScreen: NSScreen?
    private(set) lazy var bed = BedOverlay { [weak self] in self?.sendHome(false) }
    private var resting: Bool { pet.den != .away }
    var observation: VolumeObserver?
    private var monitors: [Any] = []
    private var timer: Timer?
    private var rate = 0.0
    private var lastChange = 0.0
    private var lastMouse = CGPoint.zero
    weak var studio: NSWindow?
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    init(_ pet: Companion) {
        self.pet = pet
        sprite = Sprite(pet:pet)
        window = NSPanel(contentRect:NSRect(x:0,y:0,width:pet.size,height:pet.size),
                         styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        window.isReleasedWhenClosed = false
        window.isFloatingPanel = true
        window.hidesOnDeactivate = false
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = .statusBar
        window.isExcludedFromWindowsMenu = true
        window.animationBehavior = .none
        window.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.stationary,.ignoresCycle]
        window.contentView = sprite
        window.setAccessibilityElement(false)
        screens = NSScreen.screens
        observation = VolumeObserver { [weak pet] level, muted in
            guard let pet, pet.enabled, pet.relay.here, pet.den == .away else { return }
            pet.demo(.meow,audible:level > 0.001 && !muted)
        }
        pet.onCue = { [weak self] pose, duration in
            guard let self, self.pet.enabled, self.pet.relay.here, !self.crossingEdge, !self.resting else { return }
            self.motion.trigger(pose,now:self.now,duration:duration,pointer:NSEvent.mouseLocation)
            self.lastChange = self.now
            self.schedule(60)
        }
        pet.onVisibility = { [weak self] in self?.refresh() }
        pet.onRest = { [weak self] in self?.sendHome($0) }
    }
    private func sendHome(_ rest:Bool) {
        if crossingEdge { restAfterLanding = rest; return }
        if rest { motion.rest() } else { motion.recall() }
        lastChange = now
        if pet.enabled { tick() }
    }
    func refresh() {
        stop()
        guard pet.enabled else { return }
        pet.relay.activate(true)
        observation?.start()
        activationToken = NSWorkspace.shared.notificationCenter.addObserver(
            forName:NSWorkspace.didActivateApplicationNotification,object:nil,queue:.main
        ) { [weak self] notification in
            MainActor.assumeIsolated {
                guard let self, self.pet.enabled, self.pet.relay.here, !self.crossingEdge, !self.resting else { return }
                self.elements.reset()
                guard self.pet.cursorReactions,
                      let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
                self.context.activated(now:self.now)
                self.lastChange = self.now
                self.schedule(60)
            }
        }
        let mask: NSEvent.EventTypeMask = [.leftMouseDown,.rightMouseDown,.otherMouseDown,.scrollWheel]
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching:mask,handler:{ [weak self] event in
            self?.react(event)
        }) { monitors.append(monitor) }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching:mask,handler:{ [weak self] event in
            self?.react(event)
            return event
        }) { monitors.append(monitor) }
        lastChange = now
        tick()
    }
    func stop() {
        timer?.invalidate(); timer = nil; rate = 0
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors.removeAll()
        if let activationToken {
            NSWorkspace.shared.notificationCenter.removeObserver(activationToken)
            self.activationToken = nil
        }
        elements.reset()
        checkingControls = false
        context = PointerContext()
        local = LocalCrossing()
        crossingEdge = false
        restAfterLanding = false
        pet.relay.activate(false)
        observation?.stop()
        window.orderOut(nil)
        bed.hide()
    }
    func react(_ event:NSEvent) {
        let t = now
        if !pet.relay.here || crossingEdge || resting || (context.current.quiet && event.type != .scrollWheel) || (studio != nil && event.window === studio) { return }
        switch event.type {
        case .scrollWheel:
            guard let d = event.contentTravel, NSEvent.pressedMouseButtons == 0 else { return }
            motion.scroll(delta:d.y,horizontal:d.x,now:t)
        case .leftMouseDown:
            let point = event.window?.convertPoint(toScreen:event.locationInWindow) ?? event.locationInWindow
            motion.click(at:point,now:t)
        case .rightMouseDown: motion.trigger(.right,now:t,duration:0.42)
        case .otherMouseDown: motion.trigger(.both,now:t,duration:0.53)
        default: return
        }
        lastChange = t
        schedule(60)
    }
    private func schedule(_ fps:Double) {
        guard fps != rate else { return }
        timer?.invalidate()
        let clock = Timer(timeInterval:1/fps,repeats:true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        clock.tolerance = 0.08/fps
        RunLoop.main.add(clock,forMode:.common)
        rate = fps; timer = clock
    }
    func tick() {
        let mouse = NSEvent.mouseLocation
        guard pet.enabled else { stop(); return }
        // An active fall stays on its display even if the pointer moves to
        // another monitor. Reacquire the pointer only after recovery starts.
        let cat = motion.snapshot
        let location = cat.state == .dizzy ? cat.position : mouse
        let pinned = resting ? screens.first { $0 == bedScreen } : nil
        guard let screen = pinned ?? screens.first(where:{$0.frame.contains(location)}) ?? NSScreen.main else {
            window.orderOut(nil); schedule(5); return
        }
        let t = now
        if !resting && mouse != lastMouse { lastChange = t; lastMouse = mouse }
        let size = pet.size
        let bounds = screen.visibleFrame
        let transfer = pet.relay.step(now:t,mouse:mouse,screen:screen.frame,size:size,
                                      position:cat.position,resting:resting,carry:motion.carry,
                                      moment:motion.displayMoment,visible:bounds)
        if !transfer.visible {
            if !onOtherMac {
                onOtherMac = true
                local = LocalCrossing(); crossingEdge = false; restAfterLanding = false
                window.orderOut(nil); bed.hide()
                motion.adopt(motion.carry)
                space = CompanionSpace(); context = PointerContext(); elements.reset()
                pet.den = .away; bedScreen = nil
            }
            schedule(30)
            return
        }
        onOtherMac = false
        if let arrival = transfer.arrival {
            motion.adopt(arrival)
            bedScreen = nil; pet.den = .away
            space = CompanionSpace(); context = PointerContext(); elements.reset()
            lastChange = t
        }
        let flight: EdgeFrame?
        if transfer.door != nil || resting || cat.state == .dizzy {
            local = LocalCrossing()
            flight = transfer.frame
        } else {
            flight = local.step(now:t,mouse:mouse,screen:screen.frame,visible:bounds,size:size,
                                position:cat.position,moment:motion.displayMoment,carry:motion.carry)
        }
        if crossingEdge && flight == nil {
            lastChange = t
            space = CompanionSpace(); context = PointerContext(); elements.reset()
            // Stay on the side we landed on instead of running through the cursor.
            _ = space.destination(mouse:mouse,screen:bounds,size:size)
            space.approach(from:cat.position,toward:mouse)
            if restAfterLanding { motion.rest(); restAfterLanding = false }
        }
        crossingEdge = flight != nil
        let crossing = crossingEdge || transfer.door != nil
        // A manual summons can wake a cat in bed. Automatic requests never do.
        if crossing && pet.resting { motion.recall() }
        let sign:CGFloat = pet.bedOnLeft ? 1 : -1
        let edge = pet.bedOnLeft ? bounds.minX : bounds.maxX
        let pillow = CGPoint(x:round(edge+sign*(size/2+12)),y:round(bounds.minY+size/2+7))
        let box = CGRect(x:round(pillow.x-size/2),y:round(pillow.y-size/2),width:size,height:size)
        let inStudio = studio.map { $0.isVisible && $0.isKeyWindow && $0.frame.contains(mouse) } ?? false
        let buttons = resting || inStudio || crossing ? 0 : NSEvent.pressedMouseButtons
        if checkingControls && !pet.controlReactions { elements.reset(); space = CompanionSpace() }
        checkingControls = pet.controlReactions && !resting && !crossing
        let hint = checkingControls ? elements.sample(mouse:mouse,now:t,enabled:true) : ElementHint()
        let cursor = pet.cursorReactions && !resting ? pet.cursors.sample(now:t) : .unknown
        let previous = context.current
        let focus = context.sample(cursor,hint:hint,now:t,buttons:buttons)
        if previous != focus { lastChange = t }
        let target = resting || crossing ? nil : space.destination(mouse:mouse,screen:bounds,size:size,avoid:hint.frame)
        let result: (center:CGPoint,moment:Moment)
        if let flight {
            result = motion.cross(flight,now:t,mouse:mouse,screen:flight.visible,size:size)
        } else {
            result = motion.update(now:t,mouse:mouse,screen:bounds,size:size,
                                   buttons:buttons,napAfter:pet.nap,centerTarget:transfer.door,
                                   companionTarget:target,interest:crossing ? .plain:focus,
                                   bed:pillow,autoRest:pet.autoRest && !crossing,
                                   allowIdleWash:window.isVisible && !crossing,
                                   landmarks:sprite.landmarks,avoidControl:hint.frame,
                                   socialEnabled:window.isVisible && !crossing)
        }
        let m = result.moment
        let snapshot = motion.snapshot
        let charge = Int((snapshot.stamina*100).rounded())
        if charge != pet.energy { pet.energy = charge }
        if pet.den != snapshot.den {
            pet.den = snapshot.den
            lastChange = t
            if resting {
                bedScreen = screen
                elements.reset(); context = PointerContext()
            } else { bedScreen = nil; space = CompanionSpace() }
        }
        if resting {
            bed.display(at:box,now:t,phase:pet.den,cat:m,stamina:snapshot.stamina,opacity:transfer.alpha)
            if pet.den.occupied {
                if window.isVisible { window.orderOut(nil) }
                schedule(pet.den == .asleep ? 8:60)
                return
            }
        } else { bed.hide() }
        if m.hunt == .pouncing && cat.hunt != .pouncing {
            space.approach(from:cat.position,toward:motion.snapshot.lastSeen ?? mouse)
        }
        let viewport = flight.map { EdgeViewport(frame:$0,size:size) }
        let next = viewport?.panel ?? NSRect(x:round(result.center.x-size/2),y:round(result.center.y-size/2),
                                            width:size,height:size)
        // Keep settings and their controls unobstructed, even while previewing.
        if let studio, studio.isVisible, (studio.isKeyWindow || NSApp.isActive), studio.frame.intersects(next) {
            if window.isVisible { window.orderOut(nil) }
        } else {
            if window.frame != next { window.setFrame(next,display:false) }
            sprite.artwork = viewport?.artwork
            let offset = viewport?.artwork.origin ?? .zero
            // The old Mac retains a parked pointer at the seam while the
            // real pointer is already elsewhere. Don't punch a hole in Teemo.
            let departed = (flight?.moment.edgeLeap ?? 0) < 0 && transfer.door != nil
            sprite.cursor = departed ? CGPoint(x:-1000,y:-1000) :
                CGPoint(x:mouse.x-next.minX-offset.x,y:next.maxY-mouse.y-offset.y)
            let clearance = crossingEdge ? 1 : CompanionSpace.opacity(cursor:sprite.cursor,side:size,petting:m.touchPresence)
            let alpha = clearance * (resting ? 0.83 : 1) * transfer.alpha
            if window.alphaValue != alpha { window.alphaValue = alpha }
            sprite.moment = m
            sprite.needsDisplay = true
            if !window.isVisible { window.orderFrontRegardless() }
        }
        let calm = m.pose == .idle || m.pose == .sleep || m.pose == .sit
        // Finish settling at animation cadence before throttling a still cat.
        let settling = snapshot.social.intent != .follow || m.previous != nil || abs(snapshot.spin)>0.1 || m.scroll != .zero
        schedule(settling || crossing || transfer.alpha<1 || !calm || m.trick != .none || m.hunt != .tracking || m.interest != .plain || t-lastChange < 0.62 ? 60 : (m.pose == .sleep ? 8 : 15))
    }
}

@MainActor
final class TeemoApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var pet: Companion!
    var desktop: Desktop!
    var status: NSStatusItem!
    var studio: NSWindow!
    let menu = NSMenu()
    private let args = CommandLine.arguments
    private var testDirectory: String? {
        guard let i = args.firstIndex(of:"--check"), i+1 < args.count else { return nil }
        return args[i+1]
    }
    func applicationDidFinishLaunching(_ notice:Notification) {
        if let directory = testDirectory {
            pet = Companion(defaults:UserDefaults(suiteName:"Teemo.SelfTest." + UUID().uuidString)!,
                            folder:URL(fileURLWithPath:directory).appendingPathComponent("CheckData"))
        } else { pet = Companion() }
        desktop = Desktop(pet)
        studio = NSWindow(contentRect:NSRect(x:0,y:0,width:720,height:604),
                          styleMask:[.titled,.closable,.miniaturizable,.fullSizeContentView],
                          backing:.buffered,defer:false)
        studio.isReleasedWhenClosed = false
        studio.title = "Teemo"
        studio.titleVisibility = .hidden
        studio.titlebarAppearsTransparent = true
        studio.isMovableByWindowBackground = false
        studio.appearance = NSAppearance(named:.aqua)
        let hosting = NSHostingView(rootView:Studio(pet:pet))
        hosting.sizingOptions = []
        hosting.safeAreaRegions = []
        studio.contentView = hosting
        studio.setContentSize(NSSize(width:720,height:604))
        studio.center()
        desktop.studio = studio
        makeMenus()
        desktop.refresh()
        if let directory = testDirectory {
            studio.orderFrontRegardless()
            DispatchQueue.main.asyncAfter(deadline:.now()+0.65) { self.check(directory) }
        } else {
            showStudio()
            if args.contains("--gallery") { pet.page = 1 }
            if args.contains("--interactions") { pet.page = 3 }
            if args.contains("--tricks") { pet.page = 4 }
            if args.contains("--relay") { pet.page = 2; pet.showRelay = true }
        }
    }
    func applicationDidChangeScreenParameters(_ notification:Notification) {
        desktop?.screens = NSScreen.screens
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool {
        if studio != nil { showStudio() }
        return true
    }
    func applicationWillTerminate(_ n:Notification) {
        desktop?.stop()
        if let status { NSStatusBar.system.removeStatusItem(status) }
    }
    private func makeMenus() {
        status = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        if let button = status.button {
            button.image = MenuIcon.image()
            button.toolTip = String(localized: "Teemo Settings")
        }
        status.menu = menu; menu.delegate = self
        menuNeedsUpdate(menu)
        let main = NSMenu()
        let application = main.addItem(withTitle:"Teemo",action:nil,keyEquivalent:"")
        let appMenu = NSMenu()
        appMenu.addItem(withTitle:String(localized: "Close Window"),action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        appMenu.addItem(withTitle:String(localized: "Quit Teemo"),action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        main.setSubmenu(appMenu,for:application)
        let edit = main.addItem(withTitle:String(localized: "Edit"),action:nil,keyEquivalent:"")
        let editMenu = NSMenu(title:String(localized: "Edit"))
        for (name, selector, key) in [(String(localized: "Undo"),"undo:","z"),(String(localized: "Cut"),"cut:","x"),(String(localized: "Copy"),"copy:","c"),
                                      (String(localized: "Paste"),"paste:","v"),(String(localized: "Select All"),"selectAll:","a")] {
            editMenu.addItem(withTitle:name,action:NSSelectorFromString(selector),keyEquivalent:key)
        }
        main.setSubmenu(editMenu,for:edit)
        NSApp.mainMenu = main
    }
    func menuNeedsUpdate(_ menu:NSMenu) {
        menu.removeAllItems()
        func item(_ label:String,_ action:Selector,_ key:String = "") {
            let command = menu.addItem(withTitle:label,action:action,keyEquivalent:key)
            command.target = self
        }
        item(String(format: NSLocalizedString("Play with %@…", comment: ""), pet.displayName),#selector(showStudio))
        item(String(localized: "Practice Tricks…"),#selector(tricks))
        item(String(localized: "Pointer Reactions…"),#selector(interactions))
        item(String(localized: "Teemo Across Macs…"),#selector(pair))
        item(String(localized: "Settings…"),#selector(settings),",")
        if pet.enabled && !pet.relay.here {
            item(String(localized: "Bring Teemo Here"),#selector(summon))
        } else if pet.enabled {
            let label = pet.resting ? String(format: NSLocalizedString("Wake %@", comment: ""), pet.displayName) : String(localized: "Go to Bed")
            item(String(format: NSLocalizedString("%@  ·  %ld%% energy", comment: ""), label, pet.energy),#selector(toggleBed))
        }
        item(pet.enabled ? String(localized: "Hide Desktop Cat") : String(localized: "Show Desktop Cat"),#selector(toggle))
        item(pet.voice ? String(localized: "Mute Meows") : String(localized: "Enable Meows"),#selector(sound))
        if pet.enabled && pet.relay.here && pet.den == .away {
            item(String(localized: "Pounce"),#selector(wave))
            item(String(localized: "Groom"),#selector(groom))
        }
        menu.addItem(.separator())
        item(String(localized: "Quit Teemo"),#selector(quit),"q")
    }
    @objc func tricks() {
        showStudio()
        pet.page = 4
    }
    @objc func interactions() {
        showStudio()
        pet.page = 3
    }
    @objc func pair() {
        settings()
        pet.showRelay = true
    }
    @objc func summon() { pet.relay.summon() }
    @objc func settings() {
        showStudio()
        pet.page = 2
    }
    @objc func showStudio() {
        pet.page = 0
        if studio.isMiniaturized { studio.deminiaturize(nil) }
        NSApp.activate(ignoringOtherApps:true)
        studio.makeKeyAndOrderFront(nil)
    }
    @objc func toggleBed() { pet.toggleBed() }
    @objc func toggle() { pet.enabled.toggle() }
    @objc func sound() { pet.voice.toggle() }
    @objc func wave() { pet.demo(.both) }
    @objc func groom() {
        // Finish tracking the menu selection before watching for new clicks.
        DispatchQueue.main.async { [weak self] in self?.pet.demo(.groom) }
    }
    @objc func quit() { NSApp.terminate(nil) }

    // Runs in an isolated preferences suite. No synthetic global events or volume changes.
    private func check(_ directory:String) {
        let folder = URL(fileURLWithPath:directory)
        func verify(_ condition:Bool,_ label:String) {
            guard condition else { print("FAIL",label); exit(1) }
            print("PASS",label)
        }
        func screenshot(_ name:String, _ v:NSView) {
            v.layoutSubtreeIfNeeded()
            let rep = v.bitmapImageRepForCachingDisplay(in:v.bounds)!
            v.cacheDisplay(in:v.bounds,to:rep)
            try! rep.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent(name+".png"))
        }
        verify(LiveCat.shared.ready,"live Metal rig")
        for pose in Pose.allCases {
            let key = FrameKey(Moment(pose:pose,time:0,facingLeft:false))
            verify(SpriteBank.main.frame(key) != nil,"sprite " + pose.rawValue)
        }
        let audio = try? AVAudioPlayer(contentsOf:Bundle.main.url(forResource:"Meow",withExtension:"wav")!)
        verify((audio?.duration ?? 0)>0.5,"decodable meow")
        verify(status.button?.image?.isTemplate == true && menu.items.count >= 5,"menu")
        verify(pet.nap == Motion.automaticNap && menu.items.contains { $0.action == #selector(groom) },
               "automatic nap preference and menu grooming action")
        let face = MenuIcon.path()
        verify(face.contains(CGPoint(x: 9, y: 7), using: .evenOdd) &&
               !face.contains(CGPoint(x: 5.5, y: 9.5), using: .evenOdd) &&
               !face.contains(CGPoint(x: 12.5, y: 9.5), using: .evenOdd),
               "menu cat face and transparent eyes")
        verify(desktop.window.ignoresMouseEvents && desktop.window.styleMask.contains(.nonactivatingPanel),"pointer passthrough")
        screenshot("Studio",studio.contentView!)
        Task { @MainActor in
            // Send the same local request as the button. Exercise Stage,
            // its time base and drawing without clicking through the overlay.
            verify(pet.playStatus != nil,"Play frame clock")
            pet.offerTreat()
            let snackDeadline = ProcessInfo.processInfo.systemUptime+12
            var placed = false, tapped = false, tasted = false, lookedUp = false
            while ProcessInfo.processInfo.systemUptime < snackDeadline {
                try? await Task.sleep(for:.milliseconds(45))
                let m = pet.playMotion.displayMoment
                if m.treatPoint != nil {
                    if !placed { screenshot("Offered",studio.contentView!) }
                    placed = true
                    if m.pose == .left || m.pose == .right { tapped = true }
                    if tapped && m.pose == .sniff && !tasted {
                        tasted = true
                        screenshot("Eating",studio.contentView!)
                    }
                } else if tasted && m.pose == .sit && pet.playMotion.isFeeding {
                    lookedUp = true
                }
                if placed && !pet.playMotion.isFeeding { break }
            }
            verify(placed,"Play offers a treat")
            verify(tapped,"Play reaches the treat")
            verify(tasted,"Play eats after reaching")
            verify(lookedUp && !pet.playMotion.isFeeding,"Play looks up and releases the feeding action")
            for (page, label) in [(1,"Actions"),(2,"Settings"),(3,"Interaction"),(4,"Tricks")] {
                pet.page = page
                try? await Task.sleep(for:.milliseconds(page == 3 ? 740:400))
                screenshot(label,studio.contentView!)
            }
            verify(pet.cursorReactions && !pet.controlReactions,"controls opt in only")
            verify(!pet.relay.enabled && !pet.relay.paired && !pet.relay.linked,"no network by default")
            pet.page = 2
            pet.showRelay = true
            try? await Task.sleep(for:.milliseconds(660))
            if let sheet = studio.attachedSheet?.contentView { screenshot("Pairing",sheet) }
            pet.showRelay = false
            try? await Task.sleep(for:.milliseconds(300))
            studio.orderOut(nil)
            desktop.tick()
            verify(desktop.window.isVisible,"floating panel")
            screenshot("ActualSize",desktop.sprite)
            toggle()
            verify(!desktop.window.isVisible,"hide desktop cat")
            toggle()
            menu.performActionForItem(at:menu.indexOfItem(withTarget:self,andAction:#selector(groom)))
            try? await Task.sleep(for:.milliseconds(60))
            desktop.tick()
            verify(desktop.sprite.moment.pose == .groom,"menu grooming reaches the desktop")
            pet.demo(.meow,audible:false)
            desktop.tick()
            verify(desktop.sprite.moment.pose == .meow,"silent reaction")
            toggleBed()
            verify(pet.resting && desktop.bed.isVisible,"bed appears during return")
            let walk = desktop.motion.snapshot
            let remaining = hypot(walk.target.x-walk.position.x,walk.target.y-walk.position.y)
            let timeout = remaining/max(1,walk.speedLimit) + 7
            let deadline = ProcessInfo.processInfo.systemUptime + timeout
            var walked = true
            while pet.den != .asleep && ProcessInfo.processInfo.systemUptime < deadline {
                if pet.den == .returning && desktop.motion.snapshot.pose != .walk { walked = false }
                try? await Task.sleep(for:.milliseconds(100))
            }
            verify(walked,"walk to bed without running")
            verify(pet.den == .asleep && !desktop.window.isVisible && desktop.bed.canWake,"one sleeping cat")
            screenshot("Bed",desktop.bed.artwork)
            pet.page = 0
            studio.orderFrontRegardless()
            try? await Task.sleep(for:.milliseconds(2400))
            screenshot("BedStudio",studio.contentView!)
            studio.orderOut(nil)
            let button = desktop.bed.wakeButton
            verify(button.window?.styleMask.contains(.nonactivatingPanel) == true &&
                   button.frame.width < desktop.bed.artwork.frame.width,"small nonactivating wake button")
            // Exercise the local click path without sending any system input.
            let click = NSEvent.mouseEvent(with:.leftMouseDown,location:.zero,modifierFlags:[],
                                           timestamp:ProcessInfo.processInfo.systemUptime,
                                           windowNumber:button.window!.windowNumber,context:nil,
                                           eventNumber:1,clickCount:1,pressure:1)!
            button.mouseDown(with:click)
            verify(pet.den == .emerging && !desktop.bed.canWake,"click bed to stretch")
            try? await Task.sleep(for:.milliseconds(1500))
            verify(pet.den == .away && !desktop.bed.isVisible && desktop.window.isVisible,"follow after waking")
            desktop.stop()
            NSApp.terminate(nil)
        }
    }
}
