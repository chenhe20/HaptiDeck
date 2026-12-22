import Foundation
import Metal
let dev=MTLCreateSystemDefaultDevice()!
let pool=dev.makeCommandQueue()!
let program=try dev.makeLibrary(source:String(contentsOfFile:"film/show/vortex.metal",encoding:.utf8),options:nil)
let pipeline=try dev.makeComputePipelineState(function:program.makeFunction(name:"film")!)
func bytes(_ file:String) throws -> Data {
    try Data(contentsOf:URL(fileURLWithPath:".build/show/"+file),options:.alwaysMapped)
}
func texture(_ w:Int,_ h:Int,_ write:Bool=false)->MTLTexture {
    let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba8Unorm,width:w,height:h,mipmapped:false)
    d.storageMode = .shared
    d.usage=write ? .shaderWrite:.shaderRead
    return dev.makeTexture(descriptor:d)!
}
var inputs=[MTLTexture]()
for (file,w,h) in [("gamepad",1800,3600),("travel",1280,1500),("shadow",1800,3600),("panels",1392,4800),("labels",2160,3600)] {
    let t=texture(w,h)
    let d=try bytes(file+".rgba");precondition(d.count==w*h*4)
    d.withUnsafeBytes {t.replace(region:MTLRegionMake2D(0,0,w,h),mipmapLevel:0,withBytes:$0.baseAddress!,bytesPerRow:4*w)}
    inputs.append(t)
}
let meter=texture(1248,380)
let meters=try bytes("meter.bin"), anim=try bytes("animation.bin")
let width=3840,height=2160
let out=texture(width,height,true)
let ptr=UnsafeMutableRawPointer.allocate(byteCount:width*height*4,alignment:4096)
let raw=Data(bytesNoCopy:ptr,count:width*height*4,deallocator:.none)
let frames=CommandLine.arguments.count==1 ? Array(0..<1200):CommandLine.arguments.dropFirst().map{Int($0)!}
for j in frames {
    try autoreleasepool {
        meters.withUnsafeBytes {meter.replace(region:MTLRegionMake2D(0,0,1248,380),mipmapLevel:0,withBytes:$0.baseAddress!+j*1248*380*4,bytesPerRow:1248*4)}
        let work=pool.makeCommandBuffer()!
        let enc=work.makeComputeCommandEncoder()!
        enc.setComputePipelineState(pipeline)
        for (i,t) in (inputs+[meter,out]).enumerated(){enc.setTexture(t,index:i)}
        anim.withUnsafeBytes {enc.setBytes($0.baseAddress!+j*512,length:512,index:0)}
        var f=Float(j);enc.setBytes(&f,length:4,index:1)
        enc.dispatchThreads(MTLSize(width:width,height:height,depth:1),threadsPerThreadgroup:MTLSize(width:16,height:8,depth:1))
        enc.endEncoding();work.commit();work.waitUntilCompleted()
        if let error=work.error {throw error}
        out.getBytes(ptr,bytesPerRow:4*width,from:MTLRegionMake2D(0,0,width,height),mipmapLevel:0)
        try FileHandle.standardOutput.write(contentsOf:raw)
        if j%100==0 {fputs("frame \(j)\n",stderr)}
    }
}
