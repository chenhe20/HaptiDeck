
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
        let short=ProcessInfo.processInfo.environment["ENCORE"]=="1"
        let groove=ProcessInfo.processInfo.environment["GROOVE"]=="1"
        let punch=groove && ProcessInfo.processInfo.environment["PUNCH"]=="1"
        let score=short ? try Data(contentsOf:file("score.bin")).withUnsafeBytes{Array($0.bindMemory(to:Float.self))} : []
        let rush=ProcessInfo.processInfo.environment["RUSH"]=="1"
        let fieldEdit=punch && ProcessInfo.processInfo.environment["FIELD"]=="1"
        var fieldTrack=[Float]()
        let pulse=ProcessInfo.processInfo.environment["PULSE"]=="1"
        var shoulders=UTShoulders(),shoulderTrack=[Float](),field=JoyField()
        let kit=JoyDrums()
        var drumPlay=Options.initial(for:.joy).play
        drumPlay.volume=punch ? 0.72:groove ? 0.56:0.94
        var drumInput=PadInput(),voiceClock=0
        var lastPad:Pad?
        for f in 0..<1200 {
            func cue(_ column:Int)->Float {score[16*f+column]}
            let beat=Float(f)*152/3600
            let pad:Pad=short ? [Pad.sony,.joy,.classic][Int(cue(0))] : (f<474 ? .sony:f<758 ? .joy:.classic)
            let change=pad != lastPad
            lastPad=pad
            func active(_ from:Float,_ to:Float)->Bool {beat>=from && beat<to}
            func arch(_ from:Float,_ to:Float)->Float {
                active(from,to) ? sin(.pi*(beat-from)/(to-from)):0
            }
            let fx=short ? abs(cue(3))>0.018 : (active(10,14))
            let a=Float.pi*(beat-10)
            let touch=short ? cue(3) : (fx ? cos(a)*0.62:0)
            let pos=short ? cue(2) : (fx ? sin(a):0)
            let down=short ? cue(1)==512 : (active(32.25,33.9) || active(34.25,35.9))
            let filter=short ? cue(5) : (0.974*arch(36.25,41.75))
            let pitch=short ? cue(4) : (0.88*arch(6,9.25))
            let room=short ? (rush ? cue(13):0) : (0.91*arch(16,19.6))
            var key:UInt32=0
            if active(2,3.18) {key=PadKey.triangle.mask}
            if active(4,4.95) || active(27,28.5) {key=PadKey.circle.mask}
            if active(16,19.6) {key=PadKey.l3.mask}
            if active(23,24) || active(25,25.66) {key=PadKey.up.mask}
            if down {key=PadKey.r1.mask}
            if short {key=UInt32(cue(1))}
            let level:Float
            if rush && ((f<238 && key != 0) || (f>530 && f<627) || (f>765 && f<858)) {level=0.155}
            else if punch {
                if key==PadKey.triangle.mask || key==PadKey.r1.mask {level=0.29}
                else if pad == .joy && f<858 {level=0.265}
                else if pad == .classic && f<858 {level=0.19}
                else {level=amount}
            } else if groove {
                level=pad == .joy ? 0.13:f<284 ? 0.115:f<700 ? 0.19:f<858 ? 0.10:amount
            } else {
                level=short && pad == .joy ? 0.27:amount
            }
            let separated=fieldEdit && pad == .joy && f<568
            var landing:Float = -1
            if change {pressLog=PlayHistory();edges=EdgeBuffer()}
            var raw=PadInput()
            if short && pad == .classic {raw.lx=cue(8);raw.ly=cue(9)}
            raw.live=true;raw.held=key;raw.scratch=touch;raw.ry = -filter;raw.right=Double(pitch);raw.room=room >= 0.01 ? room:0
            // R3 is a brief echo tap. Keep the L3 tilt gesture separate.
            if rush && key==PadKey.r3.mask {raw.taps=key}
            if pulse && pad == .classic {
                raw.left=(key & 1024) != 0 ? 1:0
                raw.right=(key & 2048) != 0 ? 1:0
            }
            edges.read(key,raw.left,raw.right,Double(f)/60)
            raw.events=edges.drain()
            if short {
                // Pass button edges through the same drum bus as live input so
                // pressing A clears the preceding wrist label immediately.
                drumInput.events+=raw.events
                drumInput.held=raw.held
                for i in 0...1 where cue(6+i)>0 {
                    drumInput.joyHits.append(JoyHit(side:i==0 ? .left:.right,power:Double(cue(6+i)),time:Double(f)/60))
                }
            }
            raw.joyHits=drumInput.joyHits
            pressLog.update(raw,raw,PlayOptions(dj:true,keys:true,motion:pad.isJoy),remix:true,now:Double(f)/60,nintendo:pad != .sony)
            r.history=pressLog
            let previousKey=previous
            src.withUnsafeBufferPointer {ip in
                dst.withUnsafeMutableBufferPointer {op in
                    for chunk in 0..<4 {
                        var drumCut:UInt32=0
                        // JoyDrums supplies 20 ms of samples per call. Feed the original
                        // 15 kHz voice bus in real time, independent of video frame rate.
                        if short && f*800+chunk*200>=voiceClock {
                            let now=Double(f*800+chunk*200)/48000
                            if fieldEdit {
                                drumInput.live=separated
                                if separated {
                                    // Signed accelerometer samples drive the production motion engine.
                                    for side in [SwitchSide.left,.right] {
                                        var v=[UInt8](repeating:0,count:62)
                                        let angle=Double(cue(12))
                                        let x=Int(sin(angle)*4096)*(side == .left ? 1:-1)
                                        let z=Int(cos(angle)*4096)
                                        for (index,value) in [(48,x),(52,z)] {
                                            v[index]=UInt8(truncatingIfNeeded:value)
                                            v[index+1]=UInt8(truncatingIfNeeded:value>>8)
                                        }
                                        drumInput.pose(JoyPose(v,at:48,side:side,ble:true,now:now),side)
                                    }
                                }
                            }
                            var grip=Grip(h)
                            if pulse {
                                // The master supplies all percussion. Use motion data only
                                // for the controller display and stereo processing.
                                _=field.update(drumInput,drumPlay,now,&grip,0.9)
                            } else {
                                let hit=kit.render(drumInput,play:drumPlay,now:now,grip:&grip,intensity:0.9)
                                drumCut=hit.cut
                                utRemixVoice(mix,hit.notes,Int32(hit.notes.count))
                            }
                            if fieldEdit {
                                let state=pulse ? field:kit.field
                                utJoyField(mix,state.spread,state.landing,state.active ? 1:0)
                                if state.landing>=0 {landing=state.landing;print("Return",f,state.landing)}
                            }
                            drumInput.joyHits=[];drumInput.events=[]
                            voiceClock+=960
                        }
                        utDeck(mix,touch,room,0)
                        utRemixControl(mix,drumCut | (key & ~previous & ~PadKey.l3.mask),key & ~PadKey.l3.mask,raw.lx,raw.ly,0,-filter,Float(raw.left),Float(raw.right),level,152)
                        previous=key
                        let i=f*1600+chunk*400
                        let p=op.baseAddress!+i
                        utRemixProcess(mix,ip.baseAddress!+i,p,200)
                        // Parallel scratch bus: keep the consonants and the kick on time.
                        if groove && f<150 {
                            for n in 0..<400 {
                                let original=ip[i+n]
                                p[n]=original+(punch ? 0.68:0.39)*(p[n]-original)
                            }
                        }
                        utTrace(bus,p,p+1,2,200);utAnalyze(bus,p,p+1,2,200)
                    }
                }
            }
            precondition(utRead(bus,&h,50,0)==50)
            var g=Grip(h)
            if pulse {
                let down=UInt8((key>>10)&3),edges=UInt8(((key & ~previousKey)>>10)&3)
                let z=utNintendoShoulders(&shoulders,Double(f)/60,pad == .classic ? 3:0,down,edges,0.86,g.bass,g.attack,152)
                shoulderTrack += [z.left,z.right]
                g.left=max(g.left,z.left);g.right=max(g.right,z.right)
                g.impact=max(g.impact,z.impact)
            }
            r.left=g.left;r.right=g.right
            r.scope.read(bus);r.scope.wet=utRemixWet(mix);r.scope.cutoff=utRemixCutoff(mix)
            r.status=pad == .sony ? "DualSense":pad == .joy ? "Joy-Con L + R":"Switch Pro"
            r.rgb=lamps.rgb(g,enabled:true,now:Double(f)/60,wet:Double(r.scope.wet))
            actions += [Float(key),pitch,room]+r.rgb.map{Float($0)/255}
            r.performance=fx ? "搓碟":down ? "循环":filter>0 ? "低通":"混音中"
            if short {r.gesture=pad == .joy ? kit.label:"";r.performance=r.status}
            if fieldEdit {
                let state=pulse ? field:kit.field
                r.leftReady=separated;r.rightReady=separated
                r.fieldCue=separated ? state.cue:.ready
                r.spread=Int((state.spread*100).rounded())
                r.returnSpeed=Int(state.lastSpeed*100)
                if separated {
                    r.gesture=pulse ? (state.cue == .wide ? "声场 \(r.spread)%":""):kit.display
                }
                fieldTrack += [state.spread,landing]
            }
            if change {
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
                try rep.representation(using:.png,properties:[:])!.write(to:file("panel\(pad == .sony ? 0:pad == .joy ? 474:758).png"))
            }
            model.meter=r
            phase += short ? (fx ? touch*0.31:down ? 0.063:0.013) : (fx ? touch*0.35:down ? 0.062:0.015)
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
        if fieldEdit {
            try fieldTrack.withUnsafeBytes{try Data($0).write(to:file("field.bin"))}
        }
        if pulse {try shoulderTrack.withUnsafeBytes{try Data($0).write(to:file("shoulders.bin"))}}
        try actions.withUnsafeBytes {try Data($0).write(to:file("actions.bin"))}
        try controls.withUnsafeBytes {try Data($0).write(to:file("controls.bin"))}
        try dst.withUnsafeBytes {try Data($0).write(to:file("output.f32"))}
    }
}
