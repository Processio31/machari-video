import Foundation

struct Strip: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var kind: String
    var address = ""
    var camera: UUID?
    var volume: Float = 1
    var gain: Float = 0
    var pan: Float = 0
    var mute = false, solo = false, mono = false, afv = false, cue = false
    var low: Float = 0, mid: Float = 0, high: Float = 0
    var gate: Float = -80, threshold: Float = 0, ratio: Float = 4, ceiling: Float = 0
    var delay = 0
    var channel = 0

    static let defaults = [
        Strip(id: "main", name: "Master", kind: "main", volume: 0.8),

        Strip(id: "music", name: "Musique", kind: "music", volume: 0.5)
    ]

    func enabled(soloing: Bool, active: Set<UUID>) -> Bool {
        !mute && (kind == "main" || !soloing || solo) &&
        (!afv || camera.map { active.contains($0) } ?? true)
    }
}

typealias Stereo = SIMD2<Float>

// All DSP runs at 48 kHz. A strip is only mutated from the render callback.
struct Dynamics {
    private var bass = Stereo.zero, smooth = Stereo.zero
    private var envelope: Float = 0, gateLevel: Float = 1
    private var delayLine = [Stereo](repeating: .zero, count: 96001)
    private var cursor = 0
    private var gain: Float = 1, low: Float = 1, mid: Float = 1, high: Float = 1
    private var gate: Float = 0, limit: Float = 1, threshold: Float = 1
    private var scale = Stereo(repeating: 1)
    private var delay = 0
    private var mono = false
    private var exponent: Float = 0
    private(set) var peak: Float = 0
    private(set) var clipped = false

    mutating func configure(_ strip: Strip) {
        func amplitude(_ db: Float) -> Float { powf(10, db / 20) }
        gain = amplitude(strip.gain)
        low = amplitude(strip.low)
        mid = amplitude(strip.mid)
        high = amplitude(strip.high)
        gate = strip.gate <= -80 ? 0 : amplitude(strip.gate)
        limit = amplitude(min(0, strip.ceiling))
        threshold = amplitude(strip.threshold)
        exponent = strip.threshold >= 0 ? 0 : 1 / max(1, strip.ratio) - 1
        scale = Stereo(min(1, 1 - strip.pan), min(1, 1 + strip.pan)) * strip.volume
        mono = strip.mono
        delay = min(2000, max(0, strip.delay)) * 48
        clipped = false
        peak = 0
    }

    mutating func tick(_ input: Stereo) -> Stereo {
        var x = input * gain
        if mono { x = Stereo(repeating: (x.x + x.y) * 0.5) }
        // Complementary first-order crossovers at 180 Hz and 4 kHz.
        bass += (x - bass) * 0.023286
        smooth += (x - smooth) * 0.407615
        x = bass * low + (smooth - bass) * mid + (x - smooth) * high
        envelope = max(max(abs(x.x), abs(x.y)), envelope * 0.9998)
        gateLevel += ((envelope >= gate ? 1 : 0) - gateLevel) * 0.005
        if exponent != 0 && envelope > threshold { x *= powf(envelope / threshold, exponent) }
        x *= gateLevel
        x *= scale
        let p = max(abs(x.x), abs(x.y))
        clipped = clipped || p >= 1
        if p > limit { x *= limit / p }
        delayLine[cursor] = x
        let out = delayLine[(cursor + 96001 - delay) % 96001]
        cursor = (cursor + 1) % 96001
        peak = max(peak, abs(out.x), abs(out.y))
        return out
    }
}

// Bounded queue. The audio thread skips a busy producer rather than waiting on I/O.
final class PCMQueue {
    private var samples = [Stereo](repeating: .zero, count: 48000)
    private var start = 0, count = 0
    private var phase = 0.0
    private let lock = NSLock()
    func put(_ frames: Int, rate: Double = 48000, read: (Int) -> Stereo) {
        guard rate >= 8000, frames > 0 else { return }
        lock.lock()
        defer { lock.unlock() }
        while phase < Double(frames) {
            let frame = read(Int(phase))
            samples[(start + count) % samples.count] = frame
            if count == samples.count { lost += 1; start = (start + 1) % samples.count } else { count += 1 }
            phase += rate / 48000
        }
        phase -= Double(frames)
    }
    private(set) var lost = 0
    func drain() -> ([Stereo],Int) {
        lock.lock()
        let n = count,offset = start,skipped = lost
        if n == 0 {lock.unlock();return ([],0)}
        let end = min(samples.count,offset+n)
        var result = Array(samples[offset..<end])
        if n > end-offset {result.append(contentsOf:samples.prefix(n-end+offset))}
        start = 0;count = 0;lost = 0;lock.unlock()
        return (result,skipped)
    }
    func clear() {
        lock.lock()
        count = 0
        phase = 0
        lock.unlock()
    }
    func pop(_ frames: Int, into output: inout [Stereo]) {
        let acquired = lock.try()
        let n = acquired ? min(frames, count) : 0
        for i in 0..<n { output[i] = samples[(start + i) % samples.count] }
        if acquired {
            start = (start + n) % samples.count
            count -= n
            lock.unlock()
        }
        for i in n..<frames { output[i] = .zero }
    }
}
