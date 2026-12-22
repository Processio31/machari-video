import AVFoundation
import MediaToolbox
import CoreAudio
import SwiftUI

final class MixLane {
    let queue = PCMQueue()
    var dsp = Dynamics()
    private let lock = NSLock()
    private var peak: Float = 0, clip = false
    private var remotePeak: Float = 0
    func samplePeak() -> Float {
        lock.lock()
        defer { remotePeak = 0; lock.unlock() }
        return remotePeak
    }
    func record() {
        guard lock.try() else { return }
        peak = max(peak, dsp.peak)
        remotePeak = max(remotePeak,dsp.peak)
        clip = clip || dsp.clipped
        lock.unlock()
    }
    func read() -> (Float, Bool) {
        lock.lock()
        defer { peak = 0; clip = false; lock.unlock() }
        return (peak, clip)
    }
}

final class MixRender {
    struct Route {
        let lane: MixLane
        let config: Strip
        let enabled: Bool
    }
    private var taps = [String:PCMQueue]()
    func setTaps(_ next:[String:PCMQueue]) {
        lock.lock(); taps = next; lock.unlock()
    }
    private var routes: [Route] = []
    private let lock = NSLock()
    private var scratch = [Stereo](repeating: .zero, count: 8192)
    private var sum = [Stereo](repeating: .zero, count: 8192)
    private var phones = [Stereo](repeating: .zero, count: 8192)
    let monitor = PCMQueue()
    private var outputs: [PCMQueue] = []
    func outputQueues(_ queues: [PCMQueue]) {
        lock.lock()
        outputs = queues
        lock.unlock()
    }
    func update(_ next: [Route]) {
        lock.lock()
        routes = next
        lock.unlock()
    }
    func block(_ n: Int, left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>) {
        guard n <= sum.count, lock.try() else {
            left.update(repeating: 0, count: n)
            right.update(repeating: 0, count: n)
            return
        }
        let current = routes
        let sinks = outputs
        let capture = taps
        lock.unlock()
        for i in 0..<n { sum[i] = .zero; phones[i] = .zero }
        for r in current where r.config.kind != "main" {
            r.lane.queue.pop(n, into: &scratch)
            capture["raw:"+r.config.id]?.put(n) { self.scratch[$0] }
            r.lane.dsp.configure(r.config)
            for i in 0..<n {
                let v = r.lane.dsp.tick(scratch[i])
                scratch[i] = v
                if r.enabled { sum[i] += v }
                if r.config.cue { phones[i] += v }
            }
            capture["post:"+r.config.id]?.put(n) { self.scratch[$0] }
            r.lane.record()
        }
        guard let main = current.first(where: { $0.config.kind == "main" }) else {
            left.update(repeating: 0, count: n)
            right.update(repeating: 0, count: n)
            return
        }
        capture["raw:"+main.config.id]?.put(n) { self.sum[$0] }
        main.lane.dsp.configure(main.config)
        for i in 0..<n {
            let v = main.lane.dsp.tick(main.enabled ? sum[i] : .zero)
            left[i] = main.enabled ? v.x : 0
            right[i] = main.enabled ? v.y : 0
            if main.config.cue && main.enabled { phones[i] += v }
        }
        capture["post:"+main.config.id]?.put(n) { Stereo(left[$0],right[$0]) }
        capture["monitor"]?.put(n) { Stereo(left[$0],right[$0]) }
        main.lane.record()
        for output in sinks { output.put(n) { Stereo(left[$0],right[$0]) } }
        monitor.put(n) { self.phones[$0] }
    }
}

final class MixOutput {
    let engine = AVAudioEngine()
    init(render: MixRender, phones: Bool, device: AudioDeviceID) throws {
        if device != 0, let unit = engine.outputNode.audioUnit {
            var id = device
            let status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice,
                kAudioUnitScope_Global, 0, &id, UInt32(MemoryLayout.size(ofValue: id)))
            if status != noErr { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        }
        let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
        var buf = [Stereo](repeating: .zero, count: 8192)
        let node = AVAudioSourceNode(format: format) { _, _, frames, list in
            let b = UnsafeMutableAudioBufferListPointer(list)
            guard b.count == 2, frames <= 8192 else { return kAudio_ParamError }
            let l = b[0].mData!.assumingMemoryBound(to: Float.self)
            let r = b[1].mData!.assumingMemoryBound(to: Float.self)
            if phones {
                render.monitor.pop(Int(frames), into: &buf)
                for i in 0..<Int(frames) {
                    l[i] = min(1, max(-1, buf[i].x))
                    r[i] = min(1, max(-1, buf[i].y))
                }
            } else { render.block(Int(frames), left: l, right: r) }
            return noErr
        }
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        try engine.start()
    }
    deinit { engine.stop() }

