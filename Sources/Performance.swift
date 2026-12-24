import Foundation
import IOKit.hid

enum Percussion:String,Codable,CaseIterable {
    case hat="Drill · 短闭镲", roll="Drill · 三连镲", rim="干边击", clap="叠拍手", bell="暗色金属铃", wood="木鱼"
}
enum JoyTone:String,CaseIterable,Codable {
    case kick="底鼓",snare="军鼓",rim="边击",accent="边击＋镲",clap="拍手"
    case hat="闭镲",roll="三连镲",bell="金属铃",wood="木鱼"
}
struct PlayOptions:Codable,Equatable {
    var aftershock=false, dj=false, keys=false, motion=false
    var tone=Percussion.hat
    var sensitivity=0.55, volume=0.32
    // Older profiles predate hand assignments. Retain their original sounds.
    var joyLeft:JoyTone?,joyRight:JoyTone?
    // Existing profiles have no preference for the drum switch.
    var joyDrums:Bool?
    var drumsEnabled:Bool {
        get {joyDrums ?? true}
        set {joyDrums=newValue}
    }
    var leftTone:JoyTone {
        get {joyLeft ?? .kick}
        set {joyLeft=newValue}
    }
    var rightTone:JoyTone {
        get {joyRight ?? .accent}
        set {joyRight=newValue}
    }
    var enabled:Bool {aftershock || interactive}
    var playing:Bool {volume>0 && enabled}
    var interactive:Bool {dj || keys || motion}
}

