import Foundation
import IOKit.hid

// Read only accelerometer fields. No raw reports, buttons or audio are written to disk.
private var start = 0.0
private var last:[Double] = []
private var readings:[(Double,Double)] = []
private var reports=0
@main struct Motion {
    static func main() throws {
        guard let device=SonyRadio.lookup(),IOHIDDeviceOpen(device,0)==0 else {throw Failure("No DualSense")}
        let input=UnsafeMutablePointer<UInt8>.allocate(capacity:1024)
        IOHIDDeviceRegisterInputReportCallback(device,input,1024,{_,_,_,_,_,bytes,n in
            reports+=1
            guard n>=30,bytes[0]==0x31 else{return}
            let values=[23,25,27].map{pos -> Double in
                Double(Int16(bitPattern:UInt16(bytes[pos]) | (UInt16(bytes[pos+1])<<8)))
            }
            let time=ProcessInfo.processInfo.systemUptime-start
            if !last.isEmpty{
                let sq=zip(values,last).reduce(0.0){s,p in let v=p.0-p.1;return s+v*v}
                readings.append((time,sqrt(sq)))
            }
            last=values
        },nil)
        IOHIDDeviceScheduleWithRunLoop(device,CFRunLoopGetCurrent(),CFRunLoopMode.commonModes.rawValue)
        start=ProcessInfo.processInfo.systemUptime
        let duration=Double(CommandLine.arguments.dropFirst().first ?? "") ?? 2
        RunLoop.current.run(until:Date(timeIntervalSinceNow:duration))
        IOHIDDeviceUnscheduleFromRunLoop(device,CFRunLoopGetCurrent(),CFRunLoopMode.commonModes.rawValue)
        IOHIDDeviceClose(device,0)
        if CommandLine.arguments.contains("--peaks") {
            let filename=CommandLine.arguments.last!
            let values=try String(contentsOfFile:filename,encoding:.utf8).split(separator:" ").compactMap{Double($0.trimmingCharacters(in:.whitespacesAndNewlines))}
            guard values.count==2 else{return}
            let t0=values[0]-start
            print("estimated output latency",values[1],"s")
            for k in 1...6 {
                let beat=t0+Double(k)*0.5
                let onset=readings.first{$0.0>=beat-0.02 && $0.0<beat+0.44 && $0.1>65}
                let group=readings.filter{$0.0>=beat && $0.0<beat+0.48}
                let peak=group.map{$0.1}.max() ?? 0
                print("pulse",k,"ms relative to scheduled playback",onset.map{Int(($0.0-beat)*1000)} ?? -1,"peak",Int(peak))
            }
            return
        }
        print("reports",reports,"differentials",readings.count)
        for i in 0..<Int(duration*10) {
            let a=readings.filter{Int($0.0*10)==i}.map{$0.1}
            print("\(i*100) ms",Int(a.reduce(0,+)/Double(max(1,a.count))),terminator:i%5==4 ? "\n":" | ")
        }
    }
}
