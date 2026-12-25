import Foundation
import Network
import Security
import CryptoKit

/// Optional, one-peer transport. Constructing the object does not open a port
/// or browse the network. All handlers execute on the main queue in wire order.
@MainActor final class RelayLink {
    enum Status: Equatable { case off, waiting, linked, failed(String) }
    var statusChanged: ((Status) -> Void)?
    var received: ((Data) -> Void)?
    private(set) var status = Status.off
    static let maxMessage = 16 * 1024

    private static let service = "_teemo-cat._tcp"
    private let loopback: NWEndpoint.Port?
    private var key = Data()
    private var name = ""
    private var hosting = false
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var peer: NWConnection?
    private var timer: DispatchSourceTimer?
    private var ready = false
    private var outstanding = 0
    private var lastInput = 0.0
    private var lastPing = 0.0
    private var retryAt = 0.0
    private var retryDelay = 0.5
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    /// The loopback harness never enters the Bonjour code paths.
    init(loopback: NWEndpoint.Port? = nil) { self.loopback = loopback }
    var loopbackPort: NWEndpoint.Port? {
        guard loopback != nil, let listener, listener.state == .ready,
              let port = listener.port, port != .any else { return nil }
        return port
    }

    deinit {
        timer?.cancel()
        listener?.cancel()
        browser?.cancel()
        peer?.cancel()
    }

