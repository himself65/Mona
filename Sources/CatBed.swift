import CoreGraphics
import Foundation

/// Two translucent surfaces in the rig's 256-point space. Draw the sleeping
/// cat between them so the chin is visible over the low entrance.
enum CatBed {
    static func draw(in g: CGContext, rect: CGRect, front: Bool) {
        guard !rect.isEmpty else { return }
        g.saveGState()
        g.translateBy(x:rect.minX,y:rect.maxY)
        g.scaleBy(x:1,y:-1)
        g.interpolationQuality = .high
        g.draw(front ? near : far,in:CGRect(origin:.zero,size:rect.size))
        g.restoreGState()
    }

    // Render the fabric once, not on each breathing or ear-twitch frame.
    private static let far = surface(false)
    private static let near = surface(true)
    private static let space = CGColorSpace(name:CGColorSpace.sRGB)!

    // A small seamless swatch keeps the fabric still during animation and
    // avoids rasterising thousands of threads when the bed first opens.
    private static let fabric: CGImage = {
        let g = CGContext(data:nil,width:129,height:87,bitsPerComponent:8,bytesPerRow:516,
                          space:space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        g.setLineCap(.round)
        g.setLineWidth(1.28)
        var seed:UInt32 = 719
        func sample() -> CGFloat {
            seed = seed &* 1664525 &+ 1013904223
            return CGFloat(seed >> 16)/65536
        }
        for pass in 0...1 {
            if pass == 0 { g.setStrokeColor(red:0.55,green:0.25,blue:0.15,alpha:0.09) }
            else { g.setStrokeColor(red:1,green:1,blue:0.97,alpha:0.16) }
            for row in 0..<24 {
                for col in 0..<28 {
                    let x = (CGFloat(col)+sample())*129/28
                    let y = (CGFloat(row)+sample())*87/24
                    g.move(to:CGPoint(x:x,y:y))
                    g.addLine(to:CGPoint(x:x+sample()*2.4,y:y+1.05))
                }
                g.strokePath()
            }
        }
        return g.makeImage()!
    }()

    private static func surface(_ front: Bool) -> CGImage {
        let g = CGContext(data:nil,width:768,height:768,bitsPerComponent:8,bytesPerRow:3072,
                          space:space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        g.translateBy(x:0,y:768)
        g.scaleBy(x:3,y:-3)
        g.setLineJoin(.round)
        g.setLineCap(.round)

        func color(_ hex:Int,_ opacity:CGFloat=1) -> CGColor {
            let rgb = [16,8,0].map{ CGFloat((hex >> $0) & 255)/255 }
            return CGColor(colorSpace:space,components:rgb+[opacity])!
        }
        func oval(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat) -> CGPath {
            CGPath(ellipseIn:CGRect(x:x-w/2,y:y-h/2,width:w,height:h),transform:nil)
        }
        func curve(_ x:CGFloat,_ y:CGFloat,_ segments:[[CGFloat]]) -> CGMutablePath {
            let path = CGMutablePath()
            path.move(to:CGPoint(x:x,y:y))
            for v in segments {
                path.addCurve(to:CGPoint(x:v[4],y:v[5]),control1:CGPoint(x:v[0],y:v[1]),
                              control2:CGPoint(x:v[2],y:v[3]))
            }
            return path
        }
        func fill(_ shape:CGPath,_ ink:CGColor) {
            g.addPath(shape); g.setFillColor(ink); g.fillPath()
        }
        func stitch(_ path:CGPath,_ ink:CGColor,_ width:CGFloat,_ dash:[CGFloat] = []) {
            g.setLineDash(phase:0,lengths:dash)
            g.setStrokeColor(ink); g.setLineWidth(width)
            g.addPath(path); g.strokePath()
        }
        func inside(_ path:CGPath,_ body:()->Void) {
            g.saveGState(); g.addPath(path); g.clip(); body(); g.restoreGState()
        }
        func silk(_ start:CGFloat,_ finish:CGFloat,_ palette:[Int]) {
            let stops = palette.map{color($0)} as CFArray
            let ramp = CGGradient(colorsSpace:space,colors:stops,locations:nil)!
            g.drawLinearGradient(ramp,start:CGPoint(x:0,y:start),end:CGPoint(x:0,y:finish),
                                 options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
        }
        func glow(_ x:CGFloat,_ y:CGFloat,_ rx:CGFloat,_ ry:CGFloat,_ hex:Int,_ alpha:CGFloat) {
            let stops = [color(hex,alpha),color(hex,alpha*0.61),color(hex,0)] as CFArray
            let ramp = CGGradient(colorsSpace:space,colors:stops,locations:nil)!
            g.saveGState();g.translateBy(x:x,y:y);g.scaleBy(x:rx,y:ry)
            g.drawRadialGradient(ramp,startCenter:.zero,startRadius:0,endCenter:.zero,endRadius:1,options:[])
            g.restoreGState()
        }
        func weave() {
            g.draw(fabric,in:CGRect(x:0,y:0,width:43,height:29),byTiling:true)
        }
        let back = curve(8,172,[
            [8,136,59,120,125,120],[202,120,248,139,248,172]
        ])
        let base = curve(248,172,[
            [248,213,193,232,128,232],[61,232,8,213,8,172]
        ])
        let edge = curve(8,172,[
            [8,158,18,151,30,153],[47,156,45,182,67,196],
            [91,212,147,214,181,200],[210,188,205,158,227,153],
            [240,150,248,160,248,172]
        ])
        let shell = (front ? edge:back).mutableCopy()!
        shell.addCurve(to:CGPoint(x:128,y:232),control1:CGPoint(x:248,y:213),control2:CGPoint(x:193,y:232))
        shell.addCurve(to:CGPoint(x:8,y:172),control1:CGPoint(x:61,y:232),control2:CGPoint(x:8,y:213))
        shell.closeSubpath()
        let vanilla = color(0xFFFAEF)
        if !front {
            glow(128,221,128,24,0x431E1A,0.25)
            glow(128,222,100,15,0x48253A,0.23)
            stitch(shell,vanilla,6)
            inside(shell) {
                silk(119,181,[0xFFE4B9,0xFFC68F,0xE39460,0xAE593D])
                glow(84,124,109,20,0xFFF2D2,0.77)
                let seam = curve(16,161,[[32,115,227,112,240,162]])
                stitch(seam,color(0xBA6739,0.37),1.65)
                stitch(seam,color(0xFFF0CF),1.25,[3,3.5])
                for x:CGFloat in [42,76,117,159,197,219] {
                    let h = pow((x-128)/99,2)
                    let fold = curve(x,120+h*21,[[x,125+h*24,x+(128-x)*0.12,144+h*14,x+(128-x)*0.21,148+h*16]])
                    stitch(fold,color(0xCC6E49,0.09),4)
                    stitch(fold,color(0xC77746,0.20),1)
                }
                let hollow = oval(128,178,200,78)
                inside(hollow) {
                    silk(139,173,[0xD68053,0xB56242,0xA5553E])
                    glow(103,142,94,18,0xFFE3AE,0.42)
                    let pillow = oval(126,188,180,61)
                    inside(pillow) {
                        silk(157,212,[0xD59060,0xF9CB93,0xFFEABF,0xF8BA80])
                        glow(102,187,80,27,0xFFF8D4,0.82)
                        glow(139,203,78,21,0x98533E,0.41)
                    }
                }
                weave()
            }
        } else {
            inside(shell) {
                silk(153,232,[0xFFCC9C,0xF3A874,0xF5A672,0xE28957,0xAE5236])
                glow(116,214,115,20,0xFFD197,0.88)
                glow(22,174,23,27,0xFFE3AD,0.87)
                glow(224,165,22,28,0xFFEAC0,0.76)
                glow(231,214,73,27,0x97402C,0.47)
                for x:CGFloat in [53,201] {
                    let u:CGFloat = x<100 ? -1:1
                    let fold = curve(x,181,[[x+3*u,192,x+8*u,201,x+15*u,208]])
                    stitch(fold,color(0xA84731,0.09),6)
                    stitch(fold,color(0xA84731,0.18),1.5)
                }
                // Rounded piping rolls over the soft front bolster.
                for width in stride(from:26,through:4,by:-2) {
                    let light = 1 - CGFloat(width)/28
                    stitch(edge,color(0xFFE9BD,light*0.38),CGFloat(width))
                }
                stitch(edge,color(0xFFF2CA,0.83),2.5)
                stitch(base,color(0x843925,0.28),7)
                let hem = curve(15,178,[[23,212,74,223,128,223],[182,223,231,212,241,178]])
                stitch(hem,color(0xAA4F34,0.41),2)
                stitch(hem,color(0xFFE8C5),1.45,[3.5,3.5])
                weave()
            }
            // A small sewn-on paw patch, just to the right of the entrance.
            g.translateBy(x:165,y:213)
            g.rotate(by:-0.17)
            let patch = CGPath(roundedRect:CGRect(x:-15,y:-10,width:30,height:20),
                                cornerWidth:7,cornerHeight:7,transform:nil)
            stitch(patch,color(0x954529,0.28),3.2)
            fill(patch,color(0xFFF2D8))
            stitch(patch,color(0xD48B59),0.75,[1.4,2.1])
            let copper = color(0xB7603B)
            let pad = curve(-5,4,[[-6,2,-3,-2,0,-2],[3,-2,6,2,5,4],
                [4,6,1,4,0,4],[-1,4,-4,6,-5,4]])
            fill(pad,copper)
            for s:CGFloat in [-1,1] {
                fill(oval(s*2.2,-4.4,3.2,4.1),copper)
                fill(oval(s*6.1,-1.8,3.1,3.8),copper)
            }
        }
        return g.makeImage()!
    }
}
