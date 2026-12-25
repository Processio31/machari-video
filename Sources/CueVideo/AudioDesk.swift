import SwiftUI
import AVFoundation
import CueATEM

// User-started streams only. No shell, no userinfo, no local file protocol.
final class StreamAudio {
    private var task: Process?
    private var retry: DispatchWorkItem?
    private let queue: PCMQueue
    private let address: String
    private let executable: String
    var report: (String) -> Void = { _ in }
    init?(address: String, queue: PCMQueue) {
        guard let u = URLComponents(string: address), let scheme = u.scheme?.lowercased(),
              ["http", "https", "rtsp","rtmp","rtmps","srt"].contains(scheme), u.host != nil,
              u.user == nil, u.password == nil, u.query == nil,
              let path = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"].first(where: {
                  FileManager.default.isExecutableFile(atPath: $0)
              }) else { return nil }
        self.address = address
        self.queue = queue
        executable = path
    }
    func start() {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: executable)
        var args = ["-nostdin", "-loglevel", "error", "-protocol_whitelist", "rtsp,http,https,tcp,tls,rtp,udp,crypto,rtmp,rtmps,srt,ffrtmphttp", "-rw_timeout", "5000000"]
        if address.lowercased().hasPrefix("rtsp:") { args += ["-rtsp_transport", "tcp", "-timeout", "5000000"] }
        p.arguments = args + ["-i", address, "-map", "0:a:0", "-vn", "-ar", "48000", "-ac", "2", "-f", "f32le", "pipe:1"]
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { report("FFmpeg indisponible"); return }
        task = p
        report("Connexion…")
        DispatchQueue.global(qos: .userInitiated).async { [weak self, queue] in
            var data = Data()
            var first = true
            while let part = try? pipe.fileHandleForReading.read(upToCount: 4096), !part.isEmpty {
                data.append(part)
                let n = data.count / 8
                data.withUnsafeBytes { bytes in
                    queue.put(n) { i in bytes.loadUnaligned(fromByteOffset: i * 8, as: Stereo.self) }
                }
                data = Data(data.suffix(data.count % 8))
                if first {
                    first = false
                    DispatchQueue.main.async { [weak self] in self?.report("PCM 48 kHz") }
                }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.task === p else { return }
                self.report("Sans son · reconnexion")
                let retry = DispatchWorkItem { [weak self] in self?.start() }
                self.retry = retry
                DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: retry)
            }
        }
    }
    func stop() {
        retry?.cancel()
        if let task, task.isRunning { task.terminate() }
        task = nil
    }
    deinit { stop() }
}

final class AudioDesk: ObservableObject {
    static let shared = AudioDesk()
    @Published var tracks = Strip.defaults { didSet { route() } }
    @Published var state: [String:String] = [:]
    @Published var warning: String?
    @Published var mainID: UInt32 = 0
    @Published var cueID: UInt32 = 0
    private var render = MixRender()
    private var lanes: [String:MixLane] = [:]
    private var microphones: [String:MicInput] = [:]
    private var streams: [String:StreamAudio] = [:]
    private var output: MixOutput?
    private var headphones: MixOutput?
    var active = Set<UUID>() { didSet { route() } }

