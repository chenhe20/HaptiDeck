import Foundation
import IOKit.hid
@main struct Direct {
    static func main() throws {
        guard let d=SonyRadio.lookup(),IOHIDDeviceOpen(d,0)==0 else {throw Failure("No device")}
        defer {IOHIDDeviceClose(d,0)}
        let start=ProcessInfo.processInfo.systemUptime
        print(start,0)
        for i in 0..<12 {
            let time=start+0.5*Double(i/2+1)+(i%2==1 ? 0.092 : 0)
            Thread.sleep(forTimeInterval:max(0,time-ProcessInfo.processInfo.systemUptime))
            let grip=Grip(i%2==0 ? [UTFrame(left:0.2,right:0.2,impact:0.24,weight:0.12,accent:0,input:0,music:UTFeatures())]:[])
            let p=Packet.control(sequence:UInt8(i),rgb:nil,rumble:grip)
            _=IOHIDDeviceSetReport(d,kIOHIDReportTypeOutput,0x31,p,p.count)
        }
    }
}