// Face, hat, shoulder and system buttons occupy separate lanes. Keep
// the two triggers analog so a digital press cannot double a played note.
enum PadKey:Int,CaseIterable {
    case square, cross, circle, triangle, up, right, down, left
    case l1, r1, create=12, options, l3, r3, ps, touch, mute
    var mask:UInt32 {1 << rawValue}
}
// Keep edges between HID reads in order, even if two taps fall in the same audio tick.
enum GestureMark:Equatable {
    case stick(left:Bool,direction:Int),swipe(right:Bool),wrist(left:Bool),tilt(verb:Bool)
    var title:String {
        switch self {
        case let .stick(left,d):return (left ? "L ":"R ")+["↑","→","↓","←"][d]
        case let .swipe(right):return right ? "触摸板 →":"触摸板 ←"
        case let .wrist(left):return left ? "左手甩腕":"右手甩腕"
        case let .tilt(verb):return verb ? "倾斜混响":"倾斜回声"
        }
    }
}
struct KeyStroke:Equatable {
    let index:Int
    let time:Double
    var gesture:GestureMark?=nil
    func title(_ pad:Pad)->String {
        if let gesture {return gesture.title}
        let sony=["□","×","○","△","↑","→","↓","←","L1","R1","L2","R2","创建","选项","L3","R3","PS","触板","静音"]
        let nintendo=["Y","B","A","X","↑","→","↓","←","L","R","ZL","ZR","−","+","LS","RS","⌂","截屏","静音","SL","SR"]
        return (pad == .sony ? sony:nintendo)[index]
    }
    var lane:Int {index == 19 ? 8:index == 20 ? 9:index}
}
struct EdgeBuffer {
    private var last:UInt32=0
    private(set) var pending=[KeyStroke]()
    mutating func read(_ held:UInt32,_ left:Double,_ right:Double,_ time:Double){
        var mask=held
        if left>(last & 1024 == 0 ? 0.09:0.055) {mask |= 1024}
        if right>(last & 2048 == 0 ? 0.09:0.055) {mask |= 2048}
        var edges=mask & ~last
        last=mask
        while edges != 0 {
            pending.append(KeyStroke(index:edges.trailingZeroBitCount,time:time))
            edges &= edges-1
        }
        if pending.count>6 {pending.removeFirst(pending.count-6)}
    }
    mutating func drain()->[KeyStroke] {
        defer {if !pending.isEmpty {pending=[]}}
        return pending
    }
}
struct PlayHistory {
    private(set) var strokes=[KeyStroke]()
    private(set) var hint=""
    private var until=0.0
    private var left:Int?,right:Int?,swipe:Bool?,tilt:Bool?
    private var swiped = -10.0
    // Schmitt thresholds keep a held stick and small diagonal jitter out of history.
    private static func direction(_ x:Float,_ y:Float,_ old:Int?)->Int? {
        let a=max(abs(x),abs(y))
        guard a >= (old==nil ? 0.25:0.14) else{return nil}
        if let old,[y,x,-y,-x][old] >= a*0.78 {return old}
        return abs(x)>abs(y) ? (x>0 ? 1:3):(y>0 ? 0:2)
    }
    mutating func update(_ raw:PadInput,_ input:PadInput,_ options:PlayOptions,remix:Bool,now:Double,nintendo:Bool=false){
        func record(_ mark:GestureMark) {
            strokes.append(KeyStroke(index:-1,time:now,gesture:mark))
        }
        if !raw.events.isEmpty {strokes+=raw.events}
        defer {if strokes.count>6 {strokes.removeFirst(strokes.count-6)}}
        guard raw.live else {
            hint="";left=nil;right=nil;swipe=nil;tilt=nil;return
        }
        // History reflects physical input even in practice or when DJ audio is unavailable.
        var gestureHint=""
        let l=Self.direction(input.lx,input.ly,left),r=Self.direction(input.rx,input.ry,right)
        if let d=l,d != left {record(.stick(left:true,direction:d))}
        if let d=r,d != right {record(.stick(left:false,direction:d))}
        left=l;right=r
        if options.dj && remix,let d=l {gestureHint=["上滑音","快推","下滑音","回拉"][d]}
        if options.dj && remix,let d=r {gestureHint=["高通","长回声","低通","短回声"][d]}
        if now-swiped>0.10 {swipe=nil}
        if abs(input.scratch)>0.02 {
            let positive=input.scratch>0
            if swipe != positive {record(.swipe(right:positive))}
            swipe=positive;swiped=now
        }
        let depth=max(input.room,input.delay)
        if depth>0.04 {
            let verb=input.room>=input.delay
            if tilt != verb {record(.tilt(verb:verb))}
            tilt=verb
        } else if depth<0.015 {tilt=nil}
        if options.motion && options.drumsEnabled && nintendo && remix {
            for hit in input.joyHits where now-hit.time<=0.09 {
                record(.wrist(left:hit.side == .left))
            }
        }
        guard options.playing,options.interactive,!nintendo || (remix && options.dj) else {
            hint="";return
        }
        let key=raw.events.last ?? strokes.last(where:{$0.gesture==nil && raw.observed & (1 << $0.lane) != 0})
        let changed = !raw.events.isEmpty
        let presenting = changed || (key.map{raw.observed & (1 << $0.lane) != 0} ?? false)
        var text=gestureHint
        if let i=key?.lane,presenting {
            if i==10 || i==11 {
                if nintendo && (raw.observed & 3072) == 3072 {text="双侧蓄力"}
                else if options.keys {text=remix ? (i==10 ? "降调":"升调"):(i==10 ? "贝斯":"合成音")}
            } else if options.dj {
                if remix {
                    if i==14 || i==15 {
                        text=i==14 ? "倾斜混响":"倾斜回声"
                    } else {text=i==9 ? "四分之一拍循环":PadInput.effects[i]}
                } else {
                    text=["打碟","底鼓","拍手","三连镲","高音 A","低音 E","低音 A","低音 C","闭镲","军鼓","","","倒带","上升音","边击","金属铃","吊镲","刹车","闷击"][i]
                }
            }
        }
        if remix && options.dj {
            if input.taps & PadKey.l3.mask != 0 {text="慢放"}
            if input.taps & PadKey.r3.mask != 0 {text="短回声"}
            if abs(input.scratch)>0.02 || input.room>0 || input.delay>0 {text=input.action}
        }
        if changed || !text.isEmpty {hint=text;until=now+1.15}
        if now>until {hint=""}
    }
}

