import Foundation
import IOKit.hid

enum Pad: String, CaseIterable, Codable {
    case sony = "DualSense"
    case pro = "Switch 2 Pro"
    case joy2 = "Joy-Con 2"
    case classic = "Switch Pro"
    case joy = "Joy-Con"
    var isJoy:Bool {self == .joy || self == .joy2}
    var directBLE:Bool {self == .pro || self == .joy2}
    var switchControls:Bool {originalSwitch || self == .joy2}
    var originalSwitch:Bool {self == .classic || self == .joy}
    var count:Int { self == .sony ? 64 : directBLE ? 45 : 60 }
}
struct Options: Codable, Equatable {
    private var savedPlay:PlayOptions?
    var play:PlayOptions {
        get {savedPlay ?? PlayOptions()}
        set {savedPlay=newValue}
    }
    private var savedStage:StageOptions?
    var stage:StageOptions {
        get {savedStage ?? StageOptions()}
        set {savedStage=newValue}
    }
    var intensity = 0.54
    var punch = 0.94
    var weight = 0.67
    // Earlier releases stored three enabled colors and 3 for off.
    private var light = 0
    var lightsEnabled:Bool {
        get {light != 3}
        set {light=newValue ? 0:3}
    }
    var output = 0
    // Optional fields preserve profiles saved by 0.2.
    private var savedCrisp: Double?
    private var savedDensity: Double?
    var crisp:Double {
        get {savedCrisp ?? 0.72}
        set {savedCrisp=newValue}
    }
    var density:Double {
        get {savedDensity ?? 0.68}
        set {savedDensity=newValue}
    }
    init(output:Int=0){self.output=output}
    // Diagnostics construct a neutral Options value. The app applies these
    // defaults only to new profiles, retaining the user's saved switches.
    static func initial(for pad:Pad)->Options {
        var value=Options()
        if pad.switchControls {value.play=PlayOptions(dj:true,keys:true,motion:pad.isJoy,volume:0.65)}
        if pad == .sony {
            value.stage.triggers=true
            value.play=PlayOptions(aftershock:true,dj:true,keys:true,motion:true)
        }
        return value
    }
    var triggerAmount:Double {
        guard stage.triggers else{return 0}
        return stage.force
    }
}
struct Grip {
    var left:Float=0, right:Float=0, impact:Float=0, accent:Float=0, weight:Float=0, input:Float=0
    var bass:Float=0,attack:Float=0,air:Float=0,pan:Float=0,pitch:Float=60,glide:Float=0
    var level:Float { max(left,right) }
    init(_ frames:[UTFrame]) {
        for f in frames {
            bass=max(bass,f.music.bass);attack=max(attack,f.music.attack);air=max(air,f.music.treble)
            if abs(f.music.glide)>abs(glide) {glide=f.music.glide}
            if abs(f.music.pan)>abs(pan) {pan=f.music.pan}
            if f.music.pitch>0 {pitch=f.music.pitch}
            left=max(left,abs(f.left)); right=max(right,abs(f.right))
            impact=max(impact,f.impact); accent=max(accent,f.accent); weight=max(weight,f.weight); input=max(input,f.input)
        }
    }
}

