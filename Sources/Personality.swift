import Foundation

/// Stable preferences. The current willingness to play or be touched lives in Emotion.
struct Personality {
    let independence = 0.75
    let curiosity = 0.65
    let sociability = 0.60
    let playfulness = 0.55
    let patience = 0.45
    let sensitivity = 0.25
    let laziness = 0.70

    func tolerance(for zone: TouchZone, comfort: Double) -> Double {
        switch zone {
        case .forehead, .cheek, .chin: return 1
        case .back: return 0.92
        case .ears: return 0.74
        case .belly: return comfort > 0.78 ? 0.80 : 0.45
        case .tail: return 0.32
        case .feet: return 0.39
        }
    }
}
