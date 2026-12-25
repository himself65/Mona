import Foundation

/// Local, bounded history. No pointer coordinates, window titles, or events
/// are saved to disk or transferred to a second Mac.
struct SocialMemory {
    private var contacts: [(time: Double, seconds: Double)] = []
    private var retreats: [Double] = []
    private(set) var lastContact = -Double.infinity
    private(set) var lastDisturbance = -Double.infinity
    private(set) var lastPursuit = -Double.infinity
    private(set) var lastOffer = -Double.infinity
    private(set) var approaches = 0
    private(set) var interrupted = false
    private(set) var touchSeconds = 0.0
    var retreatCount: Int { retreats.count }
    var invited: Bool { lastOffer.isFinite && lastOffer >= lastDisturbance }

    mutating func age(at now: Double) {
        // Group samples into small bins to keep this independent of event rate.
        while let first = contacts.first, now-first.time > 10 {
            touchSeconds = max(0,touchSeconds-first.seconds)
            contacts.removeFirst()
        }
        retreats.removeAll { now-$0 > 60 }
        if now-lastDisturbance > 6 { approaches = 0 }
        if now-lastContact > 4 { interrupted = false }
        if now-lastOffer > 8 { lastOffer = -.infinity }
    }

    mutating func touch(_ seconds: Double, at now: Double, interrupted: Bool) {
        lastContact = now
        self.interrupted = self.interrupted || interrupted
        touchSeconds += seconds
        if let sample = contacts.last, now-sample.time < 0.125 {
            contacts[contacts.count-1].seconds += seconds
        } else { contacts.append((now,seconds)) }
    }
    mutating func intrusion(at now: Double) {
        if now-lastDisturbance > 0.4 { approaches += 1 }
        lastDisturbance = now
    }
    mutating func retreat(at now: Double, chased: Bool) {
        retreats.append(now)
        if chased { lastPursuit = now }
        lastDisturbance = now
        lastOffer = -.infinity
    }
    mutating func offer(at now: Double) { lastOffer = now }
}
