import Foundation
import IOKit.hid

private final class SwitchFixture:SwitchEndpoint {
    let side:SwitchSide
    var lost=false
    var reader=SwitchReader()
    var sent=[[UInt8]]()
    var error:IOReturn=0
    var closed=false
    init(_ side:SwitchSide) {self.side=side}
    func transmit(_ bytes:[UInt8])->IOReturn {sent.append(bytes);return error}
    func close(){closed=true}
}

func checkNintendo(_ check:(Bool,String)->Void) {
    checkJoy2(check)
    checkField(check)
    let silent:[UInt8]=[0,1,64,64]
    var packet=SwitchPacket()
    let neutral=packet.make()
    check(neutral.count==49 && neutral.prefix(10).elementsEqual([16,0]+silent+silent),"Switch neutral packet")
    var wraps=true
    for n in 1...34 {wraps = wraps && packet.make()[1]==UInt8(n&15)}
    check(wraps,"independent four-bit packet counter wraps")
    var l=Grip([]);l.left=0.69;l.attack=0.63;l.pitch=37
    var r=Grip([]);r.right=0.69;r.attack=0.63;r.pitch=80
    let left=packet.make(l),right=packet.make(r)
    check(Array(left[6...9])==silent && Array(right[2...5])==silent,"HD rumble separates left and right")
    check(left[4]&127 != right[8]&127,"bass glides move the HD carrier")
    check(SwitchSide.left.accepts(.joy) && !SwitchSide.left.accepts(.pro) && !SwitchSide.pro.accepts(.joy),"Joy-Con, Pro and Switch 2 stay separate")
    let radio=NintendoRadio(queue:DispatchQueue(label:"fixture"))
    let a=SwitchFixture(.left),b=SwitchFixture(.right)
    radio.attach(a)
    func write(_ t:Double,_ v:Grip){radio.send(v,now:t,idle:false)}
    write(0,l);write(0.01,l);write(0.08,l);write(0.16,r)
    check(a.sent.count==3 && a.sent[0][10...11].elementsEqual([0x48,1]) &&
          a.sent[1][10...11].elementsEqual([3,0x30]),"Bluetooth vibration enable and full input mode")
    check(radio.connected && a.sent[2][2...5].elementsEqual(a.sent[2][6...9]) &&
          !a.sent[2][2...5].elementsEqual(silent),"single left Joy-Con receives a right-only kick")
    radio.attach(b);write(0.2,r);write(0.28,r);write(0.36,r)
    check(b.sent[0][1]==0 && a.sent.last![2...5].elementsEqual(silent) &&
          !b.sent.last![6...9].elementsEqual(silent),"second Joy-Con switches to stereo and starts a new sequence")
    var report=[UInt8](repeating:0,count:49)
    report[0]=0x30;report[3]=0x84;report[4]=0x02;report[5]=0x42
    report[6]=0;report[7]=0x0e;report[8]=128;report[9]=0;report[10]=8;report[11]=32
    a.reader.receive(report,side:.left,now:0.4);b.reader.receive(report,side:.right,now:0.4)
    let p=radio.read(now:0.42)
    check(p.held==0x2112 && p.taps==p.held && p.right==1 && p.lx>0.9 && p.ry < -0.9,"merge two Joy-Con reports with both axes and buttons")
    check(radio.liveHands==3,"two live Joy-Con lanes can play independent ZL/ZR feedback")
    var shoulders=UTShoulders()
    let click=utNintendoShoulders(&shoulders,0.42,radio.liveHands,2,2,1,0,0,140)
    check(click.right>0.9 && click.left==0,"ZR only clicks on the right")
    _=utNintendoShoulders(&shoulders,0.55,radio.liveHands,2,0,1,0,0,140)
    a.reader.receive(report,side:.left,now:0.68)
    _=radio.read(now:0.69)
    let stale=utNintendoShoulders(&shoulders,0.69,radio.liveHands,0,0,1,0,0,140)
    check(radio.liveHands==1 && stale.right==0 && stale.left==0,"stale right input cannot rebound into the remaining left Joy-Con")
    check(radio.read(now:0.7).taps==0 && radio.read(now:0.99).held==0 && radio.liveHands==0,"edges consumed once, stale holds released")
    var pro=SwitchReader()
    pro.receive([0x30],side:.pro,now:1)
    check(pro.reports==0,"ignore truncated HID input")
    var seen:UInt32=0
    for offset in 3...5 {
        for bit in 0..<8 {
            var bytes=[UInt8](repeating:0,count:49);bytes[0]=0x30;bytes[offset]=1<<bit
            pro.receive(bytes,side:.pro,now:1)
            seen |= pro.take(1).observed
        }
    }
    check(seen==0x3ffff,"Pro reports reach all 18 controls including ZL and ZR")
    a.lost=true;write(1,l);write(1.04,l)
    check(a.closed && !b.sent.last![6...9].elementsEqual(silent),"removal restores single Joy-Con fold-down")
    radio.close()
    check(!radio.connected && b.closed && b.sent.last![2...9].elementsEqual(silent+silent),"close sends neutral to remaining Joy-Con")
    let c=SwitchFixture(.pro)
    radio.attach(c);c.error=kIOReturnError
    write(2,l);write(2.1,l);write(2.2,l)
    check(c.closed && radio.errors==3 && !radio.connected,"failed output is retired and eligible for reconnect")
    let d=SwitchFixture(.pro)
    radio.attach(d);write(3,l)
    report[0]=0x21;report[13]=0;report[14]=0x48
    d.reader.receive(report,side:.pro,now:3.04);write(3.08,l)
    check(d.closed && !radio.connected,"negative enable acknowledgement rejects output")
    radio.close()
    checkJoyMotion(check)
    checkMotionRecovery(check)
}

