import Foundation
import IOKit.hid

// Switch (2017) Bluetooth HID. Switch 2 Pro uses SwitchRadio's separate BLE service.
enum SwitchSide:Int,CaseIterable {
    case left=0x2006,right=0x2007,pro=0x2009
    func accepts(_ pad:Pad)->Bool {
        self == .pro ? pad == .classic : pad == .joy
    }
    var label:String {self == .pro ? "Switch Pro":self == .left ? "Joy-Con L":"Joy-Con R"}
}

struct SwitchPacket {
    private var counter:UInt8=0
    mutating func make(_ grip:Grip=Grip([]),single:Bool=false,command:UInt8?=nil,imu:Bool=false)->[UInt8] {
        var bytes=[UInt8](repeating:0,count:49)
        utNintendo(&bytes,counter,grip.left,grip.right,grip.pitch,grip.attack,grip.accent,single ? 1:0)
        counter=(counter+1)&15
        if let command {
            bytes[0]=1;bytes[10]=command;bytes[11]=command==0x40 ? (imu ? 1:0):command==0x48 ? 1:0x30
        }
        return bytes
    }
}

// Both generations expressed in the same frame: right edge up = positive,
// buttons up = positive face. Rotation about the face normal is a sweep.
struct JoyPose {
    let time:Double, lateral:Double, face:Double
    let gravity:Double, sweep:Double
    init(_ v:[UInt8],at i:Int,side:SwitchSide,ble:Bool,now:Double) {
        func g(_ k:Int)->Double {Double(Int16(bitPattern:UInt16(v[k]) | UInt16(v[k+1])<<8))/4096}
        let x=g(i),y=g(i+2),z=g(i+4)
        time=now
        gravity=sqrt(x*x+y*y+z*z)
        // Classic HID right-hand Y/Z axes are inverted (Linux hid-nintendo).
        let sign:Double=side == .right ? -1:1
        lateral=ble ? x : -sign*y
        face=ble ? z : sign*z
        // A strong horizontal swing can peak after the initial impact or
        // between two drum onsets. Use gyro dominance, not transient gravity.
        let pitch=g(i+6),roll=g(i+8),yaw=g(i+10)
        let speed=yaw*4096*0.061
        sweep=abs(speed)>310 && abs(yaw)>hypot(pitch,roll)*1.1 ? speed:0
    }
    var stable:Bool {(0.67...1.36).contains(gravity) && hypot(lateral,face)>0.54}
}
enum JoyStroke {
    case drum,roll,sweep
    static func classify(rate:Double,roll:Double,yaw:Double)->JoyStroke {
        if abs(roll)>rate*0.73 {return .roll}
        return abs(yaw)>max(310,rate*0.78) ? .sweep:.drum
    }
}
struct JoyHit {
    let side:SwitchSide
    let power:Double
    let time:Double
    var stroke:JoyStroke = .drum
}

