import Foundation

/// Only aggregate feelings travel between displays. A remaining duration
/// works even when the two Macs have unrelated monotonic clocks.
struct MoodCarry: Codable, Equatable {
    var affection = 0.60
    var curiosity = 0.55
    var irritation = 0.0
    var arousal = 0.22
    var comfort = 0.70
    var startle = 0.0
    var spaceRemaining = 0.0
    var wary = false

    var valid: Bool {
        let levels = [affection, curiosity, irritation, arousal, comfort, startle]
        return levels.allSatisfy { $0.isFinite && (0...1).contains($0) } &&
            spaceRemaining.isFinite && (0...30).contains(spaceRemaining)
    }
}
