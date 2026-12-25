import MachariSuite
import SwiftUI
import CueATEM
import CoreImage

func safeName(_ text:String) -> String {
    String(text.prefix(56).map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "_" })
}
func productionStamp() -> String {
    ISO8601DateFormatter().string(from:Date()).replacingOccurrences(of:":",with:"-")+"-"+UUID().uuidString.prefix(8)
}
struct Production:Codable,Identifiable {
    var id = UUID(), name = "Nouvelle production", place = "", date = Date()
    var folder:URL?
    var profiles = [String:[String]]()
}
private final class ProductionPipe {
    let sink:FileHandle
    let writer = DispatchQueue(label:"machari.collaboration")
    let available = DispatchSemaphore(value:1)
    let sound = DispatchSemaphore(value:2)
    init(_ sink:FileHandle){
        self.sink = sink
        _ = fcntl(sink.fileDescriptor,F_SETNOSIGPIPE,1)
    }
    func send(_ value:YMap,transient:Bool = false) {
        let gate = value["pcm"] != nil ? sound : available
        if transient && gate.wait(timeout:.now()) != .success { return }
        writer.async {
            defer {if transient {gate.signal()} }
            guard JSONSerialization.isValidJSONObject(value),var data = try? JSONSerialization.data(withJSONObject:value) else {return}
            data.append(10)
            do {try self.sink.write(contentsOf:data)} catch {return}
        }
    }
}

