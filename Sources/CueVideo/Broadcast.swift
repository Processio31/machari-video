import SwiftUI
import AVFoundation

struct PublishPreferences: Codable {
    var profiles = [PublishProfile()]
    var selected = 0
    var recording = EncodeOptions()
    var directory: URL?
}
final class OutputJob: ObservableObject {
    @Published var active = false
    @Published var sending = false
    @Published var message = ""
    @Published var stats = ""
    @Published var since:Date?
    @Published var dropped = 0
    var encoder:ProgramEncoder?
    private var lastTime = 0.0, lastFrames = 0, lastBytes = 0
    private var attempts = 0
    private var retry:DispatchWorkItem?
    private var watchdog:Timer?
    private var destination = ""
    private var options = EncodeOptions()
    private var generation = UUID()
    let network:Bool
    let queue = PCMQueue()
    init(network:Bool) { self.network = network }

    @MainActor func start(_ settings:EncodeOptions,to destination:String) {
        guard !active else { return }
        active = true
        self.destination = destination
        options = settings
        since = nil; dropped = 0; stats = ""; attempts = 0
        Broadcast.shared.updateMaster()
        connect()
    }
    @MainActor private func connect() {
        let enc = ProgramEncoder(options,network:network,audio:queue)
        encoder = enc
        message = network ? "Connexion…" : "Préparation…"
        let token = UUID()
        generation = token
        lastFrames = 0; lastBytes = 0
        lastTime = ProcessInfo.processInfo.systemUptime
        enc.report = { [weak self] frames,bytes,lost in
            guard let self, self.generation == token else { return }
            let now = ProcessInfo.processInfo.systemUptime
            let dt = max(0.01,now-self.lastTime)
            if frames > 0 {
                if self.since == nil { self.since = Date() }
                self.sending = true
                self.attempts = 0
                let speed = Double(bytes-self.lastBytes)*8/dt/1e6
                let fps = Double(frames-self.lastFrames)/dt
                self.message = lost > self.dropped || fps < Double(self.options.fps)*0.8 ? "Sous charge" : "Stable"
                self.stats = String(format:"%.1f Mbit/s  ·  %.1f i/s  ·  %d sautées",speed,fps,lost)
                self.dropped = lost
            }
            self.lastTime = now; self.lastFrames = frames; self.lastBytes = bytes
        }
        enc.failure = { [weak self] error in
            guard let self,self.generation == token else { return }
            self.failed(error,reconnect:self.network)
        }
        Task { @MainActor in
            do {
                for _ in 0..<50 {
                    if Broadcast.shared.window != nil || self.generation != token { break }
                    try await Task.sleep(nanoseconds:100_000_000)
                }
                guard self.generation == token else { return }
                guard let window = Broadcast.shared.window else { throw InputError("Ouvre la fenêtre Programme avec Sortie.") }
                try await enc.start(destination,window:window)
                guard self.generation == token else { enc.stop();return }
                self.lastTime = ProcessInfo.processInfo.systemUptime
                self.watchdog = Timer.scheduledTimer(withTimeInterval:1,repeats:true) { [weak self] _ in
                    guard let self,self.generation == token else { return }
                    if ProcessInfo.processInfo.systemUptime-self.lastTime > 14 {
                        self.failed("Délai de réponse dépassé.",reconnect:self.network)
                    }
                }
            } catch {
                if self.generation == token { self.failed(error.localizedDescription,reconnect:false) }
            }
        }
    }
    private func failed(_ reason:String,reconnect:Bool) {
        closeWorker()
        guard reconnect,active else { stop();message = reason;return }
        attempts += 1
        let interval = min(30,2 * (1 << min(attempts-1,4)))
        message = "Reconnexion dans \(interval) s"
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self,self.active else { return }
                self.connect()
            }
        }
        retry = work
        DispatchQueue.main.asyncAfter(deadline:.now()+Double(interval),execute:work)
    }
    private func closeWorker() {
        generation = UUID()
        watchdog?.invalidate();watchdog = nil
        encoder?.stop();encoder = nil
        sending = false
        stats = ""
    }
    func stop() {
        retry?.cancel();retry = nil
        closeWorker()
        active = false;message = "";since = nil;destination = ""
        Broadcast.shared.updateMaster()
    }
}

