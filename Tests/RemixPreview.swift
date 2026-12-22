// Standalone, original instrumental. Never opens a tap, speaker or controller.
import Foundation
import AVFoundation
@main struct RemixPreview {
    static func main() throws {
        let rate=48000, beat=60.0/140
        let count=Int(32*beat*Double(rate))
        let format=AVAudioFormat(commonFormat:.pcmFormatFloat32,sampleRate:Double(rate),channels:2,interleaved:true)!
        let deck=CommandLine.arguments.contains("--deck")
        let target=URL(fileURLWithPath:deck ? "Results/Deck.wav":"Results/Remix.wav")
        let file=try AVAudioFile(forWriting:target,settings:[AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:48000,
            AVNumberOfChannelsKey:2,AVLinearPCMBitDepthKey:16],commonFormat:.pcmFormatFloat32,interleaved:true)
        let mix=utRemixCreate(Double(rate))!
        defer {utRemixDestroy(mix)}
        let kit=PlayEngine()
        let options=PlayOptions(dj:true,keys:true,volume:0.71)
        var seed:UInt32=55,previous=0.0,phase=0.0
        let tau=Double.pi*2
        var last:UInt32=0
        for start in stride(from:0,to:count,by:1024){
            let n=min(count-start,1024)
            var dry=[Float]()
            for j in 0..<n {
                let t=Double(start+j)/Double(rate)
                let bar=(t/beat).truncatingRemainder(dividingBy:8)
                let note=Int(2*bar)
                let a=beat*(bar-Double(note)/2)
                let freq=[440.0,523.25,659.25,440,830.61,659.25,440,523.25,440,523.25,659.25,329.63,392,523.25,659.25,493.88][note]
                let p=tau*freq*a
                let keys=(sin(p)+0.38*sin(2.004*p)+0.17*sin(3*p))*exp(-9*a)*(1-exp(-380*a))
                let u=beat*(bar-[0.0,1.75,3.5,4.0,5.25,6.75,7.5].last{$0<=bar}!)
                let kick=sin(tau*(53*u+3*(1-exp(-78*u))))*exp(-19*u)
                phase+=tau*(bar>6.75 ? 55+24*exp(-9*u):bar>3.49 && bar<4 ? 41.2:55)/Double(rate)
                let sub=(sin(phase)+0.19*sin(2*phase))*exp(-3*u)*(1-exp(-100*u))
                seed=seed &* 1664525 &+ 1013904223
                let noise=Double(seed)/2147483648-1
                let s=beat*(bar+2).truncatingRemainder(dividingBy:4)
                let snare=(noise+0.6*sin(tau*205*s))*exp(-24*s)
                let hat=(noise-previous)*exp(-85*a)
                previous=noise
                let body=0.32*kick+0.24*sub+0.17*snare
                let envelope=min(1,(Double(count-start-j)/6000))
                dry += [Float((body+0.21*keys+0.05*hat)*envelope),Float((body+0.15*keys+0.075*hat)*envelope)]
            }
            let t=Double(start)/Double(rate),b=t/beat
            var pad=PadInput(live:true)
            if (4..<8).contains(b){pad.ly=Float(sin(.pi*(b-4)/2))}
            if (8..<12).contains(b){pad.ry=Float(-sin(.pi*(b-8)/2))}
            if (12..<14).contains(b){pad.held=PadKey.l1.mask}
            if (14..<16).contains(b){pad.held=PadKey.r1.mask;pad.ly=Float((b-14)*0.45)}
            if (16..<17).contains(b){pad.held=PadKey.triangle.mask}
            if (18..<19).contains(b){pad.held=PadKey.square.mask}
            if (20..<23).contains(b){pad.rx=0.9}
            if (23..<24).contains(b){pad.held=PadKey.touch.mask}
            if (24..<26).contains(b){pad.left=sin(.pi*(b-24)/2)}
            if (26..<28).contains(b){pad.right=sin(.pi*(b-26)/2)}
            if deck {
                pad=PadInput(live:true)
                if (4..<8).contains(b) {pad.scratch=Float(0.63*sin(.pi*(b-4)*2))}
                if (8..<15).contains(b) {pad.room=Float(min(1,(b-8)*0.9))}
                if (16..<22).contains(b) {pad.delay=Float(min(1,(b-16)*0.85))}
                if (22..<28).contains(b) {pad.ry=Float(-sin(.pi*(b-22)/3))}
            }
            pad.taps=pad.held & ~last;last=pad.held
            pad.control(mix,options,140)
            let notes=kit.render(options,pad,Grip([]),now:t)
            utRemixVoice(mix,notes,320)
            let buffer=AVAudioPCMBuffer(pcmFormat:format,frameCapacity:AVAudioFrameCount(n))!
            buffer.frameLength=buffer.frameCapacity
            utRemixProcess(mix,dry,buffer.floatChannelData![0],Int32(n))
            try file.write(from:buffer)
        }
    }
}
