import AppKit
import Metal
import simd

// Keep screen-space gestures, gait and the orthographic Metal camera in sync.
let frameSpan: CGFloat = 162

struct Pose {
    var head = SIMD4<Float>(0, 0, 0, 0)
    var body = SIMD4<Float>(0, 0, 0, -1)
    var gaze = SIMD4<Float>(0, 0, 0, 0)
    var expression = SIMD4<Float>.zero
    var visitor = SIMD4<Float>.zero
    var detail = SIMD4<Float>.zero
    var action = SIMD4<Float>.zero
    var gear = SIMD4<Float>.zero
    var idle = SIMD4<Float>.zero
    var ball = SIMD4<Float>.zero
    var catchHand = SIMD4<Float>.zero
    var social = SIMD4<Float>.zero
    var snarl = SIMD4<Float>.zero
    var walk = SIMD4<Float>.zero
}

struct PetError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
struct Frame {
    let palm: SIMD2<Float>?
    let ball: SIMD4<Float>
    let pixels: Data
    let size: Int
    var image: CGImage {
        let options = CGBitmapInfo.byteOrder32Little.union(CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue))
        return CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size*4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: options,
                       provider: CGDataProvider(data: pixels as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    }
    func covers(_ location: CGPoint, in bounds: CGRect) -> Bool {
        guard bounds.contains(location) else { return false }
        let x = min(size - 1, Int(location.x / bounds.width * CGFloat(size)))
        let y = size - 1 - min(size - 1, Int(location.y / bounds.height * CGFloat(size)))
        return pixels[(y * size + x) * 4 + 3] > 28
    }
    func save(_ path: String) throws {
        let bitmap = NSBitmapImageRep(cgImage: image)
        guard let data = bitmap.representation(using: .png, properties: [:]) else { throw PetError("Can't encode preview") }
        try data.write(to: URL(fileURLWithPath: path))
    }
}
private struct Model {
    let vertices, indices: MTLBuffer
    let count: Int
    init(_ device: MTLDevice, _ url: URL) throws {
        let bytes = try Data(contentsOf: url, options: .mappedIfSafe)
        guard bytes.count >= 8 else { throw PetError("Missing figure") }
        let n = bytes.withUnsafeBytes { Int($0.loadUnaligned(as: UInt32.self)) }
        let m = bytes.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: 4, as: UInt32.self)) }
        guard bytes.count == 8 + n*64 + m*4, n > 0, m > 0, m.isMultiple(of:3) else { throw PetError("Invalid figure") }
        vertices = bytes.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress! + 8, length: n*64)! }
        indices = bytes.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress! + 8 + n*64, length: m*4)! }
        count = m
    }
}

// Bake the roots once in bind space. Draw the same ribbons on every frame,
// including across blinks, costume changes on the bare head and resizing.
private struct Coat {
    static let strideBytes = 32 // Four Metal half4 vectors.
    let strands: MTLBuffer
    let count, portraitStart: Int

