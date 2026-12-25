import ApplicationServices
import Foundation

// Exercise recognition, permission fallback and delayed replies with synthetic
// AX values only. This executable never queries any running application.
@main struct ElementTests {
    static func check(_ ok: Bool, _ detail: String, line: Int = #line) {
        if !ok {
            print("Element tests failed at \(line): \(detail)")
            exit(1)
        }
    }

    static func recognition() {
        let examples: [(String, String?, ElementKind)] = [
            ("AXButton", "AXCloseButton", .close), ("AXButton", "AXMinimizeButton", .minimize),
            ("AXButton", "AXZoomButton", .zoom), ("AXButton", "AXFullScreenButton", .zoom),
            ("AXMenuBar", nil, .menuBar), ("AXMenuBarItem", nil, .menuBar),
            ("AXMenuItem", nil, .menuItem), ("AXDockItem", "AXApplicationDockItem", .dock),
            ("AXDockItem", "AXSeparatorDockItem", .none), ("AXDockItem", nil, .dock),
            ("AXTextField", "AXSecureTextField", .text), ("AXTextArea", nil, .text),
            ("AXComboBox", nil, .text), ("AXTextField", "AXSearchField", .text),
            ("AXLink", nil, .link), ("AXCheckBox", "AXSwitch", .button),
            ("AXButton", nil, .button), ("AXImage", nil, .icon),
            ("AXStaticText", nil, .none), ("AXGroup", nil, .none), ("AXUnknown", nil, .none)
        ]
        for (role, subrole, expected) in examples {
            check(ElementKind.classify(role: role, subrole: subrole) == expected, role)
        }
        let point = CGPoint(x: -615, y: 1140)
        check(ElementReader.axPoint(point, primaryTop: 900) == CGPoint(x: -615, y: -240), "upper display")
        var origin = CGPoint(x: -630, y: -270)
        var size = CGSize(width: 40, height: 60)
        var unsupported = AXError.attributeUnsupported
        let position = AXValueCreate(.cgPoint, &origin)!
        let dimensions = AXValueCreate(.cgSize, &size)!
        let missing = AXValueCreate(.axError, &unsupported)!
        let valid = ElementReader.decode(["AXButton" as NSString, missing, position, dimensions], primaryTop: 900)
        check(valid == ElementHint(kind: .button, frame: CGRect(x: -630, y: 1110, width: 40, height: 60)),
              "AX frame conversion")
        let partial = ElementReader.decode(["AXImage" as NSString, NSNull(), missing, dimensions], primaryTop: 900)
        check(partial == ElementHint(kind: .icon), "missing geometry")
        check(ElementReader.decode([NSNull(), missing, position, dimensions], primaryTop: 900).kind == .none,
              "missing role")
        check(ElementReader.decode([], primaryTop: 900).kind == .none, "malformed batch")
    }

    private final class Probe: @unchecked Sendable {
        private let lock = NSLock()
        private var accesses = 0
        private var reads = 0
        let gate = DispatchSemaphore(value: 0)
        var calls: (Int, Int) { lock.withLock { (accesses, reads) } }

        @MainActor func waitForCall(allowed: Bool = true) async throws {
            for _ in 0..<400 {
                if calls == (1, allowed ? 1 : 0) {
                    try await Task.sleep(for: .milliseconds(10))
                    return
                }
                try await Task.sleep(for: .milliseconds(4))
            }
            check(false, "worker never started")
        }

        @MainActor func make(allowed: Bool = true, hold: Bool = false, hit: Bool = true) -> ElementSense {
            ElementSense(access: {
                self.lock.withLock { self.accesses += 1 }
                return allowed
            }, read: { point in
                dispatchPrecondition(condition: .notOnQueue(.main))
                self.lock.withLock { self.reads += 1 }
                if hold { _ = self.gate.wait(timeout: .now() + 1) }
                if !hit { return ElementHint() }
                return ElementHint(kind: .close, frame: CGRect(x: point.x - 5, y: point.y - 5,
                                                               width: 10, height: 10))
            })
        }
    }

    @MainActor static func main() async throws {
        recognition()
        let p = CGPoint(x: 42, y: 17)
        let no = Probe()
        let denied = no.make(allowed: false)
        _ = denied.sample(mouse: p, now: 0, enabled: false)
        check(no.calls == (0, 0), "disabled")
        for frame in 0..<60 {
            let hint = denied.sample(mouse: p, now: Double(frame)/60, enabled: true)
            check(hint.kind == .none, "untrusted")
            if frame == 0 { try await no.waitForCall(allowed: false) }
        }
        check(no.calls == (1, 0), "denial must back off without probing")
        let inaccessible = Probe()
        let unavailable = inaccessible.make(hit: false)
        _ = unavailable.sample(mouse: p, now: 0, enabled: true)
        try await inaccessible.waitForCall()
        check(unavailable.sample(mouse: p, now: 0.04, enabled: true).kind == .none, "unavailable app")

        let good = Probe()
        let sense = good.make()
        _ = sense.sample(mouse: p, now: 1, enabled: true)
        try await good.waitForCall()
        check(sense.sample(mouse: p, now: 1.03, enabled: true).kind == .close, "worker reply")
        let outside = CGPoint(x: p.x + 6, y: p.y)
        check(sense.sample(mouse: outside, now: 1.05, enabled: true).kind == .none, "left control")
        check(good.calls == (1, 1), "throttle")

        let slow = Probe()
        let stale = slow.make(hold: true)
        _ = stale.sample(mouse: p, now: 2, enabled: true)
        try await slow.waitForCall()
        for frame in 1...100 {
            _ = stale.sample(mouse: .zero, now: 2 + Double(frame) / 2000, enabled: true)
        }
        slow.gate.signal()
        try await Task.sleep(for: .milliseconds(30))
        check(stale.sample(mouse: p, now: 2.06, enabled: true).kind == .none, "old pointer")
        check(slow.calls == (1, 1), "at most one in flight")

        let timeout = Probe()
        let overdue = timeout.make(hold: true)
        _ = overdue.sample(mouse: p, now: 2.5, enabled: true)
        try await Task.sleep(for: .milliseconds(170))
        timeout.gate.signal()
        try await Task.sleep(for: .milliseconds(30))
        check(overdue.sample(mouse: p, now: 2.68, enabled: true).kind == .none, "late IPC")

        let reset = Probe()
        let canceled = reset.make(hold: true)
        _ = canceled.sample(mouse: p, now: 3, enabled: true)
        canceled.reset()
        reset.gate.signal()
        try await Task.sleep(for: .milliseconds(30))
        check(canceled.sample(mouse: p, now: 3.03, enabled: true).kind == .none, "late reply after reset")
        reset.gate.signal()
        print("PASS element roles, global coordinates, rejected access, throttling, timeout and stale replies")
    }
}
