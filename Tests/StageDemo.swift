import Foundation

// Calibration sound enters the same analyzer as program audio. No song identifiers,
// source files, output-device changes or scripted HID effects.
final class StageDemo {
    private let bus=utCreate(48000)!
    private var sample=0
    private var phase=0.0
    var ended:Bool { sample >= 8*48000 }
    deinit {utDestroy(bus)}
    func next(_ options:Options,count:Int) -> [UTFrame] {
        let fx=options.stage
        utSpace(bus,Float(fx.width),Float(fx.glide),fx.audible ? 1:0)
        utParams(bus,Float(options.intensity),Float(options.punch),Float(options.weight))
        utArticulation(bus,Float(options.crisp),Float(options.density))
        var l=[Float](repeating:0,count:count*16),r=l
        let tau=2*Double.pi
        for i in l.indices {
            let t=Double(sample)/48000
            sample+=1
            if t>=7.65 || (t>=5.12 && t<6.0) { continue }
            let u=t.truncatingRemainder(dividingBy:0.5)
            let pan=0.5+0.5*cos(.pi*t*2)
            let build=t>=4 && t<5.12
            let glide=t>=2 && t<4
            let hz=glide ? 52+19*sin(2 * .pi * t):52
            phase+=hz*tau/48000
            let thud=0.29*sin(tau*(65*u+2.1*(1-exp(-56*u))))*exp(-27*u)
            let bass=0.19*sin(phase)*(glide ? 1:exp(-5*u))
            let hit=build ? t.truncatingRemainder(dividingBy:0.125):u
            let chime=sin(tau*740*hit)+0.45*sin(tau*1480*hit)
            let top=(build ? (t-3.9)*0.32:0.15)*chime*exp(-14*hit)
            let body=build ? 0 : bass+(glide ? 0:thud)
            l[i]=Float(body*(t<2 ? pan:0.72)+top*pan)
            r[i]=Float(body*(t<2 ? 1-pan:0.72)+top*(1-pan))
        }
        utAnalyze(bus,l,r,1,Int32(l.count))
        var frames=[UTFrame](repeating:UTFrame(),count:count)
        _=utRead(bus,&frames,Int32(count),0)
        return frames
    }
}
