import Foundation

func checkPerformance(_ check:(Bool,String)->Void) throws {
    var edge=EdgeBuffer()
    edge.read(2,0,0,0);edge.read(2,0,0,0.002);edge.read(0,0,0,0.004)
    edge.read(8,0,0,0.006);edge.read(0,0,0,0.007);edge.read(2,0,0,0.008)
    check(edge.drain().map(\.index)==[1,3,1],"history preserves repeated taps within one display interval")
    check(edge.drain().isEmpty,"key events consumed once")
    edge.read(0,0.14,0,1);edge.read(0,0.08,0,2);edge.read(0,0.12,0,3)
    check(edge.drain().map(\.index)==[10],"trigger hysteresis suppresses repeated taps")
    var log=PlayHistory(),sample=PadInput()
    sample.live=true
    let enabled=PlayOptions(dj:true,keys:true)
    for i in 0...9 {
        sample.events=[KeyStroke(index:i,time:Double(i))]
        log.update(sample,sample,enabled,remix:true,now:Double(i))
    }
    check(log.strokes.map(\.index)==[4,5,6,7,8,9] && log.hint=="四分之一拍循环","history shows latest six with DJ hint")
    check(log.strokes.last?.title(.classic)=="R" && log.strokes.last?.title(.sony)=="R1","shoulder labels follow connected device")
    log.update(sample,sample,enabled,remix:false,now:10)
    check(log.hint=="军鼓","solo instrument names follow live mapping")
    sample.events=[];log.update(sample,sample,enabled,remix:false,now:12)
    check(log.hint.isEmpty && log.strokes.count==6,"release expires label, leaves six events")
    var pair=PlayHistory(),chord=PadInput(events:[KeyStroke(index:11,time:0)],held:3072,live:true)
    pair.update(chord,chord,enabled,remix:true,now:0,nintendo:true)
    check(pair.hint=="双侧蓄力","a simultaneous ZL/ZR press labels the grip response")
    chord.held=2048;chord.events=[]
    pair.update(chord,chord,enabled,remix:true,now:0.1,nintendo:true)
    check(pair.hint=="升调","single ZR restores pitch control after a chord")
    var gestures=PlayHistory(),move=PadInput(live:true)
    func show(_ t:Double) {gestures.update(move,move,enabled,remix:true,now:t)}
    move.lx=0.8;show(0);move.ly=0.82;show(0.01);show(0.3)
    check(gestures.strokes.count==1 && gestures.hint=="快推","stick hold and diagonal jitter do not spam the history")
    move.lx=0;show(0.4);move.ry = -0.8;show(0.5)
    check(gestures.strokes.map{$0.title(.sony)}==["L →","L ↑","R ↓"] && gestures.hint=="低通","both sticks log direction changes")
    move.scratch=0.5;show(0.6);show(0.61);move.scratch = -0.6;show(0.64)
    check(gestures.strokes.count==5 && gestures.hint=="搓碟 ◀","scratch logs swipe and reversal separately")
    move=PadInput(live:true);move.room=0.6;show(0.72)
    move=PadInput(joyHits:[JoyHit(side:.right,power:1,time:1)],live:true)
    gestures.update(move,move,PlayOptions(motion:true),remix:true,now:1,nintendo:true)
    check(gestures.strokes.count==6 && gestures.strokes.last?.gesture == .wrist(left:false),"motion shares the bounded key history")
    var offline=PlayHistory()
    move=PadInput(live:true,lx:0.9,ry:0.8,scratch:0.6)
    offline.update(move,move,enabled,remix:false,now:1)
    check(offline.strokes.map{$0.title(.sony)}==["L →","R ↑","触摸板 →"] && offline.hint.isEmpty,"offline gestures remain visible without a false DJ hint")
    move=PadInput(live:true,lx:0.7)
    offline.update(move,move,PlayOptions(motion:true),remix:true,now:1.1,nintendo:true)
    move=PadInput(joyHits:[JoyHit(side:.left,power:1,time:1.2)],live:true)
    offline.update(move,move,PlayOptions(motion:true),remix:true,now:1.2,nintendo:true)
    check(offline.strokes.last?.gesture == .wrist(left:true) && offline.hint.isEmpty,"Joy-Con drums log with DJ switched off")
    var a=PadInput(),b=PadInput()
    a.live=true;b.live=true
    a.events=[KeyStroke(index:9,time:1.5)];b.events=[KeyStroke(index:0,time:1.4)]
    check(SwitchReader.merge([a,b]).events.map(\.index)==[0,9],"two Joy-Con halves merge in timestamp order")
    var reader=PadReader()
    var bytes=[UInt8](repeating:0,count:78)
    func push(_ time:Double){
        bytes.withUnsafeBufferPointer{reader.receive($0,now:time)}
    }
    push(0)
    check(!reader.consume(now:0).live,"reject non-Bluetooth input")
    bytes[0]=0x31;bytes[9]=8;push(0.01)
    bytes[6]=128;bytes[7]=255;bytes[9]=0x28;bytes[18]=21;push(0.025)
    let tap=reader.consume(now:0.026)
    check(tap.taps==2 && abs(tap.left-0.502)<0.001 && tap.right==1,"button and analog trigger layout")
    check(tap.speed==0,"reject isolated gyro spike")
    push(0.04)
    let held=reader.consume(now:0.045)
    check(held.taps==0 && held.speed>5000,"held button does not repeat, two rotation samples trigger")
    bytes[9]=0x88;push(0.055);bytes[9]=8;push(0.066)
    check(reader.consume(now:0.07).taps==8,"hold a quick tap across radio ticks")
    let stale=reader.consume(now:0.3)
    check(!stale.live && stale.right==0,"release keys on stale input")
    var gate=GestureGate()
    let fired=[0.0,4000,4400,0,3000,0,4500].enumerated().map{ i,v in
        gate.fire(v,sensitivity:0.55,now:Double(i)*0.04)>0
    }
    check(fired==[false,true,false,false,false,false,true],"motion requires rearming and cooldown")
    var strong=GestureGate(),weak=GestureGate()
    check(strong.fire(1300,sensitivity:1,now:1)>0 && weak.fire(1300,sensitivity:0,now:1)==0,"gesture sensitivity adjusts threshold")
    var o=Options()
    o.play=PlayOptions(aftershock:true,dj:true,keys:true,motion:true,tone:.rim)
    let decoded=try JSONDecoder().decode(Options.self,from:JSONEncoder().encode(o))
    check(o.play==decoded.play && !Options().play.playing,"persist kit and keep diagnostic settings silent")
    var hit=Grip([])
    hit.attack=0.8;hit.bass=0.65
    var guide=BeatGuide()
    for i in 0..<6 {
        _=guide.observe(hit,now:Double(i)*0.4)
        _=guide.observe(Grip([]),now:Double(i)*0.4+0.05)
    }
    check(guide.bpm==150 && guide.delay(now:2.087)>0 && guide.delay(now:2.05)==0,"short beat alignment only near the next subdivision")
    let player=PlayEngine()
    func peak(_ a:[Float])->Float {a.map{abs($0)}.max() ?? 0}
    var profile=Options.initial(for:.sony)
    check(profile.stage.triggers && profile.lightsEnabled && profile.play.keys && profile.play.dj && profile.play.motion && profile.play.aftershock,"DualSense initial music effects and interactive controls enabled")
    check(profile.triggerAmount>0 && profile.play.keys && !profile.stage.speaker,"triggers play notes and resist without replaying system audio")
    profile.play.motion=false
    let prior=try JSONDecoder().decode(Options.self,from:JSONEncoder().encode(profile))
    check(!prior.play.motion && prior.play.keys && prior.play.dj,"individual overrides persist")
    check(Options.initial(for:.pro).play.dj && !Options.initial(for:.pro).play.motion,"Switch 2 Pro enables DJ without wrist drums")
    func pressed(_ face:UInt8=8,_ shoulders:UInt8=0,_ misc:UInt8=0)->PadInput {
        var r=PadReader()
        var raw=[UInt8](repeating:0,count:78)
        raw[0]=0x31;raw[9]=8
        for i in 2...5 {raw[i]=128}
        raw.withUnsafeBufferPointer{r.receive($0,now:0)}
        raw[9]=face;raw[10]=shoulders;raw[11]=misc
        raw.withUnsafeBufferPointer{r.receive($0,now:0.015)}
        return r.consume(now:0.019)
    }
    let mapped:[(PadKey,PadInput)]=[
        (.square,pressed(0x18)),(.cross,pressed(0x28)),(.circle,pressed(0x48)),(.triangle,pressed(0x88)),
        (.up,pressed(0)),(.right,pressed(2)),(.down,pressed(4)),(.left,pressed(6)),
        (.l1,pressed(8,1)),(.r1,pressed(8,2)),(.create,pressed(8,16)),(.options,pressed(8,32)),
        (.l3,pressed(8,64)),(.r3,pressed(8,128)),(.ps,pressed(8,0,1)),(.touch,pressed(8,0,2)),(.mute,pressed(8,0,4))
    ]
    var sounds=Set<[Float]>()
    let active=Options.initial(for:.sony).play
    for (key,snapshot) in mapped {
        let player=PlayEngine()
        var note=[Float]()
        for i in 0..<24 {
            note+=player.render(active,i==0 ? snapshot:PadInput(live:true),Grip([]),now:Double(i)*64/3000)
        }
        check(snapshot.taps==key.mask && peak(note)>0.01 && peak(Array(note.suffix(320)))==0,"HID → instrument → release: "+String(describing:key))
        sounds.insert(note)
    }
    check(sounds.count==PadKey.allCases.count,"all 17 digital actions sound distinct")
    check(pressed(1).taps==PadKey.up.mask|PadKey.right.mask && pressed(7).taps==PadKey.left.mask|PadKey.up.mask,"diagonals combine two notes")
    check(pressed(8,12).taps==0,"no digital double hit on analog triggers")
    for key in [PadKey.l1,PadKey.r1] {
        let repeater=PlayEngine()
        var pattern=[Float]()
        for i in 0..<58 {
            let input=PadInput(taps:i==0 ? key.mask:0,held:i<32 ? key.mask:0,live:true)
            pattern+=repeater.render(active,input,Grip([]),now:Double(i)*64/3000)
        }
        check(peak(Array(pattern[6000..<10240]))>0.01 && peak(Array(pattern.suffix(1600)))==0,"hold and release "+String(describing:key))
    }
    let movements=[(1.0,0.0),(-1.0,0.0),(0.0,1.0),(0.0,-1.0)]
    var licks=Set<[Float]>()
    for (x,y) in movements {
        let player=PlayEngine()
        var signal=[Float]()
        for i in 0..<28 {
            signal+=player.render(active,PadInput(stickL:x,stickR:y,live:true),Grip([]),now:Double(i)*64/3000)
        }
        check(peak(signal)>0.01 && peak(Array(signal.suffix(1400)))==0,"stick requires re-centering")
        licks.insert(signal)
    }
    check(licks.count==4,"four stick directions produce separate effects")
    var echo=[Float]()
    for i in 0..<30 {echo+=player.render(o.play,PadInput(),hit,now:Double(i)*64/3000)}
    check(peak(Array(echo.prefix(375)))==0 && peak(echo)>0.04 && peak(Array(echo.suffix(3000)))==0,"one delayed aftershock per sustained onset, then silence")
    let delayed=PlayEngine()
    var early=Grip([])
    early.attack=0.8;early.bass=0.14
    _=delayed.render(o.play,PadInput(),early,now:0)
    early.attack=0;early.bass=0.26
    _=delayed.render(o.play,PadInput(),early,now:0.021)
    let tail=delayed.render(o.play,PadInput(),early,now:0.042)
    check(peak(tail)>0.015,"aftershock tolerates attack leading bass rise")
    let demo=StageDemo()
    var audible=0, frameIndex=0
    while !demo.ended {
        let samples=demo.next(o,count:64)
        if peak(player.render(o.play,PadInput(),Grip(samples),now:Double(frameIndex)*64/3000+20))>0.001 {audible+=1}
        frameIndex+=1
    }
    check(audible>10,"synthesized stage demo drives aftershock")
    var patterns=Set<[Float]>()
    for tone in Percussion.allCases {
        o.play.tone=tone
        let drum=PlayEngine()
        var signal=[Float]()
        for i in 0..<20 {
            signal+=drum.render(o.play,PadInput(speed:i==0 ? 5500:0,live:true),Grip([]),now:Double(i)*64/3000)
        }
        check(peak(signal)>0.018 && peak(signal)<0.18 && peak(Array(signal.suffix(800)))==0,"finite motion voice "+tone.rawValue)
        patterns.insert(signal)
    }
    check(patterns.count==6,"six distinct percussion renderings")
    var padSounds=Set<[Float]>()
    for bit in 0...3 {
        let dj=PlayEngine()
        var samples=[Float]()
        for i in 0..<12 {
            samples+=dj.render(o.play,PadInput(taps:i==0 ? 1<<bit:0,live:true),Grip([]),now:Double(i)*64/3000)
        }
        padSounds.insert(samples)
    }
    check(padSounds.count==4 && padSounds.allSatisfy{peak($0)>0.018},"four distinct DJ pad sounds")
    let keys=PlayEngine()
    let bass=keys.render(o.play,PadInput(left:1,live:true),Grip([]),now:1)
    let lead=PlayEngine().render(o.play,PadInput(right:1,live:true),Grip([]),now:1)
    check(bass != lead && peak(bass)>0.03 && peak(lead)>0.03,"left and right trigger voices")
    let soft=PlayEngine().render(o.play,PadInput(right:0.22,live:true),Grip([]),now:1)
    check(peak(lead)>peak(soft)*1.3,"trigger pressure increases intensity")
    var release=[Float]()
    for i in 0..<9 {release=keys.render(o.play,PadInput(),Grip([]),now:2+Double(i)*64/3000)}
    check(peak(release)==0,"trigger audio releases on input loss")
    var f=[UTFrame](repeating:UTFrame(),count:64)
    f[0].music.room=(0.6,0.6,0.6,0.6,0.6)
    PlayEngine.mix(lead,into:&f,room:0)
    check(f[0].music.room.0==lead[0] && Grip(f).level==0,"solo performance avoids program audio and grip feedback")
}