    static func uid(_ device: UInt32) -> String? {
        guard device != 0 else { return nil }
        var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceUID, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        var raw: Unmanaged<CFString>?
        var n = UInt32(MemoryLayout.size(ofValue: raw))
        guard AudioObjectGetPropertyData(device, &a, 0, nil, &n, &raw) == noErr else { return nil }
        return raw?.takeRetainedValue() as String?
    }
    static func devices() -> [AudioDeviceID: String] {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == 0 else { return [:] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / 4)
        guard !ids.isEmpty, AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &ids) == 0 else { return [:] }
        var result: [AudioDeviceID: String] = [:]
        for id in ids {
            addr.mSelector = kAudioDevicePropertyStreams
            addr.mScope = kAudioDevicePropertyScopeOutput
            guard AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size) == 0, size > 0 else { continue }
            addr.mSelector = kAudioObjectPropertyName
            addr.mScope = kAudioObjectPropertyScopeGlobal
            var name: Unmanaged<CFString>?
            size = UInt32(MemoryLayout.size(ofValue: name))
            if AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &name) == 0,
               let name { result[id] = name.takeRetainedValue() as String }
        }
        return result
    }
}

private final class TapSink {
    let queue: PCMQueue
    var format = AudioStreamBasicDescription()
    init(_ queue: PCMQueue) { self.queue = queue }
    static func get(_ tap: MTAudioProcessingTap) -> TapSink {
        Unmanaged<TapSink>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    }
}

// Pull decoded audio from the player's own timebase. Clear its direct output to avoid doubling.
func connectMedia(_ item: AVPlayerItem, to queue: PCMQueue) -> Bool {
    guard let track = item.asset.tracks(withMediaType: .audio).first else { return false }
    let sink = Unmanaged.passRetained(TapSink(queue))
    var callbacks = MTAudioProcessingTapCallbacks(version: 0, clientInfo: sink.toOpaque(),
        init: { _, info, storage in storage.pointee = info },
        finalize: { tap in Unmanaged<TapSink>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release() },
        prepare: { tap, _, format in TapSink.get(tap).format = format.pointee },
        unprepare: nil, process: { tap, count, _, list, produced, flags in
            guard MTAudioProcessingTapGetSourceAudio(tap, count, list, flags, nil, produced) == noErr else {
                produced.pointee = 0
                return
            }
            let target = TapSink.get(tap)
            let f = target.format
            let buffers = UnsafeMutableAudioBufferListPointer(list)
            defer {
                for b in buffers { if let p = b.mData { memset(p, 0, Int(b.mDataByteSize)) } }
            }
            guard f.mFormatFlags & kAudioFormatFlagIsFloat != 0, f.mBitsPerChannel == 32,
                  let a = buffers.first, let p = a.mData else { return }
            let left = p.assumingMemoryBound(to: Float.self)
            let stride = Int(a.mNumberChannels)
            let right = buffers.count > 1 ? buffers[1].mData!.assumingMemoryBound(to: Float.self) :
                left.advanced(by: stride > 1 ? 1 : 0)
            target.queue.put(Int(produced.pointee), rate: f.mSampleRate) {
                Stereo(left[$0 * stride], right[$0 * stride])
            }
        })
    var tap: MTAudioProcessingTap?
    guard MTAudioProcessingTapCreate(nil, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tap) == 0 else {
        sink.release()
        return false
    }
    let params = AVMutableAudioMixInputParameters(track: track)
    params.audioTapProcessor = tap
    let mix = AVMutableAudioMix()
    mix.inputParameters = [params]
    item.audioMix = mix
    return true
}

final class MicInput: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    let queue: PCMQueue
    let channel: Int
    let single: Bool
    private let work = DispatchQueue(label: "machari.input")
    init(device: AVCaptureDevice, queue: PCMQueue, channel: Int, single: Bool) throws {
        self.queue = queue
        self.channel = channel
        self.single = single
        super.init()
        let input = try AVCaptureDeviceInput(device: device)
        let out = AVCaptureAudioDataOutput()
        out.audioSettings = [AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32,
                             AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false]
        guard session.canAddInput(input) else { throw CocoaError(.fileReadNoPermission) }
        session.addInput(input)
        guard session.canAddOutput(out) else { throw CocoaError(.fileReadUnknown) }
        session.addOutput(out)
        out.setSampleBufferDelegate(self, queue: work)
        work.async { [session] in session.startRunning() }
    }
    func stop() { work.async { [session] in session.stopRunning() } }
    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let format = sample.formatDescription?.audioStreamBasicDescription,
              let data = sample.dataBuffer, format.mBitsPerChannel == 32,
              format.mFormatFlags & kAudioFormatFlagIsFloat != 0 else { return }
        let channels = Int(format.mChannelsPerFrame)
        guard channel >= 0, channel < channels else { return }
        var pointer: UnsafeMutablePointer<Int8>?
        var length = 0
        guard CMBlockBufferGetDataPointer(data, atOffset: 0, lengthAtOffsetOut: &length,
                totalLengthOut: nil, dataPointerOut: &pointer) == noErr,
              let pointer, length >= sample.numSamples * channels * 4 else { return }
        let floats = UnsafeRawPointer(pointer).assumingMemoryBound(to: Float.self)
        queue.put(sample.numSamples, rate: format.mSampleRate) { i in
            Stereo(floats[i * channels + self.channel], floats[i * channels + min(channels - 1, self.channel + (self.single ? 0 : 1))])
        }
    }
}
