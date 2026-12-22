import Foundation
import IOKit.hid

// Read only. No output reports, no changes to speaker, light or motors.
@main struct InputProbe {
    static func main() throws {
        guard let d=SonyRadio.lookup(),IOHIDDeviceOpen(d,0)==0 else {print("No Bluetooth DualSense");return}
        let monitor=PadMonitor()
        var calibration=[UInt8](repeating:0,count:41),n=41
        calibration[0]=5
        _=IOHIDDeviceGetReport(d,kIOHIDReportTypeFeature,5,&calibration,&n)
        monitor.attach(d)
        var peaks=[Double]()
        for _ in 0..<96 {
            Thread.sleep(forTimeInterval:64/3000.0)
            let input=monitor.consume(now:ProcessInfo.processInfo.systemUptime)
            if input.live {peaks.append(input.speed)}
        }
        IOHIDDeviceCancel(d)
        IOHIDDeviceClose(d,0)
        print("reports",monitor.count,"live ticks",peaks.count,"/ 96","median rotation raw",peaks.isEmpty ? 0:Int(peaks.sorted()[peaks.count/2]),"max",Int(peaks.max() ?? 0))
    }
}