    init() { route() }
    func setTaps(_ taps:[String:PCMQueue]) { render.setTaps(taps) }
    func lane(_ id: String) -> MixLane {
        if let existing = lanes[id] { return existing }
        let result = MixLane()
        lanes[id] = result
        return result
    }
    func route() {
        let known = Set(tracks.map(\.id))
        lanes = lanes.filter { known.contains($0.key) }
        let solo = tracks.contains { $0.solo && $0.kind != "main" }
        render.update(tracks.map { strip in
            let current = strip.kind != "clip" || active.contains(where: { $0.uuidString == strip.id })
            return MixRender.Route(lane: lane(strip.id), config: strip, enabled: current && strip.enabled(soloing: solo, active: active))
        })
    }
    func detach(_ id: String) {
        stop(id)
        tracks.removeAll { $0.id == id }
    }
    func outputQueues(_ queues: [PCMQueue]) {
        if !queues.isEmpty { ensureOutput() }
        render.outputQueues(queues)
    }
    func ensureOutput() {
        guard output == nil else { return }
        do { output = try MixOutput(render: render, phones: false, device: mainID) }
        catch { warning = "Sortie audio non disponible · " + error.localizedDescription }
    }
    func outputDevice(_ id: UInt32, cue: Bool) {
        if id != 0 && (cue ? mainID : cueID) == id {
            warning = "Choisis deux sorties distinctes."
            return
        }
        if cue {
            headphones = nil
            cueID = 0
            render.monitor.clear()
            guard id != 0 else { return }
            do { headphones = try MixOutput(render: render, phones: true, device: id); cueID = id }
            catch { warning = "Sortie casque indisponible" }
        } else {
            output = nil
            mainID = id
            ensureOutput()
            if output == nil { mainID = 0; ensureOutput() }
        }
    }
    func restoreDevices(main: String?, phones: String?) {
        output = nil
        headphones = nil
        mainID = 0
        cueID = 0
        guard main != nil || phones != nil else { return }
        let devices = MixOutput.devices().keys
        if let main {
            if let id = devices.first(where: { MixOutput.uid($0) == main }) { mainID = id }
            else { warning = "Sortie mémorisée absente · sortie système sélectionnée." }
        }
        if let phones, let id = devices.first(where: { MixOutput.uid($0) == phones }) {
            outputDevice(id, cue: true)
        }
    }
    func prepare(_ player: AVPlayer, id: String) {
        guard let item = player.currentItem else { return }
        lane(id).queue.clear()
        if connectMedia(item, to: lane(id).queue) {
            player.volume = 1
            state[id] = "Lecteur"
        } else {
            player.volume = 0
            state[id] = "Sans piste PCM"
        }
    }
    func attach(_ camera: PTZCamera) {
        let id = camera.id.uuidString
        guard !tracks.contains(where: { $0.id == id }) else { return }
        tracks.append(Strip(id: id, name: camera.name, kind: "network", address: camera.rtspURL(.main), camera: camera.id, afv: true))
    }
    func running(_ id: String) -> Bool { microphones[id] != nil || streams[id] != nil }
    func stop(_ id: String) {
        streams.removeValue(forKey: id)?.stop()
        microphones.removeValue(forKey: id)?.stop()
        lane(id).queue.clear()
        state[id] = nil
    }
    func stopInputs() {
        for t in tracks where running(t.id) { stop(t.id) }
    }
    func toggle(_ track: Strip) {
        let id = track.id
        if running(id) { stop(id); return }
        warning = nil
        ensureOutput()
        if track.kind == "network" {
            guard let stream = StreamAudio(address: track.address, queue: lane(id).queue) else {
                warning = "Vérifie FFmpeg et l’URL RTSP ou HTTP(S), sans identifiants ni paramètres."
                return
            }
            streams[id] = stream
            stream.report = { [weak self] in self?.state[id] = $0 }
            stream.start()
        } else {
            AVCaptureDevice.requestAccess(for: .audio) { ok in
                DispatchQueue.main.async {
                    guard ok, let device = AVCaptureDevice(uniqueID: track.address) else {
                        self.warning = "Microphone absent ou accès refusé"
                        return
                    }
                    guard self.tracks.contains(where: { $0.id == id }), !self.running(id) else { return }
                    do {
                        self.microphones[id] = try MicInput(device: device, queue: self.lane(id).queue, channel: track.channel, single: track.mono)
                        self.state[id] = "Entrée active"
                    } catch { self.warning = error.localizedDescription }
                }
            }
        }
    }
}

