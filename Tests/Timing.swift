import AVFoundation
import Foundation
import Darwin
@main struct Timing {
    static func main() throws {
        let engine=AVAudioEngine(), player=AVAudioPlayerNode()
        let file=try AVAudioFile(forReading:URL(fileURLWithPath:CommandLine.arguments[1]))
        engine.attach(player); engine.connect(player,to:engine.mainMixerNode,format:file.processingFormat)
        try engine.start()
        let at=mach_absolute_time()+AVAudioTime.hostTime(forSeconds:0.45)
        let wall=ProcessInfo.processInfo.systemUptime
        let scheduled=wall + AVAudioTime.seconds(forHostTime:at-mach_absolute_time())
        print(scheduled,engine.outputNode.presentationLatency)
        player.scheduleFile(file,at:nil)
        player.play(at:AVAudioTime(hostTime:at))
        Thread.sleep(forTimeInterval:0.8+Double(file.length)/file.processingFormat.sampleRate)
        player.stop();engine.stop()
    }
}
