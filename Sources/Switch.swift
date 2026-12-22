import Foundation
import CoreBluetooth

// No bonding commands, flash reads/writes, virtual devices or game input mapping.
final class SwitchRadio: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    private let queue: DispatchQueue
    private var central:CBCentralManager?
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
    private static let vib=CBUUID(string:"cc483f51-9258-427d-a939-630c31f72b05")
    private static let ctrl=CBUUID(string:"649d4ac9-8eb7-4e6c-af44-1ea54fe5f005")
    private static let responses=[CBUUID(string:"c765a961-d9d8-4d36-a20a-5315b111836a"),CBUUID(string:"506d9f7d-4278-4e95-a549-326ba77657e0")]
    private static let input=CBUUID(string:"ab7de9be-89fe-49ad-828f-118f09df7fd2")
    static func matches(_ manufacturer:Data) -> Bool {
        manufacturer.count>=9 && Array(manufacturer.dropFirst(5).prefix(4)) == [0x7e,5,0x69,0x20]
    }
    private static func cmd(_ op:UInt8,_ sub:UInt8,_ payload:[UInt8]=[]) -> Data {
        Data([op,0x91,1,sub,0,UInt8(payload.count),0,0]+payload)
    }
    private static let boot:[Data] = [
        cmd(7,1),cmd(9,7,[1,0,0,0,0,0,0,0]),cmd(12,2,[47,0,0,0]),
        cmd(10,8,[1,255,255,255,255,255,255,255,255,53,0,70,0,0,0,0,0,0,0,0]),
        cmd(12,4,[47,0,0,0])
    ]
    init(queue:DispatchQueue){self.queue=queue;super.init()}
    func start(){
        guard central==nil else {return}
        status="正在启动蓝牙"
        central=CBCentralManager(delegate:self,queue:queue,options:[CBCentralManagerOptionShowPowerAlertKey:false])
    }
    func centralManagerDidUpdateState(_ manager:CBCentralManager) {
        guard manager===central else{return}
        if manager.state == .poweredOn {scan()}
        else { reset();status=manager.state == .unauthorized ? "请在隐私设置中允许蓝牙" : "蓝牙未开启或不可用" }
    }
    private func scan(){
        guard let central,central.state == .poweredOn else{return}
        status="搜索中 · 请长按顶部 SYNC"
        central.scanForPeripherals(withServices:nil)
    }
    func centralManager(_ manager:CBCentralManager,didDiscover p:CBPeripheral,advertisementData:[String:Any],rssi RSSI:NSNumber){
        guard manager===central,current==nil,let data=advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data,Self.matches(data) else{return}
        current=p;p.delegate=self;manager.stopScan();status="正在连接";manager.connect(p)
        let tag=generation
        queue.asyncAfter(deadline:.now()+9){ [weak self] in
            guard let self,self.generation==tag,!self.ready else{return}
            self.retry()
        }
    }
    private func reset(){
        generation+=1;step=0;ready=false;pending=nil;current?.delegate=nil
        command=nil;vibration=nil;current=nil
    }
    private func retry(){
        if let p=current { central?.cancelPeripheralConnection(p) }
        reset();scan()
    }
    func centralManager(_ manager:CBCentralManager,didDisconnectPeripheral p:CBPeripheral,error:Error?){
        if p===current {reset();scan()}
    }
    func centralManager(_ manager:CBCentralManager,didFailToConnect p:CBPeripheral,error:Error?){
        if p===current {reset();scan()}
    }
    func centralManager(_ manager:CBCentralManager,didConnect p:CBPeripheral){
        guard p===current else{return}
        p.discoverServices([Self.service])
    }
    func peripheral(_ p:CBPeripheral,didDiscoverServices error:Error?) {
        guard p===current else{return}
        guard let service=p.services?.first(where:{$0.uuid==Self.service}) else{retry();return}
        p.discoverCharacteristics(nil,for:service)
    }
    func peripheral(_ p:CBPeripheral,didDiscoverCharacteristicsFor service:CBService,error:Error?){
        guard p===current else{return}
        for item in service.characteristics ?? [] {
            if item.uuid==Self.vib {vibration=item}
            if item.uuid==Self.ctrl {command=item}
            if Self.responses.contains(item.uuid) {p.setNotifyValue(true,for:item)}
        }
        guard command != nil,vibration != nil else{retry();return}
        status="正在启用 HD 震动 2"
        let tag=generation
        queue.asyncAfter(deadline:.now()+0.08){[weak self] in self?.advance(tag,0)}
    }
    private func advance(_ tag:Int,_ expected:Int) {
        guard tag==generation,step==expected,let p=current,let command else{return}
        if step==Self.boot.count {
            if let input=command.service?.characteristics?.first(where:{$0.uuid==Self.input}) {p.setNotifyValue(true,for:input)}
            ready=true;status="已连接 · 临时会话";return
        }
        let type:CBCharacteristicWriteType=command.properties.contains(.writeWithoutResponse) ? .withoutResponse:.withResponse
        if type == .withoutResponse && !p.canSendWriteWithoutResponse {
            queue.asyncAfter(deadline:.now()+0.02){[weak self] in self?.advance(tag,expected)}
            return
        }
        p.writeValue(Self.boot[step],for:command,type:type)
        step+=1
        queue.asyncAfter(deadline:.now()+0.32){[weak self] in self?.advance(tag,expected+1)}
    }
    func peripheral(_ p:CBPeripheral,didUpdateValueFor c:CBCharacteristic,error:Error?) {
        guard p===current,!ready,step>0,Self.responses.contains(c.uuid),let v=c.value,v.count>=4,
              v[0]==Self.boot[step-1][0],v[3]==Self.boot[step-1][3] else{return}
        advance(generation,step)
    }
    func peripheral(_ p:CBPeripheral,didWriteValueFor c:CBCharacteristic,error:Error?){
        if p===current && error != nil {retry()}
    }
    func write(_ grip:Grip){
        guard connected else{return}
        pending=Packet.pro(sequence:seq,grip:grip)
        push()
    }
    private func push(){
        guard let p=current,let vibration,let data=pending else{return}
        let type:CBCharacteristicWriteType=vibration.properties.contains(.writeWithoutResponse) ? .withoutResponse:.withResponse
        if type == .withoutResponse && !p.canSendWriteWithoutResponse {return}
        p.writeValue(data,for:vibration,type:type)
        seq &+= 1;pending=nil
    }
    func peripheralIsReady(toSendWriteWithoutResponse peripheral:CBPeripheral){if peripheral===current{push()}}
    func close(){
        write(Grip([]))
        central?.stopScan()
        if let p=current {central?.cancelPeripheralConnection(p)}
        central?.delegate=nil;central=nil;reset();status="等待搜索"
    }
}