// Accents last one 21 ms HID tick. A held button never creates a static buzz.
enum Cue {
    static func apply(_ frames:inout [UTFrame],_ pad:PadInput,level:Float)->Bool {
        let scratch=abs(pad.scratch)>0.08
        guard level>0,scratch || pad.taps != 0 else{return false}
        let leftKeys:UInt32=0xc0 | PadKey.l1.mask | PadKey.create.mask | PadKey.l3.mask
        let left=scratch ? pad.scratch<0 : pad.taps & leftKeys != 0
        let heavy=pad.taps & (PadKey.cross.mask | PadKey.touch.mask) != 0
        let direction=pad.taps & 0xf0
        let hz:Double
        if scratch {hz=125+90*Double(abs(pad.scratch))}
        else if heavy {hz=86}
        else if direction != 0 {hz=[202,163,92,120][direction.trailingZeroBitCount-4]}
        else {hz=left ? 142:182}
        let power=level*(scratch ? 0.20+abs(pad.scratch)*0.18:heavy ? 0.55:0.41)
        for i in frames.indices {
            let v=power*Float(sin(Double(i)*2 * .pi*hz/3000)*sin(.pi*Double(i)/Double(frames.count)))
            frames[i].left=max(-1,min(1,frames[i].left+v*(left || heavy ? 1:0.25)))
            frames[i].right=max(-1,min(1,frames[i].right+v*(!left || heavy ? 1:0.25)))
            frames[i].impact=max(frames[i].impact,abs(v))
        }
        return true
    }
}
enum Packet {
    static func sony(sequence:UInt8,index:UInt8,first:Bool,frames:[UTFrame]) -> [UInt8] {
        precondition(frames.count==64)
        var bytes:[UInt8] = [first ? 0x33 : 0x32,sequence << 4,0x91]
        bytes += first ? [7,254,48,48,48,48,48] : [3,98,48]
        bytes += [index &* 2,210,64]
        for frame in frames {
            for value in [frame.left,frame.right] {
                bytes.append(UInt8(bitPattern:Int8(clamping:Int((value*127).rounded()))))
            }
        }
        let n=first ? 206 : 142
        bytes += Array(repeating:0,count:n-bytes.count)
        utChecksum(&bytes,Int32(n))
        return bytes
    }
    static func control(sequence:UInt8, rgb:[UInt8]?, rumble:Grip?=nil, release:Bool=false, triggers:TriggerState?=nil, speaker:Bool?=nil) -> [UInt8] {
        var bytes=[UInt8](repeating:0,count:78)
        bytes[0]=0x31; bytes[1]=sequence << 4; bytes[2]=0x10
        if let r=rumble {
            bytes[3]=3
            // Preserve headroom on long 808 notes. A kick excites both sides;
            // continuous energy favors the deeper motor.
            let hit = max(0,r.impact-0.015)
            let base = min(1,r.weight*0.65 + r.level*0.35)
            let peak = max(0.001,r.level)
            bytes[5]=UInt8(min(116,(hit*181+r.accent*106+base*64)*(r.right/peak)))
            bytes[6]=UInt8(min(124,(hit*182+base*104)*(r.left/peak)))
        }
        if let r=rumble,abs(r.glide)>0 {
            // Compatible rumble only supports amplitudes. Shift the mix between
            // fast and deep motors instead of pretending to set the carrier.
            let pitch=min(1,max(0,(r.pitch-30)/60))
            bytes[5]=UInt8(min(116,Float(bytes[5])+r.right*(90+175*pitch)))
            bytes[6]=UInt8(min(124,Float(bytes[6])+r.left*(205-125*pitch)))
        }
        if release { bytes[4]=8 }
        else if let rgb { bytes[4]=4; bytes.replaceSubrange(47...49,with:rgb) }
        if let state=triggers {
            bytes[3] |= 0x0c
            bytes.replaceSubrange(13..<24,with:TriggerState.effect(state.strike>0 ? state.strike:state.right,vibration:state.strike>0))
            bytes.replaceSubrange(24..<35,with:TriggerState.effect(state.bass,vibration:false))
        }
        if let enabled=speaker {
            // Speaker route + amplitude only. Never enable a microphone session.
            bytes[3] |= 0xa0; bytes[4] |= 0x80
            bytes[8]=enabled ? 0x68:0;bytes[10]=enabled ? 0x30:0
            bytes[40]=0 // no hardware pre-gain
        }
        utChecksum(&bytes,78)
        return bytes
    }
    // Switch 2 Pro BLE LRA format. See WaveBird-LICENSE.txt and README for references.
    static func pro(sequence:UInt8, grip:Grip) -> Data {
        var out=Data(count:42)
        for (idx,amplitude) in [(1,grip.left),(17,grip.right)] {
            let active=amplitude>0.002
            out[idx]=(active ? 0x50 : 0x10) | (sequence & 15)
            guard active else { continue }
            let ratio=amplitude/max(0.001,grip.level)
            let low = UInt32(420*min(1,ratio*(grip.weight+0.64*grip.impact+0.25*grip.level)))
            let high = UInt8(101*min(1,ratio*(grip.impact+grip.accent*0.85+0.18*grip.level)))
            let carrier=UInt32(274+Int(grip.glide*36))
            let word:UInt32 = 0x8000_0000 | carrier | (low << 10) | (0x187 << 20)
            for i in 0..<4 { out[idx+1+i]=UInt8(truncatingIfNeeded:word >> (8*i)) }
            out[idx+5]=high
        }
        return out
    }
}