struct PadInput {
    var joyHits=[JoyHit]()
    var joyL:JoyPose?,joyR:JoyPose?
    mutating func pose(_ p:JoyPose,_ side:SwitchSide) {
        if side == .left {joyL=p}
        if side == .right {joyR=p}
    }
    var events=[KeyStroke]()
    var taps:UInt32=0, held:UInt32=0
    var stickL=0.0, stickR=0.0
    var left=0.0,right=0.0, speed=0.0
    var live=false
    var lx:Float=0,ly:Float=0,rx:Float=0,ry:Float=0
    var scratch:Float=0,room:Float=0,delay:Float=0
    var observed:UInt32 {held | taps | (left>0.09 ? 1024:0) | (right>0.09 ? 2048:0)}
    static let names=["□","×","○","△","↑","→","↓","←","L1","R1","L2","R2","创建","选项","L3","R3","PS","触摸板","麦克风"]
    static let effects=["打碟","下坠","长回声","三连切片","升八度","升五度","降八度","降四度","半拍循环","四分之一拍","下滑","上滑","快倒","爬升","慢放","短回声","高通","刹车","低通"]
    var action:String {
        if abs(scratch)>0.02 {return scratch<0 ? "搓碟 ◀":"搓碟 ▶"}
        if room>0 || delay>0 {return (room>=delay ? "混响 ":"回声 ")+String(Int(max(room,delay)*100))+"%"}
        let mask=taps != 0 ? taps:observed
        if mask != 0 {
            let i=mask.trailingZeroBitCount
            return Self.names[i]+" · "+Self.effects[i]
        }
        if max(abs(lx),abs(ly))>max(abs(rx),abs(ry)){
            if abs(lx)>abs(ly){return lx>0 ? "快推":"回拉"}
            return String(format:"滑音 %+.1f",ly*12)
        }
        if abs(rx)>abs(ry){return rx>0 ? "长回声":"短回声"}
        return ry==0 ? "":ry>0 ? "高通":"低通"
    }
    func control(_ mix:OpaquePointer,_ opt:PlayOptions,_ bpm:Int?) {
        utDeck(mix,scratch,room,delay)
        utRemixControl(mix,taps,held & ~(PadKey.l3.mask | PadKey.r3.mask),lx,ly,rx,ry,opt.keys && left>0.09 ? Float(left):0,opt.keys && right>0.09 ? Float(right):0,
                       Float(opt.volume),Float(bpm ?? 140))
    }
}

// Click on release. Holding either stick arms tilt without playing the
// short press sound or pitching the track while the user finds an angle.
struct DeckPress {
    private var began=[Double?](repeating:nil,count:2)
    mutating func resolve(_ raw:PadInput,now:Double)->PadInput {
        guard raw.live else {self=DeckPress();return raw}
        var result=raw
        for (n,key) in [PadKey.l3,PadKey.r3].enumerated(){
            let bit=key.mask
            if raw.taps & bit != 0 {began[n]=now}
            result.taps &= ~bit
            result.held &= ~bit
            if raw.held & bit == 0 {
                if let at=began[n],now-at<0.18 {result.taps |= bit}
                began[n]=nil
            }
        }
        return result
    }
}

