import AppKit
import CryptoKit

enum PointerKind: String, CaseIterable {
    case arrow, text, link, help, crosshair, openHand, closedHand, resize, forbidden, copy, move, unknown
}

/// Inspect only the image and hotspot that AppKit provides for the system
/// pointer. No screen stream, synthetic events, permission checks or windows.
@MainActor
final class CursorSense {
    private let read: () -> NSCursor?
    private static let helpKey = "teemo.learnedHelpCursor.v1"
    private let defaults: UserDefaults
    private var helpSignatures: Set<Data>
    var hasLearnedHelp: Bool { !helpSignatures.isEmpty }
    private var lastPoll: Double?
    private var lastKind = PointerKind.unknown
    private var lastStamp: Stamp?
    private var lastMatch = PointerKind.unknown
    private var appearance: NSAppearance.Name?
    private lazy var references = Self.catalogue()
    private var rendered: [ObjectIdentifier:[Stamp]] = [:]

    init(read: @escaping () -> NSCursor? = { NSCursor.currentSystem },
         defaults: UserDefaults = .standard) {
        self.read = read
        self.defaults = defaults
        let stored = defaults.array(forKey:Self.helpKey) as? [Data] ?? []
        helpSignatures = Set(stored.filter { $0.count == SHA256.byteCount }.prefix(10))
    }

    /// Called explicitly at the end of the user's countdown. Read afresh:
    /// the last throttled sample can still represent the button they clicked.
    func learnHelp() -> Bool {
        guard let cursor = read(), let input = stamp(cursor), match(input) == nil,
              !helpSignatures.contains(input.signature) else { return false }
        var signatures: Set<Data> = [input.signature]
        // Store digests for available display scales, never the pointer image.
        for case let rep as NSBitmapImageRep in cursor.image.representations.prefix(9) {
            if let image = rep.cgImage, let variant = Stamp(image,input.geometry),
               match(variant) == nil { signatures.insert(variant.signature) }
        }
        defaults.set(Array(signatures),forKey:Self.helpKey)
        helpSignatures = signatures
        lastPoll = nil
        lastStamp = nil
        return true
    }

    func forgetHelp() {
        defaults.removeObject(forKey:Self.helpKey)
        helpSignatures.removeAll()
        lastPoll = nil
        lastStamp = nil
    }

    func sample(now: Double) -> PointerKind {
        guard now.isFinite else { return .unknown }
        if let t = lastPoll, now>=t && now-t < 1.0/15-1e-8 { return lastKind }
        lastPoll = now
        // currentSystem can be nil, and Apple may retire it. NSCursor.current
        // belongs to Teemo and would misreport the pointer in other apps.
        lastKind = classify(read())
        return lastKind
    }

    /// Match native cursors and equivalent bitmaps from other processes.
    /// Object identity, image names and point dimensions alone are unreliable.
    func classify(_ cursor: NSCursor?) -> PointerKind {
        guard let cursor, let input = stamp(cursor) else { return .unknown }
        if input == lastStamp { return lastMatch }
        let result = match(input) ?? (hasLearnedHelp && helpSignatures.contains(input.signature) ? .help : .unknown)
        lastStamp = input
        lastMatch = result
        return result
    }

    private func stamp(_ cursor: NSCursor) -> Stamp? {
        guard let geometry = Geometry(cursor) else { return nil }
        let mode = NSApp?.effectiveAppearance.name
        if mode != appearance {
            appearance = mode
            rendered.removeAll(keepingCapacity:true)
            lastStamp = nil
        }
        guard let image = cursor.image.cgImage(forProposedRect:nil,context:nil,hints:nil) else { return nil }
        return Stamp(image,geometry)
    }

    /// nil indicates a custom shape. .unknown denotes a known AppKit shape
    /// without a reaction, which must also be refused when learning help.
    private func match(_ input: Stamp) -> PointerKind? {
        var scores: [PointerKind:Double] = [:]
        for item in references where item.geometry.accepts(input.geometry) {
            let id = ObjectIdentifier(item.cursor)
            if rendered[id] == nil {
                // A 1x display and a Retina display may render thin lines
                // differently. Keep only the small, normalized templates.
                var stamps: [Stamp] = []
                for case let rep as NSBitmapImageRep in item.cursor.image.representations {
                    if let image = rep.cgImage, let stamp = Stamp(image,item.geometry) {
                        stamps.append(stamp)
                    }
                }
                if stamps.isEmpty, let cg = item.cursor.image.cgImage(forProposedRect:nil,context:nil,hints:nil),
                   let stamp = Stamp(cg,item.geometry) { stamps.append(stamp) }
                rendered[id] = stamps
            }
            for ref in rendered[id] ?? [] {
                // Drag badges can share an identical silhouette. In particular
                // copy, remove and forbidden must compare the glyph inside.
                let badge = item.kind == .copy || item.kind == .forbidden || item.kind == .unknown
                let d = input.difference(ref,checkBadge:badge)
                if d == 0 { return item.kind }
                scores[item.kind] = min(scores[item.kind] ?? .infinity,d)
            }
        }
        guard let best = scores.min(by:{ $0.value<$1.value }), best.value<0.16,
              !scores.contains(where:{ $0.key != best.key && $0.value-best.value<0.012 })
        else { return nil }
        return best.key
    }

