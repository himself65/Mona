import SwiftUI

/// Let AppKit deliver drawing on the main thread, just like the floating cat.
private struct LivePreview: NSViewRepresentable {
    let moment: Moment
    let bones: Bool

    final class Display: NSView {
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        var moment = Moment(pose:.idle,time:0,facingLeft:true)
        var bones = false
        override func draw(_ dirtyRect: NSRect) {
            guard let g = NSGraphicsContext.current?.cgContext else { return }
            LiveCat.shared.draw(moment,in:g,rect:bounds,showYarn:true,bones:bones)
        }
    }
    func makeNSView(context: Context) -> Display { Display(frame:.zero) }
    func updateNSView(_ view: Display, context: Context) {
        guard view.moment.pose != moment.pose || view.moment.time != moment.time ||
                view.moment.yaw != moment.yaw || view.bones != bones else { return }
        view.moment = moment
        view.bones = bones
        view.needsDisplay = true
    }
}

struct Gallery: View {
    let pet: Companion
    @State private var pose = Pose.walk
    @State private var direction = -2
    @State private var groomDirection = 0
    @State private var speed = 1.0
    @State private var playing = true
    @State private var bones = false
    @State private var offset = 0.0
    @State private var started = ProcessInfo.processInfo.systemUptime

    private var count: Int { pose.clip.frames }
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    // Open the wash facing the viewer without losing the walking angle.
    private var heading: Binding<Int> { pose == .groom ? $groomDirection : $direction }

    private func yaw(at time: Double) -> Double {
        let facing = heading.wrappedValue
        if pose == .groom && facing == 0 { return Pose.groomYaw }
        let start = Double(facing) * .pi / 4
        guard pose == .pivot else { return start }
        let u = min(1, max(0, (time / pose.clip.seconds - 0.15) / 0.7))
        let angle = start + (start <= 0 ? Double.pi : -Double.pi) * u * u * (3 - 2 * u)
        return atan2(sin(angle), cos(angle))
    }

    // Keep fractional frames across rate changes. Seeking and stepping always
    // land on whole frames, including the last frame of non-looping actions.
    private func position(at time: Double) -> Double {
        let elapsed = playing ? max(0, time - started) * speed : 0
        let frames = offset + elapsed * Double(count) / pose.clip.seconds
        return frames.truncatingRemainder(dividingBy: Double(count))
    }

    private func seek(_ index: Int, play: Bool = false) {
        offset = Double((index + count) % count) + 0.5
        started = now
        playing = play
    }

    var body: some View {
        VStack(spacing: 0) {
            TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !playing)) { _ in
                let frame = position(at: now)
                let index = Int(frame)
                let time = frame * pose.clip.seconds / Double(count)
                let angle = yaw(at: time)
                let m = Moment(pose:pose,time:time,facingLeft:angle < 0,yaw:angle)
                VStack(spacing: 0) {
                    LivePreview(moment:m,bones:bones)
                        .frame(width: 254, height: 254)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(pose.title)
                        .frame(width: 644)
                        .overlay(alignment: .leading) { rates }
                        .overlay(alignment: .trailing) { compass.padding(.trailing, 12) }
                    transport(index)
                    strip(index).padding(.top,12)
                }
            }
            .frame(width: 644, height: 380)

