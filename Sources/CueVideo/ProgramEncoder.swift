import AVFoundation
import ScreenCaptureKit
import SwiftUI
import Security

struct EncodeOptions: Codable, Equatable {
    var height = 1080
    var fps = 30
    var bitrate = 14000
    var interval = 2
    var sampleRate = 44100
    var stereo = true
    var audioRate = 128
    var constant = true
    var hardware = true
    var profile = "high"
    var quality = "veryfast"
    var format = "mp4"
    var width: Int { height*16/9 }
    static let presets: [(String,Int,Int,Int)] = [
        ("720p · connexion limitée",720,30,3000),("1080p · standard",1080,30,8000),
        ("1080p · haute qualité",1080,30,14000),("1080p · 60 i/s",1080,60,17000),
        ("1440p",1440,30,21000),("4K",2160,30,42000)
    ]
    mutating func preset(_ i:Int) {
        let p = Self.presets[i]
        height = p.1; fps = p.2; bitrate = p.3; interval = 2
        constant = true; sampleRate = 44100; stereo = true; audioRate = 128
    }
    func validate() throws {
        guard [720,1080,1440,2160].contains(height), [25,30,50,60].contains(fps),
              (500...120000).contains(bitrate),(1...4).contains(interval),
              [44100,48000].contains(sampleRate),[96,128,160,192,256,320].contains(audioRate),
              ["mp4","matroska","mov"].contains(format),["main","high"].contains(profile),
              ["ultrafast","veryfast","fast","medium"].contains(quality)
        else { throw InputError("Format invalide. Vérifie le débit et les paramètres d’encodage.") }
    }
    func args(network:Bool,check:Bool) -> [String] {
        [String(height),String(fps),String(bitrate),String(interval),String(sampleRate),stereo ? "2":"1",
         String(audioRate),constant ? "1":"0",hardware ? "h264_videotoolbox":"libx264",profile,quality,
         network ? "flv":format,check ? "check":"run"]
    }
}

struct PublishProfile: Codable,Identifiable,Equatable {
    var id = UUID()
    var name = "YouTube Live"
    var youtube = true
    var server = "rtmps://a.rtmps.youtube.com/live2"
    var video = EncodeOptions()
    func destination(_ key:String) throws -> String {
        guard let u = URLComponents(string:server), let scheme = u.scheme,
              ["rtmp","rtmps"].contains(scheme), u.host?.isEmpty == false,
              u.user == nil, u.password == nil, u.query == nil,u.fragment == nil,
              !key.isEmpty, key.count < 1500, !key.contains("/"),
              !key.contains(where:{ $0.isWhitespace || $0.isNewline || $0.isASCII && $0.asciiValue! < 32 }),
              !server.contains(where:{ $0.isWhitespace || $0.isNewline }),server.utf8.count < 2048
        else { throw InputError("Renseigne le serveur RTMP(S) et la clé dans deux champs distincts.") }
        if youtube && (!video.constant || scheme != "rtmps") { throw InputError("Utilise RTMPS et le mode CBR pour YouTube.") }
        return server + (server.hasSuffix("/") ? "" : "/") + key
    }
    // A changed endpoint must never inherit a key assigned to the previous server.
    private var query:[String:Any] {
        [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"Machari Broadcast RTMP",
         kSecAttrAccount as String:id.uuidString+"@"+server]
    }
    func readKey() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        var item:CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&item) == errSecSuccess,let d = item as? Data else { return nil }
        return String(data:d,encoding:.utf8)
    }
    func store(_ key:String) throws {
        _ = try destination(key)
        let values = [kSecValueData as String:Data(key.utf8)]
        var result = SecItemUpdate(query as CFDictionary,values as CFDictionary)
        if result == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = Data(key.utf8)
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            result = SecItemAdd(item as CFDictionary,nil)
        }
        guard result == errSecSuccess else { throw InputError("Impossible d’enregistrer la clé dans le Trousseau.") }
    }
    func forget() { SecItemDelete(query as CFDictionary) }
}

// Each output has an independent encoder and master queue. ScreenCaptureKit
// is only needed for external inputs. ProgramRender draws the stage directly.
final class ProgramEncoder: NSObject {
    let settings: EncodeOptions
    let network: Bool
    let audio: PCMQueue
    var report: ((Int,Int,Int)->Void)?
    var failure: ((String)->Void)?
    private let sink = DispatchQueue(label:"machari.write",qos:.userInitiated)
    private let capture = DispatchQueue(label:"machari.program",qos:.userInitiated)
    private let lock = NSLock()
    private var image: CVPixelBuffer?
    private var renderTimer:Timer?
    private var process:Process?
    private var pipe: FileHandle?
    private var timer:DispatchSourceTimer?
    private var stopping = false
    private var epoch = 0.0, last = -1, skipped = 0
    private var samples = [Stereo](repeating:.zero,count:48000)
    private let clock = { ProcessInfo.processInfo.systemUptime }