// Bluetooth 0x31 has a two-byte prefix before the common DualSense report.
// Retain peaks and button edges across the faster input ticks, never raw reports.
struct PadReader {
    private var state=PadInput()
    private var edges=EdgeBuffer()
    private var buttons:UInt32=0
    private var finger:Int?,lastX=0
    private var tilt=Float(0),origin=Float(0),armedAt:Double?
    private var gravity=false
    // A relative reference keeps a sloping desk or a reclined grip neutral.
    private mutating func gestures(_ p:UnsafeBufferPointer<UInt8>,_ now:Double,_ fresh:Bool,_ x:Double,_ y:Double,_ z:Double) {
        if !fresh {finger=nil;armedAt=nil;gravity=false}
        let dt=Float(max(0.003,min(0.08,now-last)))
        if p.count>=42, p[34]&128==0, state.held & PadKey.touch.mask == 0 {
            let id=Int(p[34]&127),position=Int(p[35])+Int(p[36]&15)*256
            if id==finger && position<1920 {
                let dx=position-lastX
                let speed=abs(dx)<4 ? 0 : max(-1,min(1,Float(dx)/(dt*3450)))
                if abs(speed)>abs(state.scratch) || speed*state.scratch<0 {state.scratch=speed}
            }
            finger=id;lastX=position
        } else {finger=nil}
        let norm=sqrt(x*x+y*y+z*z)
        if (6100...10300).contains(norm) {
            let angle=Float(asin(max(-1,min(1,x/norm))))
            tilt=gravity ? tilt+min(1,dt*14)*(angle-tilt):angle
            gravity=true
        }
        state.room=0;state.delay=0
        let a=state.held & PadKey.l3.mask != 0,b=state.held & PadKey.r3.mask != 0
        guard gravity,a || b else {armedAt=nil;return}
        guard let start=armedAt else {origin=tilt;armedAt=now;return}
        guard now-start>=0.18 else{return}
        let depth=min(1,max(0,(abs(tilt-origin)-0.095)/0.56))
        state.room=a ? depth:0;state.delay=b ? depth:0
    }
    private var peakL=0.0,peakR=0.0
    private var last = -10.0, previousSpeed=0.0
    private(set) var count=0
    mutating func receive(_ p:UnsafeBufferPointer<UInt8>,now:Double) {
        guard p.count>=29,p[0]==0x31 else{return}
        let fresh=now-last<0.12
        if !fresh {edges=EdgeBuffer();state=PadInput();previousSpeed=0;peakL=0;peakR=0}
        let hat=Int(p[9]&15)
        let directions:[UInt32]=[1,3,2,6,4,12,8,9]
        let dpad=hat<8 ? directions[hat]:0
        let face=UInt32(p[9] >> 4)
        let shoulders=UInt32(p[10]&0xf3)<<8
        let system=UInt32(p[11]&7)<<16
        let next=face | (dpad<<4) | shoulders | system
        state.held=next
        func stick(_ i:Int)->Double {
            let x=Int(p[i])-128,y=128-Int(p[i+1])
            return Double(abs(x)>abs(y) ? x:y)/128
        }
        func normalized(_ index:Int)->Float {
            let v=(Float(p[index])-127.5)/127.5
            return max(0,abs(v)-0.12)/0.88 * (v<0 ? -1:1)
        }
        state.lx=normalized(2);state.ly = -normalized(3)
        state.rx=normalized(4);state.ry = -normalized(5)
        state.stickL=stick(2);state.stickR=stick(4)
        if fresh {state.taps |= next & ~buttons}
        buttons=next
        state.left=Double(p[6])/255
        state.right=Double(p[7])/255
        edges.read(next,state.left,state.right,now)
        peakL=max(peakL,state.left);peakR=max(peakR,state.right)
        func axis(_ i:Int)->Double {Double(Int16(bitPattern:UInt16(p[i]) | UInt16(p[i+1])<<8))}
        gestures(p,now,fresh,axis(23),axis(25),axis(27))
        let x=axis(17),y=axis(19),z=axis(21)
        let speed=sqrt(x*x+y*y+z*z)
        // Require sustained rotation. Grip rumble can cause large accelerometer
        // spikes without moving the wrist through a corresponding angle.
        state.speed=max(state.speed,min(previousSpeed,speed))
        previousSpeed=speed
        last=now;state.live=true;count+=1
    }
    mutating func consume(now:Double)->PadInput {
        defer {state.scratch=0;state.taps=0;state.speed=0;peakL=0;peakR=0}
        guard now-last<0.12 else{return PadInput()}
        var value=state
        value.events=edges.drain()
        value.left=max(value.left,peakL);value.right=max(value.right,peakR)
        return value
    }
}

