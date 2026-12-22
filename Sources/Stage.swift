import Foundation

struct StageOptions: Codable, Equatable {
    var width=0.78, glide=0.72, brightness=0.80
    var triggers=false, force=0.45
    var speaker=false, volume=0.30
    var audible:Bool {speaker && volume>0}
}

struct TriggerState:Equatable {
    var bass=0, strike=0, right=0
    static func effect(_ force:Int, vibration:Bool) -> [UInt8] {
        var bytes=[UInt8](repeating:0,count:11)
        guard force>0 else {bytes[0]=5;return bytes}
        bytes[0]=vibration ? 0x26:0x21
        // Leave the first two zones free so a resting finger feels no pressure.
        let zones:UInt16=0x3fc
        bytes[1]=UInt8(truncatingIfNeeded:zones);bytes[2]=UInt8(zones>>8)
        var values:UInt32=0
        for z in 2..<10 {values |= UInt32(min(force,7)-1) << (3*z)}
        for i in 0..<4 {bytes[3+i]=UInt8(truncatingIfNeeded:values>>(8*i))}
        if vibration {bytes[9]=UInt8(20+force*2)}
        return bytes
    }
}

struct TriggerTrack {
    private var end = -1.0
    private var lastHit = -1.0
    private var strength=0
    private var left=0
    private var lastUpdate = -1.0
    private var body=0.0
    mutating func value(_ g:Grip,amount:Double,now:Double) -> TriggerState {
        guard amount>0, g.input>0.0003 else {self=Self();return .init()}
        // Up to seven of eight hardware steps. Both triggers keep a wall
        // between beats, with a short moving detent on R2 during attacks.
        let force=min(1,amount)
        let resting=max(1,Int((force*4.2).rounded()))
        body=max(Double(g.bass),body*0.86)
        let target=min(7,resting+Int((body*force*4.6).rounded()))
        if now-lastUpdate>0.085 || target>left {
            left=target;lastUpdate=now
        }
        if g.attack>0.17 && now-lastHit>0.14 {
            lastHit=now;end=now+0.082
            strength=min(7,resting+max(1,Int((Double(g.attack)*force*5).rounded())))
        }
        return TriggerState(bass:left,strike:now<end ? strength:0,right:resting)
    }
}

