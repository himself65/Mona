import SwiftUI

/// An on-demand rehearsal. It shares the desktop paths, screen clipping and
/// Metal poses, without activating Bonjour or sending synthetic mouse events.
struct EdgePreview: View {
    @State private var right = false
    @State private var started: Double?
    private static let display = CGRect(x:0,y:0,width:134,height:78)
    private static let side = 62.0

    var body: some View {
        HStack(spacing:22) {
            TimelineView(.animation(minimumInterval:1.0/60,paused:started == nil)) { _ in
                let f = sample()
                HStack(spacing:12) {
                    monitor(warm:true,frame:f.onRight ? nil:f.frame)
                    monitor(warm:false,frame:f.onRight ? f.frame:nil)
                }
            }.accessibilityHidden(true)
            Button {
                if started == nil { started = ProcessInfo.processInfo.systemUptime }
            } label: {
                Label(String(localized: "Try a Jump"),systemImage:right ? "arrow.left":"arrow.right")
                    .font(.system(size:12,weight:.semibold))
                    .padding(.horizontal,14).frame(height:30)
                    .background(.white.opacity(0.93),in:Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Preview Teemo jumping between screens"))
            .help(String(localized: "Preview a jump without pairing"))
            .disabled(started != nil)
        }
        .task(id:started) {
            guard let started else { return }
            let seconds = max(0,1.42-(ProcessInfo.processInfo.systemUptime-started))
            try? await Task.sleep(for:.seconds(seconds))
            if !Task.isCancelled { right.toggle(); self.started = nil }
        }
    }

    private func monitor(warm:Bool,frame:EdgeFrame?) -> some View {
        let colors: [Color] = warm ?
            [Color(red:1,green:0.79,blue:0.49),Color(red:0.92,green:0.39,blue:0.44)] :
            [Color(red:0.42,green:0.88,blue:0.89),Color(red:0.20,green:0.43,blue:0.85)]
        let screen = RoundedRectangle(cornerRadius:8,style:.continuous)
        return ZStack {
            LinearGradient(colors:colors,startPoint:.topLeading,endPoint:.bottomTrailing)
            Ellipse().fill(.white.opacity(0.15)).frame(width:192,height:74)
                .rotationEffect(.degrees(warm ? 16:-16)).offset(y:42)
            Ellipse().fill(.black.opacity(0.09)).frame(width:174,height:70)
                .rotationEffect(.degrees(warm ? -12:12)).offset(y:54)
            if let frame { Rehearsal(frame:frame,size:Self.side).frame(width:134,height:78) }
        }
        .frame(width:134,height:78)
        .clipShape(screen).overlay(screen.strokeBorder(graphite,lineWidth:2.5))
    }

    private func sample() -> (onRight:Bool,frame:EdgeFrame) {
        let s = Self.display, size = Self.side
        let edge:DisplayEdge = right ? .left:.right
        let seam = CGPoint(x:s.midX,y:size/2+1)
        let position = CGPoint(x:right ? size*1.39:s.width-size*1.39,y:seam.y)
        let pose = Moment(pose:.idle,time:0.53,facingLeft:!right,yaw:right ? 1.08:-1.08)
        let carry = Motion().carry
        guard let started else {
            return (right,EdgeFrame(screen:s,visible:s,center:position,moment:pose,carry:carry))
        }
        let t = (ProcessInfo.processInfo.systemUptime-started)*0.85
        let run = EdgePath(outOf:s,visible:s,edge:edge,at:seam,now:0,size:size,
                           position:position,moment:pose,carry:carry)
        if t<run.duration { return (right,run.sample(t)) }
        let jump = EdgePath(into:s,visible:s,edge:edge.opposite,at:seam,now:run.duration,
                            size:size,carry:carry)
        if t<jump.duration+run.duration { return (!right,jump.sample(t)) }
        let turn = min(1,(t-run.duration-jump.duration)/0.16)
        let facing = (right ? -1.0:1.0) * (Double.pi/2+(1.08-Double.pi/2)*turn*turn*(3-2*turn))
        let settled = Moment(pose:.idle,time:0.53,facingLeft:right,yaw:facing)
        return (!right,EdgeFrame(screen:s,visible:s,center:jump.end,moment:settled,carry:carry))
    }
}

private struct Rehearsal: NSViewRepresentable {
    let frame: EdgeFrame
    let size: Double
    final class Artwork: NSView {
        override var isFlipped: Bool { true }
        var sample: EdgeFrame?
        var side = 62.0
        override func draw(_ dirtyRect:NSRect) {
            guard let sample, let g = NSGraphicsContext.current?.cgContext else { return }
            let viewport = EdgeViewport(frame:sample,size:side)
            let panel = viewport.panel
            g.saveGState()
            g.translateBy(x:panel.minX,y:bounds.height-panel.maxY)
            g.clip(to:CGRect(origin:.zero,size:panel.size))
            LiveCat.shared.draw(sample.moment,in:g,rect:viewport.artwork)
            g.restoreGState()
        }
    }
    func makeNSView(context:Context) -> Artwork { Artwork(frame:.zero) }
    func updateNSView(_ view:Artwork,context:Context) {
        view.sample = frame
        view.side = size
        view.needsDisplay = true
    }
}
