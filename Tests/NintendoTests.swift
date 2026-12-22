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
    checkDuet(check)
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
    check(radio.read(now:0.44).taps==0 && radio.read(now:0.8).held==0,"edges consumed once, stale holds released")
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
    check(migrated.play.leftTone == .kick && migrated.play.rightTone == .accent && !migrated.play.dj && migrated.play.tone == .wood && migrated.intensity==0.8,"old profiles retain sound and user preferences")
    for pad in [Pad.joy,.joy2] {
        var options=Options.initial(for:pad)
        options.play.leftTone = .wood;options.play.rightTone = .snare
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

private func checkDuet(_ check:(Bool,String)->Void) {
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
    var d=JoyDuet(),g=Grip([])
    func tick(_ p:PadInput,_ t:Double)->[JoyHit] {
        g=Grip([])
        return d.update(p,play,t,120,&g,1)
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
    func flick(_ t:Double,_ side:SwitchSide)->PadInput {
        var p=pair(t)
        p.joyHits=[JoyHit(side:side,power:1,time:t,stroke:.sweep)]
        return p
    }
    d=JoyDuet()
    let start=tick(flick(2,.left),2)
    check(start.isEmpty && d.event == -1 && g.left>0 && g.right==0,"throw starts on left without playing a drum")
    _=tick(flick(2.12,.left),2.12)
    check(d.event==0 && d.sends==1,"wrist rebound cannot retrigger a throw")
    _=tick(pair(2.26),2.26)
    check(g.left==0 && g.right>0 && d.label=="右手接拍","receiver pulses half a beat later")
    check(d.cue == .receive(left:false) && (0.7...0.8).contains(d.timeLeft),"catch guide shows the hand and remaining time")
    _=tick(pair(2.36),2.36)
    check(g.level==0,"brief gap separates receiver taps")
    _=tick(pair(2.40),2.40)
    check(g.right>0.9 && g.left==0,"second haptic cue targets the receiver")
    _=tick(flick(2.42,.right),2.42)
    check(d.event==2 && d.catches==1 && d.label=="← 倒放","right catch reverses clip")
    _=tick(pair(2.68),2.68)
    check(g.left>0 && g.right==0,"return pulses original hand")
    _=tick(flick(3,.right),3)
    check(d.event==1 && d.sends==2,"right can initiate the next pass")
    var one=flick(3.3,.left);one.joyR=nil
    let solo=tick(one,3.3)
    check(!d.active && d.event==0 && solo.count==1,"losing a hand cancels transfer and preserves solo drums")
    play.dj=false
    let noDJ=tick(flick(3.6,.right),3.6)
    check(!d.active && noDJ.count==1,"DJ off preserves motion drums")
    play.dj=true
    func backhand(_ t:Double,_ rate:Int)->PadInput {
        var p=pair(t)
        var v=[UInt8](repeating:0,count:62)
        v[53]=16;v[59]=UInt8(truncatingIfNeeded:rate>>8)
        p.joyL=JoyPose(v,at:48,side:.left,ble:true,now:t)
        return p
    }
    _=tick(backhand(4,-10000),4)
    _=tick(backhand(4.3,10000),4.3)
    check(d.event==0 && d.sends==3,"quick recoil does not catch a pass")
    _=tick(backhand(5.03,10000),5.03)
    check(d.event==2 && d.catches==2,"deliberate backhand after a pause catches on the same wrist")
    _=tick(backhand(5.7,10000),5.7)
    _=tick(backhand(6.93,-10000),6.93)
    check(d.event == -1 && d.catches==2,"late motion starts a new clip instead of returning expired history")
    let mix=utRemixCreate(48000)!
    defer {utRemixDestroy(mix)}
    var forward=[Float](),back=[Float](),repeatTail=[Float](),modified=0.0
    for k in 0..<160 {
        let send:Int32=k==25 ? -1:k==65 ? 2:0
        utJoyDuet(mix,1,k>=95 && k<116 ? 1:0,send)
        PadInput().control(mix,play,120)
        var src=[Float](repeating:0,count:960),dst=src
        if k<25 || k>=95 {
            for j in 0..<480 {
                let a=Float(sin(Double(k*480+j)*0.117)*0.18)
                src[j*2]=a;src[j*2+1]=k<25 ? a:-a
            }
        }
        utRemixProcess(mix,src,&dst,480)
        if (25..<50).contains(k) {forward+=dst}
        if (50..<65).contains(k) {repeatTail+=dst}
        if (65..<90).contains(k) {back+=dst}
        if k==110 {modified=zip(src,dst).reduce(0.0){$0+Double(abs($1.0-$1.1))}}
    }
    func energy(_ start:Int,_ ch:Int)->Float {
        stride(from:start+ch,to:start+4800,by:2).reduce(Float(0)){$0+abs(forward[$1])}
    }
    check(repeatTail.prefix(7200).contains{abs($0)>0.09} && repeatTail[10200..<11600].allSatisfy{abs($0)<0.0001}
          && repeatTail.suffix(1400).contains{abs($0)>0.09},"receiver plays two gated quarter-beat cuts")
    check(energy(0,0)>energy(0,1)*3 && energy(19200,1)>energy(19200,0)*3,"audio travels left to right")
    let error=(480..<11520).reduce(Float(0)){$0+abs(forward[2*$1]-back[23998-2*$1])}
    check(error<0.01 && back.contains{abs($0)>0.1},"catch reverses the original audio sample for sample")
    check(modified>10 && utRemixWet(mix)<0.04,"stereo widening reaches mixer and decays on close")
    var lowBand=0.0,clean=true
    for k in 0..<210 {
        utJoyDuet(mix,1,k<75 ? 1:0,0)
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
}