// Standard 0x30 report, three 5 ms samples. Use angular velocity magnitude
// so the two controllers can be held at different angles. Require a quiet
// interval before the first hit and between strokes to reject motor buzz.
private struct JoyWrist {
    private var quiet=0, armed=false, lastHit = -10.0
    private var timer:UInt8?
    mutating func read(_ v:[UInt8],_ side:SwitchSide,_ now:Double)->JoyHit? {
        guard side != .pro, v[0]==0x30, v.count>=49, timer != v[1] else{return nil}
        timer=v[1]
        func axis(_ i:Int)->Double {
            Double(Int16(bitPattern:UInt16(v[i]) | UInt16(v[i+1])<<8))
        }
        var peak=0.0, strong=0, stroke=JoyStroke.drum
        for i in [19,31,43] {
            let x=axis(i),y=axis(i+2),z=axis(i+4)
            let rate=sqrt(x*x+y*y+z*z)*0.06103
            if rate>175 {strong+=1}
            if rate>peak {
                peak=rate
                stroke=JoyStroke.classify(rate:rate,roll:x*0.06103,yaw:z*0.06103)
            }
        }
        if peak<74 {
            quiet+=1
            if quiet>=2 {armed=true}
        } else {quiet=0}
        guard armed,strong>=2 else{return nil}
        armed=false
        guard now-lastHit>=0.13 else{return nil}
        lastHit=now
        return JoyHit(side:side,power:min(1,0.42+(peak-175)/650),time:now,stroke:stroke)
    }
}
struct SwitchReader {
    private var wrist=JoyWrist()
    private var motion=false
    private(set) var imuRejected=false
    private(set) var lastMotion = -10.0
    mutating func setMotion(_ on:Bool) {
        motion=on;wrist=JoyWrist();latest.joyHits=[];latest.joyL=nil;latest.joyR=nil;lastMotion = -10
        if on {imuRejected=false}
    }
    private var latest=PadInput()
    private var edges=EdgeBuffer()
    private var last = -10.0
    private(set) var reports=0
    private(set) var acknowledged=false
    private(set) var rejected=false
    mutating func receive(_ v:[UInt8],side:SwitchSide,now:Double) {
        guard v.count>=13,[0x21,0x30,0x31].contains(v[0]) else{return}
        if v[0]==0x21 {
            if v.count>=15 && v[14]==0x40 && v[13]&0x80==0 {
                imuRejected=true;setMotion(false)
            }
            if v.count>=15 && v[14]==0x48 {
                acknowledged=v[13]&0x80 != 0;rejected = !acknowledged
            }
            return
        }
        if now-last>0.28 {edges=EdgeBuffer();latest=PadInput();wrist=JoyWrist()}
        var next=PadInput()
        next.live=true
        if motion {next.joyHits=latest.joyHits;next.joyL=latest.joyL;next.joyR=latest.joyR}
        if motion && v[0]==0x30 && v.count>=49 {
            if v[13..<49].contains(where:{$0 != 0}) {
                lastMotion=now
                next.pose(JoyPose(v,at:37,side:side,ble:false,now:now),side)
            }
            if let hit=wrist.read(v,side,now) {next.joyHits=[hit]}
        }
        func map(_ data:UInt8,_ table:[Int]) {
            for (i,index) in table.enumerated() where index>=0 && (data & (1<<i)) != 0 {
                next.held |= UInt32(1)<<index
            }
        }
        func axis(_ raw:Int)->Float {
            let x=Float(raw-2048)/1510
            let a=min(1,max(0,(abs(x)-0.14)/0.86))
            return x<0 ? -a:a
        }
        func stick(_ i:Int)->(Float,Float) {
            let x=Int(v[i]) | Int(v[i+1]&15)<<8
            let y=Int(v[i+1]>>4) | Int(v[i+2])<<4
            return x==0 && y==0 ? (0,0):(axis(x),axis(y))
        }
        if side != .left {
            map(v[3],[0,3,1,2,9,8,9,-1])
            next.right=v[3]&128==0 ? 0:1
            (next.rx,next.ry)=stick(9)
        }
        if side != .right {
            map(v[5],[6,4,5,7,9,8,8,-1])
            next.left=v[5]&128==0 ? 0:1
            (next.lx,next.ly)=stick(6)
        }
        map(v[4],[12,13,15,14,16,17])
        var physical=next.held
        if side != .pro {
            let bits = side == .left ? v[5]:v[3]
            if bits&16 != 0 {physical |= 1<<20;if bits&64==0 || side == .left {physical &= ~(1<<9)}}
            if bits&32 != 0 {physical |= 1<<19;if bits&64==0 || side == .right {physical &= ~(1<<8)}}
        }
        edges.read(physical,next.left,next.right,now)
        next.taps=latest.taps | (next.held & ~latest.held)
        latest=next;reports+=1;last=now
    }
    mutating func take(_ now:Double)->PadInput {
        if now-last>0.28 {latest=PadInput();edges=EdgeBuffer()}
        defer {latest.taps=0;latest.joyHits=[]}
        var value=latest;value.events=edges.drain()
        return value
    }
    static func merge(_ inputs:[PadInput])->PadInput {
        var p=PadInput()
        for a in inputs where a.live {
            p.events.append(contentsOf:a.events)
            p.joyHits.append(contentsOf:a.joyHits)
            if let l=a.joyL {p.joyL=l}
            if let r=a.joyR {p.joyR=r}
            p.live=true;p.held |= a.held;p.taps |= a.taps
            p.left=max(p.left,a.left);p.right=max(p.right,a.right)
            if abs(a.lx)>abs(p.lx){p.lx=a.lx}
            if abs(a.ly)>abs(p.ly){p.ly=a.ly}
            if abs(a.rx)>abs(p.rx){p.rx=a.rx}
            if abs(a.ry)>abs(p.ry){p.ry=a.ry}
        }
        if p.joyHits.count>1 {p.joyHits.sort{$0.time<$1.time}}
        if p.events.count>1 {p.events.sort{$0.time<$1.time}}
        return p
    }
}