final class Broadcast: ObservableObject {
    static let shared = Broadcast()
    let stream = OutputJob(network:true)
    let record = OutputJob(network:false)
    let relay = OutputJob(network:true)
    weak var window:NSWindow?
    @Published var config:PublishPreferences {
        didSet {
            if let data = try? JSONEncoder().encode(config) {
                UserDefaults.standard.set(data,forKey:"machari.publish.v1")
            }
        }
    }
    @Published var panel = false
    @Published var issue:String?
    var profile:PublishProfile { config.profiles[config.selected] }
    private init() {
        if let data = UserDefaults.standard.data(forKey:"machari.publish.v1"),
           let value = try? JSONDecoder().decode(PublishPreferences.self,from:data),
           value.profiles.indices.contains(value.selected) { config = value }
        else { config = PublishPreferences() }
    }
    func updateMaster() {
        AudioDesk.shared.outputQueues([stream,record,relay].filter(\.active).map(\.queue))
    }
    @MainActor func startStream(_ open:OpenWindowAction) {
        do {
            let item = profile
            guard let key = item.readKey() else { panel = true;issue = "Enregistre la clé dans le Trousseau pour ce serveur.";return }
            let destination = try item.destination(key)
            try item.video.validate()
            issue = nil
            open(id:"program")
            stream.start(item.video,to:destination)
        } catch { issue = error.localizedDescription;panel = true }
    }
    @MainActor func startRecord(_ open:OpenWindowAction) {
        do {
            guard let folder = ProductionHost.shared.programFolder ?? config.directory,folder.isFileURL,FileManager.default.isWritableFile(atPath:folder.path) else {
                issue = "Choisis un dossier accessible pour l’enregistrement.";panel = true;return
            }
            let item = config.recording
            try item.validate()
            let fmt = item.format == "matroska" ? "mkv" : item.format
            let stamp = ISO8601DateFormatter().string(from:Date()).replacingOccurrences(of:":",with:"-")
            let url = folder.appendingPathComponent("Machari-\(stamp)-\(UUID().uuidString.prefix(5)).\(fmt)")
            issue = nil
            open(id:"program")
            record.start(item,to:url.path)
            ProductionHost.shared.startProgramReport(url)
        } catch { issue = error.localizedDescription;panel = true }
    }
}

struct ProgramAnchor: NSViewRepresentable {
    final class Anchor:NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window {
                Broadcast.shared.window = window
                window.contentAspectRatio = NSSize(width:16,height:9)
            }
        }
    }
    func makeNSView(context:Context) -> Anchor { Anchor() }
    func updateNSView(_ v:Anchor,context:Context) {}
}