final class PadMonitor {
    private let buffer=UnsafeMutablePointer<UInt8>.allocate(capacity:1024)
    private let lock=NSLock()
    private var reader=PadReader()
    private var listening=true, disconnected=false
    var removed:Bool {lock.lock();defer{lock.unlock()};return disconnected}
    private let queue=DispatchQueue(label:"undertone.performance.input",qos:.userInteractive)
    deinit {buffer.deallocate()}
    func attach(_ device:IOHIDDevice){
        IOHIDDeviceRegisterRemovalCallback(device,{ctx,_,_ in
            guard let ctx else{return}
            let obj=Unmanaged<PadMonitor>.fromOpaque(ctx).takeUnretainedValue()
            obj.lock.lock();obj.disconnected=true;obj.lock.unlock()
        },Unmanaged.passUnretained(self).toOpaque())
        IOHIDDeviceRegisterInputReportCallback(device,buffer,1024,{ctx,result,_,_,_,bytes,n in
            guard result==kIOReturnSuccess,let ctx else{return}
            let obj=Unmanaged<PadMonitor>.fromOpaque(ctx).takeUnretainedValue()
            obj.lock.lock()
            guard obj.listening else {obj.lock.unlock();return}
            obj.reader.receive(UnsafeBufferPointer(start:bytes,count:n),now:ProcessInfo.processInfo.systemUptime)
            obj.lock.unlock()
        },Unmanaged.passUnretained(self).toOpaque())
        IOHIDDeviceSetDispatchQueue(device,queue)
        // Keep the context, its receive buffer, and the device alive until drained.
        IOHIDDeviceSetCancelHandler(device){[self,device] in withExtendedLifetime((self,device)){} }
        IOHIDDeviceActivate(device)
    }
    func consume(now:Double,enabled:Bool=true)->PadInput {
        lock.lock();defer{lock.unlock()}
        if listening != enabled {reader=PadReader();listening=enabled}
        return reader.consume(now:now)
    }
    var count:Int {lock.lock();defer{lock.unlock()};return reader.count}
}