protocol SwitchEndpoint:AnyObject {
    var side:SwitchSide {get}
    var lost:Bool {get}
    var reader:SwitchReader {get set}
    func transmit(_ bytes:[UInt8])->IOReturn
    func close()
}

private final class SwitchHID:SwitchEndpoint {
    let side:SwitchSide
    let device:IOHIDDevice
    private let buffer=UnsafeMutablePointer<UInt8>.allocate(capacity:512)
    private(set) var lost=false
    var reader=SwitchReader()
    // All callbacks run on Session's serial radio queue.
    init?(_ d:IOHIDDevice,side:SwitchSide,queue:DispatchQueue){
        self.side=side;self.device=d
        guard IOHIDDeviceOpen(d,0)==kIOReturnSuccess else{return nil}
        let ctx=Unmanaged.passUnretained(self).toOpaque()
        IOHIDDeviceRegisterRemovalCallback(d,{ctx,_,_ in
            guard let ctx else{return}
            Unmanaged<SwitchHID>.fromOpaque(ctx).takeUnretainedValue().lost=true
        },ctx)
        IOHIDDeviceRegisterInputReportCallback(d,buffer,512,{ctx,result,_,_,id,data,n in
            guard let ctx,result==kIOReturnSuccess,n>0,n<=512 else{return}
            let link=Unmanaged<SwitchHID>.fromOpaque(ctx).takeUnretainedValue()
            if link.lost{return}
            var bytes=Array(UnsafeBufferPointer(start:data,count:n))
            if bytes.first != UInt8(truncatingIfNeeded:id) && id>0 {bytes.insert(UInt8(truncatingIfNeeded:id),at:0)}
            link.reader.receive(bytes,side:link.side,now:ProcessInfo.processInfo.systemUptime)
        },ctx)
        IOHIDDeviceSetDispatchQueue(d,queue)
        IOHIDDeviceSetCancelHandler(d){[self,d] in withExtendedLifetime((self,d)){}}
        IOHIDDeviceActivate(d)
    }
    deinit {buffer.deallocate()}
    func transmit(_ bytes:[UInt8])->IOReturn {
        IOHIDDeviceSetReport(device,kIOHIDReportTypeOutput,CFIndex(bytes[0]),bytes,bytes.count)
    }
    func close(){
        lost=true;IOHIDDeviceCancel(device);IOHIDDeviceClose(device,0)
    }
}