    func start(host: Bool, key: Data) {
        stop()
        guard key.count == 16 else { announce(.failed(String(localized: "Check the length of the pairing code."))); return }
        self.key = key
        hosting = host
        // A public, purpose-specific pairing identifier avoids contacting other
        // Teemo installations. It is not used to authenticate the connection.
        let tag = HMAC<SHA256>.authenticationCode(for: Data("Teemo Bonjour v1".utf8),
                                                   using: SymmetricKey(data:key))
        name = "Teemo-" + tag.prefix(12).map { String(format:"%02x",$0) }.joined()
        let clock = DispatchSource.makeTimerSource(queue:.main)
        clock.schedule(deadline:.now()+0.5, repeating:0.5, leeway:.milliseconds(60))
        clock.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.tick() } }
        timer = clock
        clock.resume()
        announce(.waiting)
        tick()
    }

    func stop() {
        timer?.cancel()
        timer = nil
        listener?.cancel()
        listener = nil
        browser?.cancel()
        browser = nil
        peer?.cancel()
        peer = nil
        key = Data()
        name = ""
        ready = false
        outstanding = 0
        retryAt = 0
        retryDelay = 0.5
        announce(.off)
    }

    func send(_ data: Data) {
        guard status == .linked, let peer, !data.isEmpty, data.count <= Self.maxMessage else { return }
        write(data, to:peer)
    }

    private func announce(_ next: Status) {
        if status != next { status = next; statusChanged?(next) }
    }

    // Use Network.framework's native TLS-PSK handshake, not a certificate
    // verification exception. Only this PSK suite can carry a Teemo frame.
    static func parameters(key: Data, loopback: Bool) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let options = tls.securityProtocolOptions
        sec_protocol_options_set_min_tls_protocol_version(options,.TLSv12)
        sec_protocol_options_set_max_tls_protocol_version(options,.TLSv12)
        sec_protocol_options_set_tls_tickets_enabled(options,false)
        sec_protocol_options_set_tls_resumption_enabled(options,false)
        let psk = key.withUnsafeBytes { DispatchData(bytes:$0) }
        let identity = Data("Teemo relay v1".utf8).withUnsafeBytes { DispatchData(bytes:$0) }
        sec_protocol_options_add_pre_shared_key(options,psk as __DispatchData,identity as __DispatchData)
        let suite = tls_ciphersuite_t(rawValue:UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!
        sec_protocol_options_append_tls_ciphersuite(options,suite)
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let params = NWParameters(tls:tls,tcp:tcp)
        params.acceptLocalOnly = true
        params.includePeerToPeer = !loopback
        if loopback {
            params.requiredInterfaceType = .loopback
            params.requiredLocalEndpoint = .hostPort(host:.ipv4(.loopback),port:.any)
        }
        return params
    }

    private func tick() {
        guard timer != nil else { return }
        if let peer {
            if now-lastInput > 5 {
                drop(peer, reason:ready ? .waiting : .failed(String(localized: "Connection timed out. Retrying…")))
            } else if ready && now-lastPing >= 1 {
                ping(peer)
            }
        } else if now >= retryAt {
            if hosting {
                if listener == nil { listen() }
            } else if let loopback {
                connect(.hostPort(host:.ipv4(.loopback),port:loopback))
            } else if let browser {
                discover(browser.browseResults)
            } else {
                browse()
            }
        }
    }

    private func retry() {
        retryAt = now + retryDelay
        retryDelay = min(8,retryDelay*2)
    }

    private func listen() {
        let params = Self.parameters(key:key,loopback:loopback != nil)
        if let loopback {
            params.allowLocalEndpointReuse = true
            params.requiredLocalEndpoint = .hostPort(host:.ipv4(.loopback),port:loopback)
        }
        let server: NWListener
        do { server = try NWListener(using:params) }
        catch { retry(); announce(.failed(String(localized: "Teemo can’t accept connections yet. Retrying…"))); return }
        listener = server
        if loopback == nil { server.service = .init(name:name,type:Self.service,domain:"local.") }
        server.newConnectionHandler = { [weak self,weak server] incoming in
            MainActor.assumeIsolated {
                guard let self, let server, self.listener === server, self.peer == nil else {
                    incoming.cancel()
                    return
                }
                self.attach(incoming)
            }
        }
        server.stateUpdateHandler = { [weak self,weak server] state in
            MainActor.assumeIsolated {
                guard let self, let server, self.listener === server else { return }
                switch state {
                case .ready:
                    self.retryDelay = 0.5
                    if self.peer == nil { self.announce(.waiting) }
                case .waiting:
                    if self.peer == nil { self.announce(.failed(String(localized: "Check your connection and Local Network access."))) }
                case .failed:
                    self.listener = nil
                    server.cancel()
                    self.retry()
                    if self.peer == nil { self.announce(.failed(String(localized: "Teemo can’t accept connections yet. Retrying…"))) }
                default: break
                }
            }
        }
        server.start(queue:.main)
    }

    private func browse() {
        let params = NWParameters.tcp
        params.includePeerToPeer = true
        let search = NWBrowser(for:.bonjour(type:Self.service,domain:"local."),using:params)
        browser = search
        search.stateUpdateHandler = { [weak self,weak search] state in
            MainActor.assumeIsolated {
                guard let self, let search, self.browser === search else { return }
                switch state {
                case .ready:
                    if self.peer == nil { self.announce(.waiting) }
                case .waiting:
                    if self.peer == nil { self.announce(.failed(String(localized: "Check your connection and Local Network access."))) }
                case .failed:
                    self.browser = nil
                    search.cancel()
                    self.retry()
                    if self.peer == nil { self.announce(.failed(String(localized: "Looking for the other Mac again…"))) }
                default: break
                }
            }
        }
        search.browseResultsChangedHandler = { [weak self,weak search] results,_ in
            MainActor.assumeIsolated {
                guard let self, let search, self.browser === search else { return }
                self.discover(results)
            }
        }
        search.start(queue:.main)
    }

    private func discover(_ results: Set<NWBrowser.Result>) {
        guard peer == nil, now >= retryAt else { return }
        for item in results {
            if case let .service(label,_,_,_) = item.endpoint, label == name {
                connect(item.endpoint)
                return
            }
        }
    }

    private func connect(_ endpoint: NWEndpoint) {
        attach(NWConnection(to:endpoint,using:Self.parameters(key:key,loopback:loopback != nil)))
    }

    private func attach(_ c: NWConnection) {
        peer = c
        ready = false
        outstanding = 0
        lastInput = now
        c.stateUpdateHandler = { [weak self,weak c] state in
            MainActor.assumeIsolated {
                guard let self, let c, self.peer === c else { return }
                switch state {
                case .ready:
                    guard !self.ready else { return }
                    guard let tls = c.metadata(definition:NWProtocolTLS.definition) as? NWProtocolTLS.Metadata,
                          sec_protocol_metadata_get_negotiated_tls_protocol_version(tls.securityProtocolMetadata) == .TLSv12,
                          sec_protocol_metadata_get_negotiated_tls_ciphersuite(tls.securityProtocolMetadata).rawValue
                            == UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256) else {
                        self.drop(c,reason:.failed(String(localized: "Teemo couldn’t verify the pairing.")))
                        return
                    }
                    self.ready = true
                    self.lastInput = self.now
                    self.ping(c)
                    self.read(c)
                case .waiting, .failed, .cancelled:
                    self.drop(c,reason:self.ready ? .waiting : .failed(String(localized: "Check the pairing code and network on both Macs.")))
                default: break
                }
            }
        }
        c.start(queue:.main)
    }

    private func drop(_ c: NWConnection, reason: Status) {
        guard peer === c else { return }
        peer = nil
        ready = false
        outstanding = 0
        c.cancel()
        if !hosting { retry() }
        announce(reason)
    }

    // Two-byte network-order size, followed by exactly that many bytes. Zero
    // is a keepalive and must be the first frame in each direction.
    private func read(_ c: NWConnection, body: Int? = nil) {
        guard peer === c else { return }
        let count = body ?? 2
        c.receive(minimumIncompleteLength:count, maximumLength:count) { [weak self,weak c] data,_,end,error in
            MainActor.assumeIsolated {
                guard let self, let c, self.peer === c else { return }
                guard let data, data.count == count else { self.drop(c,reason:.waiting); return }
                var next: Int?
                if body != nil {
                    self.lastInput = self.now
                    self.received?(data)
                } else {
                    let n = data.reduce(0) { ($0 << 8) | Int($1) }
                    if n == 0 {
                        self.lastInput = self.now
                        self.retryDelay = 0.5
                        self.announce(.linked)
                    } else if n <= Self.maxMessage && self.status == .linked {
                        next = n
                    } else {
                        self.drop(c,reason:.failed(String(localized: "Teemo couldn’t read the message from the other Mac.")))
                        return
                    }
                }
                if end || error != nil { self.drop(c,reason:.waiting) }
                else { self.read(c,body:next) }
            }
        }
    }

    private func ping(_ c: NWConnection) {
        lastPing = now
        write(Data(),to:c)
    }

    private func write(_ bytes: Data, to c: NWConnection) {
        let n = bytes.count
        var packet = Data([UInt8(n >> 8), UInt8(n & 0xff)])
        packet.append(bytes)
        let cost = packet.count
        // Bound the send queue even when the remote Mac suspends its app.
        guard outstanding+cost <= 256*1024 else { drop(c,reason:.waiting); return }
        outstanding += cost
        c.send(content:packet,completion:.contentProcessed { [weak self,weak c] error in
            MainActor.assumeIsolated {
                guard let self, let c, self.peer === c else { return }
                self.outstanding -= cost
                if error != nil { self.drop(c,reason:.waiting) }
            }
        })
    }
}
