// Bluetooth bandwidth test: silent compressed audio and RGB control packets only.
// No system capture, no microphone session, no trigger actuation or grip vibration.
import Foundation
@main struct LinkProbe {
    static func main() throws {
        let radio=SonyRadio()
        radio.connect()
        guard radio.connected else {throw Failure("No Bluetooth DualSense")}
        defer {radio.close()}
        var opts=Options()
        opts.stage.speaker=true
        var frames=[UTFrame](repeating:UTFrame(),count:64)
        frames[0].input=0.2
        let start=ProcessInfo.processInfo.systemUptime
        var late=0
        for i in 0..<144 {
            let due=start+Double(i)*64/3000
            Thread.sleep(forTimeInterval:max(0,due-ProcessInfo.processInfo.systemUptime))
            let now=ProcessInfo.processInfo.systemUptime
            if now-due>0.015 {late+=1}
            frames[0].music.attack=i%24<3 ? 0.7:0
            frames[0].music.bass=i%24<10 ? 0.6:0
            radio.write(frames,Grip(frames),opts,now:now)
            guard radio.connected else{throw Failure("HID write failed")}
        }
        print("silent Opus reports:",radio.audioPackets,"control:",radio.controlPackets,"ticks >15ms late:",late,"elapsed:",ProcessInfo.processInfo.systemUptime-start)
        print(radio.status)
    }
}
