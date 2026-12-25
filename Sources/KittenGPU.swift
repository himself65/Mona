import Foundation
import Metal
import CoreGraphics

/// A frame contains ten base vectors, optional transition layers, a rig and a
/// premultiplied RGBA image. Call from a single queue per renderer.
final class KittenGPU {
    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
    typealias Vec = SIMD4<Float>
    typealias Channels = (face:Vec, body:Vec, detail:Vec)
    static let layerStride = 9
    private let pipeline, rigPipeline: MTLComputePipelineState
    private let queue: MTLCommandQueue
    private let rig, joints: MTLBuffer
    private var textures: [Int:MTLTexture] = [:]
    private let space = CGColorSpace(name:CGColorSpace.sRGB)!

    init(source: String) throws {
        guard let device = MTLCreateSystemDefaultDevice(), let commands = device.makeCommandQueue(),
              let buffer = device.makeBuffer(length:4096, options:.storageModeShared),
              let marks = device.makeBuffer(length:30*MemoryLayout<Vec>.stride, options:.storageModeShared)
        else { throw Failure("Metal unavailable") }
        let library = try device.makeLibrary(source:source, options:nil)
        guard let function = library.makeFunction(name:"kitten"),
              let pose = library.makeFunction(name:"poseRig") else { throw Failure("Missing rig kernels") }
        pipeline = try device.makeComputePipelineState(function:function)
        rigPipeline = try device.makeComputePipelineState(function:pose)
        queue = commands
        rig = buffer
        joints = marks
    }

    private func texture(_ side:Int) throws -> MTLTexture {
        if let t = textures[side] { return t }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba8Unorm,
            width:side, height:side, mipmapped:false)
        descriptor.usage = .shaderWrite
        descriptor.storageMode = .shared
        guard let t = queue.device.makeTexture(descriptor:descriptor) else { throw Failure("Cannot allocate texture") }
        textures[side] = t
        return t
    }

    func render(_ frame:Vec, motion:Vec = Vec(1,0,0,0), previous:Vec = Vec(-1,0,1,1), turning:Float = 0,gaze:SIMD3<Float> = .zero,pounce:Float = -1,trick:SIMD3<Float> = .zero,
                edgeLeap:Float = -1, scroll:Vec = .zero,
                expression:Channels = (.zero,.zero,.zero), source:[Vec] = [], accessory:Float = 0, side:Int, into address:UnsafeMutableRawPointer, rowBytes:Int) throws {
        let canvas = try texture(side)
        guard let commands = queue.makeCommandBuffer(), let setup = commands.makeComputeCommandEncoder()
        else { throw Failure("Cannot begin frame") }
        setup.setComputePipelineState(rigPipeline)
        var params = [frame,motion,previous,Vec(turning,gaze.x,gaze.y,gaze.z),
                      Vec(pounce,trick.x,trick.y,trick.z),Vec(edgeLeap,Float(source.count/Self.layerStride),accessory,0),scroll,
                      expression.face,expression.body,expression.detail]
        params.append(contentsOf:source)
        params.withUnsafeBytes { raw in setup.setBytes(raw.baseAddress!,length:raw.count,index:0) }
        setup.setBuffer(rig,offset:0,index:1)
        setup.setBuffer(joints,offset:0,index:2)
        let one = MTLSize(width:1,height:1,depth:1)
        setup.dispatchThreads(one,threadsPerThreadgroup:one)
        setup.endEncoding()
        guard let pass = commands.makeComputeCommandEncoder() else { throw Failure("Cannot begin pass") }
        pass.setComputePipelineState(pipeline)
        pass.setTexture(canvas,index:0)
        pass.setBuffer(rig,offset:0,index:0)
        let w = pipeline.threadExecutionWidth
        let h = max(1,min(8,pipeline.maxTotalThreadsPerThreadgroup/w))
        pass.dispatchThreads(MTLSize(width:side,height:side,depth:1),
                             threadsPerThreadgroup:MTLSize(width:w,height:h,depth:1))
        pass.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        if let error = commands.error { throw error }
        canvas.getBytes(address,bytesPerRow:rowBytes,from:MTLRegionMake2D(0,0,side,side),mipmapLevel:0)
    }

    func image(_ frame:Vec,motion:Vec,previous:Vec,turning:Float = 0,gaze:SIMD3<Float> = .zero,pounce:Float = -1,trick:SIMD3<Float> = .zero,edgeLeap:Float = -1,scroll:Vec = .zero,
                expression:Channels = (.zero,.zero,.zero), source:[Vec] = [],accessory:Float = 0,side:Int) throws -> (CGImage,[Vec]) {
        var rgba = Data(count:side*side*4)
        try rgba.withUnsafeMutableBytes { (raw:UnsafeMutableRawBufferPointer) in
            try render(frame,motion:motion,previous:previous,turning:turning,gaze:gaze,pounce:pounce,trick:trick,edgeLeap:edgeLeap,scroll:scroll,expression:expression,source:source,accessory:accessory,side:side,into:raw.baseAddress!,rowBytes:4*side)
        }
        let info = CGBitmapInfo(rawValue:CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue)
        guard let provider = CGDataProvider(data:rgba as CFData),
              let image = CGImage(width:side,height:side,bitsPerComponent:8,bitsPerPixel:32,
                bytesPerRow:4*side,space:space,bitmapInfo:info,provider:provider,decode:nil,
                shouldInterpolate:true,intent:.defaultIntent) else { throw Failure("Cannot form frame") }
        return (image, Array(UnsafeBufferPointer(start:joints.contents().assumingMemoryBound(to:Vec.self),count:30)))
    }
}
