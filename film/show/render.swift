import Foundation
import Metal
let dev=MTLCreateSystemDefaultDevice()!
let pool=dev.makeCommandQueue()!
let program=try dev.makeLibrary(source:String(contentsOfFile:"film/motion/studio.metal",encoding:.utf8)+"\n"+String(contentsOfFile:"film/show/vortex.metal",encoding:.utf8),options:nil)
let pipeline=try dev.makeComputePipelineState(function:program.makeFunction(name:"film")!)
struct Assembly {
    let mesh,poses: MTLBuffer
    let count,first,stride:Int
    init(_ name:String,_ start:Int,_ last:Int) throws {
        func buffer(_ suffix:String) throws -> MTLBuffer {
            let data=try Data(contentsOf:URL(fileURLWithPath:".build/kine/"+name+suffix),options:.alwaysMapped)
            return data.withUnsafeBytes {dev.makeBuffer(bytes:$0.baseAddress!,length:data.count,options:.storageModeShared)!}
        }
        mesh=try buffer(".mesh");poses=try buffer(".pose")
        count=mesh.length/48;first=start;stride=poses.length/(last-start)
    }
    func draw(_ encoder:MTLRenderCommandEncoder,_ frame:Int){
        encoder.setVertexBuffer(mesh,offset:0,index:0)
        encoder.setVertexBuffer(poses,offset:(frame-first)*stride,index:1)
        encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:count)
    }
}
let encore=ProcessInfo.processInfo.environment["ENCORE"]=="1"
let extended=encore && ProcessInfo.processInfo.environment["CHORUS"]=="1"
let count=encore && !extended ? 900:1200
let lastPose=extended ? 1120:(encore ? 840:1100)
let rigs=try encore ? [Assembly("DualSense",0,lastPose),Assembly("Joy-Con",284,extended ? 1042:711),Assembly("Switch-Pro",474,extended ? 995:758)] : [Assembly("DualSense",0,474),Assembly("Joy-Con",474,758),Assembly("Switch-Pro",758,1100)]
func attachment(_ depth:Bool=false,_ shadow:Bool=false,_ resolve:Bool=false,_ mips:Bool=false)->MTLTexture {
    let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:depth ? .depth32Float:.rgba16Float,width:shadow ? 2048:2560,height:shadow ? 2048:1800,mipmapped:mips)
    d.storageMode = .private
    d.usage=[.renderTarget,.shaderRead]
    if !shadow && !resolve {d.textureType = .type2DMultisample; d.sampleCount=4}
    return dev.makeTexture(descriptor:d)!
}
let shadowMap=attachment(true,true),zBuffer=attachment(true)
let surfaces=[attachment(),attachment(),attachment()]
let resolved=[attachment(false,false,true,true),attachment(false,false,true),attachment(false,false,true,true)]
let state=MTLDepthStencilDescriptor()
state.depthCompareFunction = .less;state.isDepthWriteEnabled=true
let depthTest=dev.makeDepthStencilState(descriptor:state)!
func createPipeline(_ shadow:Bool) throws -> MTLRenderPipelineState {
    let desc=MTLRenderPipelineDescriptor()
    desc.vertexFunction=program.makeFunction(name:shadow ? "cast":"studio")
    desc.depthAttachmentPixelFormat = .depth32Float
    if !shadow {
        desc.fragmentFunction=program.makeFunction(name:"surface")
        desc.rasterSampleCount=4
        for i in 0...2 {desc.colorAttachments[i].pixelFormat = .rgba16Float}
    }
    return try dev.makeRenderPipelineState(descriptor:desc)
}
let caster=try createPipeline(true),studio=try createPipeline(false)
func pad(_ frame:Int,_ cmd:MTLCommandBuffer,_ preRoll:Bool){
    if frame>=lastPose {return}
    let index=encore ? Int(anim.withUnsafeBytes{$0.loadUnaligned(fromByteOffset:frame*512+113*4,as:Float.self)}) : (frame<474 ? 0:frame<758 ? 1:2)
    let model=rigs[index]
    for shadow in [true,false] {
        let p=MTLRenderPassDescriptor()
        p.depthAttachment.texture=shadow ? shadowMap:zBuffer
        p.depthAttachment.clearDepth=1;p.depthAttachment.loadAction = .clear
        p.depthAttachment.storeAction=shadow ? .store:.dontCare
        if !shadow {
            for i in 0...2 {
                let a=p.colorAttachments[i]!
                a.texture=surfaces[i];a.resolveTexture=resolved[i]
                a.loadAction = .clear;a.clearColor=MTLClearColorMake(0,0,0,0);a.storeAction = .multisampleResolve
            }
        }
        let pass=cmd.makeRenderCommandEncoder(descriptor:p)!
        pass.setRenderPipelineState(shadow ? caster:studio)
        pass.setDepthStencilState(depthTest)
        if !shadow {
            pass.setFragmentTexture(shadowMap,index:0)
            if encore && preRoll {
                let off=[Float](repeating:0,count:128)
                off.withUnsafeBytes {pass.setFragmentBytes($0.baseAddress!,length:512,index:0)}
            } else {
                anim.withUnsafeBytes {pass.setFragmentBytes($0.baseAddress!+frame*512,length:512,index:0)}
            }
            var distance:Float=index==2 ? 34:11.8
            pass.setVertexBytes(&distance,length:4,index:2)
        }
        model.draw(pass,frame)
        pass.endEncoding()
    }
    let mip=cmd.makeBlitCommandEncoder()!
    if index==0 {mip.generateMipmaps(for:resolved[2])}
    mip.generateMipmaps(for:resolved[0]);mip.endEncoding()
}

