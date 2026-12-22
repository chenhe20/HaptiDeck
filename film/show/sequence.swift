
private var demoPage=0
@main struct SequenceRenderer {
    static func file(_ path:String)->URL {URL(fileURLWithPath:path)}
    @MainActor static func main() throws {
        let app=NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let model=Model()
        let src=try Data(contentsOf:file("input.f32")).withUnsafeBytes{Array($0.bindMemory(to:Float.self))}
        var dst=[Float](repeating:0,count:src.count)
        let amount=Float(ProcessInfo.processInfo.environment["MIX_LEVEL"] ?? "0.65") ?? 0.65
        precondition(amount>=0 && amount<=1)
        let mix=utRemixCreate(48000)!, bus=utCreate(48000)!
        defer {utRemixDestroy(mix);utDestroy(bus)}
        utParams(bus,0.86,0.94,0.67);utArticulation(bus,0.72,0.68);utSpace(bus,0.78,0.72,0)
        var h=[UTFrame](repeating:UTFrame(),count:50),controls=[Float]()
        var panel=Panel(model:model)
        var previous:UInt32=0
        let cs=CGColorSpace(name:CGColorSpace.sRGB)!
        let dir=FileManager.default
        let url=file("meter.bin")
        dir.createFile(atPath:url.path,contents:nil)
        let writer=try FileHandle(forWritingTo:url)
        var r=Meter();r.connected=true;r.input=true;r.running=true;r.remixing=true
        var phase:Float=0
        var pressLog=PlayHistory(),edges=EdgeBuffer(),lamps=LightShow()
        var actions=[Float]()
        for f in 0..<1200 {
            let beat=Float(f)*152/3600
            let pad:Pad=f<474 ? .sony:f<758 ? .joy:.classic
            func active(_ from:Float,_ to:Float)->Bool {beat>=from && beat<to}
            func arch(_ from:Float,_ to:Float)->Float {
                active(from,to) ? sin(.pi*(beat-from)/(to-from)):0
            }
            let fx=active(10,14)
            let a=Float.pi*(beat-10)
            let touch=fx ? cos(a)*0.62:0
            let pos=fx ? sin(a):0
            let down=active(32.25,33.9) || active(34.25,35.9)
            let filter=0.974*arch(36.25,41.75)
            let pitch=0.88*arch(6,9.25)
            let room=0.91*arch(16,19.6)
            var key:UInt32=0
            if active(2,3.18) {key=PadKey.triangle.mask}
            if active(4,4.95) || active(27,28.5) {key=PadKey.circle.mask}
            if active(16,19.6) {key=PadKey.l3.mask}
            if active(23,24) || active(25,25.66) {key=PadKey.up.mask}
            if down {key=PadKey.r1.mask}
            if [0,474,758].contains(f) {pressLog=PlayHistory();edges=EdgeBuffer()}
            var raw=PadInput()
            raw.live=true;raw.held=key;raw.scratch=touch;raw.ry = -filter;raw.right=Double(pitch);raw.room=room
            edges.read(key,0,raw.right,Double(f)/60)
            raw.events=edges.drain()
            // Hide the last scratch hint during the haptic close-up. Keep the
            // input history in place as the track plays without a DJ gesture.
            var display=raw
            display.live = !active(14,16)
            pressLog.update(display,raw,PlayOptions(dj:true,keys:true),remix:true,now:Double(f)/60,nintendo:pad != .sony)
            r.history=pressLog
            src.withUnsafeBufferPointer {ip in
                dst.withUnsafeMutableBufferPointer {op in
                    for chunk in 0..<4 {
                        utDeck(mix,touch,room,0)
                        utRemixControl(mix,key & ~previous & ~PadKey.l3.mask,key & ~PadKey.l3.mask,0,0,0,-filter,0,pitch,amount,152)
                        previous=key
                        let i=f*1600+chunk*400
                        let p=op.baseAddress!+i
                        utRemixProcess(mix,ip.baseAddress!+i,p,200)
                        utTrace(bus,p,p+1,2,200);utAnalyze(bus,p,p+1,2,200)
                    }
                }
            }
            precondition(utRead(bus,&h,50,0)==50)
            let g=Grip(h)
            r.left=g.left;r.right=g.right
            r.scope.read(bus);r.scope.wet=utRemixWet(mix);r.scope.cutoff=utRemixCutoff(mix)
            r.status=pad == .sony ? "DualSense":pad == .joy ? "Joy-Con L + R":"Switch Pro"
            r.rgb=lamps.rgb(g,enabled:true,now:Double(f)/60,wet:Double(r.scope.wet))
            actions += [Float(key),pitch,room]+r.rgb.map{Float($0)/255}
            r.performance=fx ? "搓碟":down ? "循环":filter>0 ? "低通":"混音中"
            if [0,474,758].contains(f) {
                demoPage=pad == .sony ? 2:0
                model.pad=pad;model.options=Options.initial(for:pad)
                model.options.intensity=0.86;model.options.play.volume=Double(amount)
                model.meter=r
                panel=Panel(model:model)
                let view=NSHostingView(rootView:panel)
                let win=NSWindow(contentRect:NSRect(origin:.zero,size:view.fittingSize),styleMask:[.borderless],backing:.buffered,defer:false)
                win.contentView=view;win.appearance=NSAppearance(named:.darkAqua)
                view.frame=NSRect(origin:.zero,size:view.fittingSize)
                view.layoutSubtreeIfNeeded()
                let rect=view.bounds
                print(f,rect)
                let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:4*Int(rect.width),pixelsHigh:4*Int(rect.height),bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
                rep.size=rect.size
                view.cacheDisplay(in:rect,to:rep)
                try rep.representation(using:.png,properties:[:])!.write(to:file("panel\(f).png"))
            }
            model.meter=r
            phase += (fx ? touch*0.35:down ? 0.062:0.015)
            controls += [g.left,g.right,g.impact,g.input,pos,touch,down ? 1:0,filter,phase,r.scope.wet,r.scope.cutoff,g.bass]
            try autoreleasepool {
                let meter=ImageRenderer(content:panel.meter.frame(width:312).environment(\.colorScheme,.dark).foregroundStyle(Color.white))
                meter.scale=4
                let img=meter.cgImage!
                if f==0 {print("meter",img.width,img.height)}
                let ctx=CGContext(data:nil,width:img.width,height:img.height,bitsPerComponent:8,bytesPerRow:img.width*4,space:cs,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
                ctx.draw(img,in:CGRect(x:0,y:0,width:img.width,height:img.height))
                try writer.write(contentsOf:Data(bytesNoCopy:ctx.data!,count:img.width*img.height*4,deallocator:.none))
            }
        }
        try writer.close()
        try actions.withUnsafeBytes {try Data($0).write(to:file("actions.bin"))}
        try controls.withUnsafeBytes {try Data($0).write(to:file("controls.bin"))}
        try dst.withUnsafeBytes {try Data($0).write(to:file("output.f32"))}
    }
}
