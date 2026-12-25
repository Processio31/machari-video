import SwiftUI
import ScreenCaptureKit
import AVFoundation
import CueATEM

enum InputKind: String,Codable,CaseIterable {
    case device = "Webcam / USB / HDMI", ptz = "Caméra PTZ", rtsp = "RTSP / caméra IP"
    case ndi = "NDI", rtmp = "RTMP / RTMPS", srt = "SRT"
    case display = "Écran", window = "Fenêtre / présentation", web = "Navigateur web"
    case still = "Image", movie = "Vidéo", audio = "Fichier audio", text = "Texte", color = "Couleur unie"
}
struct InputSpec: Codable, Equatable, Identifiable {
    var id = UUID()
    var name = ""
    var kind = InputKind.device
    var address = ""
    var format = 0, fps = 30
    var mirror = false
    var angle = 0
    var crop = 0.0
    var mic = ""
    var needsStart: Bool { [.device,.display,.window,.rtmp,.srt,.rtsp,.ndi,.web].contains(kind) }
    var valid: Bool {
        let options: [InputKind:[String]] = [.rtsp:["rtsp"],.rtmp:["rtmp","rtmps"],.srt:["srt"],.web:["https"]]
        guard let schemes = options[kind] else { return true }
        guard let url = URLComponents(string:address),let scheme = url.scheme, schemes.contains(scheme),
              url.host?.isEmpty == false,url.user == nil,url.password == nil else { return false }
        return kind == .web || url.query == nil
    }
}

final class FramePort: NSObject,ObservableObject,AVCaptureVideoDataOutputSampleBufferDelegate,SCStreamOutput,SCStreamDelegate {
    @Published var frame: CGImage?
    @Published var fault: String?
    @Published var started = false
    let queue = DispatchQueue(label:"machari.capture",qos:.userInitiated)
    private let gate = DispatchSemaphore(value:1)
    var session: AVCaptureSession?
    var stream: SCStream?
    var process: Process?
    var retry: DispatchWorkItem?
    var token = UUID()
    static func frameInterval(_ fps:Int, minimum:CMTime, maximum:CMTime) -> CMTime {
        // Preserve the exact rational bounds for fixed-rate 29.97/59.94 devices.
        min(max(CMTime(value:1, timescale:CMTimeScale(fps)), minimum), maximum)
    }
    func ingest(_ sample: CMSampleBuffer, from origin:AnyObject) {
        guard let buffer = sample.imageBuffer,gate.wait(timeout:.now()) == .success else { return }
        let image = RTSPFeed.image(buffer)
        DispatchQueue.main.async {
            defer { self.gate.signal() }
            if self.started, (self.session?.outputs.contains { $0 === origin } == true || self.stream === origin),let image { self.frame = image; self.fault = nil }
        }
    }
    func captureOutput(_ output: AVCaptureOutput,didOutput sampleBuffer: CMSampleBuffer,from connection:AVCaptureConnection) {
        ingest(sampleBuffer, from:output)
    }
    func stream(_ stream: SCStream,didOutputSampleBuffer sampleBuffer: CMSampleBuffer,of type: SCStreamOutputType) {
        if type == .screen { ingest(sampleBuffer, from:stream) }
    }
    func stream(_ stream: SCStream,didStopWithError error:Error) {
        DispatchQueue.main.async { if self.stream === stream { self.fault = error.localizedDescription; self.stop() } }
    }
    private var captureObservers: [NSObjectProtocol] = []

    func observeCamera(_ capture: AVCaptureSession, device: AVCaptureDevice, source:UUID) {
        let center = NotificationCenter.default
        for (name, object, reason) in [
            (AVCaptureSession.runtimeErrorNotification, capture as NSObject, "Erreur de capture vidéo"),
            (AVCaptureDevice.wasDisconnectedNotification, device as NSObject, "Caméra déconnectée")
        ] {
            captureObservers.append(center.addObserver(forName:name, object:object, queue:.main) {
                [weak self, weak capture] note in
                guard let self, let capture, self.session === capture else { return }
                let message = (note.userInfo?[AVCaptureSessionErrorKey] as? Error)?.localizedDescription
                self.stop()
                AudioDesk.shared.stop(source.uuidString)
                self.fault = message ?? reason
            })
        }
    }

