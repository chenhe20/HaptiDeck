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
    mutating func make(_ grip:Grip=Grip([]),single:Bool=false,command:UInt8?=nil)->[UInt8] {
        var bytes=[UInt8](repeating:0,count:49)
        utNintendo(&bytes,counter,grip.left,grip.right,grip.pitch,grip.attack,grip.accent,single ? 1:0)
        counter=(counter+1)&15
        if let command {
            bytes[0]=1;bytes[10]=command;bytes[11]=command==0x48 ? 1:0x30
        }
        return bytes
    }
}

// Parse only the common input prefix. No SPI access or persistent pairing changes.
struct SwitchReader {
    private var latest=PadInput()
    private var edges=EdgeBuffer()
    private var last = -10.0
    private(set) var reports=0
    private(set) var acknowledged=false
    private(set) var rejected=false
    mutating func receive(_ v:[UInt8],side:SwitchSide,now:Double) {
        guard v.count>=13,[0x21,0x30,0x31].contains(v[0]) else{return}
        if v[0]==0x21 {
            if v.count>=15 && v[14]==0x48 {
                acknowledged=v[13]&0x80 != 0;rejected = !acknowledged
            }
            return
        }
        if now-last>0.28 {edges=EdgeBuffer();latest=PadInput()}
        var next=PadInput()
        next.live=true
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
        defer {latest.taps=0}
        var value=latest;value.events=edges.drain()
        return value
    }
    static func merge(_ inputs:[PadInput])->PadInput {
        var p=PadInput()
        for a in inputs where a.live {
            p.events.append(contentsOf:a.events)
            p.live=true;p.held |= a.held;p.taps |= a.taps
            p.left=max(p.left,a.left);p.right=max(p.right,a.right)
            if abs(a.lx)>abs(p.lx){p.lx=a.lx}
            if abs(a.ly)>abs(p.ly){p.ly=a.ly}
            if abs(a.rx)>abs(p.rx){p.rx=a.rx}
            if abs(a.ry)>abs(p.ry){p.ry=a.ry}
        }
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
        var next=0.0
        var ready:Bool {setup>=2 && !link.lost && !link.reader.rejected}
        init(_ link:SwitchEndpoint){self.link=link}
        func close(){
            if !link.lost {_=link.transmit(packets.make())}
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
    func read(now:Double)->PadInput {
        let p=SwitchReader.merge(lanes.values.filter{$0.ready}.map{$0.link.reader.take(now)})
        observed |= p.observed
        return p
    }
    // One sequence per physical device. Boot steps are spaced so Bluetooth
    // can return its ACK. Continue polling while only one Joy-Con is present.
    func send(_ grip:Grip,now:Double,idle:Bool){
        let single=lanes.values.filter{$0.ready}.count==1 && lanes[.pro]==nil
        for (key,lane) in lanes {
            if lane.link.lost || lane.link.reader.rejected {
                if lane.link.reader.rejected {errors+=1;faultUntil=now+1.5;search=now+1}
                lane.close();lanes[key]=nil;continue
            }
            guard now>=lane.next else{continue}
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