    private struct Geometry: Equatable {
        let aspect, x, y: Double

        init?(_ cursor: NSCursor) {
            let size = cursor.image.size, p = cursor.hotSpot
            guard size.width.isFinite, size.height.isFinite, size.width>0, size.height>0,
                  (0...size.width).contains(p.x), (0...size.height).contains(p.y) else { return nil }
            aspect = size.width/size.height
            x = p.x/size.width
            y = p.y/size.height
        }

        func accepts(_ other: Geometry) -> Bool {
            abs(aspect-other.aspect)<0.06*aspect && hypot(x-other.x,y-other.y)<0.065
        }
    }

    private struct Stamp: Equatable {
        let geometry: Geometry
        let pixels: [UInt8]
        let area: Int

        var signature: Data {
            var digest = SHA256()
            let geometryBytes = [geometry.x,geometry.y,min(3.9,geometry.aspect)].map { UInt8(($0*64).rounded()) }
            digest.update(data:geometryBytes)
            digest.update(data:pixels)
            return Data(digest.finalize())
        }

        init?(_ image: CGImage, _ shape: Geometry) {
            let n = 36
            var bytes = [UInt8](repeating:0,count:n*n*4)
            let options = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            let ok = bytes.withUnsafeMutableBytes { buffer -> Bool in
                guard let space = CGColorSpace(name:CGColorSpace.sRGB),
                      let c = CGContext(data:buffer.baseAddress,width:n,height:n,bitsPerComponent:8,
                                        bytesPerRow:n*4,space:space,bitmapInfo:options) else { return false }
                c.interpolationQuality = .high
                c.draw(image,in:CGRect(x:0,y:0,width:n,height:n))
                return true
            }
            guard ok else { return nil }
            geometry = shape
            pixels = bytes
            area = stride(from:3,to:bytes.count,by:4).reduce(0) { $0+Int(bytes[$1]) }
            guard area>4*255 else { return nil }
        }

        func difference(_ ref: Stamp, checkBadge: Bool) -> Double {
            if pixels == ref.pixels { return 0 }
            var mask = 0, color = 0
            for i in stride(from:0,to:pixels.count,by:4) {
                mask += abs(Int(pixels[i+3])-Int(ref.pixels[i+3]))
                for k in i...i+2 { color += abs(Int(pixels[k])-Int(ref.pixels[k])) }
            }
            let scale = Double(max(area,ref.area))
            let shape = Double(mask)/scale
            let ink = Double(color)/(scale*3)
            // Inverted or tinted pointers can still have the same outline.
            return shape + 0.55 * (checkBadge ? ink : min(ink,0.12))
        }
    }

    private struct Reference {
        let cursor: NSCursor
        let kind: PointerKind
        let geometry: Geometry
    }

    private static func catalogue() -> [Reference] {
        var list: [(NSCursor,PointerKind)] = [
            (.arrow,.arrow),(.iBeam,.text),(.iBeamCursorForVerticalLayout,.text),
            (.pointingHand,.link),(.dragLink,.link),(.crosshair,.crosshair),
            (.openHand,.openHand),(.closedHand,.closedHand),
            (.operationNotAllowed,.forbidden),(.dragCopy,.copy),
            // Negative references prevent an unsupported badge from being
            // mistaken for a similar supported one.
            (.contextualMenu,.unknown),(.disappearingItem,.unknown)
        ]
        if #available(macOS 15,*) {
            list += [(.zoomIn,.resize),(.zoomOut,.resize),
                     (.columnResize,.resize),(.rowResize,.resize),
                     (.columnResize(directions:.left),.resize),(.columnResize(directions:.right),.resize),
                     (.rowResize(directions:.up),.resize),(.rowResize(directions:.down),.resize)]
            for edge: NSCursor.FrameResizePosition in [.top,.bottom,.left,.right,.topLeft,.topRight,.bottomLeft,.bottomRight] {
                list += [(.frameResize(position:edge,directions:.all),.resize),
                         (.frameResize(position:edge,directions:.inward),.resize),
                         (.frameResize(position:edge,directions:.outward),.resize)]
            }
        } else {
            list += [(.resizeLeft,.resize),(.resizeRight,.resize),(.resizeLeftRight,.resize),
                     (.resizeUp,.resize),(.resizeDown,.resize),(.resizeUpDown,.resize)]
        }
        // No public NSCursor template for help or move. Reserve these for
        // explicit contextual information instead of guessing from an arrow.
        return list.compactMap { cursor,kind in
            guard let geometry = Geometry(cursor) else { return nil }
            return Reference(cursor:cursor,kind:kind,geometry:geometry)
        }
    }
}
