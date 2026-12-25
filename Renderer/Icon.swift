import Foundation
import CoreGraphics
import ImageIO

// Run `swift Renderer/Icon.swift Resources` after baking the idle animation.
private let space = CGColorSpace(name: CGColorSpace.sRGB)!
private func rgb(_ value: Int, _ opacity: CGFloat = 1) -> CGColor {
    let c = [16, 8, 0].map { CGFloat((value >> $0) & 255) / 255 }
    return CGColor(colorSpace: space, components: c + [opacity])!
}

private func artwork(_ cat: CGImage, size: Int) -> CGImage {
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 4 * size,
                        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let k = CGFloat(size) / 1024
    ctx.scaleBy(x: k, y: k)
    ctx.interpolationQuality = .high
    let plate = CGMutablePath()
    plate.move(to: CGPoint(x: 512, y: 100))
    // Continuous, gently rounded corners and a transparent safety margin.
    for i in 0..<4 {
        let transform = CGAffineTransform(translationX: 512, y: 512)
            .rotated(by: CGFloat(i) * .pi / 2).translatedBy(x: -512, y: -512)
        plate.addLine(to: CGPoint(x: 637, y: 100), transform: transform)
        plate.addCurve(to: CGPoint(x: 866, y: 158), control1: CGPoint(x: 750, y: 100),
                       control2: CGPoint(x: 818, y: 110), transform: transform)
        plate.addCurve(to: CGPoint(x: 924, y: 387), control1: CGPoint(x: 914, y: 206),
                       control2: CGPoint(x: 924, y: 274), transform: transform)
        plate.addLine(to: CGPoint(x: 924, y: 512), transform: transform)
    }
    plate.closeSubpath()
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12*k), blur: 23*k, color: rgb(0x1C2347, 0.35))
    ctx.addPath(plate)
    ctx.setFillColor(rgb(0x737DAB))
    ctx.fillPath()
    ctx.restoreGState()
    ctx.addPath(plate)
    ctx.clip()
    let gradient = CGGradient(colorsSpace: space, colors: [rgb(0xAFBCE4), rgb(0x8593C7), rgb(0x6571A3)] as CFArray,
                              locations: [0, 0.57, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 390, y: 933), end: CGPoint(x: 622, y: 99),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.setStrokeColor(rgb(0xFFFFFF, 0.38))
    ctx.setLineWidth(7)
    ctx.addPath(plate)
    ctx.strokePath()
    let scale: CGFloat = 4.28
    // The chosen frame's silhouette is centered near (112, 135) in top-left coordinates.
    let dest = CGRect(x: 501 - scale*112, y: 516 - scale*(256-135), width: scale*256, height: scale*256)
    ctx.setShadow(offset: CGSize(width: 0, height: -17*k), blur: 24*k, color: rgb(0x322544, 0.35))
    ctx.draw(cat, in: dest)
    return ctx.makeImage()!
}

private func run() throws {
    let files = FileManager.default
    let resources = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "Resources", isDirectory: true)
    let atlas = resources.appendingPathComponent("idle-1.png")
    let icon = resources.appendingPathComponent("Teemo.icns")
    let scratch = files.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".iconset")
    try files.createDirectory(at: scratch, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: scratch) }
    let i = 26
    let tile = CGRect(x: i % 4 * 256, y: i / 4 * 256, width: 256, height: 256)
    guard let source = CGImageSourceCreateWithURL(atlas as CFURL, nil),
          let sheet = CGImageSourceCreateImageAtIndex(source, 0, nil),
          let cat = sheet.cropping(to: tile) else { throw CocoaError(.fileReadCorruptFile) }
    for points in [16, 32, 128, 256, 512] {
        for density in 1...2 {
            let suffix = density == 1 ? "" : "@2x"
            let file = scratch.appendingPathComponent("icon_\(points)x\(points)\(suffix).png")
            guard let out = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil)
            else { throw CocoaError(.fileWriteUnknown) }
            CGImageDestinationAddImage(out, artwork(cat, size: points * density), nil)
            guard CGImageDestinationFinalize(out) else { throw CocoaError(.fileWriteUnknown) }
        }
    }
    let pack = Process()
    pack.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    pack.arguments = ["-c", "icns", "-o", icon.path, scratch.path]
    try pack.run()
    pack.waitUntilExit()
    guard pack.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
    print(icon.path)
}

do { try run() }
catch { fputs("Icon: \(error.localizedDescription)\n", stderr); exit(1) }