struct BroadcastBar: View {
    @ObservedObject var yt = YouTubeDesk.shared
    @ObservedObject var model = Broadcast.shared
    @ObservedObject var live = Broadcast.shared.stream
    @ObservedObject var rec = Broadcast.shared.record
    let open:OpenWindowAction
    let recording:Bool
    @State private var stop = false
    var body: some View {
        HStack(spacing:8) {
            Button { model.panel = true } label: { Image(systemName:"antenna.radiowaves.left.and.right") }
                .help("Diffusion en direct et enregistrement")
            if !recording {
            Button("Préparer un direct") { yt.panel = true }
            if yt.managed {
                YouTubeStatus()
                if let event = yt.store.history.first {
                    Button { event.copyLink() } label: { Image(systemName:"link") }.help("Copier le lien YouTube")
                }
            }
            Button(live.active ? "Arrêter le direct" : "Démarrer le direct") {
                if live.active { stop = true } else if yt.managed { yt.start(open) } else { model.startStream(open) }
            }.buttonStyle(.borderedProminent).disabled(yt.busy).tint(live.active ? Color.red : Color.blue)
            } else {
            Button { Booth.shared.view = .production } label: { Text("ISO / WAV") }
            Button { if rec.active { rec.stop() } else { model.startRecord(open) } } label: {
                Label(rec.active ? "Stop REC" : "REC",systemImage:rec.active ? "stop.fill":"circle.fill")
                    .foregroundStyle(rec.active ? Color.red : .primary)
            }
            }
            if live.active || rec.active || !live.message.isEmpty || !rec.message.isEmpty {
                VStack(alignment:.leading,spacing:2) {
                    if !recording && (live.active || !live.message.isEmpty) { JobReadout(job:live) }
                    if recording && (rec.active || !rec.message.isEmpty) { JobReadout(job:rec) }
                }
            }
            Spacer(minLength:0)
            if !recording { StudioVitals() }
        }.font(.system(size:11,weight:.medium)).controlSize(.small).padding(.horizontal,12).frame(height:34)
        .background(T.surface)

        .confirmationDialog("Arrêter l’envoi du programme ?",isPresented:$stop) {
            Button("Arrêter le direct",role:.destructive) { if yt.current != nil { yt.stop() } else { live.stop() } }
            Button("Annuler",role:.cancel) {}
        } message: { Text(yt.current != nil ? "Terminer le direct YouTube et conserver la vidéo ? L’enregistrement local continue." : "L’enregistrement local éventuel continue. Vérifie la fin de l’événement dans YouTube Studio.") }
    }
}
struct JobReadout: View {
    @ObservedObject var job:OutputJob
    var body: some View {
        HStack(spacing:6) {
            Text(job.sending ? (job.network ? "● LIVE · envoi":"● REC") : (job.network ? "RTMP":"Fichier"))
                .foregroundStyle(job.sending ? Color.red : .orange).bold()
            if let since = job.since { Text(since,style:.timer).monospacedDigit().fixedSize() }
            Text(job.message).lineLimit(1).help(job.message)
            Text(job.stats).monospacedDigit().lineLimit(1)
        }.help("Débit encodé et images sautées à l’encodage. La publication sur YouTube se vérifie dans Studio.")
    }
}

