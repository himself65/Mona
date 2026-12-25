import AppKit

/// The artwork never intercepts input. Only the small padded area on top
/// of the bed is a button, even though the cat's sprite has a square canvas.
@MainActor final class BedOverlay {
    private final class Fabric: NSView {
        var cat: Moment?
        var stamina = 1.0
        override var isFlipped: Bool { true }
        override func draw(_ dirtyRect: NSRect) {
            guard let g = NSGraphicsContext.current?.cgContext else { return }
            g.clear(bounds)
            CatBed.draw(in:g,rect:bounds,front:false)
            if let cat { LiveCat.shared.draw(cat,in:g,rect:bounds) }
            CatBed.draw(in:g,rect:bounds,front:true)
            if stamina < 0.999 {
                let bar = CGRect(x:bounds.width*0.22,y:bounds.height*0.93,width:bounds.width*0.56,height:3)
                g.setLineCap(.round)
                for (amount,color) in [(1.0,NSColor.black.withAlphaComponent(0.24)),
                                       (stamina,stamina < 0.20 ? NSColor.systemOrange : NSColor.systemYellow)] {
                    g.setStrokeColor(color.cgColor)
                    g.setLineWidth(bar.height)
                    g.move(to:CGPoint(x:bar.minX,y:bar.midY))
                    g.addLine(to:CGPoint(x:bar.minX+bar.width*amount,y:bar.midY))
                    g.strokePath()
                }
            }
        }
    }

    private final class Pillow: NSView {
        var action: (() -> Void)?
        override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
        override func mouseDown(with event:NSEvent) { action?() }
        override func accessibilityPerformPress() -> Bool { action?(); return true }
        override func resetCursorRects() { addCursorRect(bounds,cursor:.pointingHand) }
    }

    private let panel: NSPanel
    private let button: NSPanel
    private let fabric = Fabric(frame:.zero)
    private let pillow = Pillow(frame:.zero)
    private var began = 0.0
    var isVisible: Bool { panel.isVisible }
    var wakeButton: NSView { pillow }
    var artwork: NSView { fabric }
    var canWake: Bool { button.isVisible && !button.ignoresMouseEvents }

    init(wake:@escaping ()->Void) {
        func overlay() -> NSPanel {
            let p = NSPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],
                            backing:.buffered,defer:false)
            p.isReleasedWhenClosed = false
            p.hidesOnDeactivate = false
            p.backgroundColor = .clear
            p.isOpaque = false; p.hasShadow = false
            p.level = .statusBar
            p.isExcludedFromWindowsMenu = true
            p.animationBehavior = .none
            p.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.stationary,.ignoresCycle]
            return p
        }
        panel = overlay(); button = overlay()
        panel.contentView = fabric
        panel.ignoresMouseEvents = true
        panel.setAccessibilityElement(false)
        button.backgroundColor = NSColor.white.withAlphaComponent(0.01)
        button.contentView = pillow
        pillow.setAccessibilityElement(true)
        pillow.setAccessibilityRole(.button)
        pillow.setAccessibilityLabel(String(localized: "Wake Mona in her bed"))
        pillow.toolTip = String(localized: "Click to wake Mona")
        pillow.action = wake
    }

    func hide() {
        if panel.isVisible { panel.orderOut(nil) }
        if button.isVisible { button.orderOut(nil) }
    }

    func display(at box:CGRect, now:Double, phase:Motion.Den, cat:Moment, stamina:Double, opacity:Double = 1) {
        guard phase != .away else { hide(); return }
        if !panel.isVisible { began = now }
        if panel.frame != box { panel.setFrame(box,display:false) }
        let fadeIn = min(1,(now-began)/0.23)
        panel.alphaValue = fadeIn * opacity
        fabric.cat = phase.occupied ? cat : nil
        fabric.stamina = stamina
        fabric.needsDisplay = true
        if !panel.isVisible { panel.orderFrontRegardless() }
        if phase == .emerging { if button.isVisible { button.orderOut(nil) }; return }
        let pad = CGRect(x:box.minX+box.width*0.09,y:box.minY+box.height*0.115,
                         width:box.width*0.82,height:box.height*0.395).integral
        if button.frame != pad { button.setFrame(pad,display:false) }
        if !button.isVisible && fadeIn>=0.8 { button.orderFrontRegardless() }
    }
}