private func checkMotionRecovery(_ check:(Bool,String)->Void) {
    let radio=NintendoRadio(queue:DispatchQueue(label:"recovery.fixture"))
    let l=SwitchFixture(.left),r=SwitchFixture(.right)
    radio.attach(l);radio.attach(r)
    let empty=Grip([])
    func send(_ t:Double,_ on:Bool=true){radio.send(empty,now:t,idle:true,motion:on)}
    var zero=[UInt8](repeating:0,count:49)
    zero[0]=0x30
    var still=zero
    still[42]=16 // 1 g on Z, no rotation
    for t in [0.0,0.08,0.16] {send(t)}
    for i in 1...20 {
        let t=0.16+Double(i)*0.02
        l.reader.receive(zero,side:.left,now:t)
        r.reader.receive(still,side:.right,now:t)
        send(t)
    }
    check(l.sent.count==3 && r.sent.count==3,"allow IMU startup without command spam")
    send(0.67)
    check(l.sent.count==4 && l.sent.last![10...11].elementsEqual([0x40,1]) &&
          r.sent.count==3,"recover zero-filled IMU without disturbing stationary peer")
    var button=zero;button[5]=2
    l.reader.receive(button,side:.left,now:0.7)
    check(radio.read(now:0.71).taps==PadKey.up.mask,"buttons work during IMU retry")
    send(0.8)
    check(l.sent.count==4,"retry has a cooldown")
    for i in 1...65 {
        let t=0.8+Double(i)*0.02
        l.reader.receive(still,side:.left,now:t)
        r.reader.receive(still,side:.right,now:t)
        send(t)
    }
    check(l.sent.count==4 && r.sent.count==3 && radio.motionIssue(now:2.1).isEmpty &&
          radio.motionReports(.left)==65 && radio.motionReports(.right)==85,
          "gravity alone keeps both sensors healthy and updates counters")
    l.error=kIOReturnError
    send(2.62)
    check(l.sent.count==5 && r.sent.count==4 && radio.connected,"mid-session stall retries both IMUs even in silence")
    l.error=0
    send(3.13)
    check(l.sent.count==6 && l.sent.last![11]==1,"retry recovers a failed IMU write")
    send(3.2,false)
    let count=l.sent.count
    send(20,false)
    check(l.sent.count==count && l.sent.last![11]==0,"motion off cancels pending retries")
    radio.close()
}