struct MeterStrip: View {
    @Binding var track: Strip
    let lane: MixLane
    @State private var db = -60.0
    @State private var clipped = false
    @State private var settings = false
    @ObservedObject var desk = AudioDesk.shared
    var body: some View {
        VStack(spacing: 5) {
            Button(track.name) { settings = true }.lineLimit(1).help("Paramètres de piste")
            Text(clipped ? "CLIP" : (db <= -60 ? "−∞ dBFS" : String(format: "%.1f dBFS", db)))
                .font(.system(size: 10, design: .monospaced)).foregroundStyle(clipped ? Color.red : Color.secondary)
                .onTapGesture { clipped = false }
            HStack(spacing: 6) {
                GeometryReader { geo in
                    let h = geo.size.height
                    let fraction = CGFloat((db + 60) / 60)
                    ZStack(alignment: .bottomLeading) {
                        RoundedRectangle(cornerRadius: 2).fill(Color.black).frame(width: 11)
                        LinearGradient(stops: [.init(color: .green, location: 0), .init(color: .green, location: 0.79),
                            .init(color: .orange, location: 0.8), .init(color: .orange, location: 0.94),
                            .init(color: .red, location: 0.95)], startPoint: .bottom, endPoint: .top)
                            .frame(width: 11).mask(alignment: .bottom) { Rectangle().frame(height: h * fraction) }
                        ForEach([0,6,12,24,36,48,60], id: \.self) { mark in
                            Text("\(-mark)").font(.system(size: 9, design: .monospaced))
                                .position(x: 25, y: 5 + (h - 10) * CGFloat(mark) / 60)
                        }
                    }
                }.frame(width: 36)
                GeometryReader { geo in
                    Slider(value: $track.volume, in: 0...1).frame(width: geo.size.height)
                        .rotationEffect(.degrees(-90)).position(x: 10, y: geo.size.height/2)
                        .accessibilityLabel("Volume " + track.name)
                }.frame(width: 21)
            }.frame(height: 114)
            HStack(spacing: 3) {
                flag("M", $track.mute, .red)
                if track.kind != "main" { flag("S", $track.solo, .orange) }
                flag("♫", $track.cue, .blue)
            }
            Button("Réglages") { settings = true }.controlSize(.small)
            if let status = desk.state[track.id] {
                Text(status).font(.system(size: 10)).lineLimit(1).help(status)
            }
        }.frame(width: 88).padding(5).background(T.surfaceRaised, in: RoundedRectangle(cornerRadius: 6))
        .onReceive(Timer.publish(every: 0.05, on: .main, in: .common).autoconnect()) { _ in
            let (peak, overload) = lane.read()
            db = max(-60, db - 3, min(0, 20 * log10(Double(max(peak, 0.000001)))))
            clipped = clipped || overload
        }
        .popover(isPresented: $settings) { StripInspector(track: $track) }
    }
    private func flag(_ label: String, _ value: Binding<Bool>, _ color: Color) -> some View {
        Button(label) { value.wrappedValue.toggle() }.buttonStyle(.borderedProminent)
            .tint(value.wrappedValue ? color : T.surface).controlSize(.small)
            .help(label == "M" ? "Muet" : label == "S" ? "Solo programme" : "Écoute casque")
    }
}

