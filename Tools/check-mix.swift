import Foundation
@main struct Check {
    static func main() {
        var dsp = Dynamics()
        var strip = Strip(id: "test", name: "test", kind: "clip")
        dsp.configure(strip)
        for _ in 0..<4800 {
            let out = dsp.tick(Stereo(0.5, -0.5))
            precondition(abs(out.x - 0.5) < 0.0001)
        }
        precondition(abs(20 * log10(dsp.peak) + 6.0206) < 0.01)
        strip.ceiling = -6
        strip.pan = -1
        dsp.configure(strip)
        let x = dsp.tick(Stereo(2, 2))
        precondition(dsp.clipped && x.y == 0 && abs(x.x - 0.501187) < 0.0001)
        var delayed = Dynamics()
        strip.delay = 1
        delayed.configure(strip)
        for _ in 0..<48 { precondition(delayed.tick(Stereo(0.25, 0)) == .zero) }
        precondition(delayed.tick(.zero).x > 0.24)
        let q = PCMQueue()
        q.put(441, rate: 44100) { _ in Stereo(1, 1) }
        var frames = Array(repeating: Stereo.zero, count: 512)
        q.pop(512, into: &frames)
        precondition(frames[479].x == 1 && frames[481].x == 0)
        let id = UUID()
        strip.camera = id
        strip.afv = true
        precondition(!strip.enabled(soloing: false, active: []))
        precondition(strip.enabled(soloing: false, active: [id]))
        precondition(!strip.enabled(soloing: true, active: [id]))
        var opt = Strip(id: "m",name: "m",kind: "mic")
        var processing = Dynamics()
        opt.mono = true
        opt.gain = 6
        processing.configure(opt)
        let mono = processing.tick(Stereo(0.25, 0))
        precondition(abs(mono.x-0.2494)<0.001 && mono.x == mono.y)
        opt.gain = 0
        opt.gate = -10
        processing.configure(opt)
        for _ in 0..<48000 { _ = processing.tick(Stereo(repeating: 0.01)) }
        precondition(processing.tick(Stereo(repeating: 0.01)).x < 0.00001)
        opt.gate = -80
        opt.threshold = -20
        processing.configure(opt)
        for _ in 0..<4800 { _ = processing.tick(Stereo(repeating: 0.8)) }
        let compressed = processing.tick(Stereo(repeating: 0.8)).x
        precondition(compressed > 0.16 && compressed < 0.18)
        opt.threshold = 0
        opt.low = -6
        processing.configure(opt)
        for _ in 0..<2400 { _ = processing.tick(Stereo(repeating: 0.5)) }
        precondition(abs(processing.tick(Stereo(repeating: 0.5)).x-0.2506) < 0.002)
        print("OK gain, mono, gate, compression et EQ")
        print("OK • dBFS, balance, limiteur, saturation, délai, conversion 44,1/48, AFV, solo")
    }
}