enum Voice:Int,CaseIterable {
    case echo, kick, clap, scratch, hat, rim, bell, wood
    case low, minor, fifth, octave, snare, rewind, rise, glide, brake, crash, muted, subKick
    static let rate=15000.0
    static let bank=allCases.map{$0.render()}
    private func render()->[Double] {
        let tau=2*Double.pi
        let duration=[0.29,0.18,0.19,0.31,0.072,0.10,0.25,0.12,
                      0.34,0.34,0.34,0.34,0.18,0.38,0.45,0.30,0.34,0.40,0.09,0.24][rawValue]
        var seed:UInt32=280734,lp=0.0,lo=0.0
        func tone(_ hz:Double,_ t:Double)->Double {sin(tau*hz*t)}
        var out=[Double]()
        for i in 0..<Int(duration*Self.rate) {
            let t=Double(i)/Self.rate
            seed=seed &* 1664525 &+ 1013904223
            let noise=Double(seed)/2147483648-1
            lp+=0.73*(noise-lp);lo+=0.34*(noise-lo)
            let air=lp-lo
            let v:Double
            switch self {
            case .echo:
                // A soft falling resonance with upper partials for a small speaker.
                let a=tau*(143*t+6.4*(1-exp(-18*t)))
                v=(0.22*sin(a)+0.58*sin(2*a)+0.22*sin(3*a)+0.15*lo)*exp(-13*t)*(1-exp(-150*t))
            case .subKick:
                // A fast pitch drop into a 54 Hz body, with a second harmonic
                // that stays audible through smaller laptop speakers.
                let a=tau*(54*t+2.8*(1-exp(-78*t)))
                v=(0.77*sin(a)+0.24*sin(2*a))*exp(-15*t)+air*0.5*exp(-190*t)
            case .kick:
                let a=tau*(130*t+3.5*(1-exp(-85*t)))
                v=(0.25*sin(a)+0.55*sin(2*a)+0.26*sin(3*a))*exp(-21*t)+0.46*air*exp(-235*t)
            case .clap:
                var env=0.0
                for u in [t,t-0.011,t-0.024] where u>=0 {env+=exp(-u*170)}
                v=(1.1*air+0.6*lo)*(env+0.85*exp(-t*22))
            case .scratch:
                let a=tau*(570*t-21*cos(tau*4*t))
                v=(0.26*sin(a)+0.16*sin(2*a)+0.74*air)*pow(sin(.pi*t/duration),1.4)
            case .hat:
                let metal=tone(2639,t)+0.66*tone(3521,t)+0.46*tone(4343,t)
                v=(1.5*air+0.13*metal)*exp(-t*66)
            case .rim:
                v=(0.54*tone(870,t)+0.29*tone(1763,t)+0.17*tone(2410,t))*exp(-t*56)+air*exp(-135*t)
            case .bell:
                v=(0.39*tone(548,t)+0.29*tone(822,t)+0.18*tone(1406,t)*exp(-24*t))*exp(-t*13)
            case .low,.minor,.fifth,.octave:
                let hz=[220.0,261.6256,329.6276,440.0][rawValue-Voice.low.rawValue]
                let a=tau*hz*t
                v=(0.32*sin(a)+0.36*sin(2*a)+0.15*sin(3*a)*exp(-18*t))*exp(-10*t)
            case .snare:
                v=(0.63*air+0.55*lo)*exp(-21*t)+0.48*tone(318,t)*exp(-38*t)
            case .rewind:
                let a=tau*(1480*t-1400*t*t)
                v=(0.3*sin(a)+0.3*lo+0.14*sin(a*2))*(0.68+0.32*tone(19,t))*exp(-2*t)
            case .rise:
                let a=tau*(310*t+1230*t*t)
                v=(0.2*sin(a)+0.16*sin(a*1.5)+0.52*air)*sin(.pi*t/duration)
            case .glide,.brake:
                let a=tau*(self == .glide ? 150*t+480*t*t : 580*t-730*t*t)
                v=(0.32*sin(a)+0.28*sin(2*a)+0.15*sin(3*a))*exp(-5*t)
            case .crash:
                v=(0.81*air+0.095*tone(2149,t)+0.052*tone(3233,t))*exp(-10*t)
            case .muted:
                v=(0.65*tone(391,t)+0.2*tone(779,t)+0.26*lo)*exp(-48*t)
            case .wood:
                v=(0.52*tone(640,t)+0.17*tone(1204,t)+0.46*lo)*exp(-t*35)
            }
            out.append(v*min(1,t*1100,(duration-t)*140))
        }
        return out
    }
}

