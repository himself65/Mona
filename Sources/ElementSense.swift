import ApplicationServices
import Foundation

enum ElementKind: String, CaseIterable, Sendable {
    case none, close, minimize, zoom, menuBar, menuItem, dock, button, link, text, icon

    static func classify(role: String, subrole: String?) -> Self {
        // Most traffic lights report AXButton. The green one changes subrole
        // between zoom and full screen, depending on the app and modifiers.
        switch subrole ?? role {
        case kAXCloseButtonSubrole: return .close
        case kAXMinimizeButtonSubrole: return .minimize
        case kAXZoomButtonSubrole, kAXFullScreenButtonSubrole: return .zoom
        case kAXSearchFieldSubrole, kAXSecureTextFieldSubrole: return .text
        case kAXSwitchSubrole, kAXToggleSubrole, kAXToolbarButtonSubrole: return .button
        case kAXSeparatorDockItemSubrole: return .none
        case kAXApplicationDockItemSubrole, kAXDocumentDockItemSubrole,
             kAXFolderDockItemSubrole, kAXMinimizedWindowDockItemSubrole,
             kAXURLDockItemSubrole, kAXDockExtraDockItemSubrole, kAXTrashDockItemSubrole: return .dock
        default: break
        }
        switch role {
        case kAXMenuBarRole, kAXMenuBarItemRole: return .menuBar
        case kAXMenuItemRole: return .menuItem
        case kAXDockItemRole: return .dock
        case kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole,
             kAXDateFieldRole, kAXTimeFieldRole: return .text
        case kAXButtonRole, kAXRadioButtonRole, kAXCheckBoxRole,
             kAXMenuButtonRole, kAXPopUpButtonRole, kAXDisclosureTriangleRole: return .button
        case "AXLink": return .link
        case kAXImageRole, "AXIcon": return .icon
        default: return .none
        }
    }
}

struct ElementHint: Equatable, Sendable {
    var kind: ElementKind = .none
    var frame: CGRect? = nil
}

/// All geometry is in logical points. AX and AppKit share one global origin
/// in X, but Y is flipped at the top of the primary display, even on a second
/// monitor above or to the left of it.
enum ElementReader {
    static func axPoint(_ mouse: CGPoint, primaryTop: CGFloat) -> CGPoint {
        CGPoint(x: mouse.x, y: primaryTop - mouse.y)
    }

    static func decode(_ attributes: [AnyObject], primaryTop: CGFloat) -> ElementHint {
        guard attributes.count == 4, let role = attributes[0] as? String else { return ElementHint() }
        let kind = ElementKind.classify(role: role, subrole: attributes[1] as? String)
        guard kind != .none else { return ElementHint() }
        var point = CGPoint.zero
        var size = CGSize.zero
        // The batch API can return CFNull or an AX error for individual fields.
        guard CFGetTypeID(attributes[2]) == AXValueGetTypeID(),
              CFGetTypeID(attributes[3]) == AXValueGetTypeID() else { return ElementHint(kind: kind) }
        let position = attributes[2] as! AXValue
        let dimensions = attributes[3] as! AXValue
        guard AXValueGetType(position) == .cgPoint, AXValueGetType(dimensions) == .cgSize,
              AXValueGetValue(position, .cgPoint, &point),
              AXValueGetValue(dimensions, .cgSize, &size),
              point.x.isFinite, point.y.isFinite, size.width.isFinite, size.height.isFinite,
              size.width > 0, size.height > 0 else { return ElementHint(kind: kind) }
        let frame = CGRect(x: point.x, y: primaryTop - point.y - size.height,
                           width: size.width, height: size.height)
        return ElementHint(kind: kind, frame: frame)
    }

    static func read(_ mouse: CGPoint) -> ElementHint {
        let top = CGDisplayBounds(CGMainDisplayID()).height
        let p = axPoint(mouse, primaryTop: top)
        guard top > 0, Float(p.x).isFinite, Float(p.y).isFinite else { return ElementHint() }
        let system = AXUIElementCreateSystemWide()
        // Limit IPC within Teemo only. Restore the process default after the
        // hit test and batch read. No target application settings are changed.
        guard AXUIElementSetMessagingTimeout(system, 0.045) == .success else { return ElementHint() }
        defer { AXUIElementSetMessagingTimeout(system, 0) }
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(p.x), Float(p.y), &hit) == .success,
              let hit else { return ElementHint() }
        let fields = [kAXRoleAttribute, kAXSubroleAttribute, kAXPositionAttribute, kAXSizeAttribute]
        var values: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(hit, fields as CFArray, [], &values) == .success,
              let values else { return ElementHint() }
        return decode(values as [AnyObject], primaryTop: top)
    }
}

/// A frame never waits for another process. Keep at most one request in flight
/// and retain only a short-lived semantic hint, never an AX element.
@MainActor final class ElementSense {
    private let worker = DispatchQueue(label: "com.balbalnom.teemo.hit-test", qos: .utility)
    private let access: @Sendable () -> Bool
    private let read: @Sendable (CGPoint) -> ElementHint
    private var pending = false
    private var generation: UInt = 0
    private var queryPoint = CGPoint.zero
    private var queriedAt = -Double.infinity
    private var nextProbe = -Double.infinity
    private var cached: (hint: ElementHint, mouse: CGPoint, time: Double)?

    init(access: @escaping @Sendable () -> Bool = { AXIsProcessTrusted() },
         read: @escaping @Sendable (CGPoint) -> ElementHint = { ElementReader.read($0) }) {
        self.access = access
        self.read = read
    }

    /// Explicit status checks only. The animation loop checks on the worker.
    var trusted: Bool { access() }

    func reset() {
        generation &+= 1
        queryPoint = .zero
        queriedAt = -.infinity
        nextProbe = -.infinity
        cached = nil
    }

    func sample(mouse: CGPoint, now: Double, enabled: Bool) -> ElementHint {
        guard enabled, mouse.x.isFinite, mouse.y.isFinite, now.isFinite else {
            reset()
            return ElementHint()
        }
        if now < queriedAt { reset() }
        // Expire the previous result against its own position and age. Starting
        // another read must never extend an old hint's lifetime.
        if let old = cached {
            let distance = hypot(mouse.x - old.mouse.x, mouse.y - old.mouse.y)
            let inside = old.hint.frame?.insetBy(dx: -0.5, dy: -0.5).contains(mouse) ?? (distance <= 3)
            if !inside || distance > 12 || now - old.time > 0.32 { cached = nil }
        }
        let hint = cached?.hint ?? ElementHint()
        let distance = hypot(mouse.x - queryPoint.x, mouse.y - queryPoint.y)
        if pending {
            if distance > 12 { generation &+= 1 }
            return hint
        }
        let interval = distance > 1 ? 0.065 : 0.19
        guard now >= nextProbe, now - queriedAt >= interval else { return hint }
        pending = true
        queriedAt = now
        queryPoint = mouse
        let token = generation
        let start = ProcessInfo.processInfo.systemUptime
        worker.async { [weak self, access, read] in
            let allowed = access()
            let result = allowed ? read(mouse) : ElementHint()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.pending = false
                guard token == self.generation else { return }
                if !allowed { self.nextProbe = now + 1.5 }
                let fresh = ProcessInfo.processInfo.systemUptime - start < 0.15
                self.cached = fresh && result.kind != .none ? (result, mouse, now) : nil
            }
        }
        return hint
    }
}
