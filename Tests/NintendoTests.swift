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
}
