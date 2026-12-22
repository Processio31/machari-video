import SwiftUI
import CoreImage

struct YChannel:Codable,Identifiable { var id:String;var name:String;var logo:String }
struct YDraft:Codable,Identifiable {
    var id = UUID(), name = "Nouveau modèle", channel = "", title = "Direct du {date}", description = "", privacy = "private"
    var kids:Bool?, synthetic = false, embed = false, archive = true, dvr = true, latency = "normal"
    var category = "22", language = "fr", tags = "", photo:URL?, scheduled = false, date = Date()
    var video = EncodeOptions()
    func fresh() -> Self {
        var d = self
        d.id = UUID()
        d.title = title.replacingOccurrences(of:"{date}",with:(scheduled ? date : Date()).formatted(date:.numeric,time:.omitted))
        return d
    }
}
struct YEvent:Codable,Identifiable {
    var id:String, draft:YDraft, stream = "", state = "created", start:Date? = nil, end:Date? = nil, viewers = "", created = Date()
    var url:URL { URL(string:"https://www.youtube.com/watch?v="+id)! }
}
struct YStore:Codable {
    var channels:[YChannel] = [],templates:[YDraft] = [],history:[YEvent] = []
    var preferred:UUID?,pending = false,managed = false,creating = false
}
@MainActor final class YouTubeDesk:ObservableObject {
    static let shared = YouTubeDesk()
    @Published var store:YStore { didSet { if let bytes = try? JSONEncoder().encode(store) { UserDefaults.standard.set(bytes,forKey:"machari.yt") } } }
    @Published var draft = YDraft()
    @Published var panel = false
    @Published var busy = false
    @Published var phase = ""
    @Published var health = ""
    @Published var warning = ""
    @Published var log:[String] = []
    private var token = "",owner = "", expires = Date.distantPast
    private var task:Task<Void,Never>?
    var current:YEvent? { store.pending ? store.history.first : nil }
    var managed:Bool { store.managed || store.pending }
    init() {
        let saved = (try? JSONDecoder().decode(YStore.self,from:UserDefaults.standard.data(forKey:"machari.yt") ?? Data())) ?? YStore()
        store = saved
        draft = saved.templates.first { $0.id == saved.preferred } ?? saved.history.first?.draft ?? YDraft()
        if saved.pending { phase = "À reprendre" }
    }
    func perform(_ action:@escaping @MainActor () async throws -> Void) {
        guard !busy else {return}
        busy = true
        Task {
            defer { busy = false }
            do { try await action() } catch { failure(error) }
        }
    }
    func failure(_ e:Error) {
        phase = "Erreur"
        let text = (e as? InputError)?.errorDescription ?? "Connexion indisponible ou réponse Google incorrecte."
        warning = text
        log.insert(Date().formatted()+" · "+text,at:0)
        log = Array(log.prefix(60))
    }
    func disconnect(_ id:String) {
        do {
            try GoogleLive.save(id,nil)
            token = ""; expires = .distantPast
            store.channels.removeAll { $0.id == id }
            if draft.channel == id { draft.channel = "" }
        } catch { failure(error) }
    }
    @Published var configureClient = false
    func installClient(_ id:String,_ secret:String) {
        guard let client = GoogleLive.desktopClient(id,secret) else {
            warning = "Vérifie l’identifiant et le secret du client Google de bureau."
            return
        }
        do {
            try GoogleLive.save(GoogleLive.applicationAccount,client)
            configureClient = false
            warning = ""
            connect()
        } catch { failure(error) }
    }
    func connect() {
        guard !busy, !Broadcast.shared.stream.active else {return}
        guard let client = GoogleLive.bundledClient ?? (try? GoogleLive.load(GoogleLive.applicationAccount)) else {
            configureClient = true
            return
        }
        phase = "Autorisation dans le navigateur"
        warning = ""
        perform {
            var c = try await GoogleLive.authorize(client)
            let data = try await GoogleLive.api(c.str("access_token"),"channels",["part":"snippet","mine":"true"])
            c["access_token"] = nil
            guard let row = data.rows.first,!row.str("id").isEmpty else {throw InputError("Aucune chaîne YouTube associée.")}
            let id = row.str("id"),info = row.obj("snippet")
            try GoogleLive.save(id,c)
            self.store.channels.removeAll { $0.id == id }
            self.store.channels.append(YChannel(id:id,name:info.str("title"),logo:info.obj("thumbnails").obj("default").str("url")))
            self.draft.channel = id; self.store.managed = true;self.expires = .distantPast
            self.phase = "Chaîne connectée"; self.warning = ""
        }
    }
    func auth(_ id:String) async throws -> String {
        if owner == id && expires > Date() { return token }
        let c = try GoogleLive.load(id)
        let r = try await GoogleLive.exchange(c,["grant_type":"refresh_token","refresh_token":c.str("refresh_token")])
        token = r.str("access_token");owner = id;expires = Date().addingTimeInterval(3200)
        return token
    }
    func prepare() async throws {
        guard !store.pending,!store.creating else {throw InputError("Vérifie l’événement précédent avant une nouvelle création.")}
        let d = draft.fresh()
        guard let kids = d.kids,!d.title.isEmpty,d.title.count <= 100,d.description.utf8.count <= 5000,
              !d.channel.isEmpty,!d.scheduled || d.date > Date(),d.video.constant,
              !(d.latency == "ultraLow" && d.video.height > 1080) else {throw InputError("Vérifie chaîne, titre, audience, date, CBR et latence.")}
        try d.video.validate()
        try ProgramEncoder.check(d.video,network:true)
        if let file = d.photo { guard let data = try? Data(contentsOf:file),data.count <= 2000000 else {throw InputError("Miniature absente ou supérieure à 2 Mo.")} }
        let t = try await auth(d.channel)
        _ = try await GoogleLive.api(t,"liveBroadcasts",["part":"id","mine":"true","maxResults":"1"])
        phase = "Création";warning = "";health = ""
        let snippet:YMap = ["title":d.title,"description":d.description,"scheduledStartTime":ISO8601DateFormatter().string(from:d.scheduled ? d.date:Date().addingTimeInterval(30))]
        let status:YMap = ["privacyStatus":d.privacy,"selfDeclaredMadeForKids":kids]
        let content:YMap = ["enableEmbed":d.embed,"enableDvr":d.dvr,"recordFromStart":d.archive,"latencyPreference":d.latency,"enableAutoStart":false,"enableAutoStop":false,"monitorStream":["enableMonitorStream":false]]
        store.creating = true
        let r = try await GoogleLive.api(t,"liveBroadcasts",["part":"snippet,status,contentDetails"],"POST",["snippet":snippet,"status":status,"contentDetails":content])
        guard !r.str("id").isEmpty else { throw InputError("Identifiant non reçu. Vérifier YouTube avant toute nouvelle tentative.") }
        var next = store
        next.history.insert(YEvent(id:r.str("id"),draft:d),at:0)
        next.pending = true;next.creating = false;next.managed = true
        store = next
        try await bind()
    }
    func bind() async throws {
        guard let e = current else {return}
        let d = e.draft,t = try await auth(d.channel)
        var snippet:YMap = ["title":d.title,"description":d.description,"categoryId":d.category,"tags":d.tags.split(separator:",").map { $0.trimmingCharacters(in:.whitespaces) }]
        if !d.language.isEmpty { snippet["defaultLanguage"] = d.language }
        let status:YMap = ["privacyStatus":d.privacy,"selfDeclaredMadeForKids":d.kids ?? false,"containsSyntheticMedia":d.synthetic,"embeddable":d.embed]
        _ = try await GoogleLive.api(t,"videos",["part":"snippet,status"],"PUT",["id":e.id,"snippet":snippet,"status":status])
        if let url = d.photo { _ = try await GoogleLive.api(t,"thumbnails/set",["videoId":e.id,"uploadType":"media"],"POST",photo:try Data(contentsOf:url)) }
        if e.stream.isEmpty {
            let r = try await GoogleLive.api(t,"liveStreams",["part":"snippet,cdn,contentDetails"],"POST",["snippet":["title":d.title],"cdn":["ingestionType":"rtmp","frameRate":"variable","resolution":"variable"],"contentDetails":["isReusable":false]])
            guard !r.str("id").isEmpty else {throw InputError("Flux absent")}
            store.history[0].stream = r.str("id")
        }
        _ = try await GoogleLive.api(t,"liveBroadcasts/bind",["id":e.id,"streamId":store.history[0].stream,"part":"id,contentDetails"],"POST")
        store.history[0].state = "ready"; phase = "Prêt"
    }
    func releasePreparation() {
        perform {
            guard let e = self.current, !Broadcast.shared.stream.active else {return}
            let token = try await self.auth(e.draft.channel)
            let result = try await GoogleLive.api(token,"liveBroadcasts",["part":"status","id":e.id])
            let state = result.rows.first?.obj("status").str("lifeCycleStatus")
            guard state == nil || state == "ready" || state == "created" || state == "complete" else {
                throw InputError("Termine le direct en cours avant de changer d’événement.")
            }
            self.store.history[0].state = state ?? "Introuvable"
            self.store.pending = false
            self.phase = "Préparation fermée"
            self.warning = ""
        }
    }
    func start(_ open:OpenWindowAction) {
        guard !Broadcast.shared.stream.active else {return}
        perform {
            if self.current == nil { try await self.prepare() }
            guard let e = self.current else {return}
            let token = try await self.auth(e.draft.channel)
            let result = try await GoogleLive.api(token,"liveBroadcasts",["part":"status,contentDetails","id":e.id])
            guard let b = result.rows.first else {throw InputError("Événement introuvable")}
            if b.obj("status").str("lifeCycleStatus") == "complete" { self.finish();return }
            guard b.obj("status").str("privacyStatus") == e.draft.privacy else {throw InputError("Confidentialité modifiée sur YouTube. Vérifie la vidéo avant envoi.")}
            if b.obj("contentDetails").str("boundStreamId") != e.stream || e.stream.isEmpty {try await self.bind()}
            let r = try await GoogleLive.api(token,"liveStreams",["part":"cdn","id":self.store.history[0].stream])
            let info = r.rows.first?.obj("cdn").obj("ingestionInfo") ?? [:]
            let base = info.str("rtmpsIngestionAddress"), key = info.str("streamName")
            guard base.hasPrefix("rtmps://"),!key.isEmpty else {throw InputError("Adresse RTMPS absente")}
            self.phase = "Attente du signal";self.panel = false
            open(id:"program")
            Broadcast.shared.stream.start(e.draft.video,to:base+"/"+key)
            self.task?.cancel()
            self.task = Task { await self.watch() }
        }
    }
    func watch() async {
        while !Task.isCancelled,let e = current {
            do {
                let t = try await auth(e.draft.channel)
                let s = try await GoogleLive.api(t,"liveStreams",["part":"status","id":e.stream])
                let status = s.rows.first?.obj("status") ?? [:], h = status.obj("healthStatus")
                let b = try await GoogleLive.api(t,"liveBroadcasts",["part":"snippet,status","id":e.id])
                try Task.checkCancellation()
                guard let row = b.rows.first else {throw InputError("Événement absent")}
                if health != "bad" && h.str("status") == "bad" {
                    log.insert(Date().formatted()+" · Signal faible sur YouTube",at:0)
                    NSApp.requestUserAttention(.informationalRequest)
                }
                health = h.str("status")
                let issues = h["configurationIssues"] as? [YMap] ?? []
                warning = issues.map { issue in
                    let type = issue.str("type")
                    if type.lowercased().contains("bitrate") {return "Vérifie le débit · "+type}
                    if type.lowercased().contains("keyframe") {return "Vérifie les images clés · "+type}
                    return "Avertissement YouTube · "+type
                }.joined(separator:" · ")
                let state = row.obj("status").str("lifeCycleStatus")
                store.history[0].state = state
                if state == "live",let v = try? await GoogleLive.api(t,"videos",["part":"liveStreamingDetails","id":e.id]) {
                    try Task.checkCancellation()
                    store.history[0].viewers = v.rows.first?.obj("liveStreamingDetails").str("concurrentViewers") ?? ""
                }
                if state == "complete" {finish();return}
                if state == "live" {
                    phase = status.str("streamStatus") == "active" ? "En direct" : "Signal interrompu"
                    if e.start == nil {store.history[0].start = ISO8601DateFormatter().date(from:row.obj("snippet").str("actualStartTime")) ?? Date()}
                } else if status.str("streamStatus") == "active" {
                    phase = "Signal reçu"
                    if state == "ready" && Broadcast.shared.stream.sending {
                        guard row.obj("status").str("privacyStatus") == e.draft.privacy else {
                            Broadcast.shared.stream.stop()
                            throw InputError("Visibilité modifiée. Envoi interrompu avant mise en direct.")
                        }
                        _ = try await GoogleLive.api(t,"liveBroadcasts/transition",["broadcastStatus":"live","id":e.id,"part":"status"],"POST")
                    }
                } else {phase = "Attente du signal"}
                if !Broadcast.shared.stream.active {phase = "Envoi interrompu";return}
                try await Task.sleep(nanoseconds:state == "live" ? 30_000_000_000 : 6_000_000_000)
            } catch {
                if Task.isCancelled {return}
                failure(error);health = ""
                if !Broadcast.shared.stream.active || warning.contains("Quota") || warning.contains("révoquée") {return}
                try? await Task.sleep(nanoseconds:30_000_000_000)
            }
        }
    }
    func stop() {
        task?.cancel()
        perform {
            guard let e = self.current else {return}
            self.phase = "Arrêt en cours"
            defer {Broadcast.shared.stream.stop()}
            let t = try await self.auth(e.draft.channel)
            var requested = false
            for _ in 0..<12 {
                let r = try await GoogleLive.api(t,"liveBroadcasts",["id":e.id,"part":"status"])
                let state = r.rows.first?.obj("status").str("lifeCycleStatus")
                if state == "complete" {self.finish();return}
                if state == "ready" || state == "created" {self.phase = "Prêt · hors antenne";return}
                if state == "live" && !requested { requested = true; _ = try await GoogleLive.api(t,"liveBroadcasts/transition",["broadcastStatus":"complete","id":e.id,"part":"status"],"POST") }
                try await Task.sleep(nanoseconds:2_000_000_000)
            }
            throw InputError("Fin non confirmée. Réessaie depuis le panneau YouTube.")
        }
    }
    func finish() {
        Broadcast.shared.stream.stop()
        store.history[0].state = "complete";store.history[0].end = Date()
        store.pending = false;phase = "Terminé";health = ""
    }
}
