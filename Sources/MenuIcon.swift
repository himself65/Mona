import AppKit

enum MenuIcon {
    // Points measured from the top left. The eyes and nose are transparent
    // so the menu bar can tint the face against any wallpaper.
    static func path() -> CGPath {
        let face = CGMutablePath()
        face.move(to: CGPoint(x: 1.6, y: 7.2))
        face.addCurve(to: CGPoint(x: 1.8, y: 1.8),
                      control1: CGPoint(x: 1.3, y: 5.1), control2: CGPoint(x: 1.4, y: 2.7))
        face.addQuadCurve(to: CGPoint(x: 3.2, y: 1.45), control: CGPoint(x: 2.2, y: 0.7))
        face.addLine(to: CGPoint(x: 6.5, y: 4.1))
        face.addQuadCurve(to: CGPoint(x: 11.5, y: 4.1), control: CGPoint(x: 9, y: 3.45))
        face.addLine(to: CGPoint(x: 14.8, y: 1.45))
        face.addQuadCurve(to: CGPoint(x: 16.2, y: 1.8), control: CGPoint(x: 15.8, y: 0.7))
        face.addCurve(to: CGPoint(x: 16.4, y: 7.2),
                      control1: CGPoint(x: 16.6, y: 2.7), control2: CGPoint(x: 16.7, y: 5.1))
        face.addCurve(to: CGPoint(x: 9, y: 16.8),
                      control1: CGPoint(x: 19.5, y: 13.1), control2: CGPoint(x: 14.9, y: 16.8))
        face.addCurve(to: CGPoint(x: 1.6, y: 7.2),
                      control1: CGPoint(x: 3.1, y: 16.8), control2: CGPoint(x: -1.5, y: 13.1))
        face.closeSubpath()
        for x: CGFloat in [4.25, 11.25] {
            face.addEllipse(in: CGRect(x: x, y: 8, width: 2.5, height: 3))
        }
        face.move(to: CGPoint(x: 8.2, y: 11.5))
        face.addLine(to: CGPoint(x: 9.8, y: 11.5))
        face.addQuadCurve(to: CGPoint(x: 10.1, y: 12.2), control: CGPoint(x: 10.6, y: 11.5))
        face.addLine(to: CGPoint(x: 9.4, y: 13))
        face.addQuadCurve(to: CGPoint(x: 8.6, y: 13), control: CGPoint(x: 9, y: 13.4))
        face.addLine(to: CGPoint(x: 7.9, y: 12.2))
        face.addQuadCurve(to: CGPoint(x: 8.2, y: 11.5), control: CGPoint(x: 7.4, y: 11.5))
        face.closeSubpath()
        return face
    }

    static func image() -> NSImage {
        let icon = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.addPath(path())
            context.fillPath(using: .evenOdd)
            return true
        }
        icon.isTemplate = true
        icon.accessibilityDescription = "Teemo"
        return icon
    }
}
