// Offline integration: synthetic reports -> SonyRadio -> production mixer and
// packet encoder. The link below never opens hardware or an audio device.
import Foundation
final class DeckProbeLink:SonyLink {
    var removed=false,count=0
    var frames=[UInt8](repeating:0,count:78)
    var reader=PadReader()
    var lights=Set<[UInt8]>()
    var pressures=Set<Int>()
    var cues=0
    func read(_ now:Double,enabled:Bool)->PadInput {
        frames.withUnsafeBufferPointer{reader.receive($0,now:now)}
        count+=1
        return reader.consume(now:now)
    }
    func write(_ b:[UInt8])->Int32 {
        if b[0]==0x31 && b[2]==0x10 {
            if b[4]&4 != 0 {lights.insert(Array(b[47...49]))}
            if b[5] != 0 || b[6] != 0 {cues+=1}
            if b[24]==0x21 {pressures.insert(1+Int((b[27]>>6) | ((b[28]&1)<<2)))}
        }
        return 0
    }
    func close(){}
}
@main struct DeckProbe {
    static func main(){
        let radio=SonyRadio(),link=DeckProbeLink(),mix=utRemixCreate(48000)!
        defer{radio.close();utRemixDestroy(mix)}
        let start=ProcessInfo.processInfo.systemUptime
        radio.attach(link,now:start)
        var options=Options.initial(for:.sony)
        options.play.volume=0.77;options.intensity=0.54
        let signal=(0..<2048).map{Float(0.2*sin(Double($0/2)*0.12))}
        var dest=signal
        link.frames[0]=49;link.frames[9]=8;link.frames[34]=128
        for i in 2...5 {link.frames[i]=128}
        for (index,label) in ["dry","scratch","reverb","echo","filter","release"].enumerated(){
            let before=utRemixChanged(mix)
            for tick in 0..<100 {
                let t=start+Double(index*100+tick)*64/3000
                var frames=[UTFrame](repeating:UTFrame(),count:64)
                frames[0].input=0.4
                frames[0].music.bass=Float(1-Double(tick%20)/20)
                frames[0].music.attack=tick%20==0 ? 0.84:0
                link.frames[34]=index==1 ? 3:128
                let x=Int(840+250*sin(Double(tick)*0.23))
                link.frames[35]=UInt8(x%256);link.frames[36]=UInt8(x/256)
                link.frames[10]=index==2 ? 64:index==3 ? 128:0
                let tilted=tick>18 && (index==2 || index==3)
                link.frames[24]=tilted ? 18:0;link.frames[26]=tilted ? 26:32
                link.frames[5]=index==4 ? 243:128
                radio.write(frames,Grip(frames),options,now:t,remix:mix)
                utRemixProcess(mix,signal,&dest,1024)
            }
            let n=utRemixChanged(mix)-before
            print(label,"changed frames",n,"/ 102400","mix",utRemixWet(mix),"cutoff",utRemixCutoff(mix))
            if index==0 {precondition(n==0)}
            else if index<5 {precondition(n>55000)}
            else {precondition(dest==signal)}
        }
        print("L2 force steps",link.pressures.sorted(),"resistance reports",radio.resistanceWrites,"pulse reports",radio.attackWrites)
        print("distinct RGB",link.lights.count,"cue reports",link.cues,"swipe/room/echo ticks",radio.swipes,radio.roomTicks,radio.echoTicks)
        precondition(link.pressures.count>=3 && radio.attackWrites>0 && link.cues>0 && link.lights.count>8)
    }
}
