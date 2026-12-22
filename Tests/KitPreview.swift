// Render two wrist hits per sound through the production mix and Opus encoder.
// No system audio, controller or synthetic audio device involved.
import Foundation
@main struct Preview {
    static func main() throws {
        let encoder=RoomEncoder()!
        var packets=Data()
        var options=PlayOptions(motion:true,volume:0.50)
        for tone in Percussion.allCases {
            let kit=PlayEngine()
            options.tone=tone
            for tick in 0..<56 {
                let speed:Double=tick==8 ? 4200:tick==27 ? 6400:0
                let audio=kit.render(options,PadInput(speed:speed,live:true),Grip([]),now:Double(tick)*64/3000)
                var frames=[UTFrame](repeating:UTFrame(),count:64)
                PlayEngine.mix(audio,into:&frames,room:0)
                let packet=encoder.packet(frames,volume:1,sequence:0,clock:0)!
                packets.append(contentsOf:packet[12..<74])
            }
        }
        try packets.write(to:URL(fileURLWithPath:".build/percussion.opusblocks"))
    }
}
