
private var demoPage=0
@main struct SequenceRenderer {
    static func file(_ path:String)->URL {URL(fileURLWithPath:path)}
    @MainActor static func main() throws {
        let app=NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let model=Model()
        let src=try Data(contentsOf:file("input.f32")).withUnsafeBytes{Array($0.bindMemory(to:Float.self))}
        var dst=[Float](repeating:0,count:src.count)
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
        var pressLog=PlayHistory()
        for f in 0..<1200 {
            let beat=Float(f)/25
            let pad:Pad=f<400 ? .joy:f<600 ? .sony:.classic
            let fx=(17..<23).contains(beat)
            let a=Float.pi*(beat-17)
            let touch=fx ? cos(a)*0.58:0
            let pos=fx ? sin(a):0
            let down=(24.25..<27.25).contains(beat) || (28.25..<31.5).contains(beat)
            let filter:Float=beat>32.5 && beat<40 ? 0.49*(1-cos(min(1,min((beat-32.5)/4.5,(40-beat)/1.8))*Float.pi)):0
            let key:UInt32=down ? 512:0
            if [0,400,600].contains(f) {pressLog=PlayHistory()}
            var raw=PadInput()
            raw.live=true;raw.held=key;raw.scratch=touch;raw.ry = -filter
            if key != previous && key != 0 {raw.events=[KeyStroke(index:9,time:Double(f)/60)]}
            pressLog.update(raw,raw,PlayOptions(dj:true,keys:true),remix:true,now:Double(f)/60,nintendo:pad != .sony)
            r.history=pressLog
            src.withUnsafeBufferPointer {ip in
                dst.withUnsafeMutableBufferPointer {op in
                    for chunk in 0..<4 {
                        utDeck(mix,touch,0,0)
                        utRemixControl(mix,key & ~previous,key,0,0,0,-filter,0,0,0.65,144)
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
            r.status=pad == .joy ? "Joy-Con L + R":"Switch Pro"
            r.rgb=pad == .sony ? [169,127,255]:[169,244,190]
            r.performance=fx ? "搓碟":down ? "循环":filter>0 ? "低通":"混音中"
            if [0,400,600].contains(f) {
                demoPage=pad == .sony ? 2:0
                model.pad=pad;model.options=Options.initial(for:pad)
                model.options.intensity=0.86;model.options.play.volume=0.65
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
        try controls.withUnsafeBytes {try Data($0).write(to:file("controls.bin"))}
        try dst.withUnsafeBytes {try Data($0).write(to:file("output.f32"))}
    }
}