struct BeatGuide {
    private var last = -10.0, recent=[Double]()
    private var high=false, recentAttack = -10.0, floor=0.0, locked=false
    private(set) var quarter=60.0/140
    var bpm:Int? {locked ? Int((60/quarter).rounded()):nil}
    mutating func observe(_ g:Grip,now:Double)->Bool {
        if now-last>2.4 {recent=[];quarter=60/140.0;locked=false}
        if g.attack>0.18 {recentAttack=now}
        let bass=Double(g.bass)
        let hit=bass>0.25 && (now-recentAttack<0.075 || bass>floor+0.27)
        floor+=0.28*(bass-floor)
        defer {high=hit}
        guard hit && !high && now-last>0.21 else{return false}
        var delta=now-last;last=now
        if delta<1.3 {
            while delta>0.52 {delta/=2}
            if delta<0.32 {delta*=2}
            if (0.32...0.52).contains(delta) {
                recent.append(delta)
                if recent.count>7 {recent.removeFirst()}
                let median=recent.sorted()[recent.count/2]
                if recent.filter({abs($0-median)<0.044}).count>=3 {quarter=median;locked=true}
            }
        }
        return true
    }
    func delay(now:Double)->Double {
        guard bpm != nil,now-last<1.2 else{return 0}
        let unit=quarter/4
        let wait=unit-(now-last).truncatingRemainder(dividingBy:unit)
        return wait<0.030 ? wait:0
    }
}
struct GestureGate {
    private var armed=true, last = -10.0
    mutating func fire(_ speed:Double,sensitivity:Double,now:Double)->Double {
        let threshold=3100-2300*sensitivity
        if speed<threshold*0.42 {armed=true}
        guard armed,speed>=threshold else{return 0}
        armed=false
        guard now-last>0.14 else{return 0}
        last=now
        return min(1,0.48+speed/9600)
    }
}

private struct TriggerVoice {
    var phase=0.0, depth=0.0, gain=0.0
    mutating func sample(_ pressure:Double,lead:Bool)->Double {
        let target=max(0,min(1,(pressure-0.09)/0.91))
        depth+=0.003*(target-depth)
        let amp=target>0 ? 0.14+0.86*sqrt(target):0
        gain+=(amp-gain)*(amp>gain ? 0.011:0.005)
        if gain<0.0001 && target==0 {phase=0;gain=0;return 0}
        let freq=lead ? 440.0:110*pow(2,depth)
        phase+=2*Double.pi*freq/Voice.rate
        if phase>2*Double.pi {phase-=2*Double.pi}
        if lead {return gain*(0.34*sin(phase)+depth*(0.19*sin(phase*2)+0.10*sin(phase*3)))}
        return gain*(0.14*sin(phase)+0.35*sin(phase*2)+0.18*sin(phase*3))
    }
}

