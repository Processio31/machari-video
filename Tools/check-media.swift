import AVFoundation
@main struct CheckMedia {
    static func main() {
        guard CommandLine.arguments.count == 2 else { print("Usage: check-media <fichier de test>"); exit(2) }
        let item = AVPlayerItem(url: URL(fileURLWithPath: CommandLine.arguments[1]))
        let q = PCMQueue()
        precondition(connectMedia(item, to: q))
        let player = AVPlayer(playerItem: item)
        player.play()
        var buf = [Stereo](repeating: .zero, count: 2048)
        var peak: Float = 0
        for _ in 0..<80 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.025))
            q.pop(buf.count, into: &buf)
            peak = max(peak, buf.map { abs($0.x) }.max() ?? 0)
        }
        player.pause()
        print("PCM peak:", peak)
        if !(peak > 0.001 && peak < 0.5) { exit(1) }
    }
}
