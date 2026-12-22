// Compiled together with the app's vector mark by export.sh.
func asset(_ name:String,_ pixels:Int,tile:Bool=false) throws {
    let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:pixels,pixelsHigh:pixels,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    NSGraphicsContext.saveGraphicsState()
    let g=NSGraphicsContext(bitmapImageRep:bitmap)!
    NSGraphicsContext.current=g
    let scale=CGFloat(pixels)/1024
    let t=NSAffineTransform()
    t.translateX(by:0,yBy:CGFloat(pixels))
    t.scaleX(by:scale,yBy:-scale)
    t.concat()
    let center=NSPoint(x:512,y:512)
    if tile {
        let pad:CGFloat=pixels<=32 ? 50:96
        let square=NSBezierPath(roundedRect:NSRect(x:pad,y:pad,width:1024-pad*2,height:1024-pad*2),xRadius:191,yRadius:191)
        let shadow=NSShadow()
        shadow.shadowColor=NSColor.black.withAlphaComponent(0.35)
        shadow.shadowOffset=NSSize(width:0,height:-scale*15);shadow.shadowBlurRadius=scale*19
        NSGraphicsContext.saveGraphicsState()
        shadow.set();NSColor.black.setFill();square.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(colors:[NSColor(srgbRed:0.16,green:0.19,blue:0.31,alpha:1),NSColor(srgbRed:0.039,green:0.041,blue:0.080,alpha:1),NSColor(srgbRed:0.103,green:0.079,blue:0.206,alpha:1)])!.draw(in:square,angle:58)
        square.lineWidth=4;NSColor.white.withAlphaComponent(0.17).setStroke();square.stroke()
    }
    let w:CGFloat=tile ? (pixels<=32 ? 821:739):1024
    MenuGlyph.draw(.playing,in:NSRect(x:center.x-w/2,y:center.y-w*5/12,width:w,height:w*5/6),edge:false)
    NSGraphicsContext.restoreGraphicsState()
    try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:name))
}
try asset("Mark.png",512)
for size in [16,32,64,128,256,512,1024] {try asset("App\(size).png",size,tile:true)}