final class PlayEngine {
    private struct Event {let sound:Voice,level:Double;var index:Int}
    private var voices=[Event]()
    private var left=TriggerVoice(),right=TriggerVoice(),gate=GestureGate()
    private var beat=BeatGuide()
    private var nextHat=0.0,nextSnare=0.0
    private var armL=true,armR=true
    private func buttons(_ input:PadInput,now:Double) {
        let wait=beat.delay(now:now)
        func play(_ voice:Voice,_ title:String,_ level:Double=0.8){
            add(voice,level,wait);label=title;lastLabel=now
        }
        for key in PadKey.allCases where input.taps & key.mask != 0 {
            switch key {
            case .square:play(.scratch,"打碟",0.72)
            case .cross:play(.kick,"底鼓",0.94)
            case .circle:play(.clap,"拍手",0.72)
            case .triangle:roll(0.93,wait);label="三连镲";lastLabel=now
            case .down:play(.low,"低音 A")
            case .left:play(.minor,"低音 C")
            case .right:play(.fifth,"低音 E")
            case .up:play(.octave,"高音 A")
            case .l1:play(.hat,"闭镲");nextHat=now+beat.quarter/4
            case .r1:play(.snare,"军鼓");nextSnare=now+beat.quarter/2
            case .l3:play(.rim,"边击")
            case .r3:play(.bell,"金属铃",0.65)
            case .create:play(.rewind,"倒带")
            case .options:play(.rise,"上升音")
            case .ps:play(.crash,"吊镲")
            case .touch:play(.brake,"刹车")
            case .mute:play(.muted,"闷击")
            }
        }
        if input.held & PadKey.l1.mask != 0 && now>=nextHat {
            play(.hat,"连镲",0.66);nextHat=max(now+0.04,nextHat+beat.quarter/4)
        }
        if input.held & PadKey.r1.mask != 0 && now>=nextSnare {
            play(.snare,"连鼓",0.66);nextSnare=max(now+0.08,nextSnare+beat.quarter/2)
        }
        if abs(input.stickL)<0.3 {armL=true}
        if abs(input.stickR)<0.3 {armR=true}
        if armL && abs(input.stickL)>0.75 {
            armL=false
            if input.stickL>0 {play(.glide,"上滑音")} else {play(.brake,"下滑音")}
        }
        if armR && abs(input.stickR)>0.75 {
            armR=false
            if input.stickR>0 {play(.scratch,"打碟")} else {play(.rewind,"倒带")}
        }
    }
    private var lastEcho = -10.0,lastLabel = -10.0
    private(set) var label=""
    var bpm:Int? {beat.bpm}
    init(){_ = Voice.bank}
    private func add(_ sound:Voice,_ level:Double,_ delay:Double=0) {
        if voices.count>=16 {voices.removeFirst()}
        voices.append(Event(sound:sound,level:level,index:-Int(delay*Voice.rate)))
    }
    private func roll(_ power:Double,_ delay:Double=0) {
        for (i,gain) in [1.0,0.54,0.77].enumerated(){
            add(.hat,power*gain,delay+Double(i)*beat.quarter/6)
        }
    }
    func strike(_ tone:Percussion,power:Double,now:Double) {
        switch tone {
        case .hat:add(.hat,power)
        case .roll:roll(power)
        case .rim:add(.rim,power*0.76)
        case .clap:add(.clap,power*0.85)
        case .bell:add(.bell,power*0.62)
        case .wood:add(.wood,power*0.8)
        }
        label=tone.rawValue;lastLabel=now
    }
    func silenceDrums(){voices.removeAll(keepingCapacity:true)}
    func drum(_ sound:Voice,_ power:Double) {add(sound,power)}
    func render(_ opt:PlayOptions,_ input:PadInput,_ g:Grip,now:Double,count:Int=320)->[Float] {
        var mix=[Double](repeating:0,count:count)
        if now-lastLabel>0.4 {label=""}
        let hit=beat.observe(g,now:now)
        if opt.aftershock && hit && g.bass>0.25 && now-lastEcho>0.35 {
            add(.echo,0.42+0.46*Double(g.bass),0.025)
            lastEcho=now;label="低音余震";lastLabel=now
        }
        if opt.dj && input.live {buttons(input,now:now)}
        if opt.motion && input.live {
            let power=gate.fire(input.speed,sensitivity:opt.sensitivity,now:now)
            if power>0 {strike(opt.tone,power:power,now:now)}
        }
        for i in voices.indices {
            let sample=Voice.bank[voices[i].sound.rawValue]
            let pos=voices[i].index
            for j in mix.indices where j+pos>=0 && j+pos<sample.count {mix[j]+=sample[j+pos]*voices[i].level}
            voices[i].index+=mix.count
        }
        voices.removeAll{$0.index>=Voice.bank[$0.sound.rawValue].count}
        let keys=opt.keys && input.live
        if keys && max(input.left,input.right)>0.09 {
            label="L2 \(Int(input.left*100))%   R2 \(Int(input.right*100))%";lastLabel=now
        }
        return mix.map { x in
            let a=left.sample(keys ? input.left:0,lead:false)
            let b=right.sample(keys ? input.right:0,lead:true)
            return Float(0.52*tanh((x+a+b)*1.55)*opt.volume)
        }
    }
    static func mix(_ samples:[Float],into frames:inout [UTFrame],room:Double) {
        precondition(samples.count==frames.count*5)
        for i in frames.indices {
            let r=frames[i].music.room
            let j=i*5
            func combine(_ a:Float,_ k:Int)->Float {max(-0.74,min(0.74,a*Float(room)+samples[j+k]))}
            frames[i].music.room=(combine(r.0,0),combine(r.1,1),combine(r.2,2),combine(r.3,3),combine(r.4,4))
        }
    }
}