struct LightShow {
    enum Phase:String {case silent="静音", warm="铺陈", groove="律动", build="蓄力", gap="留白", drop="重拍回归"}
    private(set) var phase=Phase.silent
    private var last = -1.0, lastHit = -10.0, lastDrop = -10.0, lastSound = -10.0
    private var lastBass = -10.0, start = -1.0, hitCount=0
    private var old=0.0, rolling=0.0, fast=0.0, pulse=0.0, build=0.0
    private var recentAir=0.0, averageAir=0.0
    private var hadBass=false, returnWindow = -1.0
    static func test(_ t:Double) -> [UInt8] {
        [[255,0,0],[0,255,0],[0,0,255]][min(2,max(0,Int(t/0.72)))]
    }
    mutating func rgb(_ g:Grip, enabled:Bool, now:Double, brightness:Double=1, wet:Double=0) -> [UInt8] {
        let dt=last<0 ? 0.021:min(0.5,max(0,now-last));last=now
        let bass=Double(g.bass),air=Double(g.air)
        let accent=Double(max(g.attack,max(g.level,g.impact)))
        let sound=g.input>0.0003 || accent>0.01
        if sound {lastSound=now;if start<0 {start=now}}
        let level=min(1,0.65*bass+0.32*air+0.27*Double(g.input))
        fast+=(level-fast)*(1-exp(-dt/0.21))
        rolling+=(level-rolling)*(1-exp(-dt/2.4))
        let isHit=accent>0.055 && old<0.055 && now-lastHit>0.21
        let pause=now-lastBass
        pulse*=exp(-dt/0.115)
        if isHit {
            lastHit=now;hitCount+=1;pulse=min(1,0.44+accent*1.6)
        }
        old=accent
        if hadBass && pause>0.75 && pause<5 {returnWindow=now+0.18}
        // The kick transient and the rise of the bass envelope need not coincide.
        if now<returnWindow && bass>0.30 && (accent>0.14 || now-lastHit<0.13) && now-lastDrop>3.2 {
            lastDrop=now;returnWindow = -1
        }
        if bass>0.24 {lastBass=now;hadBass=true}
        // Rising treble relative to its own background catches quieter builds.
        // A steady cymbal bed should settle back to the groove.
        if now==start {recentAir=air;averageAir=air}
        recentAir+=(air-recentAir)*(1-exp(-dt/0.11))
        averageAir+=(air-averageAir)*(1-exp(-dt/1.1))
        if recentAir>0.065 && recentAir>averageAir*1.27 && (fast>rolling*1.2 || bass<0.2) && now-start>0.8 {
            build=min(1,build+dt*0.9)
        } else {build=max(0,build-dt*0.62)}
        if now-lastSound>0.38 {
            phase = .silent;start = -1;build=0
            if now-lastSound>5 {hadBass=false;hitCount=0}
        } else if now-lastDrop<0.74 { phase = .drop;build=0 }
        else if build>0.53 { phase = .build }
        else if hadBass && now-lastBass>0.68 && bass<0.12 { phase = .gap }
        else if now-lastHit<1.25 || fast>0.28 {phase = .groove}
        else {phase = .warm}
        let base:[Double]
        let breath=0.5+0.5*sin(now*1.8)
        switch phase {
        case .silent: base=[0,0,0]
        case .warm: base=[35+40*breath,4,95+55*breath]
        case .gap: base=[5,1,10+14*air]
        case .groove: base=[[80,0,175],[255,0,48],[0,204,170],[208,8,255]][(hitCount/4)%4]
        case .build: base=[255,40+120*build,80*(1-build)]
        case .drop: base=now-lastDrop<0.105 ? [255,245,232]:[255,23,3]
        }
        let gain:Double
        switch phase {
        case .drop: gain=1
        case .warm,.gap: gain=0.76
        case .build: gain=min(1,build+0.22*pulse)
        default: gain=min(1,0.12+0.35*fast+0.76*pulse)
        }
        let accentColor=[[255.0,28,7],[0,255,150],[255,8,114],[255,148,0]][hitCount%4]
        let mix=phase == .groove ? pulse*0.88:0
        return (0..<3).map {i in
            let amount=min(1,max(0,wet))
            let color=base[i]*(1-mix)+accentColor[i]*mix
            let tint=[255.0,28.0,165.0][i]
            let club=(color*(1-amount)+tint*amount)*gain
            return enabled ? UInt8(max(0,min(255,club*brightness))) : 0
        }
    }
}

final class RoomEncoder {
    private let codec:OpaquePointer
    init?(){guard let encoder=utCodecCreate() else{return nil};codec=encoder}
    deinit {utCodecDestroy(codec)}
    func packet(_ samples:[UTFrame], volume:Double, sequence:UInt8, clock:UInt8) -> [UInt8]? {
        guard samples.count==64 else{return nil}
        var data=[UInt8](repeating:0,count:78)
        data.replaceSubrange(0..<12,with:[0x31,sequence<<4,0x91,6,0x7e,48,48,48,48,clock,0xd3,31])
        let status=data.withUnsafeMutableBufferPointer { bytes in
            utEncode(codec,samples,Float(volume),bytes.baseAddress!+12)
        }
        guard status==1 else{return nil}
        utChecksum(&data,78)
        return data
    }
}

final class SpeakerTest {
    private let bus=utCreate(48000)!
    private var sample=0
    var ended:Bool { sample>=115200 }
    deinit {utDestroy(bus)}
    func next(count:Int)->[UTFrame] {
        utSpace(bus,0,0,1)
        var l=[Float](repeating:0,count:count*16)
        let tau=2*Double.pi
        for i in l.indices {
            let t=Double(sample)/48000
            sample+=1
            // Three gently enveloped notes, followed by room and decoder drain.
            let position=t-0.15
            guard position>=0 && position<1.95 else{continue}
            let note=min(2,Int(position/0.65))
            let u=position-Double(note)*0.65
            let env=min(1,u/0.035)*max(0,min(1,(0.55-u)/0.12))*exp(-2.1*u)
            let a=tau*[440.0,554.365,659.255][note]*u
            l[i]=Float(0.21*env*(sin(a)+0.10*sin(2*a)))
        }
        utAnalyze(bus,l,l,1,Int32(l.count))
        var frames=[UTFrame](repeating:UTFrame(),count:count)
        _=utRead(bus,&frames,Int32(count),0)
        for i in frames.indices {
            let source=frames[i]
            frames[i]=UTFrame()
            frames[i].input=source.input
            frames[i].music.room=source.music.room
        }
        return frames
    }
}