// Stop the stream on congestion. Only a new pacing window may resume it.
struct SpeakerPacing {
    private var debt=0, sent=0
    private var lastTick:Double?
    var ready:Bool {sent>=6 && !blocked}
    private(set) var blocked=false
    private(set) var thinUntil=0.0
    mutating func observe(now:Double,elapsed:Double) {
        let gap=now-(lastTick ?? now)
        lastTick=now;sent+=1
        if elapsed>0.024 || gap>0.035 {
            thinUntil=now+3
            debt+=2
        } else {debt=max(0,debt-1)}
        if debt>=8 || elapsed>0.080 || gap>0.100 {blocked=true}
    }
}
protocol SonyLink:AnyObject {
    var removed:Bool {get}
    var count:Int {get}
    func read(_ now:Double,enabled:Bool)->PadInput
    func write(_ bytes:[UInt8])->IOReturn
    func close()
}

private final class BluetoothSonyLink:SonyLink {
    private let device:IOHIDDevice
    private let monitor=PadMonitor()
    init(_ device:IOHIDDevice){
        self.device=device
        monitor.attach(device)
    }
    var removed:Bool {monitor.removed}
    var count:Int {monitor.count}
    func read(_ now:Double,enabled:Bool)->PadInput {monitor.consume(now:now,enabled:enabled)}
    func write(_ bytes:[UInt8])->IOReturn {
        IOHIDDeviceSetReport(device,kIOHIDReportTypeOutput,CFIndex(bytes[0]),bytes,bytes.count)
    }
    func close(){
        IOHIDDeviceCancel(device)
        IOHIDDeviceClose(device,0)
    }
}

