import AppKit

/// Standalone AppKit tests. No window, pointer manipulation or screen access.
@main @MainActor struct CursorTests {
    static func check(_ ok: Bool, _ detail: @autoclosure () -> String, line: Int = #line) {
        if !ok {
            print("CursorTests failed at \(line): \(detail())")
            exit(1)
        }
    }

    static var references: [(NSCursor,PointerKind)] {
        var items: [(NSCursor,PointerKind)] = [
            (.arrow,.arrow),(.iBeam,.text),(.iBeamCursorForVerticalLayout,.text),
            (.pointingHand,.link),(.dragLink,.link),(.crosshair,.crosshair),
            (.openHand,.openHand),(.closedHand,.closedHand),
            (.dragCopy,.copy),(.operationNotAllowed,.forbidden),
            (.contextualMenu,.unknown),(.disappearingItem,.unknown),
            (.resizeLeft,.resize),(.resizeRight,.resize),(.resizeLeftRight,.resize),
            (.resizeUp,.resize),(.resizeDown,.resize),(.resizeUpDown,.resize)
        ]
        if #available(macOS 15,*) {
            items += [(.zoomIn,.resize),(.zoomOut,.resize),
                      (.columnResize,.resize),(.columnResize(directions:.left),.resize),
                      (.columnResize(directions:.right),.resize),(.rowResize,.resize),
                      (.rowResize(directions:.up),.resize),(.rowResize(directions:.down),.resize)]
            for p: NSCursor.FrameResizePosition in [.left,.right,.top,.bottom,.topLeft,.topRight,.bottomLeft,.bottomRight] {
                items += [(.frameResize(position:p,directions:.all),.resize),
                          (.frameResize(position:p,directions:.inward),.resize),
                          (.frameResize(position:p,directions:.outward),.resize)]
            }
        }
        return items
    }

    static func clone(_ cursor: NSCursor, bitmap: CGImage, scale: CGFloat) -> NSCursor {
        let s = cursor.image.size
        let image = NSImage(cgImage:bitmap,size:CGSize(width:s.width*scale,height:s.height*scale))
        let h = cursor.hotSpot
        return NSCursor(image:image,hotSpot:CGPoint(x:h.x*scale,y:h.y*scale))
    }

    static func appearanceChecks(_ reader: CursorSense) {
        let saved = NSApp.appearance
        defer { NSApp.appearance = saved }
        for name: NSAppearance.Name in [.aqua,.darkAqua] {
            NSApp.appearance = NSAppearance(named:name)
            NSApp.effectiveAppearance.performAsCurrentDrawingAppearance {
                for (cursor,expected) in references {
                    check(reader.classify(cursor) == expected,"appearance \(name), expected \(expected)")
                }
            }
        }
        // Simulate an accessibility tint while leaving all system settings alone.
        for (cursor,kind) in references.prefix(8) {
            let bitmap = cursor.image.cgImage(forProposedRect:nil,context:nil,hints:nil)!
            let c = CGContext(data:nil,width:bitmap.width,height:bitmap.height,bitsPerComponent:8,
                              bytesPerRow:0,space:CGColorSpace(name:CGColorSpace.sRGB)!,
                              bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
            let rect = CGRect(x:0,y:0,width:bitmap.width,height:bitmap.height)
            c.draw(bitmap,in:rect)
            c.setBlendMode(.sourceIn)
            c.setFillColor(red:0.4,green:0.2,blue:0.8,alpha:1)
            c.fill(rect)
            let tinted = clone(cursor,bitmap:c.makeImage()!,scale:2)
            check(reader.classify(tinted) == kind,"tinted \(kind)")
        }
    }

    static func custom(_ style: Int = 0) -> NSCursor {
        // A tiny question mark or an unrelated shape with the same geometry.
        let c = CGContext(data:nil,width:64,height:64,bitsPerComponent:8,bytesPerRow:0,
                          space:CGColorSpace(name:CGColorSpace.sRGB)!,
                          bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        if style == 0 {
            c.setStrokeColor(gray:0.4,alpha:1)
            c.setLineCap(.round)
            c.setLineWidth(6)
            c.move(to:CGPoint(x:17,y:45))
            c.addCurve(to:CGPoint(x:32,y:30),control1:CGPoint(x:23,y:67),control2:CGPoint(x:65,y:47))
            c.addLine(to:CGPoint(x:32,y:20))
            c.strokePath()
            c.fillEllipse(in:CGRect(x:29,y:6,width:6,height:6))
        } else if style == 1 {
            c.fill(CGRect(x:8,y:6,width:28,height:50))
        }
        let image = NSImage(cgImage:c.makeImage()!,size:NSSize(width:32,height:32))
        return NSCursor(image:image,hotSpot:NSPoint(x:15,y:16))
    }

    static func main() throws {
        // NSApplication needs a Quartz session. A VM's virtual display is
        // fine, so test the capability instead of checking a CI variable.
        guard CGSessionCopyCurrentDictionary() != nil else {
            print("SKIP native AppKit cursors: no Quartz GUI session")
            exit(77)
        }
        var displays: UInt32 = 0
        let status = CGGetActiveDisplayList(0,nil,&displays)
        check(status == .success,"display query failed (\(status.rawValue))")
        guard displays > 0 else {
            print("SKIP native AppKit cursors: no active display")
            exit(77)
        }
        _ = NSApplication.shared
        // Rebuild a cursor from scratch in a new process. This also exercises
        // the persisted signature without keeping any identity or image data.
        let args = CommandLine.arguments
        if args.count == 3 && args[1] == "--verify-help" {
            let d = UserDefaults(suiteName:args[2])!
            let reader = CursorSense(read:{ custom() },defaults:d)
            check(reader.hasLearnedHelp && reader.sample(now:0) == .help,"cross-process help")
            return
        }
        let suite = "com.balbalnom.teemo.CursorTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        var current: NSCursor?
        var reads = 0
        let reader = CursorSense(read:{ reads+=1; return current },defaults:defaults)
        check(reader.sample(now:0) == .unknown && !reader.learnHelp(),"nil cursor")
        current = .arrow
        check(reader.sample(now:0.03) == .unknown && reads == 2,"unthrottled poll")
        check(reader.sample(now:0.07) == .arrow && reads == 3,"missed poll")
        current = .iBeam
        check(reader.sample(now:0.01) == .text,"clock reset")
        let known = references
        var clones = 0
        for (i,item) in known.enumerated() {
            let (cursor,expected) = item
            current = cursor
            check(reader.classify(cursor) == expected,"system cursor \(i), expected \(expected)")
            check(!reader.learnHelp(),"accepted native cursor \(i) as help")
            for case let rep as NSBitmapImageRep in cursor.image.representations {
                guard let bitmap = rep.cgImage else { continue }
                for scale: CGFloat in [1,1.5,3] {
                    let copy = clone(cursor,bitmap:bitmap,scale:scale)
                    let kind = reader.classify(copy)
                    check(kind == expected,"cursor \(i), \(bitmap.width) px at \(scale)x: \(kind) vs \(expected)")
                    clones += 1
                }
            }
        }
        appearanceChecks(reader)
        check(!reader.hasLearnedHelp,"a rejection changed preferences")
        let wrong = NSCursor(image:NSCursor.arrow.image,hotSpot:.zero)
        check(reader.classify(wrong) == .unknown,"wrong hotspot")
        for pointer in [custom(),custom(1),custom(2)] {
            check(reader.classify(pointer) == .unknown,"unrecognized custom cursor")
        }
        current = custom(2)
        check(!reader.learnHelp(),"transparent cursor")
        current = custom()
        check(reader.learnHelp() && reader.hasLearnedHelp,"explicit help training")
        check(reader.sample(now:0.011) == .help,"training didn't invalidate sample")
        check(reader.classify(custom(1)) == .unknown,"different custom image")
        check(reader.classify(NSCursor(image:current!.image,hotSpot:.zero)) == .unknown,"different custom hotspot")
        current = .arrow
        check(!reader.learnHelp() && reader.hasLearnedHelp,"failed training overwrote help")
        let saved = defaults.persistentDomain(forName:suite) ?? [:]
        let signatures = saved.values.compactMap { $0 as? [Data] }.flatMap { $0 }
        check(saved.count==1 && !signatures.isEmpty && signatures.allSatisfy { $0.count==32 },
              "only normalized digests should persist")
        defaults.synchronize()
        let child = Process()
        child.executableURL = URL(fileURLWithPath:args[0])
        child.arguments = ["--verify-help",suite]
        try child.run()
        child.waitUntilExit()
        check(child.terminationStatus==0,"separate process failed")
        current = custom()
        reader.forgetHelp()
        check(!reader.hasLearnedHelp && reader.sample(now:0.012) == .unknown,"forgetting")
        check(!CursorSense(defaults:defaults).hasLearnedHelp,"stale signature")
        print("Passed \(known.count) AppKit cursors, \(clones) raster copies, appearances, unknowns, throttling and cross-process training")
    }
}
