import Foundation

/// Reconcile the pointer and optional Accessibility hit before consulting
/// the animation controller. No global observers or clocks in this layer.
struct PointerContext {
    private var appUntil = -Double.infinity
    private var held: Interest?
    private(set) var current = Interest.plain

    mutating func activated(now: Double) {
        appUntil = now+0.86
    }

    static func interpret(_ pointer: PointerKind, _ element: ElementKind) -> Interest {
        // A drag badge/precision cursor describes the user's current task
        // more accurately than the button or image underneath it.
        switch pointer {
        case .text: return .text
        case .help: return .help
        case .crosshair: return .crosshair
        case .closedHand, .move: return .grab
        case .resize: return .resize
        case .forbidden: return .forbidden
        case .copy: return .copy
        default: break
        }
        switch element {
        case .close: return .close
        case .minimize: return .minimize
        case .zoom: return .zoom
        case .menuBar, .menuItem: return .menu
        case .dock: return .dock
        case .text: return .text
        default: break
        }
        switch pointer {
        case .link: return .link
        case .openHand: return .palm
        default: break
        }
        switch element {
        case .button: return .button
        case .link: return .link
        case .icon: return .icon
        default: return .plain
        }
    }

    mutating func sample(_ pointer: PointerKind, hint: ElementHint, now: Double, buttons: Int) -> Interest {
        let observed = Self.interpret(pointer,hint.kind)
        if observed != .plain { appUntil = -.infinity }
        if buttons == 0 { held = nil }
        else if observed.quiet && (held == nil || held == .grab || held == .copy || held == .forbidden) {
            // Keep a selection quiet all the way to mouse-up, even when
            // the cursor leaves its text field and changes back to an arrow.
            held = observed
        }
        current = held ?? (observed == .plain && now < appUntil ? .app : observed)
        return current
    }
}
