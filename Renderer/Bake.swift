import Foundation
import Metal
import CoreGraphics
import ImageIO

private let side = 256
private let columns = 4
private let poses: [(name: String, count: Int, yaw: Float)] = [
    ("idle",32,0), ("walk",16,0), ("run",12,0), ("sniff",20,0.84),
    ("left",16,0.36), ("right",16,-0.36), ("both",20,0), ("yarn",16,0.85),
    ("roll",24,1.08), ("sleep",32,0.6), ("stretch",24,0.98), ("meow",28,0.24),
    ("dizzy",48,0.45), ("sit",32,0.59), ("purr",40,0), ("lie",32,0.6),
    ("creep",24,0), ("trot",16,0), ("sprint",12,0), ("brake",12,0),
    ("pivot",12,0), ("groom",192,0.21), ("loading",32,0.0), ("wake",42,0.6)
]

private func directional(_ pose: Int) -> Bool {
    pose < 3 || (16...20).contains(pose)
}

private struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

private extension KittenGPU {
    func export(_ url: URL, frames: [SIMD4<Float>], sample: Bool = false) throws {
        let width = columns * side, height = ((frames.count + columns - 1) / columns) * side
        let stride = width * 4
        var pixels = Data(count: height * stride)
        try pixels.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) in
            guard let base = raw.baseAddress else { throw Failure("Cannot allocate sheet") }
            for (index, frame) in frames.enumerated() {
                let offset = side * ((index / columns) * stride + (index % columns) * 4)
                try autoreleasepool { try render(frame, side: side, into: base.advanced(by: offset), rowBytes: stride) }
            }
            if sample {
                let p = base.assumingMemoryBound(to: UInt8.self)
                for i in Swift.stride(from: 0, to: raw.count, by: 4) {
                    let clear = 255 - Int(p[i+3])
                    for c in 0..<3 {
                        let bg = c == 2 ? 230 : 228
                        p[i+c] = UInt8(clamping: Int(p[i+c]) + (bg * clear + 127) / 255)
                    }
                    p[i+3] = 255
                }
            }
        }
        let info = CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue)
        guard let provider = CGDataProvider(data: pixels as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                  bytesPerRow: stride, space: space, bitmapInfo: info, provider: provider,
                  decode: nil, shouldInterpolate: false, intent: .defaultIntent),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)
        else { throw Failure("Cannot create \(url.path)") }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { throw Failure("Cannot save \(url.path)") }
        print(url.lastPathComponent)
        fflush(stdout)
    }
}

private func frame(_ pose: Int, _ view: Int, _ time: Float) -> SIMD4<Float> {
    let yaw = directional(pose) ? Float(view) * .pi / 8 : poses[pose].yaw
    return SIMD4(Float(pose), time, yaw, 4)
}

private func run() throws {
    let args = CommandLine.arguments
    guard args.count == 3 || (args.count == 4 && ["--sample", "--new", "--groom"].contains(args[3])) else {
        throw Failure("Usage: bake path/to/Cat.metal path/to/resources [--sample|--new|--groom]")
    }
    let baker = try KittenGPU(source: String(contentsOfFile: args[1], encoding: .utf8))
    let output = URL(fileURLWithPath: args[2], isDirectory: true)
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    if args.last == "--sample" {
        let samples = poses.indices.map { ($0, directional($0) && $0 != 0 ? 2 : 0) }
                       + [(0,2),(1,4),(1,7),(2,2),(16,4),(17,4),(18,4),(19,4),(20,4),(18,7)]
        try baker.export(output.appendingPathComponent("samples.png"),
                         frames: samples.map { frame($0.0, $0.1, 0.33) }, sample: true)
        return
    }
    for (pose, item) in poses.enumerated() {
        if args.last == "--new" && pose < 16 { continue }
        if args.last == "--groom" && item.name != "groom" { continue }
        for view in 0..<(directional(pose) ? 9 : 1) {
            let frames = (0..<item.count).map { frame(pose, view, Float($0) / Float(item.count)) }
            let url = output.appendingPathComponent("\(item.name)-\(view).png")
            try autoreleasepool { try baker.export(url, frames: frames) }
        }
    }
}

@main struct Bake {
    static func main() {
        do { try run() }
        catch { fputs("bake: \(error.localizedDescription)\n", stderr); exit(1) }
    }
}
