import AVFoundation

// The render callback only fills bounded queues. Disk I/O runs on a separate queue.
final class ProductionAudio {
    let queue = DispatchQueue(label:"machari.wav.writer",qos:.utility)
    private var timer:DispatchSourceTimer?
    private var files = [String:AVAudioFile]()
    private var taps = [String:PCMQueue]()
    private var losses = [String:Int]()
    private var report:URL?
    private var started = Date()
    private var stamp = ""
    var fault: (String)->Void = {_ in}
    func start(folder:URL,tracks:[Strip],mode:String,bits:Int) throws -> [String:PCMQueue] {
        let session = productionStamp()
        var outputs = [String:AVAudioFile]()
        var inputs = [String:PCMQueue]()
        for (i,t) in tracks.enumerated() {
            for stage in mode == "both" ? ["raw","post"] : [mode] {
                let key = stage+":"+t.id
                let url = folder.appendingPathComponent("Audio multipiste/\(i)-\(safeName(t.name))-\(stage)-\(session).wav")
                guard !FileManager.default.fileExists(atPath:url.path) else {throw InputError("Fichier déjà présent")}
                outputs[key] = try AVAudioFile(forWriting:url,settings:[
                    AVFormatIDKey:kAudioFormatLinearPCM, AVNumberOfChannelsKey:2, AVSampleRateKey:48000,
                    AVLinearPCMBitDepthKey:bits,AVLinearPCMIsFloatKey:false,AVLinearPCMIsBigEndianKey:false])
                inputs[key] = PCMQueue()
            }
        }
        queue.sync {
            files = outputs; taps = inputs; started = Date(); stamp = session; losses = [:]
            report = folder.appendingPathComponent("Journaux/audio-"+session+".json")
            let tick = DispatchSource.makeTimerSource(queue:queue)
            tick.schedule(deadline:.now()+0.1,repeating:0.1)
            tick.setEventHandler { [weak self] in self?.flush() }
            timer = tick; tick.resume()
        }
        return inputs
    }
    private func flush() {
        for (key,tap) in taps {
            let (samples,lost) = tap.drain()
            losses[key,default:0] += lost
            guard let file = files[key], !samples.isEmpty,
                  let buffer = AVAudioPCMBuffer(pcmFormat:file.processingFormat,frameCapacity:AVAudioFrameCount(samples.count)),
                  let channels = buffer.floatChannelData else {continue}
            buffer.frameLength = buffer.frameCapacity
            for (i,s) in samples.enumerated() { channels[0][i] = s.x;channels[1][i] = s.y }
            do { try file.write(from:buffer) }
            catch { files[key] = nil; fault("Écriture WAV impossible · "+key) }
        }
    }
    func stop() {
        queue.async {
            self.timer?.cancel(); self.timer = nil
            self.flush()
            if let url = self.report {
                let data:[String:Any] = ["startUTC":self.started.timeIntervalSince1970,"endUTC":Date().timeIntervalSince1970,
                    "lostSamples":self.losses,"rate":48000,"frames":self.files.mapValues{$0.length},
                    "files":self.files.mapValues{$0.url.lastPathComponent}]
                do {try JSONSerialization.data(withJSONObject:data).write(to:url,options:.atomic)}
                catch { self.fault("Journal WAV inaccessible") }
            }
            self.files.removeAll(); self.taps.removeAll(); self.report = nil
        }
    }
}