// These cases bypass the kit intentionally. A passing note trigger alone
// cannot establish that a control actually altered the song.
func checkRemix(_ check:(Bool,String)->Void){
    var play=Options.initial(for:.sony).play
    play.volume=0.78
    let n=480
    var base=[Float]()
    for i in 0..<n*120 {
        let a=Double(i)*2*Double.pi/48000
        let lo=0.13*sin(a*52)
        let hi=0.18*sin(a*(440+12*a))+0.07*sin(a*3561)
        base.append(Float(lo+hi));base.append(Float(lo-0.75*hi))
    }
    var prints=Set<[Float]>()
    for test in 0..<27 {
        let mix=utRemixCreate(48000)!
        defer{utRemixDestroy(mix)}
        var reader=PadReader(),raw=[UInt8](repeating:0,count:78)
        raw[0]=0x31;raw[9]=8
        for k in 2...5 {raw[k]=128}
        raw.withUnsafeBufferPointer{reader.receive($0,now:0)}
        switch test {
        case 0...3:raw[9]|=UInt8(16<<test)
        case 4...7:raw[9]=UInt8(2*(test-4))
        case 10,11:raw[test-4]=255
        case 8...15:raw[10]=UInt8(1<<(test-8))
        case 16...18:raw[11]=UInt8(1<<(test-16))
        default:raw[2+(test-19)/2]=test%2==1 ? 0:255
        }
        raw.withUnsafeBufferPointer{reader.receive($0,now:0.005)}
        if test==10 || test==11 {
            raw[6]=0;raw[7]=0
            raw.withUnsafeBufferPointer{reader.receive($0,now:0.006)}
        }
        var state=reader.consume(now:0.01)
        var out=[Float](repeating:0,count:base.count)
        for j in 0..<120 {
            if (60..<91).contains(j){
                state.control(mix,play,140)
                state.taps=0
            } else if j<60 {
                PadInput().control(mix,play,140)
            }
            base.withUnsafeBufferPointer{b in out.withUnsafeMutableBufferPointer{d in
                utRemixProcess(mix,b.baseAddress!+2*j*n,d.baseAddress!+2*j*n,Int32(n))
            }}
        }
        let region=120*n..<182*n
        let rms=sqrt(zip(out[region],base[region]).reduce(0.0){sum,p in sum+Double((p.0-p.1)*(p.0-p.1))}/Double(region.count))
        let label=test<19 ? PadInput.names[test]:["LX−","LX+","LY+","LY−","RX−","RX+","RY+","RY−"][test-19]
        check((test>=19 || state.observed==1<<test) && rms>0.015 && out.allSatisfy{$0.isFinite && abs($0)<=1} &&
              out.prefix(120*n)==base.prefix(120*n) && out.suffix(1000)==base.suffix(1000),
              "HID → stereo mix → timeout returns dry "+label+" ΔRMS "+String(format:"%.3f",rms))
        prints.insert(Array(out[region]))
    }
    check(prints.count>=25,"different program transformations across controls")
    for rate in [44100,48000,96000]{
        let mix=utRemixCreate(Double(rate))!
        defer {utRemixDestroy(mix)}
        var out=[Float](repeating:0,count:base.count)
        utRemixProcess(mix,base,&out,Int32(base.count/2))
        check(out==base && utRemixFrames(mix)==base.count/2,"neutral stereo bit-exact at "+String(rate))
        var active=[Float](repeating:0,count:rate)
        let tone=(0..<rate).map{Float(0.18*sin(2*Double.pi*500*Double($0/2)/Double(rate)))}
        for j in 0..<50 {
            utRemixControl(mix,0,0,0,1,0,0,0,0,0.8,140)
            let offset=j*rate/50
            tone.withUnsafeBufferPointer{a in active.withUnsafeMutableBufferPointer{b in
                utRemixProcess(mix,a.baseAddress!+offset,b.baseAddress!+offset,Int32(rate/100))
            }}
        }
        func magnitude(_ hz:Double)->Double{
            var a=0.0,b=0.0
            for j in (rate/4)..<(rate/2){
                let t=2*Double.pi*hz*Double(j)/Double(rate)
                a+=Double(active[2*j])*sin(t);b+=Double(active[2*j])*cos(t)
            }
            return hypot(a,b)*8/Double(rate)
        }
        check(magnitude(1000)>0.12 && magnitude(500)<0.07,"continuous stick shifts 500 Hz to 1000 Hz at "+String(rate))
    }
    let mix=utRemixCreate(48000)!
    defer{utRemixDestroy(mix)}
    let a=[Float](repeating:0,count:2048)
    var b=a
    let note=PlayEngine().render(play,PadInput(taps:2,live:true),Grip([]),now:0)
    utRemixVoice(mix,note,320)
    utRemixProcess(mix,a,&b,1024)
    check((b.max() ?? 0)>0.01 && b[92]==b[93],"kit reaches both channels without controller speaker")
    for _ in 0..<35 {utRemixProcess(mix,base,&b,1024)}
    check(b==Array(base.prefix(b.count)),"post-kit release returns to dry output")
}

