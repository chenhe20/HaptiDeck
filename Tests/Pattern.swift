import Foundation

// A/B test the same synthetic audio without tapping the user's system audio.
@main struct Pattern {
    static func main() throws {
        let detail=CommandLine.arguments.contains("--syncopated")
        let hw=CommandLine.arguments.contains("--hardware")
        let radio=SonyRadio()
        let opt=Options(output:2)
        if hw { radio.connect();guard radio.connected else{throw Failure("No controller")} }
        defer {radio.close()}
        let bus=utCreate(48000)!
        defer {utDestroy(bus)}
        utParams(bus,Float(opt.intensity),Float(opt.punch),Float(opt.weight))
        var active=0, seen=0, previous=false, span=0,longest=0, hits=[Int](), strengths=[Int]()
        var frames=[UTFrame](repeating:UTFrame(),count:64)
        let start=ProcessInfo.processInfo.systemUptime
        for n in 0..<330 {
            var input=[Float]()
            for j in 0..<1024 {
                let t=Double(1024*n+j)/48000-0.5
                let k=t.truncatingRemainder(dividingBy:0.5)
                let x=t.truncatingRemainder(dividingBy:1)
                let freq=[55.0,55,49,65,55,49][min(5,max(0,Int(t)))]
                let bass=sin(2*Double.pi*freq*x)+0.28*sin(4*Double.pi*freq*x)
                let strike=sin(2*Double.pi*(66*k+2.8*(1-exp(-k*48))))*exp(-k*20)
                let y=0.125*bass*min(1,x*40)*max(0,5-6*x>1 ? 1:5-6*x)+0.23*strike
                let u=k-0.25
                let clap=detail && u>=0 ? (sin(2*Double.pi*270*u)*0.105+sin(2*Double.pi*1380*u)*0.10)*exp(-u*63) : 0
                input.append(t<0 || t>=6 ? 0:Float(y+clap))
            }
            utAnalyze(bus,input,input,1,1024)
            _=utRead(bus,&frames,64,0)
            let grip=Grip(frames)
            let data=Packet.control(sequence:0,rgb:nil,rumble:grip)
            let amplitude=Int(max(data[5],data[6]))
            let ms=Int(Double(n*64)/3)-500
            if ms >= -20 && ms<6000 {
                seen+=1
                if amplitude>0 {
                    if !previous {hits.append(ms);strengths.append(0)}
                    strengths[strengths.count-1]=max(strengths.last!,amplitude)
                    span+=1;active+=1;longest=max(longest,span)
                } else {span=0}
                previous=amplitude>0
            }
            if hw {
                Thread.sleep(forTimeInterval:max(0,start+Double(n*64)/3000-ProcessInfo.processInfo.systemUptime))
                radio.write(frames,grip,opt,now:ProcessInfo.processInfo.systemUptime)
                guard radio.connected else {throw Failure(radio.status)}
            }
        }
        print("active",active,"of",seen,"duty",Double(active)/Double(seen),"longest_ms",longest*64/3)
        print("starts_ms",hits,"peak",strengths)
    }
}