    init(_ model: Model, variant: Int, _ pipeline: MTLComputePipelineState, _ queue: MTLCommandQueue) throws {
        let device = queue.device
        let v = model.vertices.contents().assumingMemoryBound(to: SIMD4<Float>.self)
        let indices = model.indices.contents().assumingMemoryBound(to: UInt32.self)
        var triangles = [UInt32](), portrait = [UInt32]()
        // Surface-area sampling avoids dense rows at the eyelids and joints.
        let limit = model.vertices.length / 64
        var budget: Float = 0.5
        for i in stride(from: 0, to: model.count, by: 3) {
            guard indices[i] < limit, indices[i+1] < limit, indices[i+2] < limit else {
                throw PetError("Invalid surface triangle")
            }
            let a = Int(indices[i])*4
            let part = v[a+3].w
            if part == 10 { continue }
            let ab = simd_make_float3(v[Int(indices[i+1])*4] - v[a])
            let ac = simd_make_float3(v[Int(indices[i+2])*4] - v[a])
            let face = part == 0 && v[a].w > 0.45
            let density: Float = face ? 7 : (part == 0 ? 3.8 : 3.6)
            budget += length(cross(ab, ac)) * 0.5 * density
            guard budget.isFinite, budget < 4096, triangles.count + portrait.count < 1_000_000 else {
                throw PetError("Invalid coat surface area")
            }
            while budget >= 1 {
                if face { portrait.append(UInt32(i)) } else { triangles.append(UInt32(i)) }
                budget -= 1
            }
        }
        portraitStart = triangles.count
        triangles.append(contentsOf:portrait)
        count = triangles.count
        guard count > 0,
              let roots = device.makeBuffer(bytes:triangles,length:count*4),
              let groom = device.makeBuffer(length:count*Self.strideBytes, options:.storageModePrivate),
              let cmd = queue.makeCommandBuffer(), let enc = cmd.makeComputeCommandEncoder()
        else { throw PetError("Can't allocate the coat") }
        strands = groom
        var style = UInt32(variant)
        enc.setComputePipelineState(pipeline)
        enc.setBuffer(model.vertices,offset:0,index:0)
        enc.setBuffer(model.indices,offset:0,index:1)
        enc.setBuffer(roots,offset:0,index:2)
        enc.setBuffer(groom,offset:0,index:3)
        enc.setBytes(&style,length:4,index:4)
        enc.dispatchThreads(MTLSize(width:count,height:1,depth:1),
                            threadsPerThreadgroup:MTLSize(width:pipeline.threadExecutionWidth,height:1,depth:1))
        enc.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()
        if let error = cmd.error { throw error }
    }
}

final class Renderer {
    private let queue: MTLCommandQueue
    private let main, snack, butterfly, ball, teeth: MTLRenderPipelineState
    private let fur: MTLRenderPipelineState
    private let depth, translucent: MTLDepthStencilState
    private let coats: [Coat]
    private let ribbons: MTLBuffer
    private let models: [Model]
    private var target: MTLTexture!
    private let pass = MTLRenderPassDescriptor()
    private let samples: Int

