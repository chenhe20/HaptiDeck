import Foundation

@main struct Check {
    static func main() throws {
        var count=0
        func check(_ ok:Bool,_ name:String){
            if !ok {fatalError("FAIL "+name)}
            print("✓",name);count+=1
        }
        checkNintendo(check)
        for rate in [44100,48000,96000] {
            let bus=utCreate(Double(rate))!
            defer{utDestroy(bus)}
            var frames=[UTFrame](repeating:UTFrame(),count:64)
            utSpace(bus,0.78,0.72,0)
            var result=[UTFrame]()
            for block in 0..<100 {
                let data=(0..<(rate/100)).map{i -> Float in
                    let t=Double(block)/100+Double(i)/Double(rate)
                    guard t>0.12,t<0.70 else{return 0}
                    return Float(sin(2 * .pi * 52*t))*0.28
                }
                utAnalyze(bus,data,data,1,Int32(data.count))
                let n=utRead(bus,&frames,64,0)
                result+=frames.prefix(Int(n))
            }
            check(result.count==3000,"\(rate) Hz → 3000 samples")
            check(Grip(Array(result.prefix(360))).level==0,"silence")
            check(Grip(result).level>0.08 && Grip(result).level<=0.37,"level and ceiling")
            check(Grip(Array(result.suffix(220))).level<0.001,"tail stops")
            check(Grip(result).impact>0.15,"bass onset")
            check(Grip(Array(result[1100..<2000])).impact<0.08,"steady bass is not a kick")
            check(Grip(Array(result[800..<2020])).level==0,"steady 52 Hz has an actual motor-off interval")
            check(Grip(Array(result[800..<2020])).glide==0,"steady bass does not trigger a slide")
            check(Grip(Array(result.suffix(220))).air<0.001,"silence has no treble regardless of crisp setting")
            check(result.allSatisfy{$0.left==$0.right},"mono centered")
        }
        let bus=utCreate(48000)!
        defer{utDestroy(bus)}
        var f=[UTFrame](repeating:UTFrame(),count:64)
        utArticulation(bus,0,0)
        var high=(0..<12000).map{Float(0.48*sin(2 * Double.pi * 3600*Double($0)/48000))}
        high[6] = .nan;high[10] = .infinity
        utAnalyze(bus,high,high,1,12000)
        check(utRead(bus,&f,64,750)==0,"hold requested delay")
        check(utRead(bus,&f,64,686)==64 && f.allSatisfy{$0.left.isFinite && abs($0.left)<0.025},"reject treble and nonfinite samples")
        check(Grip(f).air>0.35,"high band drives lights with crisp disabled")
        utFlush(bus)
        check(utRead(bus,&f,64,0)==0,"flush")
        let left=Session.pulse(0.074),right=Session.pulse(0.454)
        check(left.right==0 && right.left==0 && left.left != 0 && right.right != 0,"left/right patterns")
        f[0]=left
        let l=Grip([left])
        let first=Packet.sony(sequence:17,index:0,first:true,frames:f)
        let next=Packet.sony(sequence:2,index:1,first:false,frames:f)
        check(first.count==206 && first[1]==16 && first[0]==0x33 && first[13] != 0 && first[14]==0,"Sony start, wrap, channel order")
        check(next.count==142 && next[0]==0x32 && next[6]==2,"Sony continuation")
        let led=Packet.control(sequence:0,rgb:[1,2,3])
        check(led.count==78 && led[3]==0 && Array(led[47...49])==[1,2,3],"RGB independent of motors")
        check(SwitchRadio.matches(Data([0,0,0,0,0,126,5,105,32])) && !SwitchRadio.matches(Data([0])),"Switch 2 Pro discovery")
        let packet=Packet.pro(sequence:18,grip:l)
        check(packet.count==42 && packet[1]==0x52 && packet[17]==0x12 && packet[5]&128>0,"Pro 2 left only")
        let idle=Packet.pro(sequence:1,grip:Grip([]))
        check(idle[1]==17 && idle[17]==17 && idle.filter{$0 != 0}.count==2,"Pro 2 stop")
        let reset=Packet.control(sequence:7,rgb:nil,release:true)
        check(reset[4]==8 && reset[47]==0,"separate Bluetooth LED reset")
        var show=LightShow()
        let accent1=show.rgb(l,enabled:true,now:1)
        let rest=show.rgb(Grip([]),enabled:true,now:1.44)
        let accent2=show.rgb(l,enabled:true,now:1.5)
        check(accent1 != accent2 && rest.max()!<20,"change accent on new hit and fade in between")
        check(show.rgb(l,enabled:false,now:2)==[0,0,0],"disabled lights")
        for idx in 0...2 {
            let col=LightShow.test(Double(idx)*0.72+0.1)
            let sample=Packet.control(sequence:0,rgb:col,rumble:Grip([]))
            check(sample[47+idx]==255 && sample[4]==4 && sample[5]==0 && sample[6]==0,"lamp test channel \(idx) has zero rumble")
        }
        let b=utCreate(48000)!
        defer {utDestroy(b)}
        utParams(b,0.38,0.87,0.67)
        var responses=[UInt8]()
        for i in 0..<240 {
            let samples=(0..<1024).map { j -> Float in
                let t=Double(i*1024+j)/48000
                let u=t.truncatingRemainder(dividingBy:0.5)
                let level = Int(t*2)%2==0 ? 0.3:0.075
                return Float(level*sin(2*Double.pi*74*u)*exp(-u*26))
            }
            utAnalyze(b,samples,samples,1,1024)
            _=utRead(b,&f,64,0)
            let g=Grip(f)
            let control=Packet.control(sequence:0,rgb:nil,rumble:g)
            responses.append(max(control[5],control[6]))
        }
        let maxima=(0..<10).map{ beat -> Int in
            let pos=beat*1500/64
            return Int(responses[pos..<pos+8].max()!)
        }
        check(maxima.allSatisfy{$0>1},"quiet kicks retained")
        check(maxima[2]>maxima[3]+8,"strong/weak accent contrast")
        check(responses.filter{$0>0}.count<70,"sparse pulses over five seconds")
        // The same kick, plus a quieter broadband strike in the space after it.
        func response(crisp:Float, density:Float) -> (Int,Int,Int,Int) {
            let bus=utCreate(48000)!
            defer {utDestroy(bus)}
            utParams(bus,0.54,0.94,0.67)
            utArticulation(bus,crisp,density)
            var main=0,detail=0,crossings=0,active=0
            var previous:Float=0
            for block in 0..<24 {
                var samples=[Float]()
                for j in 0..<1024 {
                    let t=Double(1024*block+j)/48000
                    let u=t-0.25
                    let bass=0.125*sin(110*Double.pi*t)
                    let kick=0.23*sin(2*Double.pi*(66*t+2.8*(1-exp(-48*t))))*exp(-t*20)
                    let clap=u<0 ? 0:(0.105*sin(540*Double.pi*u)+0.10*sin(2760*Double.pi*u))*exp(-u*63)
                    samples.append(Float(bass+kick+clap))
                }
                utAnalyze(bus,samples,samples,1,1024)
                _=utRead(bus,&f,64,0)
                let packet=Packet.control(sequence:0,rgb:nil,rumble:Grip(f))
                if packet[5]>0 || packet[6]>0 {active+=1}
                if block<5 {
                    main=max(main,Int(packet[5]))
                    for frame in f {
                        if frame.right>0 && previous<=0 {crossings+=1}
                        previous=frame.right
                    }
                }
                if block>=10 { detail=max(detail,Int(packet[5])) }
            }
            return (main,detail,crossings,active)
        }
        let bright=response(crisp:0.72,density:0.68)
        let dark=response(crisp:0,density:0.68)
        let sparse=response(crisp:0.72,density:0)
        print("bright / dark / sparse",bright,dark,sparse)
        check(bright.0>80 && bright.0>dark.0,"stronger high motor on kick")
        check(bright.2>dark.2,"faster waveform attack")
        check(bright.1>12 && bright.1<bright.0,"distinct secondary strike")
        check(sparse.1==0 && sparse.0>0,"density zero leaves only kick")
        check(bright.3<11,"short hits leave gaps")
        let old=Data(#"{"preset":1,"intensity":0.48,"punch":0.87,"weight":0.67,"light":1,"output":2}"#.utf8)
        var restored=try JSONDecoder().decode(Options.self,from:old)
        check(restored.lightsEnabled && restored.intensity==0.48 && restored.crisp==0.72,"old profile retained")
        let lightProfile=Data(#"{"preset":4,"intensity":1,"punch":0.39,"weight":0.34,"savedCrisp":1,"savedDensity":1,"light":0,"output":0}"#.utf8)
        let migrated=try JSONDecoder().decode(Options.self,from:lightProfile)
        let data=try JSONEncoder().encode(migrated)
        check(migrated.intensity==1 && migrated.punch==0.39 && migrated.weight==0.34 && migrated.density==1 && migrated.crisp==1,"retain manual settings from former light profile")
        check(!String(decoding:data,as:UTF8.self).contains("preset"),"discard legacy mode without saving it again")
        var legacyLights=try JSONDecoder().decode(Options.self,from:Data(String(decoding:old,as:UTF8.self).replacingOccurrences(of:#""light":1"#,with:#""light":3"#).utf8))
        check(!legacyLights.lightsEnabled,"previously disabled lighting stays off")
        legacyLights.lightsEnabled=true
        let lightsOn=try JSONDecoder().decode(Options.self,from:JSONEncoder().encode(legacyLights))
        check(lightsOn.lightsEnabled,"single lighting switch persists")
        restored.crisp=0.12;restored.density=0.21
        let saved=try JSONDecoder().decode(Options.self,from:JSONEncoder().encode(restored))
        check(saved.crisp==0.12 && saved.density==0.21,"new controls persist")
        let fx=StageOptions()
        check(!restored.stage.speaker && !restored.stage.triggers && restored.stage.width>0,"speaker and triggers default off for older profiles")
        let activeFX=TriggerState(bass:2,strike:3)
        let both=Packet.control(sequence:3,rgb:[23,17,11],rumble:l,triggers:activeFX,speaker:true)
        check(both[3]==0xaf && both[4]==0x84 && both[8]==104 && both[10]==0x30 && both[47]==23,"single effects packet with playback, lights, motors and triggers")
        check(both[13]==0x26 && both[22]==26 && both[24]==0x21 && both[25]==0xfc,"independent R2 vibration / L2 resistance")
        let off=Packet.control(sequence:5,rgb:nil,rumble:Grip([]),release:true,triggers:.init(),speaker:false)
        check(off[13]==5 && off[24]==5 && off[5]==0 && off[6]==0 && off[8]==0,"neutralize all active effects")
        var rhythm=TriggerTrack()
        var hard=Grip([])
        hard.input=0.8;hard.attack=0.85;hard.bass=0.8
        let hit=rhythm.value(hard,amount:0.62,now:0)
        hard.attack=0
        let tail=rhythm.value(hard,amount:0.62,now:0.09)
        check(hit.strike>0 && hit.bass>0 && tail.strike==0 && tail.bass>0,"right trigger short, left follows sustained bass")
        check(rhythm.value(Grip([]),amount:1,now:0.1)==TriggerState(),"silence releases both triggers")
        let scene=StageDemo()
        var settings=Options()
        settings.stage.triggers=true;settings.stage.speaker=true
        var lamp=LightShow(), scenes=Set<String>()
        var index=0,panL=false,panR=false,up=false,down=false
        let encoder=RoomEncoder()!
        var decoded=[Float](repeating:0,count:960),peak:Float=0
        var silent:Float=0
        while !scene.ended {
            let samples=scene.next(settings,count:64)
            let g=Grip(samples)
            let now=Double(index)*64/3000
            let lampColor=lamp.rgb(g,enabled:true,now:now,brightness:fx.brightness)
            scenes.insert(lamp.phase.rawValue)
            if g.pan>0.5 && g.left>2*g.right && g.left>0.01 {panL=true}
            if g.pan < -0.5 && g.right>2*g.left && g.right>0.01 {panR=true}
            if g.glide>0.15 && g.level>0.005 {up=true}
            if g.glide < -0.15 && g.level>0.005 {down=true}
            let opus=encoder.packet(samples,volume:0.3,sequence:1,clock:UInt8(truncatingIfNeeded:index*2))!
            precondition(opus.count==78 && opus[4]==0x7e && opus[10]==0xd3 && opus[11]==31)
            if index%5==0 {
                let size=opus.withUnsafeBufferPointer {utDecodeTest($0.baseAddress!+12,&decoded)}
                precondition(size==960)
                peak=max(peak,decoded.map{abs($0)}.max()!)
            }
            if now>5.65 && now<5.95 {silent=max(silent,g.level);precondition(lampColor==[0,0,0])}
            index+=1
        }
        print("demo",index,panL,panR,up,down,scenes.sorted(),peak)
        check(panL && panR,"stereo placement reaches both grips")
        check(up && down,"pitch slides in both directions")
        check(peak>0.005 && peak<0.5,"Opus loopback has audible signal and headroom")
        check(silent<0.001 && scenes.contains("静音"),"break goes dark and releases grips")
        check(scenes.contains("重拍回归") && scenes.contains("蓄力"),"build and return detected from audio")
        var constant=LightShow(), steady=Grip([])
        steady.input=0.4;steady.air=0.5
        let falseBuild=(0..<300).contains { i in
            _=constant.rgb(steady,enabled:true,now:Double(i)/50)
            return constant.phase == .build
        }
        check(!falseBuild,"steady high band does not create a build")
        var rising=Grip([])
        rising.left=0.2;rising.right=0.2;rising.glide=0.6;rising.pitch=85
        var falling=rising
        falling.glide = -0.6;falling.pitch=35
        let upBT=Packet.control(sequence:0,rgb:nil,rumble:rising)
        let downBT=Packet.control(sequence:0,rgb:nil,rumble:falling)
        check(upBT[5]>downBT[5] && upBT[6]<downBT[6],"compatible rumble changes motor mix with bass pitch")
        check(Packet.pro(sequence:0,grip:rising) != Packet.pro(sequence:0,grip:falling),"Pro 2 changes low carrier for opposite slide directions")
        let centered=StageDemo()
        var flat=Options()
        flat.stage.width=0;flat.stage.glide=0
        var disabledFX=true
        while !centered.ended {
            let data=centered.next(flat,count:64)
            disabledFX = disabledFX && data.allSatisfy{$0.music.pan==0 && $0.music.glide==0}
        }
        check(disabledFX,"zero sliders disable spatial and glide cues")
        let clean=StageDemo()
        let disabled=Options()
        var baseline:Float=0
        for _ in 0..<48 {
            let block=clean.next(disabled,count:64)
            for frame in block {baseline=max(baseline,abs(frame.music.room.0))}
        }
        check(baseline==0,"no speaker feed when disabled")
        var link=SpeakerPacing()
        check(!link.ready,"warm up with silent frames")
        for i in 0..<6 {link.observe(now:Double(i)*0.02133,elapsed:0.002)}
        check(link.ready,"stable link enables sound")
        for i in 6..<10 {link.observe(now:Double(i)*0.030,elapsed:0.029)}
        for i in 10..<60 {link.observe(now:Double(i)*0.030,elapsed:0.002)}
        check(link.blocked && !link.ready,"persistent stalls latch speaker mute")
        var stalled=SpeakerPacing()
        stalled.observe(now:1,elapsed:0.1)
        check(stalled.blocked,"severe stall stops playback during warmup")
        let notes=SpeakerTest()
        var quiet=true, noteCount=0, sounding=false
        while !notes.ended {
            let block=notes.next(count:64)
            let grip=Grip(block)
            quiet = quiet && grip.level==0 && grip.attack==0 && grip.bass==0
            let hasTone=block.contains{abs($0.music.room.0)>0.005}
            if hasTone && !sounding {noteCount+=1}
            sounding=hasTone
        }
        check(quiet && noteCount==3 && !sounding,"three separated notes with no grip or trigger cues")
        try checkPerformance(check)
        checkRemix(check)
        checkRadioRecovery(check)
        checkDeck(check)
        checkMixRecovery(check)
        print(count,"checks passed")
    }
}