    func stop() {
        captureObservers.forEach { NotificationCenter.default.removeObserver($0) }
        captureObservers.removeAll()
        started = false
        token = UUID()
        retry?.cancel()
        if let session { queue.async { session.stopRunning() } }
        if let stream { stream.stopCapture(completionHandler:nil) }
        if let process,process.isRunning { process.terminate() }
        process = nil; session = nil; stream = nil; frame = nil
    }
    @MainActor func start(_ spec:InputSpec) async {
        guard !started, spec.valid else { return }
        let generation = token
        fault = nil
        started = true
        do {
            switch spec.kind {
            case .device:
                guard await AVCaptureDevice.requestAccess(for:.video), token == generation else { throw InputError("Accès caméra refusé ou annulé") }
                guard let device = AVCaptureDevice(uniqueID:spec.address),device.isConnected, spec.fps > 0, spec.fps <= 1000 else { throw InputError("Périphérique ou format indisponible") }
                let session = AVCaptureSession(), input = try AVCaptureDeviceInput(device: device)
                let output = AVCaptureVideoDataOutput()
                output.alwaysDiscardsLateVideoFrames = true
                output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA]
                output.setSampleBufferDelegate(self,queue:queue)
                guard session.canAddInput(input) else { throw InputError("Entrée déjà utilisée") }
                session.addInput(input)
                guard session.canAddOutput(output) else { throw InputError("Format indisponible") }
                session.addOutput(output)
                let formats = device.formats
                guard formats.indices.contains(spec.format) else { throw InputError("Format caméra indisponible") }
                let format = formats[spec.format]
                guard let rate = format.videoSupportedFrameRateRanges.first(where:{ $0.minFrameRate <= Double(spec.fps)+0.1 && $0.maxFrameRate >= Double(spec.fps)-0.1 }) else { throw InputError("Cadence non prise en charge") }
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                guard device.isConnected, device.formats.contains(format) else { throw InputError("Caméra déconnectée") }
                device.activeFormat = format
                let interval = Self.frameInterval(spec.fps, minimum:rate.minFrameDuration, maximum:rate.maxFrameDuration)
                device.activeVideoMinFrameDuration = interval
                device.activeVideoMaxFrameDuration = interval
                self.session = session
                observeCamera(session, device:device, source:spec.id)
                queue.async { session.startRunning() }
            case .window,.display:
                let content = try await SCShareableContent.excludingDesktopWindows(false,onScreenWindowsOnly:true)
                guard generation == token else { return }
                let filter:SCContentFilter
                if spec.kind == .display,let d = content.displays.first(where:{String($0.displayID)==spec.address}) {
                    filter = SCContentFilter(display:d,excludingWindows:[])
                } else if spec.kind == .window,let w = content.windows.first(where:{String($0.windowID)==spec.address && ($0.title ?? "") == spec.name}) {
                    filter = SCContentFilter(desktopIndependentWindow:w)
                } else { throw InputError("Écran ou fenêtre introuvable. Sélectionne à nouveau la source.") }
                let config = SCStreamConfiguration()
                config.width = min(3840,max(2,Int(filter.contentRect.width * CGFloat(filter.pointPixelScale))))
                config.height = max(2,Int(CGFloat(config.width)*filter.contentRect.height/max(1,filter.contentRect.width)))
                config.minimumFrameInterval = CMTime(value:1,timescale:CMTimeScale(spec.fps))
                config.pixelFormat = kCVPixelFormatType_32BGRA
                config.showsCursor = false
                let stream = SCStream(filter:filter,configuration:config,delegate:self)
                try stream.addStreamOutput(self,type:.screen,sampleHandlerQueue:queue)
                self.stream = stream
                try await stream.startCapture()
            case .rtmp,.srt: try network(spec)
            default: break
            }
        } catch {
            if generation == token { stop(); fault = error.localizedDescription }
        }
    }
    func network(_ spec:InputSpec) throws {
        let p = Process(), pipe = Pipe()
        let generation = token
        guard let binary = InputHub.ffmpeg else { throw InputError("FFmpeg est requis") }
        p.executableURL = URL(fileURLWithPath:binary)
        p.arguments = ["-nostdin","-loglevel","error","-rw_timeout","6000000","-i",spec.address,
            "-an","-vf","scale=1280:720:force_original_aspect_ratio=decrease,pad=1280:720:(ow-iw)/2:(oh-ih)/2","-pix_fmt","bgra","-f","rawvideo","pipe:1"]
        p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
        try p.run()
        process = p
        queue.async { [weak self] in
            let bytes = 1280*720*4
            var data = Data()
            while let chunk = try? pipe.fileHandleForReading.read(upToCount:bytes-data.count),!chunk.isEmpty {
                data.append(chunk)
                if data.count == bytes {
                    defer { data = Data() }
                    guard let self,self.gate.wait(timeout:.now()) == .success else { continue }
                    let provider = CGDataProvider(data:data as CFData)!
                    let image = CGImage(width:1280,height:720,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:5120,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:[.byteOrder32Little,CGBitmapInfo(rawValue:CGImageAlphaInfo.noneSkipFirst.rawValue)],provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent)
                    DispatchQueue.main.async {
                        if self.token == generation { self.frame = image; self.fault = nil }
                        self.gate.signal()
                    }
                }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.token == generation else { return }
                self.frame = nil
                self.fault = "Reconnexion…"
                let work = DispatchWorkItem { [weak self] in
                    guard let self,self.token == generation else { return }
                    do { try self.network(spec) } catch { self.stop(); self.fault = error.localizedDescription }
                }
                self.retry = work
                DispatchQueue.main.asyncAfter(deadline:.now()+4,execute:work)
            }
        }
    }
}
struct InputError: LocalizedError {
    var errorDescription: String?
    init(_ text:String) { errorDescription = text }
}
final class InputHub {
    static let shared = InputHub()
    static var ffmpeg: String? { ["/opt/homebrew/bin/ffmpeg","/usr/local/bin/ffmpeg"].first { FileManager.default.isExecutableFile(atPath:$0) } }
    private var ports:[UUID:FramePort] = [:]
    func port(_ id:UUID) -> FramePort {
        if let p = ports[id] { return p }
        let p = FramePort(); ports[id] = p; return p
    }
    func stop(_ id: UUID) { ports[id]?.stop(); AudioDesk.shared.stop(id.uuidString) }
    func discardTrial(_ id:UUID) { ports.removeValue(forKey:id)?.stop() }
    func reset() { ports.values.forEach { $0.stop() }; ports.removeAll() }
    @MainActor func start(_ spec:InputSpec) async {
        let p = port(spec.id)
        await p.start(spec)
        guard p.started else { return }
        let desk = AudioDesk.shared
        if let strip = desk.tracks.first(where: { $0.id == spec.id.uuidString }), !desk.running(strip.id) { desk.toggle(strip) }
    }
}

