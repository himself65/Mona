import SwiftUI

extension Mood {
    var title: String {
        switch self {
        case .relaxed: return String(localized: "Relaxed")
        case .curious: return String(localized: "Curious")
        case .playful: return String(localized: "Playful")
        case .affectionate: return String(localized: "Affectionate")
        case .content: return String(localized: "Content")
        case .annoyed: return String(localized: "Annoyed")
        case .avoiding: return String(localized: "Needs space")
        case .startled: return String(localized: "Startled")
        case .fleeing: return String(localized: "Running away")
        case .distant: return String(localized: "Wants quiet")
        case .sleepy: return String(localized: "Sleepy")
        case .sleeping: return String(localized: "Asleep")
        }
    }

    var symbol: String {
        switch self {
        case .relaxed, .content: return "face.smiling"
        case .curious: return "eye"
        case .playful: return "sparkles"
        case .affectionate: return "heart.fill"
        case .annoyed, .startled: return "exclamationmark.circle"
        case .avoiding, .fleeing, .distant: return "arrow.left.and.right"
        case .sleepy, .sleeping: return "moon.zzz.fill"
        }
    }
}

private extension Intent {
    var title: String {
        switch self {
        case .follow: return String(localized: "Following")
        case .inspect: return String(localized: "Looking closer")
        case .enjoy: return String(localized: "Enjoying pets")
        case .warn: return String(localized: "Tail flick")
        case .sidestep: return String(localized: "Stepping aside")
        case .flee: return String(localized: "Fleeing")
        case .alone: return String(localized: "Taking a break")
        case .watch: return String(localized: "Watching")
        case .returnToOwner: return String(localized: "Coming back")
        case .invite: return String(localized: "Asking for pets")
        case .startle: return String(localized: "Flinching")
        case .play: return String(localized: "Playing")
        case .lounge: return String(localized: "Lounging")
        case .ignore: return String(localized: "Looking away")
        }
    }
}

private extension TouchZone {
    var title: String {
        switch self {
        case .forehead: return String(localized: "Forehead")
        case .cheek: return String(localized: "Cheek")
        case .chin: return String(localized: "Chin")
        case .ears: return String(localized: "Ears")
        case .back: return String(localized: "Back")
        case .belly: return String(localized: "Belly")
        case .tail: return String(localized: "Tail")
        case .feet: return String(localized: "Paws")
        }
    }
}

/// Read the same throttled snapshot as the Play toolbar. Only the explicit
/// launch argument reveals the underlying drives and timers.
struct SocialInspector: View {
    static let enabled = CommandLine.arguments.contains("--inspect-mood")
    static let pettingTip = String(localized: "Stroke Teemo’s head with the pointer. Pause if the tail flicks.")
    let status: SocialStatus

    private func seconds(_ value: Double) -> String {
        String(format:NSLocalizedString("%.1f s",comment:""),value)
    }

    private func field(_ label: String, _ value: String) -> some View {
        VStack(alignment:.leading,spacing:1) {
            Text(label).font(.system(size:10,weight:.medium)).foregroundStyle(graphite2)
            Text(value).font(.system(size:11,weight:.semibold)).monospacedDigit()
        }
        .lineLimit(1).minimumScaleFactor(0.85)
        .frame(maxWidth:.infinity,alignment:.leading)
        .accessibilityElement(children:.combine)
    }

    private func level(_ label: String, _ value: Double) -> some View {
        field(label, value.formatted(.percent.precision(.fractionLength(0))))
    }

    var body: some View {
        let levels = status.levels
        VStack(spacing:5) {
            HStack(spacing:4) {
                field(String(localized: "Mood"),status.mood.title)
                field(String(localized: "Intent"),status.snacking ? String(localized: "Snack time") : status.intent.title)
                field(String(localized: "Time in state"),seconds(status.seconds))
                field(String(localized: "Touch zone"),status.zone?.title ?? "—")
                field(String(localized: "Petting"),seconds(status.touchSeconds))
                field(String(localized: "Retreats"),String(status.retreats))
                field(String(localized: "Wary"),levels.wary ? String(localized: "Yes") : String(localized: "No"))
            }
            Divider()
            HStack(spacing:4) {
                level(String(localized: "Affection"),levels.affection)
                level(String(localized: "Curiosity"),levels.curiosity)
                level(String(localized: "Irritation"),levels.irritation)
                level(String(localized: "Arousal"),levels.arousal)
                level(String(localized: "Comfort"),levels.comfort)
                level(String(localized: "Startle"),levels.startle)
                field(String(localized: "Quiet time left"),seconds(levels.spaceRemaining))
            }
        }
        .frame(width:636)
        .padding(.vertical,7).padding(.horizontal,13)
        .background(.white.opacity(0.68),in:RoundedRectangle(cornerRadius:14))
    }
}
