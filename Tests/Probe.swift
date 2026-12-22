import Foundation
@main struct Probe {
    static func main(){
        let radio=SonyRadio()
        print("route", (try? Route.current().rate) ?? 0)
        radio.connect();print("open",radio.status)
        guard radio.connected else {exit(1)}
        let opt=Options(output:CommandLine.arguments.contains("--simple") ? 2 : CommandLine.arguments.contains("--auto") ? 0 : 1)
        let start=ProcessInfo.processInfo.systemUptime
        var writes=[Double]()
        for i in 0..<65 {
            let now=ProcessInfo.processInfo.systemUptime
            let frames=(0..<64).map {CommandLine.arguments.contains("--silent") ? UTFrame() : Session.pulse(Double(i*64+$0)/3000)}
            radio.write(frames,Grip(frames),opt,now:now)
            writes.append((ProcessInfo.processInfo.systemUptime-now)*1000)
            if !radio.connected {print("failed",i,radio.status);exit(2)}
            Thread.sleep(forTimeInterval:max(0,start+Double(i+1)*64/3000-ProcessInfo.processInfo.systemUptime))
        }
        print("writes in ms",writes.map{Int($0)})
        radio.close()
        print("Sent 65 intervals incl. silence, requested stop, elapsed", ProcessInfo.processInfo.systemUptime-start)
    }
}
