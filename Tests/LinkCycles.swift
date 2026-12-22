// Stop HaptiDeck before this test. Reopen the actual Bluetooth HID handle
// twice without unpairing or disconnecting the controller from the OS.
// Send only silent audio and zero grip/trigger controls. No audio tap.
import Foundation
@main struct LinkCycles {
    static func main() throws {
        let radio=SonyRadio()
        defer {radio.close()}
        let mix=utRemixCreate(48000)!
        defer {utRemixDestroy(mix)}
        var opt=Options.initial(for:.sony)
        opt.stage.triggers=false;opt.lightsEnabled=false
        let f=[UTFrame](repeating:UTFrame(),count:64)
        let src=(0..<2048).map{Float(sin(0.12*Double($0/2))*0.17)}
        var dst=src
        for i in 1...2 {
            let startCount=radio.successes
            radio.connect()
            guard radio.connected else {throw Failure("DualSense not present")}
            let t=ProcessInfo.processInfo.systemUptime
            for k in 0..<125 {
                Thread.sleep(forTimeInterval:max(0,t+Double(k)*64/3000-ProcessInfo.processInfo.systemUptime))
                radio.write(f,Grip(f),opt,now:ProcessInfo.processInfo.systemUptime,remix:mix)
                utRemixProcess(mix,src,&dst,1024)
            }
            print("cycle",i,"reports",radio.inputCount,"successfulWrites",radio.successes-startCount,
                  "cumulativeErrors",radio.errors,"keys",radio.observed.nonzeroBitCount)
            guard radio.inputCount>40,radio.successes>startCount,radio.errors==0 else {throw Failure("link unhealthy")}
            radio.close()
            guard !radio.connected else {throw Failure("stale handle")}
            Thread.sleep(forTimeInterval:0.35)
        }
        print("Two HID open / read / write / close cycles passed. Physical Bluetooth pairing unchanged.")
    }
}