    init(_ options:EncodeOptions, network:Bool,audio:PCMQueue) {
        self.settings = options; self.network = network; self.audio = audio
    }
    static var tool:URL {
        Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("machari-encoder")
    }
    static func check(_ settings:EncodeOptions,network:Bool) throws {
        try settings.validate()
        guard FileManager.default.isExecutableFile(atPath:tool.path) else {
            throw InputError("Encodeur absent. Reconstruire avec les bibliothèques FFmpeg de Homebrew.")
        }
        let proc = Process(), data = Pipe()
        proc.executableURL = tool
        proc.arguments = settings.args(network:network,check:true)
        proc.standardInput = data; proc.standardError = FileHandle.nullDevice
        try proc.run()
        let dummy = network ? "rtmp://127.0.0.1/check/local" : "/tmp/"+UUID().uuidString
        try data.fileHandleForWriting.write(contentsOf:Data((dummy+"\n").utf8))
        try data.fileHandleForWriting.close()
        proc.waitUntilExit()
        if proc.terminationStatus != 0 { throw InputError("Profil non disponible. Essaie x264, une autre cadence ou une résolution inférieure.") }
    }
    @MainActor func start(_ destination:String,window:NSWindow) async throws {
        try Self.check(settings,network:network)
        let renderer = ProgramRender(width:settings.width,height:settings.height)
        guard let initial = renderer.render() else { throw InputError("Rendu indisponible") }
        image = initial
        let tick = Timer(timeInterval:1/Double(settings.fps),repeats:true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self,let next = renderer.render() else { return }
                self.lock.lock(); self.image = next; self.lock.unlock()
            }
        }
        renderTimer = tick
        RunLoop.main.add(tick,forMode:.common)
        try launch(destination)
    }
    private func current() -> CVPixelBuffer? {
        lock.lock();defer {lock.unlock()}
        return image
    }
    private func launch(_ destination:String) throws {
        guard !destination.contains("\n"), !destination.contains("\r") else { throw InputError("Destination incorrecte.") }
        let p = Process(), input = Pipe(), output = Pipe()
        p.executableURL = Self.tool
        p.arguments = settings.args(network:network,check:false)
        p.standardInput = input; p.standardOutput = output; p.standardError = FileHandle.nullDevice
        p.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                guard let self,!self.stopping else { return }
                self.failure?(self.network ? "Connexion RTMP interrompue." : "Écriture interrompue. Vérifie le dossier et l’espace disque.")
            }
        }
        try p.run()
        process = p
        let writer = input.fileHandleForWriting
        _ = fcntl(writer.fileDescriptor,F_SETNOSIGPIPE,1)
        pipe = writer
        try writer.write(contentsOf:Data((destination+"\n").utf8))
        DispatchQueue.global(qos:.utility).async { [weak self] in
            var buffer = Data()
            while true {
                let part = output.fileHandleForReading.availableData
                if part.isEmpty { break }
                buffer.append(part)
                while let newline = buffer.firstIndex(of:10) {
                    let stats = String(decoding:buffer[..<newline],as:UTF8.self).split(separator:" ").compactMap { Int($0) }
                    buffer.removeSubrange(...newline)
                    guard stats.count == 2,let self else { return }
                    if stats[0] == 0 { self.sink.async { self.beginFrames() } }
                    self.lock.lock();let lost = self.skipped;self.lock.unlock()
                    DispatchQueue.main.async { if !self.stopping { self.report?(stats[0],stats[1],lost) } }
                }
            }
        }
    }
    private func beginFrames() {
        guard pipe != nil else { return }
        epoch = clock()
        audio.clear()
        let t = DispatchSource.makeTimerSource(queue:sink)
        timer = t
        let interval = 1/Double(settings.fps)
        t.schedule(deadline:.now()+interval,repeating:interval,leeway:.milliseconds(1))
        t.setEventHandler { [weak self] in self?.writeFrame() }
        t.resume()
    }
    private func writeFrame() {
        guard let writer = pipe,let buffer = current() else { return }
        let frame = max(0,Int(((clock()-epoch)*Double(settings.fps)).rounded())-1)
        guard frame > last else { return }
        let delta = frame-last
        if delta > settings.fps {
            timer?.cancel()
            DispatchQueue.main.async { if !self.stopping { self.failure?("Encodeur saturé. Réduis le format ou la cadence.") } }
            return
        }
        lock.lock(); skipped += delta-1; lock.unlock()
        last = frame
        let count = delta*48000/settings.fps
        audio.pop(count,into:&samples)
        var index = UInt64(frame), n = UInt32(count)
        do {
            try withUnsafeBytes(of:&index) { try writer.write(contentsOf:$0) }
            try withUnsafeBytes(of:&n) { try writer.write(contentsOf:$0) }
            CVPixelBufferLockBaseAddress(buffer,.readOnly)
            do {
                defer { CVPixelBufferUnlockBaseAddress(buffer,.readOnly) }
                guard let base = CVPixelBufferGetBaseAddress(buffer) else { throw InputError("Image inaccessible") }
                let stride = CVPixelBufferGetBytesPerRow(buffer)
                let row = settings.width*4
                if stride == row {
                    try writer.write(contentsOf:UnsafeRawBufferPointer(start:base,count:stride*settings.height))
                } else {
                    for y in 0..<settings.height { try writer.write(contentsOf:UnsafeRawBufferPointer(start:base.advanced(by:y*stride),count:row)) }
                }
            }
            try samples.withUnsafeBytes { try writer.write(contentsOf:UnsafeRawBufferPointer(rebasing:$0.prefix(count*8))) }
        } catch {
            timer?.cancel()
            DispatchQueue.main.async { if !self.stopping { self.failure?("Encodeur arrêté.") } }
        }
    }
    func stop() {
        stopping = true
        renderTimer?.invalidate()
        renderTimer = nil
        let worker = process
        sink.async {
            self.timer?.cancel();self.timer = nil
            try? self.pipe?.close()
            self.pipe = nil
        }
        DispatchQueue.global().asyncAfter(deadline:.now()+8) {
            if let worker,worker.isRunning { worker.terminate() }
        }
    }
}