private final class SimulatedSonyLink:SonyLink {
    var removed=false,closed=false
    var result:Int32=0,count=0,writes=0
    var input=PadInput(live:true)
    func read(_ now:Double,enabled:Bool)->PadInput {
        if input.live {count+=1}
        return enabled ? input:PadInput()
    }
    func write(_ bytes:[UInt8])->Int32 {
        precondition(!closed && !removed)
        writes+=1
        return result
    }
    func close(){precondition(!closed);closed=true}
}

func checkRadioRecovery(_ check:(Bool,String)->Void) {
    let radio=SonyRadio(),link=SimulatedSonyLink()
    let mix=utRemixCreate(48000)!
    defer {radio.close();utRemixDestroy(mix)}
    let f=[UTFrame](repeating:UTFrame(),count:64)
    let base=(0..<2048).map{Float(0.23*sin(Double($0/2)*0.111))}
    var out=base
    var opt=Options.initial(for:.sony)
    opt.play.volume=0.76
    let start=ProcessInfo.processInfo.systemUptime
    var tick=0
    func run(_ n:Int){
        for _ in 0..<n {
            radio.write(f,Grip(f),opt,now:start+Double(tick)*64/3000,remix:mix)
            utRemixProcess(mix,base,&out,1024)
            tick+=1
        }
    }
    radio.attach(link,now:start)
    run(12)
    check(radio.connected && radio.audioPackets>=6 && utRemixChanged(mix)==0,"default stack sends Bluetooth packets, idle mix remains dry")
    link.result = -536870212
    run(1)
    let before=link.writes
    check(radio.errors==1 && radio.connected && !link.closed && radio.lastError==link.result,"0xe00002bc does not discard active input")
    link.input=PadInput(taps:PadKey.square.mask,held:PadKey.square.mask,live:true)
    run(1)
    link.input=PadInput(live:true,ly:0.86)
    run(3)
    check(link.writes==before && radio.observed==PadKey.square.mask && utRemixChanged(mix)>2800,"retry delay still consumes button and stick, changes stereo output")
    run(40)
    check(radio.errors>=3 && radio.connected && !link.closed && utRemixChanged(mix)>35000,"multiple rejected writes preserve live controller mix")
    let success=radio.successes
    link.result=0;link.input=PadInput(live:true)
    run(70)
    check(radio.successes>success && radio.connected && out==base,"controls resume automatically and neutral returns dry")
    link.removed=true
    run(1)
    check(link.closed && !radio.connected && radio.status==SonyRadio.waiting && radio.observed==0,"OS removal releases device and prompts PS without a stale write")
    let next=SimulatedSonyLink()
    radio.attach(next,now:start+Double(tick)*64/3000)
    next.input=PadInput(taps:PadKey.cross.mask,held:PadKey.cross.mask,live:true)
    let changed=utRemixChanged(mix)
    run(2)
    check(radio.connections==2 && radio.connected && radio.observed==PadKey.cross.mask && utRemixChanged(mix)>changed+1000,"new HID handle resumes input and output")
    next.result = -536870212;next.input=PadInput()
    run(65)
    check(!radio.connected && next.closed && radio.status==SonyRadio.waiting,"failed writes with missing input return to discovery")
    let missing=SimulatedSonyLink()
    missing.result=Int32(bitPattern:0xe00002c0)
    radio.attach(missing,now:start+Double(tick)*64/3000)
    check(missing.closed && !radio.connected,"no-device on initial setup returns to discovery immediately")
}

