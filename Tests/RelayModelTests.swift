import Foundation
import Network

/// Drive two app models over real TLS sockets confined to 127.0.0.1. The
/// pairing code comes from the temporary host file, never the pasteboard.
@main @MainActor struct RelayModelTests {
    struct Failure: Error { let message: String; let line: Int }
    static func check(_ ok: Bool, _ message: String, line: Int = #line) throws {
        if !ok { throw Failure(message:message,line:line) }
    }
    static var now: Double { ProcessInfo.processInfo.systemUptime }
    static func wait(_ message: String, line: Int = #line, until done: () -> Bool) async throws {
        let end = now + 5
        while !done() && now < end { try await Task.sleep(for:.milliseconds(15)) }
        try check(done(),message,line:line)
    }

    static func pairing(_ folder: URL) throws -> Data {
        let file = folder.appendingPathComponent("Peer.key")
        let attributes = try FileManager.default.attributesOfItem(atPath:file.path)
        let data = try Data(contentsOf:file)
        try check((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600,"private file permissions")
        try check(data.count == 16,"pairing key length")
        return data
    }

    static func exchange(from source: RelayModel, to target: RelayModel, manual: Bool) async throws {
        let screen = CGRect(x:0,y:0,width:1200,height:800)
        let mood = MoodCarry(affection:0.84,irritation:manual ? 0.78 : 0.12,spaceRemaining:manual ? 8 : 0,wary:manual)
        let carry = Motion.Carry(stamina:manual ? 0.21 : 0.72,attention:0.64,phase:0.315,exhausted:manual,mood:mood)
        let reverse = !source.host
        let start = CGPoint(x:reverse ? 37 : 1199,y:410)
        let entry = CGPoint(x:reverse ? 1199 : 1,y:410)
        let door = CGPoint(x:reverse ? 39 : 1161,y:410)
        let other = CGPoint(x:reverse ? 1161 : 39,y:410)
        try check(source.here && !target.here,"ownership before handoff")
        _ = target.step(now:now,mouse:entry,screen:screen,size:78,position:other,
                        resting:false,carry:Motion().carry)
        if manual { target.summon() }
        let pointer = manual ? entry : CGPoint(x:reverse ? 1161 : 37,y:410)
        let end = now + 3
        var passed = false
        var requests = 0
        while now < end {
            let time = now
            let out = source.step(now:time,mouse:start,screen:screen,size:78,position:door,
                                  resting:manual,carry:carry)
            let incoming = target.step(now:time,mouse:pointer,screen:screen,size:78,position:other,
                                       resting:false,carry:Motion().carry)
            try check(source.linked && target.linked,"transport dropped")
            try check(!(out.visible && incoming.visible),"duplicate cat")
            if incoming.send != nil { requests += 1 }
            if out.send != nil {
                try check(!passed && !out.visible && out.door == door,"departure edge")
                passed = true
            }
            if let value = incoming.arrival {
                try check(requests > 0 && passed && incoming.door == other,"arrival edge")
                try check(incoming.visible && !source.here && target.here,"ownership after handoff")
                var adopted = Motion()
                adopted.adopt(value)
                let state = adopted.carry
                try check(state.mood == mood,"mood changed during transfer")
                try check(state.stamina == carry.stamina && state.attention == carry.attention &&
                          state.phase == carry.phase && state.exhausted == carry.exhausted,"durable state")
                return
            }
            try await Task.sleep(for:.milliseconds(12))
        }
        throw Failure(message:"handoff timeout",line:#line)
    }

    static func run() async throws {
        let fm = FileManager.default
        let id = "TeemoRelayTest." + UUID().uuidString
        let root = fm.temporaryDirectory.appendingPathComponent(id,isDirectory:true)
        let left = root.appendingPathComponent("host"), right = root.appendingPathComponent("guest")
        let hostSuite = id + ".host", guestSuite = id + ".guest"
        let da = UserDefaults(suiteName:hostSuite)!, db = UserDefaults(suiteName:guestSuite)!
        defer {
            da.removePersistentDomain(forName:hostSuite)
            db.removePersistentDomain(forName:guestSuite)
            try? fm.removeItem(at:root)
        }
        let server = RelayLink(loopback:.any)
        let a = RelayModel(defaults:da,folder:left,link:server)
        defer { a.activate(false) }
        try check(!a.enabled && !a.paired && server.status == .off,"default off")
        a.create()
        try check(a.enabled && a.host && a.paired && !a.linked && server.status == .off,"host enrollment")
        let secret = try pairing(left)
        a.activate(true)
        try await wait("loopback listener") { server.loopbackPort != nil }
        guard let port = server.loopbackPort else { throw Failure(message:"missing port",line:#line) }
        let client = RelayLink(loopback:port)
        let b = RelayModel(defaults:db,folder:right,link:client)
        defer { b.activate(false) }
        b.activate(true)
        for invalid in ["", "1234", String(repeating:"G",count:32), String(repeating:"１",count:32)] {
            b.join(invalid)
            try check(!b.paired && !b.enabled && b.error != nil && client.status == .off,"malformed code")
            try check(!fm.fileExists(atPath:right.appendingPathComponent("Peer.key").path),"invalid key saved")
        }
        var wrong = secret
        wrong[0] ^= 1
        b.join(wrong.map { String(format:"%02X",$0) }.joined())
        try await wait("untrusted peer accepted") { b.error != nil && a.error != nil }
        try check(!a.linked && !b.linked && a.here && b.here,"wrong code hid a local cat")
        b.forget()
        b.join("  " + secret.map { String(format:"%02x",$0) }.joined(separator:"-") + "\n")
        try await wait("verified pair") { a.linked && b.linked }
        try check(try pairing(right) == secret && b.paired && b.enabled && !b.host,"guest enrollment")
        try check(a.error == nil && b.error == nil,"stale pairing error")
        try await exchange(from:a,to:b,manual:false)
        try await exchange(from:b,to:a,manual:true)
        print("PASS enrollment, mode 0600, invalid and wrong keys, edge crossing and manual return")

        b.toggle()
        try await wait("disable did not disconnect") { !a.linked && !b.linked }
        try check(b.paired && !b.enabled && b.here && a.here && client.status == .off,"disabled fallback")
        b.activate(false)
        let resumed = RelayModel(defaults:db,folder:right,link:RelayLink(loopback:port))
        defer { resumed.activate(false) }
        resumed.activate(true)
        try check(resumed.paired && !resumed.enabled && !resumed.linked && !resumed.host,"restore disabled")
        resumed.toggle()
        try await wait("enable did not reconnect") { a.linked && resumed.linked }
        a.activate(false)
        try await wait("host shutdown") { !resumed.linked && resumed.here }
        try check(a.enabled && a.paired && !a.linked,"shutdown changed preferences")

        let restored = RelayModel(defaults:da,folder:left,link:RelayLink(loopback:port))
        defer { restored.activate(false) }
        try check(restored.paired && restored.host && restored.enabled && !restored.linked,"restore host")
        restored.activate(true)
        try await wait("automatic recovery") { restored.linked && resumed.linked }
        try await exchange(from:restored,to:resumed,manual:false)
        // A real return crossing starts after the departure guard interval.
        try await Task.sleep(for:.milliseconds(250))
        try await exchange(from:resumed,to:restored,manual:false)
        resumed.forget()
        try await wait("forgotten client remained linked") { !restored.linked && restored.here }
        try check(!resumed.paired && !resumed.enabled && resumed.here && restored.paired,"forget isolation")
        restored.forget()
        for (folder,defaults) in [(left,da),(right,db)] {
            try check(!fm.fileExists(atPath:folder.appendingPathComponent("Peer.key").path),"key not deleted")
            try check(defaults.object(forKey:"relayEnabled") == nil &&
                      defaults.object(forKey:"relayHost") == nil,"persisted pairing settings")
            let clean = RelayModel(defaults:defaults,folder:folder,link:RelayLink(loopback:.any))
            try check(!clean.paired && !clean.enabled && clean.here,"forgotten pairing restored")
        }
        print("PASS pause, persistent settings, disconnect, restart, reverse crossing and local deletion")
    }

    static func main() async {
        do { try await run() }
        catch let failure as Failure {
            print("RelayModelTests failed at \(failure.line): \(failure.message)")
            exit(1)
        } catch {
            print("RelayModelTests could not complete the temporary file or timer operation")
            exit(1)
        }
    }
}
