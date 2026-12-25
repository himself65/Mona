import AppKit
import Observation
import Security

/// The pairing code is a randomly generated key, never a machine name, Apple ID
/// or password. It is only put on the pasteboard by the Copy button.
@MainActor @Observable final class RelayModel {
    private let defaults: UserDefaults
    private let file: URL
    @ObservationIgnored private let link: RelayLink
    @ObservationIgnored private var route = RelayRoute()
    @ObservationIgnored private var running = false
    @ObservationIgnored private var key: Data?
    private(set) var enabled = false
    private(set) var host = false
    private(set) var linked = false
    private(set) var here = true
    private(set) var paired = false
    private(set) var error: String?
    private(set) var statusText = String(localized: "Not paired")

    init(defaults: UserDefaults, folder: URL, link: RelayLink? = nil) {
        self.defaults = defaults
        self.link = link ?? RelayLink()
        file = folder.appendingPathComponent("Peer.key")
        if let data = try? Data(contentsOf:file), data.count == 16 {
            key = data
            paired = true
            host = defaults.bool(forKey:"relayHost")
            enabled = defaults.bool(forKey:"relayEnabled")
            statusText = enabled ? String(localized: "Waiting for Teemo to start") : String(localized: "Paused")
        }
        self.link.statusChanged = { [weak self] status in self?.state(status) }
        self.link.received = { [weak self] data in
            guard let self, self.linked else { return }
            self.route.receive(data,now:ProcessInfo.processInfo.systemUptime)
        }
    }

    private func state(_ status:RelayLink.Status) {
        switch status {
        case .linked:
            guard enabled && running else { return }
            if !linked { route.connect(host:host); here = host }
            linked = true; error = nil; statusText = String(localized: "Connected")
            return
        case .off: statusText = !paired ? String(localized: "Not paired") : enabled ? String(localized: "Waiting for Teemo to start") : String(localized: "Paused")
        case .waiting:
            statusText = host ? String(localized: "Waiting for the other Mac") : String(localized: "Looking for the other Mac")
        case .failed(let message):
            statusText = String(localized: "Disconnected"); error = message
        }
        route = RelayRoute()
        linked = false; here = true
    }

    func activate(_ active:Bool) {
        guard active != running else { return }
        running = active
        refresh()
    }

    private func refresh() {
        link.stop()
        state(.off)
        guard enabled, let key, running else { return }
        state(.waiting)
        link.start(host:host,key:key)
    }

    func create() {
        guard !paired else { return }
        var bytes = [UInt8](repeating:0,count:16)
        guard SecRandomCopyBytes(kSecRandomDefault,bytes.count,&bytes) == errSecSuccess else {
            error = String(localized: "Teemo couldn’t create a pairing code. Try again."); return
        }
        store(Data(bytes),asHost:true)
    }

    func join(_ code: String) {
        guard !paired else { return }
        let clean = code.filter { !$0.isWhitespace && $0 != "-" }
        guard clean.count == 32, clean.allSatisfy({ $0.isASCII && $0.isHexDigit }) else {
            error = String(localized: "Paste the 32-character code from the other Mac."); return
        }
        var data = Data()
        for i in stride(from:0,to:32,by:2) {
            guard let byte = UInt8(clean.dropFirst(i).prefix(2),radix:16) else { return }
            data.append(byte)
        }
        store(data,asHost:false)
    }

    private func store(_ data: Data, asHost:Bool) {
        let manager = FileManager.default
        do {
            try manager.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true,
                                        attributes:[.posixPermissions:0o700])
            guard !manager.fileExists(atPath:file.path),
                  manager.createFile(atPath:file.path,contents:data,attributes:[.posixPermissions:0o600])
            else { error = String(localized: "Teemo couldn’t save the pairing. Reopen Teemo and try again."); return }
            key = data; paired = true; host = asHost; enabled = true
            defaults.set(host,forKey:"relayHost")
            defaults.set(enabled,forKey:"relayEnabled")
            error = nil
            refresh()
        } catch { self.error = String(localized: "Teemo couldn’t save the pairing. Check file permissions on this Mac.") }
    }

    func copyCode() {
        guard let key else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let value = key.map { String(format:"%02X",$0) }.joined()
        error = pasteboard.setString(value,forType:.string) ? nil : String(localized: "Teemo couldn’t copy the code. Try again.")
    }
    func toggle() {
        guard paired else { return }
        enabled.toggle()
        defaults.set(enabled,forKey:"relayEnabled")
        error = nil
        refresh()
    }
    func forget() {
        if FileManager.default.fileExists(atPath:file.path) {
            do { try FileManager.default.removeItem(at:file) }
            catch { self.error = String(localized: "Teemo couldn’t remove the pairing on this Mac."); return }
        }
        enabled = false; paired = false; host = false; key = nil; error = nil
        defaults.removeObject(forKey:"relayHost")
        defaults.removeObject(forKey:"relayEnabled")
        refresh()
    }
    func summon() { route.summon() }

    func step(now:Double,mouse:CGPoint,screen:CGRect,size:Double,position:CGPoint,
              resting:Bool,carry:Motion.Carry,moment:Moment? = nil,visible:CGRect? = nil) -> RelayRoute.Output {
        guard linked else { return RelayRoute.Output() }
        let output = route.step(now:now,mouse:mouse,screen:screen,size:size,position:position,
                                resting:resting,carry:carry,moment:moment,visible:visible)
        if here != route.here { here = route.here }
        if let data = output.send { link.send(data) }
        return output
    }
}