func checkDeck(_ check:(Bool,String)->Void){
    var reader=PadReader(),report=[UInt8](repeating:0,count:78)
    report[0]=0x31;report[9]=8;report[25]=0;report[26]=32
    for k in 2...5 {report[k]=128}
    func send(_ time:Double,_ x:Int,_ id:UInt8=1)->PadInput {
        report[34]=id;report[35]=UInt8(x%256);report[36]=UInt8(x/256)
        report.withUnsafeBufferPointer{reader.receive($0,now:time)}
        return reader.consume(now:time)
    }
    let first=send(0,915),forward=send(0.016,1014),reverse=send(0.032,970)
    check(first.scratch==0 && forward.scratch>0.9 && reverse.scratch < -0.65,"touch coordinates, speed and reversal from 0x31 reports")
    check(send(0.048,25,2).scratch==0 && send(0.064,27,2).scratch==0 && send(0.08,0,128).scratch==0,"new finger, jitter and release never scratch")
    report[11]=2
    check(send(0.096,1500).action.contains("刹车"),"physical touchpad click keeps brake")
    report[11]=0
    func tilt(_ bit:UInt8,_ time:Double)->PadInput {
        report[10]=bit;report[23]=0;report[24]=0;report[26]=32
        var sample=PadInput()
        for i in 0..<40 {
            if i==12 {report[24]=21;report[26]=24}
            sample=send(time+Double(i)*0.016,0,128)
        }
        return sample
    }
    let unarmed=tilt(0,1),room=tilt(64,2),delay=tilt(128,3)
    check(unarmed.room==0 && unarmed.delay==0,"resting at a slope does not arm effects")
    check(room.room>0.95 && room.delay==0 && delay.delay>0.95 && delay.room==0,"relative L3 and R3 tilt sends")
    report[10]=0
    let released=send(3.65,0,128)
    check(released.room==0 && released.delay==0,"releasing either stick disarms tilt")
    var presses=DeckPress()
    let down=PadInput(taps:PadKey.l3.mask,held:PadKey.l3.mask,live:true)
    check(presses.resolve(down,now:0).observed==0 && presses.resolve(released,now:0.08).taps==PadKey.l3.mask,"short stick click acts on release")
    _=presses.resolve(down,now:1)
    check(presses.resolve(released,now:1.3).taps==0,"long tilt gesture skips short click")
    var trig=TriggerTrack(),music=Grip([])
    music.input=0.25;music.bass=0.9
    let t=trig.value(music,amount:0.45,now:0)
    let packet=Packet.control(sequence:0,rgb:nil,triggers:t)
    check(t.bass>=4 && t.right>=2 && packet[13]==0x21 && packet[24]==0x21,"two resistance walls between drum hits at existing 45 percent setting")
    var op=Options.initial(for:.sony)
    op.stage.force=1
    check(op.triggerAmount==1 && trig.value(music,amount:op.triggerAmount,now:0.09).bass==7,"instrument no longer caps resistance at 48 percent")
    music.attack=0.8
    let attack=trig.value(music,amount:1,now:0.13)
    let tail=trig.value(music,amount:1,now:0.22)
    check(Packet.control(sequence:0,rgb:nil,triggers:attack)[13]==0x26 && tail.strike==0 && tail.right>0,"attack switches back from buzz to resistance")
    var dryLED=LightShow(),wetLED=LightShow()
    let dry=dryLED.rgb(music,enabled:true,now:0),wet=wetLED.rgb(music,enabled:true,now:0,wet:1)
    check(dry != wet && wet[0]>wet[1] && wetLED.rgb(music,enabled:false,now:0.1,wet:1)==[0,0,0],"mix changes light hue, off remains off")
    var a=[UTFrame](repeating:UTFrame(),count:64),b=a,c=a
    check(Cue.apply(&a,forward,level:1) && Cue.apply(&b,reverse,level:1) && Grip(a).right>Grip(a).left*3 && Grip(b).left>Grip(b).right*3,"scratch direction moves cue between grips")
    check(!Cue.apply(&c,forward,level:0) && !Cue.apply(&c,PadInput(held:2),level:1),"no cue at zero intensity or while holding")
    let bus=utCreate(48000)!
    defer{utDestroy(bus)}
    var scope=Scope()
    let mono=(0..<48000).map{Float(sin(Double($0)*0.031)*0.25)}
    for sign:Float in [1,-1,0]{
        let side=mono.map{$0*sign}
        utTrace(bus,mono,side,1,48000)
        scope.read(bus)
        check(sign==0 ? scope.phase==nil:abs((scope.phase ?? 0)-sign)<0.0001,"measured channel correlation "+String(sign))
    }
    let zero=[Float](repeating:0,count:48000)
    utTrace(bus,zero,zero,1,48000);scope.read(bus)
    check(scope.points.allSatisfy{$0.hi==0 && $0.lo==0} && scope.phase==nil,"silence clears waveform without false phase")
    let play=Options.initial(for:.sony).play
    var prints=Set<[Float]>()
    for pad in [forward,reverse,room,delay,PadInput(live:true,ry:0.6),PadInput(live:true,ry:-0.6)] {
        let mix=utRemixCreate(48000)!
        defer {utRemixDestroy(mix)}
        var out=mono
        utRemixProcess(mix,mono,&out,24000)
        for j in 0..<50 {
            pad.control(mix,play,140)
            mono.withUnsafeBufferPointer{a in out.withUnsafeMutableBufferPointer{b in
                utRemixProcess(mix,a.baseAddress!+960*j,b.baseAddress!+960*j,480)
            }}
        }
        check(utRemixChanged(mix)>10000 && utRemixWet(mix)>0.4 && out.allSatisfy{$0.isFinite && abs($0)<=1},"live stereo effect and meter "+pad.action)
        if pad.ry != 0 {check(utRemixCutoff(mix)*pad.ry>0,"filter telemetry "+pad.action)}
        prints.insert(out)
        for _ in 0..<4 {utRemixProcess(mix,mono,&out,24000)}
        check(out==mono && utRemixWet(mix)<0.0001,"dry after stale input "+pad.action)
    }
    check(prints.count==6,"scrub, reverb, delay and filters distinct")
}