struct PublishPanel: View {
    @ObservedObject var model = Broadcast.shared
    @ObservedObject var live = Broadcast.shared.stream
    @ObservedObject var rec = Broadcast.shared.record
    @Environment(\.dismiss) var dismiss
    @State private var tab = 0
    @State private var key = ""
    @State private var status = ""
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text("Diffusion en direct").font(.title2.bold())
                Spacer()
                Button("Fermer") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Picker("Sortie",selection:$tab) {
                Text("Direct").tag(0);Text("Enregistrement local").tag(1)
            }.pickerStyle(.segmented).labelsHidden()
            ScrollView {
                VStack(alignment:.leading,spacing:12) {
                    if tab == 0 { profile.disabled(live.active) }
                    else { recording.disabled(rec.active) }
                    Divider()
                    Text("Le programme est rendu en interne. La capture d’un écran ou d’une fenêtre externe requiert une autorisation macOS. Les boutons REC et Direct sont indépendants.")
                        .font(.caption).foregroundStyle(.secondary)
                    if let issue = model.issue { Text(issue).foregroundStyle(.orange) }
                    if !status.isEmpty { Text(status) }
                }.padding(6)
            }
        }.padding(20).frame(width:680,height:630)
    }
    private var profile:some View {
        let current = $model.config.profiles[model.config.selected]
        return VStack(alignment:.leading,spacing:10) {
            HStack {
                Picker("Profil",selection:$model.config.selected) {
                    ForEach(model.config.profiles.indices,id:\.self) { i in Text(model.config.profiles[i].name).tag(i) }
                }
                Button("Nouveau") {
                    model.config.profiles.append(PublishProfile(name:"Destination \(model.config.profiles.count+1)"))
                    model.config.selected = model.config.profiles.count-1
                }
                Button("Supprimer") {
                    let i = model.config.selected
                    model.profile.forget()
                    model.config.selected = 0
                    model.config.profiles.remove(at:i)
                }.disabled(model.config.profiles.count < 2)
            }.onChange(of:model.config.selected) { _,_ in key = "";status = "" }
            TextField("Nom du profil",text:current.name)
            Picker("Service",selection:current.youtube) {
                Text("YouTube Live").tag(true);Text("RTMP / RTMPS personnalisé").tag(false)
            }.onChange(of:model.profile.youtube) { _,value in
                current.server.wrappedValue = value ? "rtmps://a.rtmps.youtube.com/live2" : ""
                key = "";status = ""
            }
            TextField("Serveur sans la clé",text:current.server).disabled(model.profile.youtube)
            HStack {
                SecureField("Clé · saisie masquée",text:$key)
                Button("Enregistrer la clé") {
                    do { try model.profile.store(key);key = "";status = "Clé dans le Trousseau.";model.issue = nil }
                    catch { model.issue = error.localizedDescription }
                }.disabled(key.isEmpty)
                Button("Oublier") { model.profile.forget();key = "";status = "Clé retirée." }
            }
            if model.profile.youtube {
                Link("Ouvrir YouTube Studio pour préparer l’événement et vérifier sa visibilité",destination:URL(string:"https://studio.youtube.com/")!)
                Text("LIVE · envoi indique le transport RTMPS. Seul YouTube Studio confirme la mise en ligne.").font(.caption)
            } else if model.profile.server.hasPrefix("rtmp:") {
                Text("RTMP envoie la clé et le flux en clair. Préfère RTMPS.").foregroundStyle(.orange)
            }
            EncodeForm(options:current.video,network:true)
        }.id(model.profile.id)
    }
    private var recording:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Button("Dossier de destination…") {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true;panel.canChooseFiles = false;panel.canCreateDirectories = true
                    if panel.runModal() == .OK { model.config.directory = panel.url;model.issue = nil }
                }
                Text(model.config.directory?.path ?? "À choisir").lineLimit(2)
            }
            Picker("Conteneur",selection:$model.config.recording.format) {
                Text("MP4").tag("mp4");Text("MOV").tag("mov");Text("MKV").tag("matroska")
            }
            EncodeForm(options:$model.config.recording,network:false)
        }
    }
}
struct EncodeForm: View {
    @Binding var options:EncodeOptions
    let network:Bool
    @State private var message = ""
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            Divider()
            HStack {
                Text("H.264").font(.headline)
                Menu("Préréglages") {
                    ForEach(EncodeOptions.presets.indices,id:\.self) { i in
                        Button(EncodeOptions.presets[i].0) { options.preset(i) }
                    }
                }.fixedSize()
                Text("Paramètres personnalisables").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Picker("Format",selection:$options.height) {
                    ForEach([720,1080,1440,2160],id:\.self) { Text("\($0)p").tag($0) }
                }
                Picker("Cadence",selection:$options.fps) {
                    ForEach([25,30,50,60],id:\.self) { Text("\($0) i/s").tag($0) }
                }
                Picker("Profil",selection:$options.profile) {
                    Text("High").tag("high");Text("Main").tag("main")
                }
            }
            HStack {
                Picker("Encodeur",selection:$options.hardware) {
                    Text("Apple VideoToolbox").tag(true);Text("Logiciel x264").tag(false)
                }
                if !options.hardware {
                    Picker("Qualité",selection:$options.quality) {
                        ForEach(["ultrafast","veryfast","fast","medium"],id:\.self) { Text($0).tag($0) }
                    }
                }
            }
            HStack {
                Text("kbit/s");TextField("Débit",value:$options.bitrate,format:.number).frame(width:84)
                Picker("Débit",selection:$options.constant) { Text("CBR").tag(true);Text("Variable").tag(false) }.labelsHidden()
                Stepper("Images clés · \(options.interval) s",value:$options.interval,in:1...4)
            }
            Divider()
            Text("Master · AAC").font(.headline)
            HStack {
                Picker("kbit/s",selection:$options.audioRate) {
                    ForEach([96,128,160,192,256,320],id:\.self) { Text("\($0)").tag($0) }
                }
                Picker("Fréquence",selection:$options.sampleRate) { Text("44,1 kHz").tag(44100);Text("48 kHz").tag(48000) }
                Picker("Canaux",selection:$options.stereo) { Text("Stéréo").tag(true);Text("Mono").tag(false) }
            }
            HStack {
                Button("Vérifier l’encodeur") {
                    do { try ProgramEncoder.check(options,network:network); message = "Encodeur disponible" }
                    catch { message = error.localizedDescription }
                }
                Text(message).font(.caption)
            }
        }.onChange(of:options) { _,_ in message = "" }
    }
}
