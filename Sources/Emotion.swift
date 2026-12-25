import Foundation

enum Mood: String, CaseIterable {
    case relaxed, curious, playful, affectionate, content, annoyed, avoiding
    case startled, fleeing, distant, sleepy, sleeping
}

/// Drives live on different time scales. A short fright fades in seconds.
/// Irritation outlasts contact, and does not erase a history of affection.
struct Emotion {
    var levels = MoodCarry()
    let character = Personality()

    mutating func settle(_ elapsed: Double, quiet: Bool, asleep: Bool, playing: Bool = false) {
        let dt = max(0,elapsed)
        func approach(_ value: Double, _ target: Double, _ seconds: Double) -> Double {
            value + (target-value)*(1-exp(-dt/seconds))
        }
        levels.startle *= exp(-dt/0.82)
        levels.arousal = approach(levels.arousal,asleep ? 0.04 : playing ? 1 : 0.20,playing ? 0.75 : 3.0)
        levels.comfort = approach(levels.comfort,asleep ? 1 : quiet ? 0.84 : 0.55,asleep ? 4 : 14)
        levels.affection = approach(levels.affection,character.sociability,55)
        levels.curiosity = approach(levels.curiosity,character.curiosity,12)
        if quiet || asleep { levels.irritation *= exp(-dt/(asleep ? 2.6 : 5.9)) }
        levels.spaceRemaining = max(0,levels.spaceRemaining-dt)
    }

    mutating func contact(_ input: TouchInput, seconds dt: Double, stamina: Double,
                          memory: SocialMemory) {
        let liking = character.tolerance(for:input.zone ?? .back,comfort:levels.comfort)
        let tired = 1 + 0.65*(1-stamina)
        let permission = memory.invited ? 0.70 : 1
        let disturbance = memory.interrupted ? 1.32 : 1
        let pressure = (input.rough ? 0.37 : 0.087) * tired * permission * disturbance
        let repeated = 1+min(0.38,0.05*max(0,memory.touchSeconds-4))
        levels.irritation = min(1,levels.irritation + dt*pressure*repeated/(liking*(0.55+character.patience)))
        let pleasant = !input.rough && liking > 0.65 && levels.irritation < 0.52
        levels.affection = min(1,max(0,levels.affection + dt*(pleasant ? 0.081 : -0.046)))
        levels.comfort = min(1,max(0,levels.comfort + dt*(pleasant ? 0.115 : -0.14)))
        levels.arousal = min(1,levels.arousal + dt*(input.rough ? 0.51 : 0.036))
    }

    mutating func surprise() {
        levels.startle = 0.72+character.sensitivity
        levels.comfort *= 0.76
        levels.arousal = max(levels.arousal,0.74)
    }

    mutating func separate(chased: Bool, repeats: Int) {
        levels.wary = true
        levels.spaceRemaining = min(30,6+4*character.independence+(chased ? 3 : 0)+2*Double(min(8,max(0,repeats-1))))
        levels.irritation = max(levels.irritation,chased ? 0.96 : 0.74)
        levels.curiosity *= chased ? 0.42 : 0.72
        levels.comfort *= 0.77
    }
}