// Reproduce a callback timeout, fallback, a rejected reopen and recovery.
// The Bluetooth endpoint stays open through the whole transition.
func checkMixRecovery(_ check:(Bool,String)->Void) {
    var route=MixRecovery()
    route.started(0)
    check(route.poll(now:0.45,frames:0,enabled:true) == .keep &&
          route.poll(now:0.7,frames:0,enabled:true) == .restoreDry,"stalled initial callback restores direct audio")
    route.failed(0.7)
    check(route.poll(now:1.69,frames:nil,enabled:true) == .keep &&
          route.poll(now:1.71,frames:nil,enabled:true) == .retry &&
          route.poll(now:1.72,frames:nil,enabled:true) == .keep,"one automatic retry after dropout without toggling DJ")
    route.failed(1.72)
    check(route.poll(now:4.71,frames:nil,enabled:true) == .keep &&
          route.poll(now:4.73,frames:nil,enabled:true) == .retry,"failed construction backs off on same audio route")
    let link=SimulatedSonyLink(),radio=SonyRadio()
    let mix=utRemixCreate(44100)!
    defer {radio.close();utRemixDestroy(mix)}
    let frames=[UTFrame](repeating:UTFrame(),count:64)
    let opt=Options.initial(for:.sony)
    let start=ProcessInfo.processInfo.systemUptime
    radio.attach(link,now:start)
    link.input=PadInput(taps:PadKey.square.mask,live:true)
    radio.write(frames,Grip(frames),opt,now:start)
    check(radio.observed==PadKey.square.mask && utRemixChanged(mix)==0,"dry fallback can see a key without changing playback")
    route.started(4.73)
    let src=(0..<2048).map{Float(0.21*sin(Double($0/2)*0.09))}
    var dst=src
    var stable=true
    for i in 1...185 {
        let t=Double(i)*1024/44100
        link.input=PadInput(taps:i==1 ? PadKey.cross.mask:0,right:i<24 ? 0.8:0,live:true)
        radio.write(frames,Grip(frames),opt,now:start+t,remix:mix)
        utRemixProcess(mix,src,&dst,1024)
        if route.poll(now:4.73+t,frames:utRemixFrames(mix),enabled:true) != .keep {stable=false}
    }
    check(stable && radio.connections==1 && radio.observed==(PadKey.square.mask | PadKey.cross.mask | (1<<11)) && utRemixChanged(mix)>12000 && dst==src,
          "same HID connection alters stereo after retry, then releases to dry")
    check(route.failures==0 && route.next==nil,"healthy callbacks reset retry budget")
    check(route.poll(now:10,frames:utRemixFrames(mix),enabled:true) == .restoreDry,"stalled running callback is also detected")
    route.failed(10)
    _=route.poll(now:11.2,frames:nil,enabled:false)
    check(route.poll(now:12,frames:nil,enabled:true) == .keep && route.failures==0,"DJ off or disconnect cancels pending recovery")
    var now=0.0
    var waits=[Double]()
    for _ in 0..<6 {
        route.failed(now)
        guard let next=route.next else {break}
        waits.append(next-now)
        now=next
        _=route.poll(now:now,frames:nil,enabled:true)
    }
    check(waits==[1,3,8,20] && route.poll(now:1000,frames:nil,enabled:true) == .keep,"unsupported device does not loop forever")
    route.started(1001)
    check(route.poll(now:1002,frames:44100,enabled:true) == .keep,"silent advancing callbacks are valid output")
}
