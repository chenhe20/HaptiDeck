import Foundation
import CoreBluetooth

// Nintendo BLE protocol references and license in THIRD_PARTY.md.
// One temporary session per peripheral. No bonding or flash commands.
// BLE supplies one fresh IMU sample at a time. Notifications may arrive in
// bursts and repeat the previous sample. Detect an onset before the next
// motor tick, without waiting for a legacy three-sample HID report.
struct Joy2Strike {
    private var last = -10.0, lastHit = -10.0
    private var armed=false, rising=false
    private var peak=0.0, valley=0.0
    mutating func read(rate:Double,gravity:Double,now:Double)->Double? {
        let gap=now-last
        last=now
        if gap>0.25 {armed=false;peak=0;valley=0}
        let bump=abs(gravity-1)
        if rate<62 && bump<0.22 {armed=true}
        // Fast wrist reversals can fall between BLE samples. A pronounced
        // trough followed by a new acceleration also starts another beat.
        let rebound=now-lastHit>=0.20 && now-lastHit<0.65 && peak>300
            && valley<peak*0.44 && rate>valley+130 && bump>0.18
        if rate>peak {peak=rate;valley=rate}
        valley=min(valley,rate)
        let sustained=rising && gap<0.085 && rate>=85
        rising=rate>=85
        guard armed || rebound, sustained || rate>=155 || (rate>=62 && bump>=0.18) else{return nil}
        armed=false
        guard now-lastHit>=0.135 else{return nil}
        lastHit=now;peak=rate;valley=rate
        return min(1,0.62+max(0,rate-85)/630+min(0.12,bump*0.22))
    }
}

struct Joy2Input {
    private var reader=SwitchReader()
    private var strike=Joy2Strike()
    private var pending:JoyHit?
    private var pose:(JoyPose,SwitchSide)?
    private var lastStamp:UInt32?
    private(set) var lastSample = -10.0
    private(set) var lastReport = -10.0
    private(set) var samples=0
    var reports:Int {reader.reports}

    // Shared 0x05 notification, without a leading USB report ID.
    mutating func receive(_ data:Data,side:SwitchSide,now:Double)->Bool {
        guard data.count>=62 else{return false}
        let v=Array(data)
        var frame=[UInt8](repeating:0,count:13)
        frame[0]=0x30
        frame[3]=v[4];frame[4]=v[5];frame[5]=v[6]
        frame[6..<12]=v[10..<16]
        let stamp=v[42..<46].reversed().reduce(UInt32(0)){($0<<8)|UInt32($1)}
        if side != .pro && stamp != lastStamp && v[48..<60].contains(where:{$0 != 0}) {
            lastSample=now;lastStamp=stamp;samples+=1
            let sample=JoyPose(v,at:48,side:side,ble:true,now:now)
            pose=(sample,side)
            func gyro(_ i:Int)->Double {
                Double(Int16(bitPattern:UInt16(v[i]) | UInt16(v[i+1])<<8))*0.061
            }
            let x=gyro(54),y=gyro(56),z=gyro(58)
            let rate=sqrt(x*x+y*y+z*z)
            if let power=strike.read(rate:rate,gravity:sample.gravity,now:now) {
                let stroke=JoyStroke.classify(rate:rate,roll:y,yaw:z)
                pending=JoyHit(side:side,power:power,time:now,stroke:stroke)
            }
        }
        reader.receive(frame,side:side,now:now);lastReport=now
        return true
    }
    mutating func take(_ now:Double)->PadInput {
        var input=reader.take(now)
        if input.live,let (p,s)=pose {input.pose(p,s)}
        if let hit=pending,input.live,now-hit.time<=0.09 {input.joyHits=[hit]}
        pending=nil
        return input
    }
}

enum BluetoothIssue {case access,off}

