// Compiled together with the app's vector mark by export.sh.
func asset(_ name:String,_ pixels:Int,tile:Bool=false) throws {
    let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:pixels,pixelsHigh:pixels,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    NSGraphicsContext.saveGraphicsState()
    let g=NSGraphicsContext(bitmapImageRep:bitmap)!
    NSGraphicsContext.current=g
    let scale=CGFloat(pixels)/1024
    let t=NSAffineTransform()
    t.scale(by:scale)
    t.concat()
    let center=NSPoint(x:512,y:512)
    if tile {
        let pad:CGFloat=pixels<=32 ? 50:96
        let square=NSBezierPath(roundedRect:NSRect(x:pad,y:pad,width:1024-pad*2,height:1024-pad*2),xRadius:191,yRadius:191)
        NSColor(srgbRed:27/255,green:29/255,blue:37/255,alpha:1).setFill()
        square.fill()
    }
    let w:CGFloat=tile ? (pixels<=32 ? 880:714):1024
    MenuGlyph.draw(.playing,in:NSRect(x:center.x-w/2,y:center.y-w/2,width:w,height:w))
    NSGraphicsContext.restoreGraphicsState()
    try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:name))
}
try asset("Mark.png",512)
for size in [16,32,64,128,256,512,1024] {try asset("App\(size).png",size,tile:true)}

// Android tints the notification mask, so it must have a transparent background.
func android(_ name:String,notification:Bool) throws {
    let side:CGFloat=notification ? 52:64
    let center=side/2
    let ink=notification ? "#FFFFFF":"#A9C7FF"
    let path=MenuGlyph.bars.map { x,y,h in
        let dy=h/2-MenuGlyph.radius
        return "M\(center+x),\(center-y-dy)V\(center-y+dy)"
    }.joined(separator:" ")
    let tile=notification ? "":"    <path android:fillColor=\"#1B1D25\" android:pathData=\"M0,0H64V64H0Z\"/>\n"
    let size=notification ? 24:48
    let xml="""
    <vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="\(size)dp" android:height="\(size)dp"
        android:viewportWidth="\(side)" android:viewportHeight="\(side)">
    \(tile)    <path android:strokeColor="\(ink)" android:strokeLineCap="round" android:strokeWidth="4.7"
            android:pathData="\(path)"/>
        <path android:fillColor="\(ink)" android:pathData="M\(center-2.35),\(center)a2.35,2.35 0,1 0,4.7 0a2.35,2.35 0,1 0,-4.7 0Z"/>
    </vector>

    """
    try xml.write(toFile:"../../android/src/main/res/drawable/"+name+".xml",atomically:true,encoding:.utf8)
}
try android("icon",notification:false)
try android("notification_wave",notification:true)