func bytes(_ file:String) throws -> Data {
    try Data(contentsOf:URL(fileURLWithPath:".build/show/"+file),options:.alwaysMapped)
}
func texture(_ w:Int,_ h:Int,_ write:Bool=false)->MTLTexture {
    let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba8Unorm,width:w,height:h,mipmapped:false)
    d.storageMode = .shared
    d.usage=write ? .shaderWrite:.shaderRead
    return dev.makeTexture(descriptor:d)!
}
func panelLayout() throws -> Data {
    if FileManager.default.fileExists(atPath:".build/show/layout.bin") {
        return try bytes("layout.bin")
    }
    // Cached pre-compact renders have a variable Joy-Con panel and two fixed heights.
    let height=try bytes("panels.rgba").count/(1392*4)
    guard height>3416 else {throw CocoaError(.fileReadCorruptFile)}
    return withUnsafeBytes(of:SIMD4<Float>(Float(height-3416),2032,1384,240)){Data($0)}
}
let layout=try panelLayout()
precondition(layout.count==MemoryLayout<SIMD4<Float>>.size)
let panelHeight=layout.withUnsafeBytes{Int($0.bindMemory(to:Float.self).prefix(3).reduce(0,+))}
var inputs=[MTLTexture]()
for (file,w) in [("panels",1392),("labels",2160)] {
    let d=try bytes(file+".rgba")
    let h=d.count/(w*4)
    precondition(d.count==w*h*4 && (file=="panels" ? h==panelHeight:h==3600))
    let t=texture(w,h)
    d.withUnsafeBytes {t.replace(region:MTLRegionMake2D(0,0,w,h),mipmapLevel:0,withBytes:$0.baseAddress!,bytesPerRow:4*w)}
    inputs.append(t)
}
let meter=texture(1248,380)
let meters=try bytes("meter.bin"), anim=try bytes("animation.bin")
let portrait=ProcessInfo.processInfo.environment["PORTRAIT"]=="1"
let width=portrait ? 2160:3840,height=portrait ? 3840:2160
let out=texture(width,height,true)
let ptr=UnsafeMutableRawPointer.allocate(byteCount:width*height*4,alignment:4096)
let raw=Data(bytesNoCopy:ptr,count:width*height*4,deallocator:.none)
let frames=CommandLine.arguments.count==1 ? Array(0..<count):CommandLine.arguments.dropFirst().map{Int($0)!}
let lead=Int(try bytes("lead.bin").withUnsafeBytes{$0.loadUnaligned(as:Int32.self)})
for frame in frames {
    precondition((0..<count).contains(frame))
    let j=max(frame-lead,0)
    try autoreleasepool {
        meters.withUnsafeBytes {meter.replace(region:MTLRegionMake2D(0,0,1248,380),mipmapLevel:0,withBytes:$0.baseAddress!+j*1248*380*4,bytesPerRow:1248*4)}
        let work=pool.makeCommandBuffer()!
        pad(j,work,frame<lead)
        let enc=work.makeComputeCommandEncoder()!
        enc.setComputePipelineState(pipeline)
        enc.setTexture(resolved[0],index:0);enc.setTexture(resolved[1],index:1);enc.setTexture(resolved[2],index:2)
        for (i,t) in (inputs+[meter,out]).enumerated(){enc.setTexture(t,index:i+3)}
        anim.withUnsafeBytes {enc.setBytes($0.baseAddress!+j*512,length:512,index:0)}
        var f=Float(frame-lead);enc.setBytes(&f,length:4,index:1)
        layout.withUnsafeBytes {enc.setBytes($0.baseAddress!,length:layout.count,index:2)}
        enc.dispatchThreads(MTLSize(width:width,height:height,depth:1),threadsPerThreadgroup:MTLSize(width:16,height:8,depth:1))
        enc.endEncoding();work.commit();work.waitUntilCompleted()
        if let error=work.error {throw error}
        out.getBytes(ptr,bytesPerRow:4*width,from:MTLRegionMake2D(0,0,width,height),mipmapLevel:0)
        try FileHandle.standardOutput.write(contentsOf:raw)
        if j%100==0 {fputs("frame \(j)\n",stderr)}
    }
}