final class NintendoRadio {
    private final class Lane {
        let link:SwitchEndpoint
        var packets=SwitchPacket()
        var setup=0,failures=0
        var imuRequested=false,imuSent=false,imuStart=0.0
        var next=0.0
        var ready:Bool {setup>=2 && !link.lost && !link.reader.rejected}
        init(_ link:SwitchEndpoint){self.link=link}
        func close(){
            if !link.lost {
                if imuSent {_=link.transmit(packets.make(command:0x40))}
                _=link.transmit(packets.make())
            }
            link.close()
        }
    }
    private let queue:DispatchQueue
    private var lanes=[SwitchSide:Lane]()
    private var search=0.0
    private var faultUntil=0.0
    private(set) var writes=0,errors=0,connections=0
    private(set) var lastError:IOReturn=0
    private(set) var observed:UInt32=0
    var reports:Int {lanes.values.reduce(0){$0+$1.link.reader.reports}}
    func ready(_ side:SwitchSide)->Bool {lanes[side]?.ready==true}
    var connected:Bool {lanes.values.contains{$0.ready}}
    var hasInput:Bool {lanes.values.contains{$0.ready && $0.link.reader.reports>0}}
    var status:String {
        if ProcessInfo.processInfo.systemUptime<faultUntil{return "发送失败 · 重试中"}
        let sides=SwitchSide.allCases.filter{lanes[$0]?.ready==true}
        if sides.isEmpty {return lanes.isEmpty ? "请先连接蓝牙":"正在连接"}
        if sides.count==2 {return "Joy-Con L + R"}
        return sides[0].label
    }
    init(queue:DispatchQueue){self.queue=queue}
    func attach(_ link:SwitchEndpoint){
        guard lanes[link.side]==nil else{link.close();return}
        lanes[link.side]=Lane(link);connections+=1
    }
    func discover(_ pad:Pad,now:Double){
        guard pad.originalSwitch else{return}
        for (key,lane) in lanes where lane.link.lost || !key.accepts(pad) {
            lane.close();lanes[key]=nil
        }
        if now<search || lanes.count==(pad == .joy ? 2:1){return}
        search=now+1
        let manager=IOHIDManagerCreate(kCFAllocatorDefault,0)
        let match=[kIOHIDVendorIDKey:0x057e]
        IOHIDManagerSetDeviceMatching(manager,match as CFDictionary)
        guard let devices=IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else{return}
        for d in devices {
            guard let product=IOHIDDeviceGetProperty(d,kIOHIDProductIDKey as CFString) as? NSNumber,
                  let side=SwitchSide(rawValue:product.intValue),side.accepts(pad),lanes[side]==nil,
                  let type=IOHIDDeviceGetProperty(d,kIOHIDTransportKey as CFString) as? String,
                  type.lowercased().contains("bluetooth") else{continue}
            if let link=SwitchHID(d,side:side,queue:queue){attach(link)}
            else {faultUntil=now+1}
        }
    }
    func motionIssue(now:Double)->String {
        var missing=[String]()
        for side in [SwitchSide.left,.right] {
            guard let lane=lanes[side],lane.ready,lane.imuRequested else{continue}
            if !lane.imuSent || lane.link.reader.imuRejected ||
                now-max(lane.imuStart,lane.link.reader.lastMotion)>1.25 {
                missing.append(side == .left ? "左":"右")
            }
        }
        return missing.isEmpty ? "":missing.joined()+"体感无信号"
    }
    func read(now:Double)->PadInput {
        let p=SwitchReader.merge(lanes.values.filter{$0.ready}.map{$0.link.reader.take(now)})
        observed |= p.observed
        return p
    }
    // One sequence per physical device. Boot steps are spaced so Bluetooth
    // can return its ACK. Continue polling while only one Joy-Con is present.
    func send(_ grip:Grip,now:Double,idle:Bool,motion:Bool=false){
        let single=lanes.values.filter{$0.ready}.count==1 && lanes[.pro]==nil
        for (key,lane) in lanes {
            if lane.link.lost || lane.link.reader.rejected {
                if lane.link.reader.rejected {errors+=1;faultUntil=now+1.5;search=now+1}
                lane.close();lanes[key]=nil;continue
            }
            guard now>=lane.next else{continue}
            // IMU support is optional. A failed subcommand must never retire
            // a working vibration and button link. Toggling retries it.
            if lane.ready && key != .pro && motion != lane.imuRequested {
                lane.imuRequested=motion;lane.imuStart=now
                let bytes=lane.packets.make(grip,single:single,command:0x40,imu:motion)
                let result=lane.link.transmit(bytes)
                if result==kIOReturnSuccess {
                    writes+=1;lane.imuSent=motion
                } else {errors+=1;lastError=result}
                lane.link.reader.setMotion(motion && result==kIOReturnSuccess)
                continue
            }
            if idle && lane.ready && lane.failures==0 {continue}
            let cmd:UInt8?=lane.setup==0 ? 0x48:lane.setup==1 ? 3:nil
            let bytes=lane.packets.make(cmd==nil ? grip:Grip([]),single:single,command:cmd)
            let result=lane.link.transmit(bytes)
            if result==kIOReturnSuccess {
                writes+=1;lane.failures=0
                if cmd != nil {lane.setup+=1;lane.next=now+0.065}
            } else {
                errors+=1;lastError=result;lane.failures+=1;lane.next=now+0.08
                faultUntil=now+0.5
                if lane.failures>=3 {lane.close();lanes[key]=nil;search=now+0.65}
            }
        }
    }
    func close(){
        for lane in lanes.values {lane.close()}
        lanes.removeAll();search=0;faultUntil=0;observed=0
    }
}