private func checkJoyMotion(_ check:(Bool,String)->Void) {
    let radio=NintendoRadio(queue:DispatchQueue(label:"wrist.fixture"))
    let l=SwitchFixture(.left),r=SwitchFixture(.right)
    radio.attach(l);radio.attach(r)
    let empty=Grip([])
    for t in [0.0,0.08,0.16] {radio.send(empty,now:t,idle:true,motion:true)}
    check([l,r].allSatisfy{$0.sent.count==3 && $0.sent.last![10...11].elementsEqual([0x40,1])},"Joy-Con enables both IMUs even on silent startup")
    func report(_ timer:UInt8,_ speed:Int16,_ samples:Int=3)->[UInt8] {
        var v=[UInt8](repeating:0,count:49)
        v[0]=0x30;v[1]=timer
        for i in 0..<samples {
            let at=19+i*12+2*i
            v[at]=UInt8(truncatingIfNeeded:speed)
            v[at+1]=UInt8(truncatingIfNeeded:speed>>8)
        }
        return v
    }
    func receive(_ device:SwitchFixture,_ t:Double,_ speed:Int16=0,_ samples:Int=3) {
        device.reader.receive(report(UInt8(truncatingIfNeeded:Int(t*1000)),speed,samples),side:device.side,now:t)
    }
    receive(l,0.19,9500)
    check(radio.read(now:0.19).joyHits.isEmpty,"motion must settle before arming")
    for side in [l,r] {receive(side,0.21);receive(side,0.23)}
    receive(l,0.25,6200,1)
    check(radio.read(now:0.25).joyHits.isEmpty,"isolated gyro spike ignored")
    receive(r,0.28,-8800);receive(l,0.26,3900)
    let first=radio.read(now:0.29)
    check(first.joyHits.map{$0.side} == [.left,.right] && first.joyHits[1].power>first.joyHits[0].power,"signed 3-axis velocity and chronological merge")
    receive(l,0.30,5100);receive(l,0.32);receive(l,0.34);receive(l,0.36,6000)
    check(radio.read(now:0.36).joyHits.isEmpty,"sustained motion and fast rebound produce one hit")
    receive(l,0.38);receive(l,0.40);receive(l,0.42,4900)
    check(radio.read(now:0.42).joyHits.count==1 && radio.read(now:0.43).joyHits.isEmpty,"each wrist rearms and drains independently")
    var nack=report(0,0)
    nack[0]=0x21;nack[14]=0x40
    l.reader.receive(nack,side:.left,now:0.44)
    check(radio.motionIssue(now:0.45)=="左体感无信号","identify refused IMU by side")
    receive(l,0.52);receive(l,0.54);receive(l,0.56,6000)
    var button=report(21,0);button[5]=2
    l.reader.receive(button,side:.left,now:0.58)
    let after=radio.read(now:0.58)
    check(radio.connected && !l.reader.rejected && after.taps==PadKey.up.mask && after.joyHits.isEmpty,"IMU refusal preserves buttons and connection")
    radio.send(empty,now:0.60,idle:true,motion:false)
    check(r.sent.last![10...11].elementsEqual([0x40,0]),"motion toggle stops sensor")
    radio.send(empty,now:0.70,idle:true,motion:true)
    check(radio.motionIssue(now:2.1)=="左右体感无信号","detect missing motion reports after successful writes")
    radio.close()
    check(l.closed && r.closed && r.sent.dropLast().last![10...11].elementsEqual([0x40,0]) && r.sent.last![0]==16,"closing sends sensor-off and neutral rumble")
    let pro=SwitchFixture(.pro)
    radio.attach(pro)
    for t in [1.0,1.08,1.16] {radio.send(empty,now:t,idle:true,motion:true)}
    check(pro.sent.count==2 && pro.sent.allSatisfy{$0[10] != 0x40},"Pro mode never requests motion")
    radio.close()
    // Before user-selectable drums, saved profiles had no joyLeft/joyRight.
    let old=Data(#"{"savedPlay":{"aftershock":false,"dj":false,"keys":true,"motion":true,"tone":"木鱼","sensitivity":0.4,"volume":0.52},"intensity":0.8,"punch":0.9,"weight":0.7,"light":0,"output":1}"#.utf8)
    let migrated=try! JSONDecoder().decode(Options.self,from:old)
    check(migrated.play.drumsEnabled,"pre-switch Joy-Con profiles default to drums on")
    check(migrated.play.leftTone == .kick && migrated.play.rightTone == .accent && !migrated.play.dj && migrated.play.tone == .wood && migrated.intensity==0.8,"old profiles retain sound and user preferences")
    for pad in [Pad.joy,.joy2] {
        var options=Options.initial(for:pad)
        check(options.play.drumsEnabled,"new profile defaults to drums on: "+pad.rawValue)
        options.play.leftTone = .wood;options.play.rightTone = .snare
        options.play.drumsEnabled=false
        let restored=try! JSONDecoder().decode(Options.self,from:JSONEncoder().encode(options))
        check(!restored.play.drumsEnabled && restored.play.motion && restored.play.leftTone == .wood,"drum mute persists independently for "+pad.rawValue)
        options.play.drumsEnabled=true
        let saved=try! JSONEncoder().encode(options)
        let loaded=try! JSONDecoder().decode(Options.self,from:saved)
        check(loaded==options && loaded.play.leftTone == .wood && loaded.play.rightTone == .snare,"independent saved drum assignments on "+pad.rawValue)
        for side in [SwitchSide.left,.right] {
            var patterns=Set<[Float]>()
            for tone in JoyTone.allCases {
                var play=loaded.play
                if side == .left {play.leftTone=tone} else {play.rightTone=tone}
                let voice=JoyDrums()
                var pcm=[Float]()
                for tick in 0..<40 {
                    let now=Double(tick*pad.count)/3000
                    let hits=tick==0 ? [JoyHit(side:side,power:0.96,time:now)]:[]
                    var grip=Grip([])
                    let block=voice.render(PadInput(joyHits:hits,live:true),play:play,now:now,grip:&grip,intensity:0.8,samples:pad.count)
                    if tick==0 {
                        let title=(side == .left ? "左 · ":"右 · ")+tone.rawValue
                        let isolated=side == .left ? grip.left>0 && grip.right==0:grip.right>0 && grip.left==0
                        check(voice.label==title && isolated && grip.pitch==(tone == .kick ? 53:103),pad.rawValue+" "+title+" label and haptics")
                    }
                    pcm+=block.notes
                }
                check(pcm.allSatisfy{$0.isFinite && abs($0)<0.52} && pcm.contains{abs($0)>0.015} && pcm.suffix(500).allSatisfy{$0==0},pad.rawValue+" "+tone.rawValue+" attack and decay")
                patterns.insert(pcm)
            }
            check(patterns.count==9,pad.rawValue+" "+side.label+" nine unique sounds")
        }
    }
    var opt=Options.initial(for:.joy).play
    check(opt.motion && !Options.initial(for:.classic).play.motion,"new Joy-Con profile enables drums only on Joy-Con")
    let kit=JoyDrums()
    var grip=empty
    let chord=kit.render(first,play:opt,now:0.29,grip:&grip,intensity:0.7)
    check(chord.cut==0 && chord.notes.count==300 && grip.left>0 && grip.right>0 && kit.label=="双手合击","both hands accent without fake button")
    let mix=utRemixCreate(48000)!
    defer {utRemixDestroy(mix)}
    var cuts=[UInt32](),pcm=[Float]()
    let pattern:[Int:SwitchSide]=[5:.left,15:.right,25:.left,35:.right]
    for tick in 0..<110 {
        let t=1+Double(tick)*0.02
        var pad=PadInput(live:true)
        if let side=pattern[tick] {pad.joyHits=[JoyHit(side:side,power:0.68,time:t)]}
        grip=empty
        let sound=kit.render(pad,play:opt,now:t,grip:&grip,intensity:0.8)
        if sound.cut != 0 {cuts.append(sound.cut)}
        if tick==5 {check(grip.left>0 && grip.right==0,"left kick pulses left grip")}
        if tick==15 {check(grip.right>0 && grip.left==0,"right rim pulses right grip")}
        pad.taps=sound.cut
        pad.control(mix,opt,kit.bpm)
        utRemixVoice(mix,sound.notes,Int32(sound.notes.count))
        let src=[Float](repeating:0,count:1920)
        var dst=src
        utRemixProcess(mix,src,&dst,960)
        pcm+=dst
    }
    check(cuts==[PadKey.r1.mask,PadKey.triangle.mask],"third and fourth alternate trigger quarter and triplet cuts")
    check(pcm.allSatisfy{$0.isFinite && abs($0)<1} && pcm.contains{abs($0)>0.04} && pcm.suffix(9600).allSatisfy{$0==0},"drums survive real mixer and decay to silence")
    check(utRemixWet(mix)<0.001 && kit.label.isEmpty,"cuts and gesture badge automatically clear")
    opt.dj=false
    var total:UInt32=0
    for i in 0..<4 {
        let t=4+Double(i)*0.20
        let p=PadInput(joyHits:[JoyHit(side:i%2==0 ? .left:.right,power:1,time:t)],live:true)
        grip=empty
        total |= kit.render(p,play:opt,now:t,grip:&grip,intensity:0).cut
    }
    check(total==0 && kit.label=="右 · 边击＋镲" && grip.level==0,"DJ off keeps heavy right rolls but disables cuts; zero intensity mutes feedback")
}

private func checkJoy2(_ check:(Bool,String)->Void) {
    let ad=Data([0,0,0,0,0,126,5,103,32]),other=Data([0,0,0,0,0,126,5,102,32])
    check(SwitchRadio.matches(ad,side:.left) && !SwitchRadio.matches(ad,side:.right) &&
          SwitchRadio.matches(other,side:.right) && !SwitchRadio.matches(other) &&
          !SwitchRadio.matches(ad.dropLast(),side:.left),"Joy-Con 2 separates BLE advertisements")
    check(Pad.joy2.directBLE && !Pad.joy2.originalSwitch && Options.initial(for:.joy2).play.motion,"Joy-Con 2 BLE profile")
    var l=Joy2Input(),r=Joy2Input()
    var v=Data(count:63)
    check(!l.receive(v.prefix(48),side:.left,now:0),"Joy-Con 2 drops truncated input")
    v[6]=0x42;v[10]=255;v[11]=15;v[12]=128
    _=l.receive(v,side:.left,now:1)
    v[4]=0x88;v[5]=2
    _=r.receive(v,side:.right,now:1.01)
    var pro2=Joy2Input()
    _=pro2.receive(v,side:.pro,now:1.01)
    let full=pro2.take(1.02)
    check(full.live && full.lx>0.9 && full.right==1 && full.held & 0x114 == 0x114 && full.joyHits.isEmpty,
          "Switch 2 Pro reads both sides of the BLE report")
    let input=SwitchReader.merge([r.take(1.02),l.take(1.02)])
    check(input.held & (1<<4) != 0 && input.held & (1<<2) != 0 && input.right==1 && input.lx>0.9 &&
          input.events.first?.time==1,"Joy-Con 2 merges D-pad, sticks, A, ZR and edges")
    check(l.take(1.03).taps==0 && !r.take(1.4).live,"Joy-Con 2 releases stale input")
    var grip=Grip([]);grip.right=0.65;grip.weight=0.6
    let voice=JoyDrums().render(input,play:Options.initial(for:.joy2).play,now:1.1,grip:&grip,intensity:0.5,samples:Pad.joy2.count)
    check(voice.notes.count==225 && Pad.joy2.count==45,"Joy-Con 2 drums match the 15 ms BLE packet cadence")
    let lOut=SwitchRadio.packet(15,grip,side:.left,single:false)
    let rOut=SwitchRadio.packet(15,grip,side:.right,single:false)
    check(lOut[1]==0x1f && rOut[1]==0x5f && rOut.count==42 && rOut.dropFirst(7).allSatisfy{$0==0} &&
          SwitchRadio.packet(15,grip,side:.left,single:true)==rOut,"Joy-Con 2 independent motor slots and single-side fold")
    v=Data(count:63);v[49]=16
    for i in 1...10 {
        v[42]=UInt8(i);v[55]=i>6 ? 22:0
        _=l.receive(v,side:.left,now:3+Double(i)*0.005)
    }
    check(l.take(3.06).joyHits.first?.side == .left && l.take(3.07).joyHits.isEmpty,"Joy-Con 2 wrist survives interleaved key reports once")
    for i in 1...12 {
        _=l.receive(v,side:.left,now:3.08+Double(i)*0.005)
    }
    check(l.take(3.15).joyHits.isEmpty,"Joy-Con 2 repeated IMU timestamps cannot retrigger a stroke")
    var wrist=Joy2Strike()
    func wave(_ rate:Double,_ g:Double,_ t:Double)->Bool {
        wrist.read(rate:rate,gravity:g,now:t) != nil
    }
    check(!wave(410,1,0) && !wave(3,1,0.03) && !wave(95,1,0.06) && wave(108,1,0.09),
          "two gentle BLE samples fire immediately after settling")
    check(!wave(9,1.7,0.12) && !wave(2,1,0.15) && !wave(310,1,0.18),
          "motor acceleration and rapid wrist return do not double trigger")
    check(!wave(4,1,0.24) && wave(75,1.26,0.27) && !wave(440,1.4,0.30),
          "a short wrist flick with acceleration fires once")
    check(!wave(520,1.4,0.36) && !wave(610,1.4,0.42) && !wave(135,1.4,0.45) && wave(450,2,0.51),
          "a fast second stroke after a velocity trough works without resting")
    check(!wave(400,2,0.92) && !wave(3,1,0.95) && !wave(99,1,1.0) && !wave(98,1,1.12),
          "stale motion and widely spaced noise cannot form a beat")
    let drums=JoyDrums(),play=Options.initial(for:.joy2).play
    func beat(_ t:Double)->Grip {
        let hits=t==0 ? [JoyHit(side:.left,power:0.75,time:t)]:[]
        var g=Grip([])
        _=drums.render(PadInput(joyHits:hits,live:true),play:play,now:t,grip:&g,intensity:0.8,samples:45)
        return g
    }
    let onset=beat(0),tail=beat(0.045),end=beat(0.075)
    check(onset.left>tail.left && tail.left>0 && tail.right==0 && end.level==0 && drums.hitsL==1 &&
          SwitchRadio.packet(0,onset,side:.left,single:false)[6]>30,
          "Joy-Con 2 kick drives BLE impact and decays over several packets")
}

private func checkField(_ check:(Bool,String)->Void) {
    var play=PlayOptions(dj:true,motion:true,volume:0.65)
    func pair(_ t:Double,_ x:Int=0,_ z:Int=4096,_ mirrored:Bool=true)->PadInput {
        var a=[Joy2Input(),Joy2Input()]
        for i in 0...1 {
            var v=Data(count:62)
            let lateral=i==0 || !mirrored ? x:-x
            v[49]=UInt8(truncatingIfNeeded:lateral>>8);v[53]=UInt8(truncatingIfNeeded:z>>8)
            _=a[i].receive(v,side:i==0 ? .left:.right,now:t)
        }
        return SwitchReader.merge([a[0].take(t),a[1].take(t)])
    }
    var d=JoyField(),g=Grip([])
    func tick(_ p:PadInput,_ t:Double)->[JoyHit] {
        g=Grip([])
        return d.update(p,play,t,&g,1)
    }
    for i in 0..<18 {
        let t=Double(i)*0.02
        _=tick(pair(t,3072,2816,false),t)
    }
    check(d.active && d.spread==0,"same-direction tilt stays dry")
    for i in 0..<18 {
        let t=0.4+Double(i)*0.02
        _=tick(pair(t,3072,2816),t)
    }
    check(d.opens==1 && d.spread>0.97,"mirrored BLE roll opens the field")
    for i in 0..<20 {
        let t=0.8+Double(i)*0.02
        _=tick(pair(t,-512,-4096),t)
    }
    check(d.opens==1 && d.spread>0.99,"full wrist turn stays wide past vertical")
    let old=pair(1.2)
    _=tick(old,1.42)
    check(!d.active && d.spread==0,"stale IMU releases field")
    var readers=[SwitchReader(),SwitchReader()]
    for i in 0...1 {
        var v=[UInt8](repeating:0,count:49)
        v[0]=0x30;v[40]=244;v[42]=i==0 ? 11:245
        readers[i].setMotion(true)
        readers[i].receive(v,side:i==0 ? .left:.right,now:1.5)
    }
    let legacy=SwitchReader.merge([readers[0].take(1.5),readers[1].take(1.5)])
    _=tick(legacy,1.5)
    check(d.spread==0,"one tilted report cannot open the field")
    _=tick(legacy,1.58)
    check(d.spread>0.4,"classic HID hands normalize opposite axes")
    func movement(_ duration:Double,_ hold:Double)->(Float,Float,Int) {
        d=JoyField()
        var felt:Float=0
        for i in 0..<Int(100*(duration+hold+0.5)) {
            let time=Double(i)*0.01
            let angle=0.31+0.43*min(1,max(0,1-(time-hold)/duration))
            let x=time>hold+duration ? 0:Int(sin(angle)*4096)
            _=tick(pair(time,x,Int(cos(angle)*4096)),time)
            if d.landing>=0 {felt=g.left}
        }
        return (d.lastSpeed,felt,d.closes)
    }
    let mutedKit=JoyDrums()
    var history=PlayHistory(),strikes=pair(0)
    strikes.joyHits=[JoyHit(side:.right,power:1,time:0)]
    _=mutedKit.render(strikes,play:play,now:0,grip:&g,intensity:1)
    play.drumsEnabled=false
    var silent=true
    for i in 1...35 {
        let t=Double(i)*0.015
        var p=pair(t)
        p.joyHits=[JoyHit(side:i%2==0 ? .left:.right,power:1,time:t)]
        g=Grip([])
        let result=mutedKit.render(p,play:play,now:t,grip:&g,intensity:1)
        history.update(p,p,play,remix:true,now:t,nintendo:true)
        silent = silent && result.notes.allSatisfy{$0==0} && result.cut==0 && g.level==0
    }
    check(silent && mutedKit.hitsL==0 && mutedKit.hitsR==1 && mutedKit.label.isEmpty,"mute drops queued hits, haptics and cuts")
    check(history.strokes.isEmpty,"muted drum swings stay out of history")
    for i in 0..<48 {
        let t=1+Double(i)*0.015
        let p=i<24 ? pair(t,3072,2816):pair(t)
        g=Grip([])
        _=mutedKit.render(p,play:play,now:t,grip:&g,intensity:1)
    }
    check(mutedKit.field.opens==1 && mutedKit.field.closes==1 && mutedKit.field.lastSpeed>0.9,"drum mute preserves paired roll and snap")
    play.drumsEnabled=true
    strikes.joyHits=[JoyHit(side:.left,power:1,time:2)]
    let resumed=mutedKit.render(strikes,play:play,now:2,grip:&g,intensity:1)
    check(resumed.cut==0 && mutedKit.hitsL==1 && resumed.notes.contains{abs($0)>0.001},"drums resume without stale cuts")
    let slow=movement(1.2,0.5),medium=movement(0.41,0.5),fast=movement(0.12,0.5)
    check(slow.2==1 && medium.2==1 && fast.2==1,"exactly one return per roll")
    check(slow.0<0.15 && slow.0<medium.0 && medium.0<fast.0 && fast.0>0.9,"return velocity maps continuously to impact")
    check(slow.1<medium.1 && medium.1<fast.1 && fast.1>0.9,"fast return lands harder in both grips")
    check(movement(0.12,2.0).0==fast.0,"holding open does not weaken a fast return")
    var horizontal=pair(4)
    horizontal.joyHits=[JoyHit(side:.right,power:1,time:4)]
    var v=[UInt8](repeating:0,count:62);v[53]=16;v[59]=40
    horizontal.joyR=JoyPose(v,at:48,side:.right,ble:true,now:4)
    check(tick(horizontal,4).count==1 && d.spread==0 && d.landing<0,"sideways swing remains a drum, without mixer events")
    horizontal.joyL=nil
    check(tick(horizontal,4.01).count==1 && !d.active,"single hand keeps drum controls")
    play.dj=false
    check(tick(pair(4.1),4.1).isEmpty && !d.active,"DJ off releases the field")
    play.dj=true
    let mix=utRemixCreate(48000)!
    defer {utRemixDestroy(mix)}
    var lowBand=0.0,clean=true
    for k in 0..<210 {
        utJoyField(mix,k<75 ? 1:0,-1,1)
        PadInput().control(mix,play,120)
        var src=[Float](repeating:0,count:960),dst=src
        for j in 0..<480 {
            let sample=Float(sin(Double(k*480+j)*2*Double.pi*70/48000)*0.33)
            src[2*j]=sample;src[2*j+1]=sample
        }
        utRemixProcess(mix,src,&dst,480)
        if (55..<75).contains(k) {
            lowBand+=dst.reduce(0.0){$0+Double($1*$1)}
        }
        if k>200 && dst != src {clean=false}
    }
    check(sqrt(lowBand/19200)<0.10,"opening reduces a centred 70 Hz tone by at least 7 dB")
    check(clean,"closing returns unmodified stereo after the reverb tail")
    func renderReturn(_ speed:Float,_ sound:Bool=true)->[Float] {
        let mixer=utRemixCreate(48000)!
        defer {utRemixDestroy(mixer)}
        var samples=[Float]()
        for k in 0..<170 {
            utJoyField(mixer,k<45 ? 1:0,k==52 ? speed:-1,1)
            PadInput().control(mixer,play,120)
            var src=[Float](repeating:0,count:960),dst=src
            if sound && k<52 {
                for j in 0..<480 {
                    src[j*2]=Float(sin(Double(k*480+j)*0.17)*0.46)
                    src[j*2+1]=src[j*2]
                }
            }
            utRemixProcess(mixer,src,&dst,480)
            if k>=52 {samples+=dst}
        }
        return samples
    }
    let soft=renderReturn(0),hard=renderReturn(1)
    check(soft[19200..<28800].contains{abs($0)>0.02} && hard[19200..<28800].allSatisfy{abs($0)<0.001},"slow return leaves a reflection; snap cuts it")
    check(hard.prefix(4800).contains{abs($0)>0.08} && hard.suffix(9600).allSatisfy{$0==0},"snap produces a bounded bass hit then clears")
    check(renderReturn(1,false).allSatisfy{$0==0},"no kick over an empty stream")
}
