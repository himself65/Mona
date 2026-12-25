import Foundation
import Network
import Security

/// All listeners and connections bind only to 127.0.0.1. No Bonjour service,
/// local-network discovery, saved pairing information or real device is used.
@main @MainActor struct RelayLinkTests {
    static func check(_ ok: Bool, _ message: String, line: Int = #line) {
        if !ok { print("RelayLinkTests failed at \(line): \(message)"); exit(1) }
    }

    static func wait(_ message: String, timeout: Double = 4, until done: () -> Bool) async throws {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        while !done() && ProcessInfo.processInfo.systemUptime < deadline {
            try await Task.sleep(for:.milliseconds(15))
        }
        check(done(),message)
    }

    static func failed(_ link: RelayLink) -> Bool {
        if case .failed = link.status { return true }
        return false
    }

    static func raw(_ port: NWEndpoint.Port, _ key: Data) -> NWConnection {
        let c = NWConnection(host:.ipv4(.loopback),port:port,
                             using:RelayLink.parameters(key:key,loopback:true))
        c.start(queue:.main)
        c.send(content:Data([0,0]),completion:.contentProcessed { _ in })
        return c
    }

    static func main() async throws {
        var bytes = [UInt8](repeating:0,count:16)
        check(SecRandomCopyBytes(kSecRandomDefault,bytes.count,&bytes) == errSecSuccess,"random key")
        let key = Data(bytes)
        let a = RelayLink(loopback:.any)
        check(a.status == .off && a.loopbackPort == nil,"default off")
        a.start(host:true,key:Data(repeating:1,count:15))
        check(failed(a) && a.loopbackPort == nil,"invalid pairing key")
        a.start(host:true,key:key)
        try await wait("no loopback listener") { a.loopbackPort != nil }
        guard let port = a.loopbackPort else { return }
        let b = RelayLink(loopback:port)
        var statuses: [RelayLink.Status] = []
        var inboxA: [Data] = [], inboxB: [Data] = []
        b.statusChanged = { statuses.append($0) }
        a.received = { inboxA.append($0) }
        b.received = { inboxB.append($0) }

        // The endpoint is known, so only the TLS handshake can reject this key.
        bytes[0] ^= 1
        b.start(host:false,key:Data(bytes))
        try await wait("wrong PSK not rejected") { failed(b) && failed(a) }
        b.send(Data([5]))
        check(!statuses.contains(.linked) && inboxA.isEmpty && inboxB.isEmpty,"unverified data")
        b.stop()

        b.start(host:false,key:key)
        try await wait("PSK pair") { a.status == .linked && b.status == .linked }
        let first = [Data([0]),Data(repeating:0xfd,count:RelayLink.maxMessage),Data([0xff,0,1])]
        let second = (0..<64).map { Data(repeating:UInt8($0),count:$0*7+1) }
        a.send(Data())
        a.send(Data(repeating:1,count:RelayLink.maxMessage+1))
        first.forEach { a.send($0) }
        second.forEach { b.send($0) }
        try await wait("bidirectional delivery") { inboxA.count == second.count && inboxB.count == first.count }
        check(inboxA == second && inboxB == first,"framing or message order")
        print("PASS TLS-PSK rejection, binary framing, 16 KiB limit and simultaneous ordered sends")

        let c = RelayLink(loopback:port)
        var admitted = false
        c.statusChanged = { if $0 == .linked { admitted = true } }
        c.start(host:false,key:key)
        try await wait("second peer still connected") { failed(c) }
        check(!admitted && b.status == .linked && a.status == .linked,"single-peer rule")
        c.stop()
        a.stop()
        try await wait("disconnect was not observed") { b.status != .linked }
        let again = RelayLink(loopback:port)
        again.start(host:true,key:key)
        try await wait("automatic reconnect",timeout:7) { again.status == .linked && b.status == .linked }
        again.send(Data([7]))
        try await wait("new session lost data") { inboxB.last == Data([7]) }
        check(statuses.filter { $0 == .linked }.count == 2,"stale session callback")
        print("PASS one peer, disconnect and automatic reconnect")

        // Keep the healthy pair idle for longer than the timeout while a
        // separate loopback connection exercises partial and broken frames.
        let faults = RelayLink(loopback:.any)
        var split: [Data] = []
        faults.received = { split.append($0) }
        faults.start(host:true,key:key)
        try await wait("second listener") { faults.loopbackPort != nil }
        guard let faultPort = faults.loopbackPort else { return }
        let malformed = raw(faultPort,key)
        try await wait("raw peer") { faults.status == .linked }
        for part in [Data([0]),Data([4,1]),Data([2,3,4])] {
            malformed.send(content:part,completion:.contentProcessed { _ in })
            try await Task.sleep(for:.milliseconds(10))
        }
        try await wait("split frame") { split == [Data([1,2,3,4])] }
        malformed.send(content:Data([0x40,0x01]),completion:.contentProcessed { _ in })
        try await wait("oversized length prefix") { failed(faults) }
        malformed.cancel()
        let silent = raw(faultPort,key)
        try await wait("silent peer") { faults.status == .linked }
        try await wait("no heartbeat timeout",timeout:7) { faults.status != .linked }
        silent.cancel()
        faults.stop()
        check(b.status == .linked && again.status == .linked && inboxB == first + [Data([7])],
              "heartbeats timed out or leaked into the payload")
        b.stop()
        try await wait("second disconnect") { again.status != .linked }
        again.stop()
        check(again.status == .off && b.status == .off,"clean stop")
        print("PASS split frames, invalid length, idle keepalive, silent-peer timeout and loopback shutdown")
    }
}