// One state machine per pair. The drum path stays available for single
// controllers, vertical strokes and simultaneous hits.
enum DuetCue:Equatable {
    case ready,wide,close,receive(left:Bool),reverse
}
struct JoyDuet {
    private(set) var cue=DuetCue.ready
    private(set) var timeLeft:Double=0
    private var closedAt = -1.0, candidate:Double?
    private var doubleTap=false
    private(set) var active=false, spread:Float=0, event:Int32=0
    private(set) var opens=0,sends=0,catches=0
    private(set) var label=""
    private var last = -1.0, valid = -1.0, target=0.0, opened=false
    private var origin:Int32=0, sent=0.0, flight=0.0, returned=0.0
    // 430 ms separates a deliberate backhand from the initial recoil.
    private var launchYaw=0.0, quietUntil = -1.0
    private var pulseAt = -1.0, pulseSide:Int32=0

    private func pulse(_ now:Double,_ intensity:Double,_ grip:inout Grip) {
        guard intensity>0,now>=pulseAt else{return}
        var t=now-pulseAt
        // Short quiet gaps make the hand-off perceptible over heavy bass.
        let landing=pulseSide==0 && !opened
        let duration=landing ? 0.155:0.091
        if doubleTap && t>=0.138 {t-=0.138}
        let peak=Float(intensity)
        if t>=duration {
            if t<duration+0.043 {grip.left*=0.12;grip.right*=0.12}
            return
        }
        let power=peak*Float(min(1,(duration-t)/(duration*0.56)))
        grip.left=pulseSide>0 ? grip.left*0.07:power
        grip.right=pulseSide<0 ? grip.right*0.07:power
        grip.impact=power;grip.attack=power
        grip.weight=landing ? power:power*0.38
        grip.accent=landing ? power*0.25:power
        grip.pitch=landing ? 48:105
    }
    mutating func update(_ input:PadInput,_ play:PlayOptions,_ now:Double,_ tempo:Int?,
                         _ grip:inout Grip,_ intensity:Double)->[JoyHit] {
        event=0;label="";cue = .ready;timeLeft=0
        guard play.dj,play.motion,play.volume>0,input.live,input.observed==0,
              let l=input.joyL,let r=input.joyR,l.gravity>0,r.gravity>0,now-min(l.time,r.time)<0.18 else {
            candidate=nil;closedAt = -1;doubleTap=false
            active=false;origin=0;spread=0;opened=false;target=0;pulseAt = -1;valid = -1;quietUntil = -1
            return input.joyHits
        }
        active=true
        let dt=min(0.05,max(0,now-last))
        last=now
        // Past vertical, the lateral component shrinks again. Hold the
        // full opening across the +/-pi wrap until the hands turn back.
        if l.stable && r.stable {
            func angle(_ p:JoyPose,_ sign:Double)->Double {
                if p.face < -0.25 && opened {return .pi/2}
                return atan2(sign*p.lateral,p.face)
            }
            let tilt=min(angle(l,1),angle(r,-1))
            let requested=max(0,min(1,(tilt-0.31)/0.43))
            // A single acceleration spike during a sideways flick is not a roll.
            if requested==0 || origin != 0 || l.sweep != 0 || r.sweep != 0 {
                candidate=nil;target=0
            } else {
                if candidate==nil {candidate=now}
                if opened || now-(candidate ?? now)>=0.065 {target=requested}
            }
            valid=now
        } else if now-valid>0.12 {target=0;candidate=nil}
        spread+=Float(dt/(0.052+dt))*(Float(target)-spread)
        if spread<0.002 {spread=0}
        if !opened && spread>0.32 {
            opened=true;opens+=1;pulseSide=0;pulseAt=now;doubleTap=true
        } else if opened && spread<0.055 {
            opened=false;pulseSide=0;pulseAt=now;doubleTap=false;closedAt=now
        }
        defer {
            if origin != 0 {
                if returned>=sent {cue = .reverse}
                else {
                    cue = .receive(left:origin>0)
                    timeLeft=max(0,1-(now-sent)/1.16)
                }
            } else if spread>0.055 {cue = .wide}
            else if now-closedAt<0.52 {cue = .close}
            pulse(now,intensity,&grip)
        }
        if origin != 0 {
            if returned>=sent {
                let t=now-returned
                if t<max(0.5,flight*2) {
                    label=origin<0 ? "← 倒放":"倒放 →"
                    if t>=flight {pulseSide=origin;pulseAt=returned+flight;doubleTap=false}
                } else {origin=0}
            } else if now-sent>1.16 {
                origin=0
            } else {
                if now-sent>=flight {pulseSide = -origin;pulseAt=sent+flight;doubleTap=true}
                label=origin<0 ? "右手接拍":"左手接拍"
            }
        }
        if spread>0.055 && origin==0 {label="声场 \(Int((spread*100).rounded()))%"}
        let hits=input.joyHits.filter{$0.time>=now-0.09}
        let together=hits.count>1 && hits.first?.side != hits.last?.side
        let horizontal=hits.first{$0.stroke == .sweep}
        // A peak must settle before it can start another pass. The other
        // hand can catch immediately on the haptic cue.
        let peak:Int32=l.sweep != 0 ? -1:r.sweep != 0 ? 1:0
        let side:Int32=peak != 0 ? peak:horizontal.map{$0.side == .left ? -1:1} ?? 0
        let yaw=side<0 ? l.sweep:r.sweep
        let ready=now>=quietUntil
        if side != 0 {quietUntil=now+0.19}
        if !together && (l.sweep==0 || r.sweep==0) {
            if origin != 0 && returned<sent && now-sent>=flight {
                let other=hits.contains{($0.side == .left ? -1:1) == -origin && $0.stroke != .roll}
                let backhand=side==origin && ready && now-sent>=0.43 && abs(yaw)>310 && yaw*launchYaw<0
                if (side == -origin && ready) || other || backhand {
                    event = -2*origin;returned=now;catches+=1
                    pulseSide = -origin;pulseAt=now;doubleTap=false
                    label=origin<0 ? "← 倒放":"倒放 →"
                }
            } else if origin==0 && ready && side != 0 && !opened && target<0.25 {
                origin=side;launchYaw=yaw;sent=now;returned = -1;event=side;sends+=1
                flight=30.0/Double(min(200,max(75,tempo ?? 140)))
                pulseSide=side;pulseAt=now;doubleTap=false
                label=side<0 ? "右手接拍":"左手接拍"
            }
        }
        if event != 0 || (origin != 0 && returned<sent && !together) {return []}
        return hits.filter { hit in
            if hit.stroke == .roll {return false}
            if together {return true}
            let pose=hit.side == .left ? l:r
            return hit.stroke != .sweep && pose.sweep==0
        }
    }
}