struct StripInspector: View {
    @Binding var track: Strip
    @ObservedObject var desk = AudioDesk.shared
    var body: some View {
        Form {
            TextField("Nom", text: $track.name)
            if track.kind == "network" || track.kind == "mic" {
                if track.kind == "network" {
                    TextField("URL", text: $track.address).disabled(desk.running(track.id))
                } else {
                    Stepper("Canal \(track.channel + 1)", value: $track.channel, in: 0...63).disabled(desk.running(track.id))
                }
                if track.camera != nil { Toggle("Suivre la caméra (AFV)", isOn: $track.afv) }
                Button(desk.running(track.id) ? "Déconnecter" : "Connecter") { desk.toggle(track) }
            }
            Toggle("Mono", isOn: $track.mono).disabled(track.kind == "mic" && desk.running(track.id))
            control("Balance", $track.pan, -1...1)
            control("Gain · dB", $track.gain, -24...24)
            control("Graves · dB", $track.low, -15...15)
            control("Médiums · dB", $track.mid, -15...15)
            control("Aigus · dB", $track.high, -15...15)
            control("Gate · dB", $track.gate, -80...0)
            control("Comp. · dB", $track.threshold, -60...0)
            control("Ratio : 1", $track.ratio, 1...20)
            control("Limite · dB", $track.ceiling, -24...0)
            HStack {
                TextField("Délai · ms", value: $track.delay, format: .number)
                Stepper("", value: $track.delay, in: 0...2000)
            }
            HStack {
                Button("←") { move(-1) }
                Button("→") { move(1) }
                if ["network","mic"].contains(track.kind) {
                    Button("Supprimer", role: .destructive) {
                        let id = track.id
                        desk.detach(id)
                    }
                }
            }
        }.padding().frame(width: 360)
    }
    func move(_ step: Int) {
        if let i = desk.tracks.firstIndex(where: { $0.id == track.id }), desk.tracks.indices.contains(i+step) {
            desk.tracks.swapAt(i, i+step)
        }
    }
    func control(_ name: String, _ value: Binding<Float>, _ range: ClosedRange<Float>) -> some View {
        HStack {
            Text(name).frame(width: 92, alignment: .leading)
            Slider(value: value, in: range)
            Text(String(format: "%.1f", value.wrappedValue)).monospacedDigit().frame(width: 45)
        }
    }
}

struct MixerRack: View {
    @ObservedObject var desk = AudioDesk.shared
    @EnvironmentObject var ptz: PTZController
    @State private var devices: [UInt32:String] = [:]
    @State private var routing = false
    @Binding var expanded: Bool
    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Label("Mixeur", systemImage: "slider.vertical.3").font(.headline)
                Spacer()
                Menu {
                    Menu("Micro / interface") {
                        ForEach(AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone], mediaType: .audio, position: .unspecified).devices, id: \.uniqueID) { device in
                            Button(device.localizedName) {
                                desk.tracks.append(Strip(id: UUID().uuidString, name: device.localizedName,
                                    kind: "mic", address: device.uniqueID, mute: true, mono: true))
                            }
                        }
                    }
                    ForEach(ptz.cameras) { c in
                        Button("PTZ · " + c.name) { desk.attach(c) }.disabled(desk.tracks.contains { $0.camera == c.id })
                    }
                    Button("Flux réseau") { desk.tracks.append(Strip(id: UUID().uuidString, name: "Réseau", kind: "network", mute: true)) }
                } label: { Image(systemName: "plus") }.fixedSize()
                Button { devices = MixOutput.devices(); routing = true } label: { Image(systemName: "headphones") }
                    .popover(isPresented: $routing) {
                        VStack {
                            ForEach([false,true], id: \.self) { cue in
                                Picker(cue ? "Casque" : "Master", selection: Binding(get: { cue ? desk.cueID : desk.mainID },
                                    set: { desk.outputDevice($0, cue: cue) })) {
                                    Text(cue ? "Désactivé" : "Sortie système").tag(UInt32(0))
                                    ForEach(devices.keys.sorted(), id: \.self) { id in Text(devices[id]!).tag(id) }
                                }
                            }
                            Text("Utilise un casque distinct du Master. ♫ écoute avant Mute et Solo.").font(.caption)
                        }.padding().frame(width: 360)
                    }
                Button { expanded.toggle() } label: { Image(systemName: expanded ? "rectangle.grid.1x2" : "rectangle.grid.2x1") }.help("Changer l’orientation du mixeur")
            }
            if let warning = desk.warning { Text(warning).font(.caption).foregroundStyle(.orange).onTapGesture { desk.warning = nil } }
            ScrollView(.horizontal) {
                (expanded ? AnyLayout(VStackLayout(spacing:5)) : AnyLayout(HStackLayout(alignment:.top,spacing:5))) {
                    ForEach($desk.tracks) { $track in MeterStrip(track: $track, lane: desk.lane(track.id)) }
                }
            }
        }
    }
}