final class SonyRadio {
    private var link:SonyLink?
    private var lastCue = -1.0
    private var presses=DeckPress()
    private var writeRetry=0.0,writeFailures=0,lastInput=0.0
    private(set) var resistanceWrites=0,attackWrites=0,swipes=0,roomTicks=0,echoTicks=0
    private(set) var errors=0,successes=0,connections=0
    private(set) var lastError:IOReturn=0
    static let waiting="按 PS 键连接"
    private var instrument:PlayEngine?,tailPlayer:PlayEngine?
    private var lastMain=false,actionUntil=0.0,action="",retry=0.0
    private(set) var history=PlayHistory()
    private(set) var observed:UInt32=0
    private(set) var performance=""
    private(set) var inputCount=0
    private var musicEnabled=false
    private func detach() {
        link?.close();link=nil;history=PlayHistory()
        instrument=nil;tailPlayer=nil;observed=0;actionUntil=0;performance="";musicEnabled=false;inputCount=0
        audio=nil;sentTrigger=nil;started=false;color=[0,0,0]
        status=Self.waiting
    }
    private var sequence:UInt8=0, index:UInt8=0
    private var initial = true, simple = false
    private var trigger=TriggerTrack()
    private var sentTrigger:TriggerState?
    private var audio:RoomEncoder?
    private var clock:UInt8=0
    private var lastAudio=0.0
    private var timing=SpeakerPacing()
    private var codecFailed=false
    private(set) var audioPackets=0
    private(set) var controlPackets=0
    var scene:String {light.phase.rawValue}
    private var lastRGB:[UInt8]?
    private var blocked=0
    private var fallback=false
    private var preference = -1
    private var light=LightShow()
    private var repeatSetup=Double.infinity
    private(set) var color:[UInt8]=[0,0,0]
    private var idleSince=0.0
    private var lastSent=0.0
    private var lastMotor:[UInt8]=[]
    var connected:Bool { link != nil }
    var status=SonyRadio.waiting
    static func lookup() -> IOHIDDevice? {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault,0)
        let match = [kIOHIDVendorIDKey:0x054c,kIOHIDProductIDKey:0x0ce6]
        IOHIDManagerSetDeviceMatching(manager,match as CFDictionary)
        guard let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else {return nil}
        return devices.first {
            let link = IOHIDDeviceGetProperty($0,kIOHIDTransportKey as CFString) as? String
            return link?.lowercased().contains("bluetooth")==true
        }
    }
    func connect() {
        guard link==nil else{return}
        guard let candidate=Self.lookup() else {status=Self.waiting;return}
        let result=IOHIDDeviceOpen(candidate,0)
        guard result==kIOReturnSuccess else {status="手柄打开失败 · \(result)";return}
        // Read the calibration report to activate the full Bluetooth report mode.
        var calibration=[UInt8](repeating:0,count:41)
        var size=calibration.count
        calibration[0]=5
        _=IOHIDDeviceGetReport(candidate,kIOHIDReportTypeFeature,5,&calibration,&size)
        attach(BluetoothSonyLink(candidate),now:ProcessInfo.processInfo.systemUptime)
    }
    func attach(_ newLink:SonyLink,now:Double){
        precondition(link==nil)
        link=newLink;connections+=1;lastCue = -1;presses=DeckPress()
        writeFailures=0;writeRetry=0;retry=0;lastInput=now
        lastMotor=[];simple=false;sequence=0
        trigger=TriggerTrack();light=LightShow();sentTrigger=nil
        audio=nil;lastAudio=0;timing=SpeakerPacing();codecFailed=false
        idleSince=0;lastSent=0;preference = -1;status="蓝牙已连接";initial=true;started=false;index=0;lastRGB=nil
        // Release the stock Bluetooth connection animation before claiming RGB.
        // Retry after the startup animation when this is a newly powered pad.
        repeatSetup=now+4.0
        send(Packet.control(sequence:next(),rgb:nil,release:true),now:now)
    }
    private func next() -> UInt8 {defer{sequence &+= 1};return sequence}
    // A rejected output report does not imply the input endpoint disappeared.
    // Discard stale packets and retry current controls, keeping the mixer fed.
    @discardableResult private func send(_ data:[UInt8],now:Double) -> Bool {
        guard let link else {return false}
        let ret=link.write(data)
        if ret==kIOReturnSuccess {
            successes+=1;writeFailures=0;writeRetry=0
            if data.count==78 && data[2]==0x10 && data[3]&0x0c==0x0c {
                if data[13]==0x21 && data[24]==0x21 {resistanceWrites+=1}
                if data[13]==0x26 {attackWrites+=1}
            }
            return true
        }
        errors+=1;lastError=ret;writeFailures+=1
        if link.removed || ret==kIOReturnNoDevice || ret==kIOReturnNotAttached ||
           ret==kIOReturnOffline || (writeFailures>=3 && now-lastInput>0.45) {
            detach();return false
        }
        writeRetry=now+min(1.2,0.12*Double(writeFailures))
        retry=now+12
        initial=true;started=false;fallback=true;lastRGB=nil
        status="手柄输出中断 · 正在重试"
        return false
    }
    func write(_ frames:[UTFrame],_ grip:Grip,_ options:Options,now:Double, testColor:[UInt8]?=nil,remix:OpaquePointer?=nil) {
        guard let link else {return}
        if link.removed {detach();return}
        let fx=options.stage
        if preference != options.output { preference=options.output;fallback=false;blocked=0 }
        let play=options.play
        let performing=play.playing && testColor==nil
        let raw=link.read(now,enabled:testColor==nil)
        let main=performing && play.dj && remix != nil
        if !main {presses=DeckPress()}
        let input=main ? presses.resolve(raw,now:now):raw
        history.update(raw,input,play,remix:main,now:now)
        inputCount=link.count
        if input.live {lastInput=now}
        if !performing || lastMain != main {
            instrument=nil;tailPlayer=nil;performance="";actionUntil=0
        }
        lastMain=main
        var kit:[Float]?
        if performing {
            if instrument==nil {instrument=PlayEngine()}
            observed |= raw.observed
            var opt=play,pad=input
            if main,let remix {
                input.control(remix,play,instrument?.bpm)
                if abs(input.scratch)>0.02 {swipes+=1}
                if input.room>0 {roomTicks+=1}
                if input.delay>0 {echoTicks+=1}
                pad.stickL=0;pad.stickR=0;opt.aftershock=false
                let name=input.action
                if !name.isEmpty {action=name;actionUntil=now+0.36}
            }
            if let instrument {
                let notes=instrument.render(opt,pad,grip,now:now)
                if main,let remix {
                    utRemixVoice(remix,notes,Int32(notes.count))
                    if play.aftershock {
                        if tailPlayer==nil {tailPlayer=PlayEngine()}
                        kit=tailPlayer?.render(PlayOptions(aftershock:true,volume:play.volume),PadInput(),grip,now:now)
                    } else {tailPlayer=nil}
                } else {kit=notes}
                let tempo=instrument.bpm.map{" · ~\($0) BPM"} ?? ""
                performance=play.interactive && !input.live ? "等待手柄输入" :
                    now<actionUntil ? action : !instrument.label.isEmpty ? instrument.label :
                    (main ? "混音中":"就绪")+tempo
            }
        }
        let wet=main ? Double(remix.map(utRemixWet) ?? 0):0
        let rgb=testColor ?? light.rgb(grip,enabled:options.lightsEnabled,now:now,brightness:fx.brightness,wet:wet)
        var feedback=frames
        if performing && play.dj && options.intensity>0 && now-lastCue>=0.082 {
            if Cue.apply(&feedback,input,level:Float(options.intensity)){lastCue=now}
        }
        let grip=now==lastCue ? Grip(feedback):grip
        if now<writeRetry {return}
        let wantAudio=(fx.audible || kit != nil) && testColor==nil
        if timing.blocked && now>=retry {timing=SpeakerPacing()}
        if musicEnabled != fx.audible && audio != nil && wantAudio {
            // Do not carry the previous program's Opus history into a solo instrument.
            audio=RoomEncoder()
        }
        musicEnabled=fx.audible
        if !wantAudio {timing=SpeakerPacing();codecFailed=false;retry=0}
        let stream=wantAudio && now>=retry && !timing.blocked && !codecFailed
        let routingChanged=stream != (audio != nil)
        if routingChanged {
            audio=stream ? RoomEncoder():nil
            if stream && audio==nil {codecFailed=true}
            clock=0;lastAudio=now
        }
        let basic = options.output==2 || fallback || wantAudio || testColor != nil
        if simple != basic {initial=true;started=false;simple=basic;index=0}
        color=rgb
        let strength=testColor==nil ? options.triggerAmount:0
        let held=trigger.value(grip,amount:strength,now:now)
        let triggers:TriggerState? = strength>0 || sentTrigger != nil ? held:nil
        let triggerChanged=triggers != sentTrigger
        let route:Bool? = (routingChanged || writeFailures>0) ? audio != nil:nil
        // Send the clocked stream first so alternating control writes don't
        // modulate its spacing. Initial routing must precede the first packet.
        func sendAudio() -> Bool {
            guard let audio else{return true}
            var source=frames
            var volume=fx.volume
            if let kit {
                PlayEngine.mix(kit,into:&source,room:fx.audible ? fx.volume:0)
                volume=1
            }
            if grip.input>0.00002 || performing {lastAudio=now}
            guard now-lastAudio<1.0 else{return true}
            clock &+= 2
            guard let p=audio.packet(source,volume:timing.ready ? volume:0,sequence:next(),clock:clock) else {
                codecFailed=true;return true
            }
            guard send(p,now:now) else{return false}
            audioPackets+=1
            return true
        }
        if !routingChanged && !sendAudio() {return}
        if now>=repeatSetup {
            repeatSetup = .infinity;lastRGB=nil
            guard send(Packet.control(sequence:next(),rgb:nil,rumble:simple ? grip:nil,release:true),now:now) else{return}
        }
        if wantAudio {
            status=codecFailed ? "音频编码失败" : (timing.blocked || now<retry) ? "蓝牙拥堵 · 手柄外放稍后重试" :
                performing ? "蓝牙 · 手柄演奏与普通震动":"蓝牙 · 空间声与普通震动"
        }
        else {status=fallback ? "蓝牙拥堵 · 已自动转普通震动" : simple ? "蓝牙 · 普通震动" : "蓝牙 · 双声道波形"}
        if grip.level>0.001 { idleSince=0 } else if idleSince==0 { idleSince=now }
        let packet=Packet.control(sequence:sequence,rgb:rgb,rumble:simple ? grip:nil,triggers:triggers,speaker:route)
        let motors=[packet[5],packet[6]]
        // Merge controls into a single transaction. Prioritize starts and releases.
        let edges=(motors==[0,0]) != (lastMotor==[0,0])
        // Defer intermediate light, pitch and pressure steps before pausing audio.
        let thin=audio != nil && now<timing.thinUntil
        let interval=audio==nil ? (simple ? 0.019:0.085) : thin ? 0.145 : (abs(grip.glide)>0.01 ? 0.061:0.104)
        let stronger=Int(max(packet[5],packet[6]))>Int(lastMotor.max() ?? 0)+42 && grip.attack>0.25
        let urgent=triggerChanged && (audio==nil || sentTrigger==nil || strength==0 ||
            held.bass==0 || held.strike != sentTrigger?.strike)
        let due=now-lastSent>=interval
        let changed=motors != lastMotor || rgb != lastRGB || triggerChanged
        let refresh=now-lastSent > (motors == [0,0] ? 1.25:max(interval,0.080))
        let force=now==lastCue || initial || routingChanged || lastRGB==nil || edges || stronger || urgent
        if force || (due && changed) || refresh {
            sequence &+= 1
            guard send(packet,now:now) else{return}
            controlPackets+=1
            lastMotor=motors;lastSent=now;lastRGB=rgb
            sentTrigger=strength>0 ? held:nil
            if initial {initial=false;if !simple {return}}
        }
        if routingChanged && !sendAudio() {return}
        if audio != nil {
            timing.observe(now:now,elapsed:ProcessInfo.processInfo.systemUptime-now)
            if timing.blocked {retry=now+8}
        }
        if simple {return}
        if idleSince>0 && now-idleSince>0.42 { started=false;index=0;return }
        if send(Packet.sony(sequence:next(),index:index,first:index==0 && !started,frames:feedback),now:now) {
            index &+= 1; started=true
            let elapsed=ProcessInfo.processInfo.systemUptime-now
            if elapsed>0.022 { blocked+=2 } else { blocked=max(0,blocked-1) }
            if blocked>=4 && options.output==0 {fallback=true}
        }
    }
    private var started=false
    func close() {
        guard let link else {return}
        defer {detach();light=LightShow()}
        guard !link.removed else{return}
        let now=ProcessInfo.processInfo.systemUptime
        let zero=[UTFrame](repeating:UTFrame(),count:64)
        if started {send(Packet.sony(sequence:next(),index:index,first:false,frames:zero),now:now)}
        send(Packet.control(sequence:next(),rgb:nil,rumble:Grip(zero),release:true,triggers:sentTrigger==nil ? nil:TriggerState(),speaker:audio==nil ? nil:false),now:now)
    }
}