// Independent Joy-Con drum voices share the existing system remix output.
// Keep synthetic cuts separate from the physical button history.
final class JoyDrums {
    private let kit=PlayEngine()
    private(set) var duet=JoyDuet()
    var display:String {duet.label.isEmpty ? label:duet.label}
    private var previous:JoyHit?
    private var leftPulse:JoyHit?,rightPulse:JoyHit?
    private var leftBass=true,rightBass=false
    private(set) var hitsL=0,hitsR=0
    private var chain=0
    private var until=0.0
    private(set) var label=""
    var bpm:Int? {kit.bpm}

    func render(_ input:PadInput,play:PlayOptions,now:Double,grip:inout Grip,intensity:Double,samples:Int=Pad.joy.count)->(notes:[Float],cut:UInt32) {
        var cut:UInt32=0
        let music=grip
        if now>=until || !input.events.isEmpty {label=""}
        if !play.dj || input.observed != 0 {chain=0}
        let hits=duet.update(input,play,now,bpm,&grip,intensity)
        if duet.event != 0 {chain=0;previous=nil;label=""}
        for hit in hits where now-hit.time<=0.09 {
            let left=hit.side == .left
            let change=previous.map{$0.side != hit.side} ?? false
            let delta=hit.time-(previous?.time ?? -1)
            let together=change && (0...0.07).contains(delta)
            previous=hit
            until=now+0.6
            let tone=left ? play.leftTone:play.rightTone
            var sound=tone.rawValue
            switch tone {
            case .kick:
                kit.drum(.subKick,hit.power)
                kit.drum(.kick,hit.power*0.35)
            case .snare:kit.drum(.snare,hit.power*0.88)
            case .rim,.accent:
                kit.drum(.rim,hit.power)
                sound=JoyTone.rim.rawValue
                if tone == .accent && hit.power>0.79 && !together {
                    kit.strike(.roll,power:hit.power*0.73,now:now)
                    sound=tone.rawValue
                }
            case .clap:kit.strike(.clap,power:hit.power,now:now)
            case .hat:kit.strike(.hat,power:hit.power,now:now)
            case .roll:kit.strike(.roll,power:hit.power,now:now)
            case .bell:kit.strike(.bell,power:hit.power,now:now)
            case .wood:kit.strike(.wood,power:hit.power,now:now)
            }
            label=(left ? "左 · ":"右 · ")+sound
            if left {
                hitsL+=1;leftPulse=hit;leftBass=tone == .kick
            } else {
                hitsR+=1;rightPulse=hit;rightBass=tone == .kick
            }
            if together {
                kit.drum(.clap,0.68)
                leftPulse=hit;rightPulse=hit
                previous=nil;chain=0;label="双手合击"
            } else if play.dj && input.observed==0 {
                chain=change && (0.10...0.36).contains(delta) ? chain+1:1
                if chain>=3 {
                    cut=chain==3 ? PadKey.r1.mask:PadKey.triangle.mask
                    label=chain==3 ? "接力 · 四分之一拍":"接力 · 三连切片"
                    if chain==4 {chain=0}
                }
            } else {chain=0}
        }
        // BLE amplitude uses impact, weight and accent. Give the kick a
        // longer low tail and the rim a shorter, sharper high transient.
        func pulse(_ hit:JoyHit?,_ duration:Double)->Float {
            guard let hit else{return 0}
            return Float(intensity*hit.power*max(0,min(1,(duration-(now-hit.time))/(duration-0.024))))
        }
        let l=pulse(leftPulse,leftBass ? 0.068:0.052),r=pulse(rightPulse,rightBass ? 0.068:0.052)
        let peak=max(l,r)
        if peak>0 {
            grip.left=max(grip.left,l);grip.right=max(grip.right,r)
            grip.attack=max(grip.attack,peak);grip.impact=max(grip.impact,peak*0.8)
            let bass=max(leftBass ? l:0,rightBass ? r:0)
            let bright=max(leftBass ? 0:l,rightBass ? 0:r)
            grip.weight=max(grip.weight,bass*0.84);grip.accent=max(grip.accent,bright*0.86)
            grip.pitch=bass>bright ? 53:103
        }
        // Match the 15 kHz voice to the 3 kHz haptic block (15 or 20 ms).
        let notes=kit.render(PlayOptions(volume:play.volume),PadInput(),music,now:now,count:samples*5)
        return (notes,cut)
    }
}