struct FeedSwitch: View {
    let spec:InputSpec
    @ObservedObject var port:FramePort
    init(spec:InputSpec) { self.spec = spec; port = InputHub.shared.port(spec.id) }
    var body: some View {
        Button(port.started ? "Déconnecter":"Connecter") {
            if port.started { InputHub.shared.stop(spec.id) }
            else { Task { await InputHub.shared.start(spec) } }
        }
    }
}

struct InputPicture: View {
    let spec:InputSpec
    let tile:Bool
    @ObservedObject var port:FramePort
    init(_ spec:InputSpec,tile:Bool = false) { self.spec = spec;self.tile = tile;port = InputHub.shared.port(spec.id) }
    var body: some View {
        ZStack {
            if spec.kind == .color { Color(studioHex:spec.address) }
            else if spec.kind == .text { Text(spec.address).foregroundStyle(.white).font(.system(size:52,weight:.bold)).minimumScaleFactor(0.1).padding() }
            else if port.started {
                switch spec.kind {
                case .rtsp: CleanCamera(picture:.rtsp(spec.address,camera:spec.id))
                case .ndi: CleanCamera(picture:.ndi(spec.address))
                case .web: if let url = URL(string:spec.address) { OutputPage(url:url) }
                default:
                    if let frame = port.frame {
                        Image(decorative:frame,scale:1).resizable().scaledToFit()
                            .scaleEffect(x:spec.mirror ? -1 : 1,y:1)
                            .rotationEffect(.degrees(Double(spec.angle))).scaleEffect(1+spec.crop)
                    }
                }
            }
            if tile && spec.needsStart && (!port.started || port.fault != nil) {
                Text(port.fault ?? "Menu · Connecter").font(.caption).foregroundStyle(.secondary).padding(5)
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity).clipped()
    }
}