    init(_ assets: URL) throws {
        guard let device = MTLCreateSystemDefaultDevice(), let q = device.makeCommandQueue() else {
            throw PetError("Xing Xing needs a Mac with Metal graphics.")
        }
        queue = q
        models = try ["Blossom","Hat-and-orange","Limbs","Bare","Bow","Crown","Apple","Daisy","Bamboo","Teddy"].map { try Model(device,assets.appendingPathComponent($0+".mesh")) }
        let code = try String(contentsOf: assets.appendingPathComponent("Pet.metal"), encoding: .utf8)
        let options = MTLCompileOptions()
        options.preprocessorMacros = ["FRAME_SPAN":NSNumber(value:Int(frameSpan))]
        let library = try device.makeLibrary(source: code, options: options)
        let aa = device.supportsTextureSampleCount(4) ? 4 : 1
        samples = aa
        guard let kernel = library.makeFunction(name:"comb") else { throw PetError("Missing coat shader") }
        let comb = try device.makeComputePipelineState(function:kernel)
        let base = models
        coats = try (0..<4).map { try Coat(base[$0],variant:$0,comb,q) }
        // Two triangles to the bend and one to a tapered tip.
        var ids = [UInt32]()
        let capacity = coats.map(\.count).max() ?? 0
        ids.reserveCapacity(capacity*9)
        for i in 0..<capacity {
            let j = UInt32(i*5)
            ids += [j,j+1,j+2, j+2,j+1,j+3, j+2,j+3,j+4]
        }
        guard let buffer = device.makeBuffer(bytes:ids,length:ids.count*4) else {
            throw PetError("Can't allocate the hair ribbons")
        }
        ribbons = buffer
        func pipeline(_ name: String, _ fragment: String = "paint") throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: name)
            d.fragmentFunction = library.makeFunction(name: fragment)
            if name == "strand" {
                let c = d.colorAttachments[0]!
                c.isBlendingEnabled = true
                c.sourceRGBBlendFactor = .one
                c.sourceAlphaBlendFactor = .one
                c.destinationRGBBlendFactor = .oneMinusSourceAlpha
                c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            d.rasterSampleCount = aa
            d.colorAttachments[0].pixelFormat = .bgra8Unorm
            d.depthAttachmentPixelFormat = .depth32Float
            return try device.makeRenderPipelineState(descriptor: d)
        }
        fur = try pipeline("strand","fibre")
        teeth = try pipeline("teeth","enamel")
        main = try pipeline("sculpture")
        snack = try pipeline("snack")
        butterfly = try pipeline("butterfly")
        ball = try pipeline("ball")
        let d = MTLDepthStencilDescriptor()
        d.depthCompareFunction = .less
        d.isDepthWriteEnabled = true
        depth = device.makeDepthStencilState(descriptor: d)!
        d.isDepthWriteEnabled = false
        translucent = device.makeDepthStencilState(descriptor: d)!
    }
    private func allocate(_ size: Int) {
        func texture(_ format: MTLPixelFormat, _ count: Int, _ shared: Bool) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: size, height: size, mipmapped: false)
            d.usage = .renderTarget
            d.storageMode = shared ? .shared : .private
            d.sampleCount = count
            if count > 1 { d.textureType = .type2DMultisample }
            return queue.device.makeTexture(descriptor: d)!
        }
        target = texture(.bgra8Unorm, 1, true)
        let color = pass.colorAttachments[0]!
        color.clearColor = MTLClearColorMake(0,0,0,0)
        color.loadAction = .clear
        color.storeAction = samples > 1 ? .multisampleResolve : .store
        color.texture = samples > 1 ? texture(.bgra8Unorm, samples, false) : target
        if samples > 1 { color.resolveTexture = target }
        pass.depthAttachment.texture = texture(.depth32Float, samples, false)
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        pass.depthAttachment.clearDepth = 1
    }
    func draw(_ input: Pose, hat: Bool, size: Int, meter: Float?=nil) -> Frame {
        if target?.width != size { allocate(size) }
        let headwear=Headwear(rawValue:Int(input.gear.x)) ?? .blossom
        let variant = hat ? 1 : (headwear == .blossom ? 0:3)
        var pose = input
        pose.gaze.w = hat ? 1:0
        let rig=Rig(pose)
        let cmd = queue.makeCommandBuffer()!
        let enc = cmd.makeRenderCommandEncoder(descriptor: pass)!
        enc.setDepthStencilState(depth)
        enc.setRenderPipelineState(main)
        rig.bones.withUnsafeBytes { bytes in
            enc.setVertexBytes(bytes.baseAddress!,length:bytes.count,index:2)
        }
        enc.setVertexBytes(&pose, length: MemoryLayout<Pose>.stride, index: 1)
        enc.setFragmentBytes(&pose, length: MemoryLayout<Pose>.stride, index: 1)
        func drawPart(_ model: Model) {
            enc.setVertexBuffer(model.vertices,offset:0,index:0)
            enc.drawIndexedPrimitives(type:.triangle,indexCount:model.count,indexType:.uint32,
                                      indexBuffer:model.indices,indexBufferOffset:0)
        }
        drawPart(models[variant])
        drawPart(models[2])
        if headwear == .bow { drawPart(models[4]) }
        if headwear == .crown { drawPart(models[5]) }
        if pose.gear.w>0.015, let item=HandItem(rawValue:Int(pose.gear.y)), item != .empty {
            drawPart(models[5+item.rawValue])
        }
        if pose.snarl.x > 0 {
            enc.setRenderPipelineState(teeth)
            // Lining, gum, eight upper crowns and four lower incisors.
            enc.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:14*32*16*6)
        }
        if pose.body.w > 0 && pose.body.w < 0.91 {
            enc.setRenderPipelineState(snack)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: (pose.detail.z == 1 ? 6 : 1)*32*16*6)
        }
        if pose.visitor.w > 0 {
            enc.setRenderPipelineState(butterfly)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 7*32*16*6)
        }
        if pose.ball.w>0 {
            enc.setRenderPipelineState(ball)
            enc.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:32*16*6)
        }
        enc.setRenderPipelineState(fur)
        enc.setDepthStencilState(translucent)
        // Below one pixel per fibre bundle, combine interleaved samples.
        // Keep the integrated coverage while reducing subpixel triangles.
        let spacing = size <= 220 ? 4 : (size <= 440 ? 3 : (size <= 600 ? 2 : 1))
        func drawFur(_ coat: Coat, _ group: Range<Int>, _ step: Int) {
            guard group.count >= step else { return }
            var detail = SIMD2(Float(frameSpan) / Float(size),Float(step))
            enc.setVertexBytes(&detail,length:MemoryLayout.size(ofValue:detail),index:3)
            enc.setVertexBuffer(coat.strands,offset:group.lowerBound*Coat.strideBytes,index:0)
            enc.drawIndexedPrimitives(type:.triangle,indexCount:(group.count/step)*9,indexType:.uint32,
                                      indexBuffer:ribbons,indexBufferOffset:0)
        }
        let coat = coats[variant]
        drawFur(coat,0..<coat.portraitStart,spacing)
        drawFur(coat,coat.portraitStart..<coat.count,max(1,spacing-1))
        drawFur(coats[2],0..<coats[2].count,spacing)
        enc.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()
        var bytes = Data(count: size*size*4)
        bytes.withUnsafeMutableBytes { target.getBytes($0.baseAddress!, bytesPerRow: size*4, from: MTLRegionMake2D(0,0,size,size), mipmapLevel: 0) }
        if let meter {
            bytes.withUnsafeMutableBytes { raw in
                let options=CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
                guard let ctx=CGContext(data:raw.baseAddress,width:size,height:size,bitsPerComponent:8,bytesPerRow:size*4,
                                        space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:options) else { return }
                let unit=max(0.76,CGFloat(size)/250)
                let level=CGFloat(min(1,max(0,meter)))
                ctx.translateBy(x:CGFloat(size)*0.746,y:CGFloat(size)*0.776)
                ctx.scaleBy(x:unit,y:unit)
                ctx.setShadow(offset:CGSize(width:0,height:-0.8),blur:2,color:CGColor(gray:0,alpha:0.34))
                for (i,h) in [5+6*level,9+10*level,5+8*level].enumerated() {
                    let rect=CGRect(x:CGFloat(i-1)*5-1.6,y:-h/2,width:3.2,height:h)
                    ctx.addPath(CGPath(roundedRect:rect,cornerWidth:1.6,cornerHeight:1.6,transform:nil))
                    ctx.setFillColor(red:1,green:0.82,blue:0.5,alpha:0.97)
                    ctx.setStrokeColor(red:0.25,green:0.16,blue:0.09,alpha:0.54)
                    ctx.setLineWidth(0.9)
                    ctx.drawPath(using:.fillStroke)
                }
            }
        }
        // Use the palm of the displayed frame, even if a newer pose is pending.
        var palm: SIMD2<Float>?
        if pose.action.x>0.82 && pose.walk.x==0 && pose.ball.w==0 && pose.body.w<0 {
            let hand=rig.bones[3]*SIMD4<Float>(0,11,0,1)
            let c=cos(pose.body.z), s=sin(pose.body.z)
            palm=SIMD2(c*hand.x-s*hand.z,s*hand.x+c*hand.z+pose.body.y-0.078*hand.y)
        }
        return Frame(palm:palm,ball:pose.ball,pixels: bytes, size: size)
    }
}