            VStack(spacing: 7) {
                actionRow(String(localized: "Daily"), [.idle, .walk, .run, .sit, .groom, .lie, .sleep, .wake])
                actionRow(String(localized: "Fun"), [.left, .right, .both, .dizzy, .purr, .stretch, .meow, .roll])
                actionRow(String(localized: "More"), [.creep, .trot, .sprint, .brake, .pivot, .sniff, .loading, .yarn])
            }
            .frame(width: 644)
            .padding(.top, 18)
            Spacer(minLength: 0)
        }
        .frame(width: 720, height: 528)
    }

    /// Show a stable page of eight consecutive frames. The last page overlaps
    /// the preceding one for clips whose length is not a multiple of eight.
    private func strip(_ index: Int) -> some View {
        let first = min(max(0, count-8), (index / 8) * 8)
        return HStack(spacing: 6) {
            ForEach(first..<min(first+8,count), id: \.self) { i in
                let t = (Double(i)+0.5)*pose.clip.seconds/Double(count)
                let angle = yaw(at:t)
                let sample = Moment(pose:pose,time:t,facingLeft:angle < 0,yaw:angle)
                Button { seek(i) } label: {
                    LivePreview(moment:sample,bones:bones)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .frame(width:66,height:66)
                        .frame(maxWidth:.infinity)
                        .frame(height:72)
                        .background(.white.opacity(index == i ? 1 : 0.52),in:RoundedRectangle(cornerRadius:12))
                        .overlay {
                            RoundedRectangle(cornerRadius:12)
                                .strokeBorder(index == i ? yellow : .clear,lineWidth:2.5)
                        }
                        .overlay(alignment:.topLeading) {
                            Text(String(format:"%02d",i+1))
                                .font(.system(size:9,weight:.semibold,design:.rounded).monospacedDigit())
                                .foregroundStyle(index == i ? graphite : graphite2)
                                .padding(.top,5).padding(.leading,7)
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(format: NSLocalizedString("Frame %ld", comment: ""), i+1))
                .accessibilityAddTraits(index == i ? .isSelected : [])
                .help(String(format: NSLocalizedString("Go to frame %ld", comment: ""), i+1))
            }
        }
        .frame(width:644,height:78)
    }

    private func actionRow(_ name: String, _ actions: [Pose]) -> some View {
        HStack(spacing: 7) {
            Text(name)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(graphite2)
                .frame(width: 40)
                .accessibilityAddTraits(.isHeader)
            ForEach(actions, id: \.self) { item in
                Button {
                    pose = item
                    seek(0, play: playing)
                    if item == .meow { pet.demo(.meow) }
                } label: {
                    Text(item.title)
                        .font(.system(size: 12, weight: item == pose ? .semibold : .medium))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                }
                .buttonStyle(GalleryPill(selected: item == pose))
                .accessibilityAddTraits(item == pose ? .isSelected : [])
            }
        }
    }

    private var rates: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text(pose.title)
                .font(.system(size: 23, weight: .bold))
                .padding(.leading, 3)
                .accessibilityAddTraits(.isHeader)
            Text(String(format: NSLocalizedString("%ld frames · %.2f s", comment: ""), count, pose.clip.seconds))
                .font(.system(size:12,weight:.medium,design:.rounded).monospacedDigit())
                .foregroundStyle(graphite2).padding(.leading,3).padding(.top,-7)
            HStack(spacing: 4) {
                ForEach([0.25, 0.5, 1.0, 2.0], id: \.self) { value in
                    let title = String(format:"%g×",value)
                    Button {
                        let instant = now
                        offset = position(at: instant)
                        started = instant
                        speed = value
                    } label: {
                        Text(title)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .frame(width: value == 0.25 ? 46 : 37, height: 27)
                    }
                    .buttonStyle(GalleryPill(selected: speed == value))
                    .accessibilityLabel(String(format: NSLocalizedString("Playback speed %@", comment: ""), title))
                    .accessibilityAddTraits(speed == value ? .isSelected : [])
                }
            }
            Toggle(String(localized: "Show skeleton"),isOn:$bones)
                .toggleStyle(.switch).controlSize(.small).fixedSize()
                .font(.system(size:12,weight:.medium))
                .padding(.leading,3)
        }
    }

    private var compass: some View {
        Grid(horizontalSpacing: 5, verticalSpacing: 5) {
            GridRow {
                arrow(-3, "up.left", String(localized: "Up left"))
                arrow(4, "up", String(localized: "Up"))
                arrow(3, "up.right", String(localized: "Up right"))
            }
            GridRow {
                arrow(-2, "left", String(localized: "Left"))
                Circle().fill(graphite2.opacity(0.5)).frame(width: 5, height: 5)
                    .accessibilityHidden(true)
                arrow(2, "right", String(localized: "Right"))
            }
            GridRow {
                arrow(-1, "down.left", String(localized: "Down left"))
                arrow(0, "down", String(localized: "Down"))
                arrow(1, "down.right", String(localized: "Down right"))
            }
        }
    }

    private func arrow(_ value: Int, _ symbol: String, _ title: String) -> some View {
        let selected = value == heading.wrappedValue
        return Button { heading.wrappedValue = value } label: {
            Image(systemName: "arrow." + symbol)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 31, height: 31)
        }
        .buttonStyle(GalleryPill(selected: selected))
        .accessibilityLabel(String(format: NSLocalizedString("Facing %@", comment: ""), title))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(String(format: NSLocalizedString("Facing %@", comment: ""), title))
    }

    private func transport(_ index: Int) -> some View {
        HStack(spacing: 14) {
            HStack(spacing: 3) {
                stepButton(-1, index: index)
                Button {
                    let instant = now
                    offset = position(at: instant)
                    started = instant
                    playing.toggle()
                } label: {
                    Image(systemName: playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(graphite, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.space, modifiers: [])
                .accessibilityLabel(playing ? String(localized: "Pause animation") : String(localized: "Play animation"))
                .help(playing ? String(localized: "Pause (Space)") : String(localized: "Play (Space)"))
                stepButton(1, index: index)
            }
            Slider(value: Binding(
                get: { Double(index) },
                set: { seek(Int($0.rounded())) }
            ), in: 0...Double(count - 1), step: 1) { editing in
                if editing && playing { seek(index) }
            }
            .controlSize(.small)
            .tint(yellow)
            .accessibilityLabel(String(localized: "Animation progress"))
            .accessibilityValue(String(format: NSLocalizedString("Frame %ld of %ld", comment: ""), index + 1, count))
            Text(String(format: "%02d / %02d", index + 1, count))
                .font(.system(size: 13, weight: .medium, design: .rounded).monospacedDigit())
                .foregroundStyle(graphite2)
                .frame(width: count >= 100 ? 76 : 59, alignment: .trailing)
                .accessibilityHidden(true)
        }
        .frame(width: 644, height: 36)
    }

    private func stepButton(_ delta: Int, index: Int) -> some View {
        let back = delta < 0
        return Button { seek(index + delta) } label: {
            Image(systemName: back ? "backward.frame.fill" : "forward.frame.fill")
                .font(.system(size: 13, weight: .medium))
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(back ? .leftArrow : .rightArrow, modifiers: [])
        .accessibilityLabel(back ? String(localized: "Previous frame") : String(localized: "Next frame"))
        .help(back ? String(localized: "Previous frame (←)") : String(localized: "Next frame (→)"))
    }
}

private struct GalleryPill: ButtonStyle {
    let selected: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(selected ? graphite : graphite2)
            .background(selected ? yellow : .white, in: Capsule())
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.65 : 1)
    }
}