final class SwitchRadio: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    private let queue: DispatchQueue
    private var central:CBCentralManager?
    private(set) var issue:BluetoothIssue?
    private var current:CBPeripheral?
    private var vibration:CBCharacteristic?
    private var command:CBCharacteristic?
    private var generation=0, step=0
    private var seq:UInt8=0
    private var ready=false
    private var pending:Data?
    private(set) var status="等待搜索"
    var connected:Bool { ready && current?.state == .connected }
    private static let service=CBUUID(string:"ab7de9be-89fe-49ad-828f-118f09df7fd0")
    private let side:SwitchSide
    private let vib:CBUUID
    private let responses:[CBUUID]
    private let boot:[Data]
    private(set) var stream=Joy2Input()
    private(set) var connections=0,writes=0,errors=0
    private var subscribed=false
    private var checked=Set<UUID>()
    private static let ctrl=CBUUID(string:"649d4ac9-8eb7-4e6c-af44-1ea54fe5f005")
    private static let input=CBUUID(string:"ab7de9be-89fe-49ad-828f-118f09df7fd2")
    static func matches(_ manufacturer:Data,side:SwitchSide = .pro) -> Bool {
        let product:UInt8=side == .pro ? 0x69:side == .left ? 0x67:0x66
        return manufacturer.count>=9 && Array(manufacturer.dropFirst(5).prefix(4)) == [0x7e,5,product,0x20]
    }
    private static func cmd(_ op:UInt8,_ sub:UInt8,_ payload:[UInt8]=[]) -> Data {
        Data([op,0x91,1,sub,0,UInt8(payload.count),0,0]+payload)
    }
    init(queue:DispatchQueue,side:SwitchSide = .pro){
        self.queue=queue;self.side=side
        let response:String
        switch side {
        case .pro:
            vib=CBUUID(string:"cc483f51-9258-427d-a939-630c31f72b05")
            response="506d9f7d-4278-4e95-a549-326ba77657e0"
        case .left:
            vib=CBUUID(string:"289326cb-a471-485d-a8f4-240c14f18241")
            response="63a3810f-aec7-474b-9010-3d52403cb996"
        case .right:
            vib=CBUUID(string:"fa19b0fb-cd1f-46a7-84a1-bbb09e00c149")
            response="640ca58e-0e88-410c-a7f3-426faf2b690b"
        }
        responses=[CBUUID(string:"c765a961-d9d8-4d36-a20a-5315b111836a"),CBUUID(string:response)]
        let mask:[UInt8]=[side == .pro ? 0x2f:0x27,0,0,0]
        boot=[
            Self.cmd(7,1),Self.cmd(9,7,[1,0,0,0,0,0,0,0]),Self.cmd(12,2,mask),
            Self.cmd(10,8,[1,255,255,255,255,255,255,255,255,53,0,70,0,0,0,0,0,0,0,0]),
            Self.cmd(12,4,mask)
        ]
        super.init()
    }
    func start(){
        guard central==nil else {return}
        status="正在启动蓝牙"
        central=CBCentralManager(delegate:self,queue:queue,options:[CBCentralManagerOptionShowPowerAlertKey:false])
    }
    func centralManagerDidUpdateState(_ manager:CBCentralManager) {
        guard manager===central else{return}
        issue=nil
        if manager.state == .poweredOn {
            if current==nil {scan()}
            return
        }
        reset()
        switch manager.state {
        case .unauthorized:issue = .access;status="请在隐私设置中允许蓝牙"
        case .poweredOff,.unsupported:issue = .off;status="蓝牙未开启或不可用"
        default:status="正在启动蓝牙"
        }
    }
    private func scan(){
        guard let central,central.state == .poweredOn else{return}
        // A second CoreBluetooth client can keep the pair online during a
        // restart. Check the side-specific motor service before any writes.
        if side != .pro,let p=central.retrieveConnectedPeripherals(withServices:[Self.service])
            .first(where:{!checked.contains($0.identifier)}) {
            checked.insert(p.identifier)
            connect(p,central)
            return
        }
        status=side == .pro ? "搜索中 · 请长按顶部 SYNC":"搜索中 · 长按内侧 SYNC"
        central.scanForPeripherals(withServices:nil)
    }
    func centralManager(_ manager:CBCentralManager,didDiscover p:CBPeripheral,advertisementData:[String:Any],rssi RSSI:NSNumber){
        guard manager===central,current==nil,let data=advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data,Self.matches(data,side:side) else{return}
        connect(p,manager)
    }
    private func connect(_ p:CBPeripheral,_ manager:CBCentralManager) {
        current=p;p.delegate=self;manager.stopScan();status="正在连接";manager.connect(p)
        let tag=generation
        queue.asyncAfter(deadline:.now()+9){ [weak self] in
            guard let self,self.generation==tag,!self.ready else{return}
            self.retry()
        }
    }
    private func reset(){
        generation+=1;step=0;ready=false;pending=nil;current?.delegate=nil
        command=nil;vibration=nil;current=nil;subscribed=false;stream=Joy2Input();seq=0
    }
    private func retry(){
        if let p=current { central?.cancelPeripheralConnection(p) }
        reset();scan()
    }
    func centralManager(_ manager:CBCentralManager,didDisconnectPeripheral p:CBPeripheral,error:Error?){
        if manager===central,p===current {reset();scan()}
    }
    func centralManager(_ manager:CBCentralManager,didFailToConnect p:CBPeripheral,error:Error?){
        if manager===central,p===current {reset();scan()}
    }
    func centralManager(_ manager:CBCentralManager,didConnect p:CBPeripheral){
        guard manager===central,p===current else{return}
        p.discoverServices([Self.service])
    }
    func peripheral(_ p:CBPeripheral,didDiscoverServices error:Error?) {
        guard p===current else{return}
        guard let service=p.services?.first(where:{$0.uuid==Self.service}) else{retry();return}
        p.discoverCharacteristics(nil,for:service)
    }
    func peripheral(_ p:CBPeripheral,didDiscoverCharacteristicsFor service:CBService,error:Error?){
        guard p===current else{return}
        guard service.characteristics?.contains(where:{$0.uuid==vib})==true else {retry();return}
        for item in service.characteristics ?? [] {
            if item.uuid==vib {vibration=item}
            if item.uuid==Self.ctrl {command=item}
            if responses.contains(item.uuid) {p.setNotifyValue(true,for:item)}
        }
        guard command != nil,vibration != nil else{retry();return}
        status="正在启用 HD 震动 2"
        let tag=generation
        queue.asyncAfter(deadline:.now()+0.08){[weak self] in self?.advance(tag,0)}
    }
    private func advance(_ tag:Int,_ expected:Int) {
        guard tag==generation,step==expected,let p=current,let command else{return}
        if step==boot.count {
            guard !subscribed else{return}
            subscribed=true
            if let input=command.service?.characteristics?.first(where:{$0.uuid==Self.input}) {
                p.setNotifyValue(true,for:input)
            } else if side != .pro {retry();return}
            if side == .pro {ready=true;connections+=1;status="已连接 · 临时会话"}
            else {status="等待手柄输入"}
            return
        }
        let type:CBCharacteristicWriteType=command.properties.contains(.writeWithoutResponse) ? .withoutResponse:.withResponse
        if type == .withoutResponse && !p.canSendWriteWithoutResponse {
            queue.asyncAfter(deadline:.now()+0.02){[weak self] in self?.advance(tag,expected)}
            return
        }
        p.writeValue(boot[step],for:command,type:type)
        step+=1
        queue.asyncAfter(deadline:.now()+0.32){[weak self] in self?.advance(tag,expected+1)}
    }
    func peripheral(_ p:CBPeripheral,didUpdateValueFor c:CBCharacteristic,error:Error?) {
        guard p===current else{return}
        if c.uuid==Self.input {
            guard subscribed,error==nil,let data=c.value,
                  stream.receive(data,side:side,now:ProcessInfo.processInfo.systemUptime) else{return}
            if !ready {ready=true;connections+=1;status="已连接"}
            return
        }
        guard !ready,!subscribed,step>0,responses.contains(c.uuid),let v=c.value,v.count>=4,
              v[0]==boot[step-1][0],v[3]==boot[step-1][3] else{return}
        advance(generation,step)
    }
    func peripheral(_ p:CBPeripheral,didWriteValueFor c:CBCharacteristic,error:Error?){
        if p===current && error != nil {errors+=1;retry()}
    }
    func peripheral(_ p:CBPeripheral,didUpdateNotificationStateFor c:CBCharacteristic,error:Error?) {
        if p===current,side != .pro,c.uuid==Self.input,error != nil || !c.isNotifying {retry()}
    }
    func read(_ now:Double)->PadInput {
        guard connected else{return PadInput()}
        if now-stream.lastReport>3 {if side != .pro {retry()};return PadInput()}
        return stream.take(now)
    }
    static func packet(_ sequence:UInt8,_ grip:Grip,side:SwitchSide,single:Bool)->Data {
        let full=Packet.pro(sequence:sequence,grip:grip)
        guard side != .pro else{return full}
        // Both Joy-Con endpoints use the first motor slot, including R.
        let from=(single ? grip.left>=grip.right:side == .left) ? 1:17
        var bytes=Data(count:42)
        bytes[1..<7]=full[from..<(from+6)]
        return bytes
    }
    func write(_ grip:Grip,single:Bool=false){
        guard connected else{return}
        pending=Self.packet(seq,grip,side:side,single:single)
        push()
    }
    private func push(){
        guard let p=current,let vibration,let data=pending else{return}
        let type:CBCharacteristicWriteType=vibration.properties.contains(.writeWithoutResponse) ? .withoutResponse:.withResponse
        if type == .withoutResponse && !p.canSendWriteWithoutResponse {return}
        p.writeValue(data,for:vibration,type:type)
        seq &+= 1;pending=nil;writes+=1
    }
    func peripheralIsReady(toSendWriteWithoutResponse peripheral:CBPeripheral){if peripheral===current{push()}}
    func close(){
        write(Grip([]))
        central?.stopScan()
        if let p=current {central?.cancelPeripheralConnection(p)}
        central?.delegate=nil;central=nil;checked.removeAll();issue=nil;reset();status="等待搜索"
    }
}

final class JoyCon2Radio {
    let left:SwitchRadio,right:SwitchRadio
    init(queue:DispatchQueue){
        left=SwitchRadio(queue:queue,side:.left)
        right=SwitchRadio(queue:queue,side:.right)
    }
    var connected:Bool {left.connected || right.connected}
    var status:String {
        if left.connected {return right.connected ? "Joy-Con 2 L + R":"Joy-Con 2 L"}
        if right.connected {return "Joy-Con 2 R"}
        return right.status.hasPrefix("正在") ? right.status:left.status
    }
    func start(){left.start();right.start()}
    func close(){left.close();right.close()}
    func read(now:Double)->PadInput {SwitchReader.merge([left.read(now),right.read(now)])}
    func write(_ grip:Grip){
        left.write(grip,single:!right.connected)
        right.write(grip,single:!left.connected)
    }
}
