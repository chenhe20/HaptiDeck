import Foundation
@main struct LightCheck {
    static func main() throws {
        let radio=SonyRadio()
        radio.connect()
        defer { radio.close() }
        guard radio.connected else { throw Failure(radio.status) }
        let zero=[UTFrame](repeating:UTFrame(),count:64)
        for n in 0..<27 {
            let t=Double(n)*0.08
            let rgb=LightShow.test(t)
            radio.write(zero,Grip(zero),Options(),now:ProcessInfo.processInfo.systemUptime,testColor:rgb)
            guard radio.connected else { throw Failure(radio.status) }
            if n%9==0 {print("HID accepted",rgb)}
            Thread.sleep(forTimeInterval:0.08)
        }
    }
}