@MainActor final class ProductionHost:ObservableObject {
    static let shared = ProductionHost()
    static let standard = ["Administrateur","Réalisateur","Habillage","Son","Enregistrement","Observateur","Live Text","Régisseur général"]
    @Published var productions = (try? JSONDecoder().decode([Production].self,from:UserDefaults.standard.data(forKey:"machari.productions") ?? Data())) ?? [Production()] {
        didSet {if !testing {UserDefaults.standard.set(try? JSONEncoder().encode(productions),forKey:"machari.productions")}}
    }
    private var testing = false
    @Published var index = 0
    @Published var running = false
    @Published var message = ""
    @Published var url = ""
    @Published var fingerprint = ""
    @Published var certificate = ""
    @Published var code = ""
    @Published var until = Date()
    @Published var users = [YMap]()
    @Published var recent = [YMap]()
    @Published var stats = ""
    @Published var worker:YMap = [:]
    @Published var relayID = ""
    private var wavStart:Date?
    private var freeGB:Double?
    private var networkMbps:Double?
    @Published var wav = false
    @Published var mode = "post"
    @Published var bits = 24
    @Published var excluded = Set<String>()
    @Published var fps = 3
    private var discovery:NetService?
    private var process:Process?
    private var pipe:ProductionPipe?
    private var timer:Timer?
    private var opener:OpenWindowAction?
    private var tileIndex = 0
    private var lastFrame = 0.0
    private let audio = ProductionAudio()
    private let monitor = PCMQueue()
    private var cpu = clock()
    private var sampled = Date()
    private var perf = ""
    private let bus = StudioBus.shared
    private let graphics = OperatorGraphics()
    private let art = Artwork.shared
    private let desk = AudioDesk.shared
    private let output = Broadcast.shared
    var production:Production {productions[index]}
    func startProgramReport(_ filename:URL) {
        guard let dir = production.folder,running else {return}
        let report = dir.appendingPathComponent("Journaux/"+filename.lastPathComponent+".json")
        let start = Date()
        let job = output.record
        Task {
            var skipped = 0
            var first:Date?
            while job.active {
                if first == nil {first = job.since}
                skipped = max(skipped,job.dropped)
                try? await Task.sleep(nanoseconds:200_000_000)
            }
            var info:YMap = ["file":filename.lastPathComponent,"startRequestedUTC":start.timeIntervalSince1970,
                             "endUTC":Date().timeIntervalSince1970,"dropped":skipped,"message":job.message]
            if let first {info["firstReportUTC"] = first.timeIntervalSince1970}
            do {try JSONSerialization.data(withJSONObject:info).write(to:report,options:.atomic)}
            catch {message = "Écriture du rapport Program impossible"}
        }
    }
    var programFolder:URL? {running ? production.folder?.appendingPathComponent("Program") : nil}
    var sources:[StudioInput] {
        Booth.shared.ptz.cameras.map(StudioInput.camera) + bus.clips.map(StudioInput.clip) + Shelf.shared.inputs + art.scenes.map(StudioInput.scene)
    }
    func save() throws {
        guard let dir = production.folder else {throw InputError("Choisir un dossier")}
        for name in ["Caméras ISO","Audio multipiste","Program","Graphismes","Journaux"] {
            try FileManager.default.createDirectory(at:dir.appendingPathComponent(name),withIntermediateDirectories:true)
        }
        try JSONEncoder().encode(production).write(to:dir.appendingPathComponent("production.json"),options:.atomic)
        try ProjectStore.shared.write(dir.appendingPathComponent("studio.json"))
    }
    func start(_ ip:String,open:OpenWindowAction?) {
        guard !running,let folder = production.folder else {return}
        do {
            if !FileManager.default.fileExists(atPath:folder.appendingPathComponent("studio.json").path) {try save()}
            guard FileManager.default.isWritableFile(atPath:folder.path) else {throw InputError("Stockage inaccessible")}
            var resource = Bundle.main.url(forResource:"server",withExtension:"py",subdirectory:"Production")
            #if DEBUG
            if testing {resource = URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("Tools/Production/server.py")}
            #endif
            guard let script = resource else {throw InputError("Service absent. Relancer build.sh.")}
            let job = Process(), input = Pipe(),output = Pipe()
            job.executableURL = URL(fileURLWithPath:"/usr/bin/python3")
            job.arguments = ["-I","-u",script.path]
            job.environment = ["PATH":"/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin","HOME":NSHomeDirectory()]
            job.standardInput = input; job.standardOutput = output
            job.terminationHandler = { [weak self] task in
                DispatchQueue.main.async {
                    guard self?.process === task else {return}
                    self?.stop();self?.message = "Service arrêté · vérifier IP, port 8765, Python 3 et OpenSSL"
                }
            }
            try job.run()
            process = job; running = true; opener = open; message = ""
            let bridge = ProductionPipe(input.fileHandleForWriting)
            pipe = bridge
            bridge.send(["port":testing ? 0 : 8765,"host":ip,"name":production.name,"profiles":production.profiles,"folder":folder.path])
            DispatchQueue.global(qos:.userInitiated).async {
                var buffer = Data()
                while true {
                    let data = output.fileHandleForReading.availableData
                    if data.isEmpty {break}
                    buffer.append(data)
                    while let i = buffer.firstIndex(of:10) {
                        let line = Data(buffer[..<i]); buffer.removeSubrange(...i)
                        guard let packet = try? JSONSerialization.jsonObject(with:line) as? YMap else {continue}
                        DispatchQueue.main.async { [weak self] in
                            guard self?.process === job else {return}
                            self?.receive(packet)
                        }
                    }
                }
            }
            audio.fault = { [weak self] text in DispatchQueue.main.async { self?.message = text } }
            desk.setTaps(["monitor":monitor])
            timer = Timer.scheduledTimer(withTimeInterval:0.1,repeats:true) { [weak self] _ in
                MainActor.assumeIsolated {self?.tick()}
            }
        } catch { message = error.localizedDescription }
    }
    func toggleRelay() {
        if output.relay.active { output.relay.stop();relayID = "";return }
        guard let open = opener,let user = users.first(where:{$0.str("id")==worker.str("id") && $0["online"] as? Bool == true}),
              user.str("kind")=="ISO",worker["program"] as? Bool == true else {message = "Aucun récepteur Program connecté";return}
        let address = user.str("ip")
        var ip = in_addr()
        guard inet_pton(AF_INET,address,&ip)==1 else {return}
        do {
            let video = output.config.recording
            try video.validate()
            open(id:"program")
            relayID = user.str("id")
            output.relay.start(video,to:"rtmp://"+address+":19350/machari/program")
        } catch {message = error.localizedDescription}
    }
    func finishWrites() { audio.queue.sync {} }
    func stop() {
        guard running else {return}
        discovery?.stop();discovery = nil
        Suite.shared.disconnected([])
        graphics.reset()
        if output.relay.active {output.relay.stop()}
        relayID = "";worker = [:]
        desk.setTaps([:]); audio.stop(); wav = false; wavStart = nil
        timer?.invalidate();timer = nil
        let job = process; process = nil
        if job?.isRunning == true { job?.terminate() }
        pipe = nil; running = false; users = []; url = ""; code = ""; stats = ""; recent = []
    }
    func admin(_ op:String,id:String = "",roles:[String] = [],key:String = "") {
        if op=="kick" && id==relayID && output.relay.active {output.relay.stop();relayID = ""}
        pipe?.send(["op":op,"id":id,"roles":roles,"key":key])
    }
    func audioRecord(_ on:Bool) throws {
        guard running,let dir = production.folder,on != wav else {throw InputError("État WAV modifié")}
        if on {
            let tracks = desk.tracks.filter{!excluded.contains($0.id)}
            guard !tracks.isEmpty else {throw InputError("Sélectionner au moins une piste")}
            var taps = try audio.start(folder:dir,tracks:tracks,mode:mode,bits:bits)
            taps["monitor"] = monitor
            desk.setTaps(taps)
        } else {desk.setTaps(["monitor":monitor]);audio.stop()}
        wavStart = on ? Date() : nil
        wav = on
    }
    private func receive(_ d:YMap) {
        if d["used"] as? String == code {code = ""}
        if let value = d["url"] as? String {url = value; fingerprint = d.str("fingerprint");certificate = d.str("cert")
            if !testing,let ip = URL(string:value)?.host,ip != "127.0.0.1" {
                let service = NetService(domain:"local.",type:"_machari._tcp.",name:Host.current().localizedName ?? "Machari Broadcast",port:8765)
                service.setTXTRecord(NetService.data(fromTXTRecord:["ip":Data(ip.utf8)]))
                discovery = service;service.publish()
            }
        }
        if let value = d["code"] as? String {code = value;until = Date().addingTimeInterval(300)}
        if let error = d["error"] as? String {message = error}
        if let roster = d["users"] as? [YMap] {
            worker = d.obj("worker")
            if output.relay.active && (worker.str("id") != relayID || worker["online"] as? Bool != true || worker["program"] as? Bool != true) {
                output.relay.stop();relayID = ""
            }
            Suite.shared.disconnected(Set(roster.filter{$0["online"] as? Bool == true && $0["text"] as? Bool == true}.map{$0.str("id")}))
            users = roster; recent = d["events"] as? [YMap] ?? []
            let bytes = (d["bytes"] as? Double ?? 0)*8/1e6,free = (d["free"] as? Double ?? 0)/1e9
            freeGB = free; networkMbps = bytes
            stats = String(format:"%.2f Mbit/s sortants · %.1f Go libres",bytes,free)+" · "+perf
            if free < 5 {message = "Stockage faible"}
        }
        if let ticket = d["ticket"] as? String {
            do {
                guard (d["until"] as? Double ?? 0)>Date().timeIntervalSince1970 else {throw InputError("Commande expirée")}
                try execute(d.obj("command"))
                pipe?.send(["ack":ticket])
            } catch {pipe?.send(["ack":ticket,"error":error.localizedDescription])}
        }
    }
    private func slot(_ i:Int)->String { (art.pending[i] ?? art.onAir[i]?.id)?.uuidString ?? "" }
    private func execute(_ d:YMap) throws {
        let op = d.str("op"),id = d.str("id"),yt = YouTubeDesk.shared
        let conflict = InputError("État modifié ou commande indisponible")

        switch op {
        case "textCue","runCue","readyCue":
            guard Suite.shared.command(d) else {throw conflict}
            if op=="textCue",d.str("task")=="send"{Suite.shared.remoteOwner = d.str("operatorID")}
        case "scene":
            guard !bus.fading,d.str("before")==bus.preview?.id.uuidString ?? "",let n = d["layout"] as? Int,
                  n >= 0,n<Composition.layouts.count-1,let ids = d["sources"] as? [String],ids.count<=4 else {throw conflict}
            let pool = sources.filter { if case .scene = $0 {return false}; return true }
            let picked = ids.compactMap { key in pool.first { $0.id.uuidString==key } }
            var scene = Composition.layout(n,sources:picked)
            guard picked.count>=scene.layers.count,art.scenes.count<256 else {throw conflict}
            let name = String(d.str("name").prefix(55))
            if !name.isEmpty {scene.name = name}
            art.scenes.append(scene)
            bus.preview = .scene(scene)
        case "preview":
            guard !bus.fading,d.str("before")==bus.preview?.id.uuidString ?? "",let src = sources.first(where:{$0.id.uuidString==id}) else {throw conflict}
            bus.preview = src
        case "take","rehearse":
            guard !bus.fading,bus.rehearsal == nil,id == bus.preview?.id.uuidString ?? "",d.str("before")==bus.live?.id.uuidString ?? "",
                  let style = TakeStyle(rawValue:d.str("style")),let duration = d["duration"] as? Double,(0.1...10).contains(duration),
                  style == .black || (bus.preview != nil && bus.preview?.id != bus.live?.id) else {throw conflict}
            var effect = bus.fx;effect.style = style;effect.duration = duration
            bus.begin(effect,test:op=="rehearse")
        case "nudge":
            guard let camera = Booth.shared.ptz.cameras.first(where:{$0.id.uuidString==id}),
                  let dir = d["value"] as? Int,(0...5).contains(dir) else {throw conflict}
            let ptz = Booth.shared.ptz
            if dir<4 {
                ptz.drive(x:dir==0 ? -0.5:dir==1 ? 0.5:0,y:dir==2 ? 0.5:dir==3 ? -0.5:0,camera:camera.id)
            } else {ptz.zoom(dir==4 ? 0.4 : -0.4,camera:camera.id)}
            DispatchQueue.main.asyncAfter(deadline:.now()+0.22) {
                if dir<4 {ptz.stopDrive(camera:camera.id)} else {ptz.zoom(0,camera:camera.id)}
            }
        case "preset":
            guard let camera = Booth.shared.ptz.cameras.first(where:{$0.id.uuidString==id}),let n = d["value"] as? Int,(1...99).contains(n) else {throw conflict}
            Booth.shared.ptz.recall(n,camera:camera.id)
        case "connection":
            guard let t = desk.tracks.first(where:{$0.id==id}),["mic","network"].contains(t.kind),
                  let on = d["on"] as? Bool,on != desk.running(id) else {throw conflict}
            desk.toggle(t)
        case "mix":
            guard let i = desk.tracks.firstIndex(where:{$0.id==id}), let v = d["value"] as? Double, v.isFinite else {throw conflict}
            var t = desk.tracks[i]
            let key = d.str("key")
            guard let before = d["before"] as? Double,abs((mixValues(t)[key] ?? -999)-before)<0.0001 else {throw conflict}
            let value = Float(v)
            switch key {
            case "volume": t.volume = max(0,min(1,value))
            case "gain": t.gain = max(-24,min(24,value))
            case "pan": t.pan = max(-1,min(1,value))
            case "low": t.low = max(-12,min(12,value))
            case "mid": t.mid = max(-12,min(12,value))
            case "high": t.high = max(-12,min(12,value))
            case "threshold": t.threshold = max(-60,min(0,value))
            case "ratio": t.ratio = max(1,min(20,value))
            case "gate": t.gate = max(-80,min(0,value))
            case "ceiling": t.ceiling = max(-20,min(0,value))
            case "delay": t.delay = Int(max(0,min(2000,v)))
            case "mute": t.mute = v == 1
            case "solo": guard t.kind != "main" else {throw conflict}; t.solo = v == 1
            case "afv": guard t.camera != nil else {throw conflict}; t.afv = v == 1
            case "cue": t.cue = v == 1
            case "mono": guard t.kind != "mic" || !desk.running(id) else {throw conflict}; t.mono = v == 1
            default: throw conflict
            }
            desk.tracks[i] = t
        case "clear","extend","restart":
            guard let i = d["slot"] as? Int,art.onAir.indices.contains(i),d.str("before")==slot(i) else {throw conflict}
            if op=="clear" {
                if art.pending[i] != nil {art.cancelPending(i)} else {art.clear(i)}
            } else {
                guard let g = art.onAir[i],art.deadlines[i] != nil else {throw conflict}
                if op=="restart" {art.schedule(i,seconds:g.duration)} else {art.extend(i,seconds:10)}
            }
        case "title","pretitle","saveTitle","newTitle","duplicateTitle","deleteTitle","favorite":
            try graphics.apply(d)
        case "program":
            guard let open = opener else {throw conflict}
            guard let on = d["on"] as? Bool,on != output.record.active else {throw conflict}
            if on {output.startRecord(open); if !output.record.active {throw conflict}} else {output.record.stop()}
        case "wavSettings":
            guard !wav,let nextBits = d["bits"] as? Int,[16,24].contains(nextBits),
                  ["raw","post","both"].contains(d.str("mode")),
                  let ids = d["ids"] as? [String],!ids.isEmpty,
                  let before = d["before"] as? [String],before == selectedTracks,
                  d["previousBits"] as? Int == bits,d.str("previousMode")==mode else {throw conflict}
            let known = Set(desk.tracks.map(\.id))
            guard Set(ids).isSubset(of:known) else {throw conflict}
            bits = nextBits; mode = d.str("mode"); excluded = known.subtracting(ids)
        case "wav":
            guard let on = d["on"] as? Bool else {throw conflict}
            try audioRecord(on)
        case "startLive","stopLive":
            guard let open = opener,!yt.busy,let e = yt.current,e.id==id,e.state != "created" else {throw conflict}
            if op=="startLive" && !output.stream.active {yt.start(open)}
            else if op=="stopLive" {yt.stop()} else {throw conflict}
        default: throw conflict
        }
    }
    private func mixValues(_ t:Strip)->[String:Double] {
        ["volume":Double(t.volume),"gain":Double(t.gain),"pan":Double(t.pan),"low":Double(t.low),"mid":Double(t.mid),"high":Double(t.high),
         "threshold":Double(t.threshold),"ratio":Double(t.ratio),"gate":Double(t.gate),"ceiling":Double(t.ceiling),"delay":Double(t.delay),
         "mute":t.mute ? 1:0,"solo":t.solo ? 1:0,"mono":t.mono ? 1:0,"cue":t.cue ? 1:0,"afv":t.afv ? 1:0]
    }
    private var selectedTracks:[String] { desk.tracks.map(\.id).filter{!excluded.contains($0)} }
    private func tick() {
        let samples = monitor.drain().0
        guard users.contains(where:{$0["online"] as? Bool == true && $0.str("kind")=="web"}) else {return}
        if !samples.isEmpty && users.contains(where:{$0["audio"] as? Bool == true}) {
            let pcm = stride(from:0,to:samples.count,by:3).map { i -> Int16 in
                let v = (samples[i].x+samples[i].y)*0.5
                return v.isFinite ? Int16(max(-1,min(1,v))*32767) : 0
            }
            pipe?.send(["pcm":pcm.withUnsafeBytes {Data($0).base64EncodedString()}],transient:true)
        }
        let now = ProcessInfo.processInfo.systemUptime
        guard now-lastFrame >= 1/Double(fps)-0.02 else {return}
        lastFrame = now
        let elapsed = Date().timeIntervalSince(sampled)
        if elapsed>=1 {
            var info = mach_task_basic_info()
            var size = mach_msg_type_number_t(MemoryLayout.size(ofValue:info)/4)
            let result = withUnsafeMutablePointer(to:&info) {p in p.withMemoryRebound(to:integer_t.self,capacity:Int(size)) {
                task_info(mach_task_self_,task_flavor_t(MACH_TASK_BASIC_INFO),$0,&size)
            }}
            let mem = result==KERN_SUCCESS ? String(info.resident_size/1048576)+" Mo" : "—"
            perf = "CPU \(Int(Double(clock()-cpu)*100/Double(CLOCKS_PER_SEC)/elapsed))% · GPU \(StudioVitals.gpu()) · RAM "+mem
            cpu = clock();sampled = Date()
        }
        let yt = YouTubeDesk.shared
        var state:YMap = ["live":bus.live?.id.uuidString ?? "","preview":bus.preview?.id.uuidString ?? "",
            "programName":bus.live.map(Shelf.shared.name) ?? "Noir","previewName":bus.preview.map(Shelf.shared.name) ?? "—",
            "record":output.record.active,"wav":wav,"stream":output.stream.active,"youtube":yt.phase,"health":yt.health,
            "stats":perf+" · "+output.stream.stats+" · "+output.record.stats+" "+output.record.message,
            "event":yt.current?.id ?? "","visibility":yt.current?.visibility ?? "","effects":TakeStyle.allCases.filter{$0 != .stinger || bus.fx.sting != nil}.map(\.rawValue)]
        let opt = output.config.recording
        var capture:YMap = ["bits":bits,"mode":mode,"ids":selectedTracks,
            "tracks":desk.tracks.map {["id":$0.id,"name":$0.name]},
            "format":opt.format,"height":opt.height,"fps":opt.fps,"bitrate":opt.bitrate,
            "codec":opt.hardware ? "VideoToolbox":"x264","relay":output.relay.sending]
        capture["free"] = freeGB
        capture["wavSince"] = wavStart?.timeIntervalSince1970
        state.merge(Suite.shared.remoteState()){_,new in new}
        state["capture"] = capture
        state["hostPerformance"] = perf
        state["network"] = networkMbps
        state["streamStats"] = output.stream.stats
        state["recordStats"] = output.record.stats
        state["recordMessage"] = output.record.message
        state["dropped"] = output.record.dropped
        state["sending"] = output.stream.sending
        state["writing"] = output.record.sending
        if output.record.active {state["recordSince"] = output.record.since?.timeIntervalSince1970}
        if output.stream.active {state["streamSince"] = output.stream.since?.timeIntervalSince1970}
        state["rehearsal"] = bus.rehearsal != nil
        state["fading"] = bus.fading
        state["layouts"] = Array(Composition.layouts.dropLast())
        state["quality"] = VideoProfile.shared.lastRate
        state["sources"] = sources.map { s -> YMap in
            var data:YMap = ["id":s.id.uuidString,"name":Shelf.shared.name(s)]
            if case .camera = s {data["camera"] = true}
            if case .scene = s {data["scene"] = true}
            return data
        }
        state["tracks"] = desk.tracks.map { t -> YMap in
            let peak = desk.lane(t.id).samplePeak()
            let measured:Float = peak.isFinite ? peak : 0
            return ["id":t.id,"name":t.name,"mix":mixValues(t),"peak":measured,"kind":t.kind,
                    "running":desk.running(t.id),"camera":t.camera != nil]
        }
        let tracks = state["tracks"] as? [YMap] ?? []
        state["masterPeak"] = tracks.first{$0.str("kind")=="main"}?["peak"]
        if users.contains(where:{$0["graphics"] as? Bool == true && $0["online"] as? Bool == true}) {
            graphics.snapshot(&state) { images in pipe?.send(["pictures":images]) }
        }
        state["slots"] = art.onAir.indices.map { i -> YMap in
            ["id":slot(i),"pending":art.pending[i] != nil,"text":art.onAir[i]?.title ?? (art.pending[i] == nil ? "Libre":"En attente"),"left":max(0,Int(art.deadlines[i]?.timeIntervalSinceNow ?? 0))]
        }
        var frames = ["program":jpeg(ProgramPicture())]
        if users.contains(where:{$0["preview"] as? Bool == true}) {
            if let run = bus.rehearsal { frames["preview"] = jpeg(TransitionPicture(run:run)) }
            else { frames["preview"] = jpeg(ZStack { StudioPicture(source:bus.preview); PreviewGraphic() }) }
        }
        var tiles = [String:String]()
        if users.contains(where:{$0["video"] as? Bool == true && $0["online"] as? Bool == true}) {
            let inputs = sources
            for _ in 0..<min(2,inputs.count) {
                let src = inputs[tileIndex % inputs.count]
                tileIndex = (tileIndex+1) % inputs.count
                tiles[src.id.uuidString] = jpeg(StudioPicture(source:src,tile:true),width:160)
            }
        }
        pipe?.send(["state":state,"frames":frames,"tiles":tiles],transient:true)
    }
    #if DEBUG
    func integration(_ dir:URL) {
        testing = true
        Suite.shared.seedChecks()
        productions = [Production(name:"Validation",folder:dir)]
        art.scenes = [Composition(name:"Plan test",layers:[Graphic(name:"Fond",kind:.box,accent:"#12b6ae")])]
        start("127.0.0.1",open:nil)
        Task {
            for _ in 0..<100 {
                if !url.isEmpty {break}
                try? await Task.sleep(nanoseconds:100_000_000)
            }
            guard !url.isEmpty else {print("Serveur indisponible",message);exit(1)}
            var invitations = [String]()
            for role in ["Administrateur","Observateur","Habillage","Réalisateur","Son","Enregistrement","Live Text","Régisseur général"] {
                code = ""
                admin("invite",roles:[role])
                for _ in 0..<50 {
                    if !code.isEmpty {break}
                    try? await Task.sleep(nanoseconds:100_000_000)
                }
                invitations.append(code)
            }
            let payload:YMap = ["url":url,"codes":invitations,"cert":certificate,"fingerprint":fingerprint]
            try! JSONSerialization.data(withJSONObject:payload).write(to:dir.appendingPathComponent("test.json"),options:.atomic)
            for _ in 0..<1400 {
                if FileManager.default.fileExists(atPath:dir.appendingPathComponent("finished").path) {break}
                try? await Task.sleep(nanoseconds:100_000_000)
            }
            let metal = MetalProgram.shared
            let previous = metal.rendered
            let renderer = ProgramRender(width:384,height:216)
            let output = renderer.render()
            precondition(output != nil)
            bus.preview = .scene(Composition(name:"Plan suivant",layers:[Graphic(name:"Autre",kind:.box)]))
            bus.scrub(0.5)
            let fade = renderer.render()
            precondition(fade != nil && (!metal.available || metal.rendered >= previous+2))
            print("Metal · images calculées",metal.rendered-previous)
            let ok = bus.live?.name == "Plan test" && desk.tracks.first?.mute == true && art.onAir[0]?.title=="TEST"
            stop()
            exit(ok ? 0:1)
        }
    }
    #endif
    private func jpeg<V:View>(_ view:V,width:CGFloat = 384)->String {
        let r = ImageRenderer(content:view.booth().environment(\.exportingProgram,true).frame(width:width,height:width*9/16).background(Color.black))
        guard let image = r.cgImage else {return ""}
        return NSBitmapImageRep(cgImage:image).representation(using:.jpeg,properties:[.compressionFactor:0.48])?.base64EncodedString() ?? ""
    }
}
