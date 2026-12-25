import SwiftUI
import Combine

enum Kind:String,CaseIterable,Codable {case quran = "Qour’an",song = "Chants",text = "Textes libres"}
struct Entry:Codable,Identifiable {
    var id = UUID()
    var kind = Kind.quran
    var underlines:[NSRange]?
    var emphasis:[PhraseStyle]?
    var title = "", language = "", category = "", artist = "", comment = "", content = ""
    var chapter = 1, start = 1, end = 7, refrain = 1
    var favorite = false, created = Date(), modified = Date()
    var theme = 0
    var sura:Chapter? { Corpus.shared.chapters.first{$0.id==chapter} }
    var name:String {kind == .quran ? (sura?.name ?? "Corpus indisponible")+" · \(start)–\(end)":title}
    var blocks:[[String]] {
        if kind == .quran {return [sura?.lines ?? []]}
        return content.split(omittingEmptySubsequences:false,whereSeparator:{$0.isNewline}).reduce(into:[[String]]()){ a,s in
            if s.trimmingCharacters(in:.whitespaces).isEmpty {a.append([])}
            else {if a.isEmpty {a.append([])};a[a.count-1].append(String(s))}
        }.filter{!$0.isEmpty}
    }
    var lines:[String] {blocks.flatMap{$0}}
    var lower:Int {kind == .quran ? start:1}
    var upper:Int {kind == .quran ? min(end,lines.count):lines.count}
    var valid:Bool {lower>=1 && lower<=upper && upper<=lines.count && theme>=0}
}

struct Theme:Codable,Identifiable {
    var id = UUID()
    var quranFont:String?
    var changeMotion:String?
    var chapterName:Bool?
    var name:String
    var back:String
    var foreground = "FFFFFF",accent = "E9C679",gradient = "071827",font = "Helvetica Neue"
    var size = 72.0, spacing = 6.0, margin = 7.0, opacity = 1.0, shadow = 3.0, stroke = 0.0
    var align = "Centre",position = "Centre",background = "Dégradé",image = ""
    var numbers = true,reference = true,bold = false
    var motion = "Fondu",exit = "Fondu",curve = "Douce",duration = 0.35
    static let defaults = [
        Theme(name:"Émeraude & or",back:"075C47"),Theme(name:"Bleu nuit",back:"14294D"),
        Theme(name:"Ivoire",back:"FCF6E9",foreground:"192923",accent:"775314",background:"Uni"),
        Theme(name:"Noir",back:"000000",background:"Uni"),
        Theme(name:"Géométrie",back:"083E38",background:"Géométrie"),
        Theme(name:"Mihrab",back:"102844",background:"Arche"),
        Theme(name:"Conférence",back:"29203C",accent:"B7B6FA"),
        Theme(name:"Grande salle",back:"080D19",size:96,bold:true),
        Theme(name:"Incrustation",back:"000000",opacity:0.68,background:"Uni")]
}
struct Destination:Codable {
    var mode = "Plein écran"
    var theme = 0
    var enabled = true
    var aspect = "16:9"
    var width = 1920, height = 1080
    var region:CGRect?
    var zone:CGRect {region ?? CGRect(x:0.1,y:0.6,width:0.8,height:0.3)}
    var ratio:Double { switch aspect {case "Vertical":return 9.0/16;case "4:3":return 4.0/3;case "Libre":return Double(width)/Double(max(height,1));default:return 16.0/9} }
}
struct Cue:Codable {
    var entry = Entry()
    var index = 1, count = 1
    var grouped = true, verse = false
    var shown:Range<Int> {
        guard entry.valid,index>=entry.lower,index<=entry.upper else {return 0..<0}
        if verse && entry.kind != .quran {
            var start = 0
            for b in entry.blocks { if index<=start+b.count {return start..<(start+b.count)};start += b.count }
        }
        return (index-1)..<min(entry.upper,index-1+max(1,min(286,count)))
    }
    var next:Int {min(entry.upper+1,verse && entry.kind != .quran ? shown.upperBound+1:index+(grouped ? count:1))}
    var label:String {entry.kind == .quran ? (entry.sura?.name ?? "")+" · \u{2066}\(shown.lowerBound+1)–\(shown.upperBound)\u{2069}":entry.title}
    mutating func move(_ step:Int) {
        guard !shown.isEmpty else {return}
        let target = step>0 ? next : verse && entry.kind != .quran ? shown.lowerBound:index-(grouped ? count:1)
        if target<=entry.upper {index = max(entry.lower,target)}
    }
}
struct SuiteData:Codable {
    var entries = [Entry](), recent = [UUID]()
    var themes = Theme.defaults
    var outputs = ["Salle":Destination(),"Retour":Destination(theme:7),"Program":Destination(mode:"Bandeau",theme:8),"Web":Destination(mode:"Incrustation",theme:8)]
    var events = [ShowEvent()], eventIndex = 0
    var favorites = Set<String>(),permanent = Set<String>()
    var categoryOutputs:[String:[String:Destination]]?
    var extraKeys:[String]?
    var currentKind:String?
    var keys = ["←","→"]
    var fallback:String?
    var returnTimer:Bool?
}
struct Frame {
    let cue:Cue
    let themes:[Theme]
    let outputs:[String:Destination]
    let black:Bool
    let id = UUID()
}

public final class Suite:ObservableObject {
    public static let shared = Suite()
    @Published var data = SuiteData() {didSet {scheduleSave()}}
    @Published var cue = Cue() {didSet {revision &+= 1}}
    @Published var live:Frame?
    @Published var previous:Frame?
    @Published var follow = false; @Published var hidden = false; @Published var preview = false
    @Published public var message = ""
    @Published var selected:UUID?
    @Published public var filter = "Toutes"
    @Published var animating = false
    public var resources:(()->[SuiteResource])?
    public var prepareResource:((String)->Bool)?
    public var diagnostics:(()->[String])?
    @Published var collection = "Qour’an"
    public var keyboardActive = false
    public var remoteOwner:String?
    public func disconnected(_ users:Set<String>) {
        guard let owner = remoteOwner,!users.contains(owner) else {return}
        remoteOwner = nil
        follow = false
        switch data.fallback {
        case "Masquer":hidden = true;revision &+= 1
        case "Noir":send(black:true)
        default:break
        }
    }
    public func openCollection(songs:Bool){
        let kind:Kind = songs ? .song:.quran
        choose(data.entries.first(where:{$0.kind==kind}) ?? Entry(kind:kind))
        collection = kind.rawValue
    }
    public var revision = 0,runVersion = 0
    var macroGeneration = UUID()
    var animationStart = Date.distantPast
    var clearTask:DispatchWorkItem?
    private var saveTask:DispatchWorkItem?
    let url:URL?
    init(file:URL? = nil,testing:Bool = false) {
        let flags = ProcessInfo.processInfo.environment
        if testing || flags["MACHARI_TEST_ROOM"] != nil || flags["MACHARI_SUITE_CHECK"] != nil || flags["CUEVIDEO_STUDIO_CHECK"] != nil {url = nil;return}
        let base = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent(Bundle.main.bundleIdentifier ?? "MachariSuite")
        url = file ?? base.appendingPathComponent("suite-v1.json")
        guard let url,FileManager.default.fileExists(atPath:url.path) else {return}
        do {
            data = try Self.decode(Data(contentsOf:url))
            if let name = data.currentKind,let kind = Kind(rawValue:name),kind != .quran {
                let entry = data.entries.first{$0.kind == kind} ?? Entry(kind:kind)
                cue = Cue(entry:entry,index:entry.lower)
            }
        } catch {
            message = "Projet illisible. Copie conservée · \(error.localizedDescription)"
            try? FileManager.default.copyItem(at:url,to:url.deletingPathExtension().appendingPathExtension(UUID().uuidString+".bak"))
        }
    }
    static func decode(_ raw:Data)throws->SuiteData {
        let v = try JSONDecoder().decode(SuiteData.self,from:raw)
        guard v.events.indices.contains(v.eventIndex),v.themes.count>=9,v.keys.count==2,
              Set(v.entries.map(\.id)).count==v.entries.count,v.entries.allSatisfy({$0.valid && v.themes.indices.contains($0.theme)}),
              v.events.allSatisfy({Set($0.rows.map(\.id)).count==$0.rows.count && $0.rows.allSatisfy{$0.minutes>=0 && $0.minutes<=1440 && $0.depth>=0 && $0.depth<=8}}),
              ["Salle","Retour","Program","Web"].allSatisfy({name in
                  guard let d = v.outputs[name] else {return false}
                  return CGRect(x:0,y:0,width:1,height:1).contains(d.zone) && d.zone.width>=0.1 && d.zone.height>=0.1 && v.themes.indices.contains(d.theme) && (1...7680).contains(d.width) && (1...7680).contains(d.height)
              }) else {throw CocoaError(.fileReadCorruptFile)}
        return v
    }
    func syncTheme(){
        guard let t = data.outputs["Salle"]?.theme,let index = data.entries.firstIndex(where:{$0.id==cue.entry.id}) else {return}
        data.entries[index].theme = t
    }
    func scheduleSave(){
        guard url != nil else {return}
        saveTask?.cancel()
        let job = DispatchWorkItem{[weak self] in self?.save()}
        saveTask = job
        DispatchQueue.main.asyncAfter(deadline:.now()+0.3,execute:job)
    }
    public func save(){
        guard let url else {return}
        do {
            try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
            try JSONEncoder().encode(data).write(to:url,options:.atomic)
        } catch {message = error.localizedDescription}
    }
    public func archive()throws->Data {try JSONEncoder().encode(data)}
    public func restore(_ raw:Data)throws {
        let value = try Self.decode(raw)
        macroGeneration = UUID()
        data = value;selected = nil;filter = "Toutes";runVersion &+= 1
        choose(data.entries.first ?? Entry())
    }
    func choose(_ entry:Entry) {
        follow = false
        let changing = entry.kind.rawValue != (data.currentKind ?? cue.entry.kind.rawValue)
        if changing {
            var saved = data.categoryOutputs ?? [:]
            saved[data.currentKind ?? cue.entry.kind.rawValue] = data.outputs
            data.currentKind = entry.kind.rawValue
            data.categoryOutputs = saved
            let routes = saved[entry.kind.rawValue] ?? SuiteData().outputs
            if routes.keys.sorted() == data.outputs.keys.sorted(), routes.values.allSatisfy({data.themes.indices.contains($0.theme)}) {
                data.outputs = routes
            }
        }
        cue = Cue(entry:entry,index:entry.lower,count:cue.count,grouped:cue.grouped,verse:cue.verse)
        if data.entries.contains(where:{$0.id == entry.id}) {data.outputs["Salle"]?.theme = entry.theme}
    }
    func store(_ entry:Entry){
        guard entry.valid else {message = "Passage ou texte vide";return}
        var copy = entry
        copy.modified = Date()
        if let i = data.entries.firstIndex(where:{$0.id==entry.id}) {data.entries[i] = copy}
        else {data.entries.append(copy)}
        choose(copy)
    }
    var prepared:Frame {Frame(cue:cue,themes:data.themes,outputs:data.outputs,black:false)}
    public var staticProgramID:UUID? {
        guard !animating,!hidden,let live,!live.moving("Program") else {return nil}
        return live.id
    }
    public var active:Bool {live != nil || previous != nil}
    func send(black:Bool = false) {
        guard black || !cue.shown.isEmpty else {message = "Sélectionner un passage valide";return}
        if !black && data.entries.contains(where:{$0.id==cue.entry.id}) {
            data.recent = Array(([cue.entry.id]+data.recent.filter{$0 != cue.entry.id}).prefix(18))
        }
        remoteOwner = nil;hidden = false
        transition(Frame(cue:cue,themes:data.themes,outputs:data.outputs,black:black))
    }
    public func remove(){ remoteOwner = nil;follow = false;transition(nil) }
    func transition(_ frame:Frame?) {
        revision &+= 1
        clearTask?.cancel()
        previous = live;live = frame;animationStart = Date();animating = true
        let job = DispatchWorkItem{[weak self] in self?.previous = nil;self?.animating = false}
        clearTask = job
        let duration = max(previous?.themes.map(\.duration).max() ?? 0,frame?.themes.map(\.duration).max() ?? 0)
        DispatchQueue.main.asyncAfter(deadline:.now()+min(5,max(0,duration)),execute:job)
    }
    var bindings:[String] {
        data.keys + (data.extraKeys?.count == 4 ? data.extraKeys! : ["↑","↓","Début","Fin"])
    }
    func press(_ key:String)->Bool {
        guard !key.isEmpty,let index = bindings.firstIndex(of:key) else {return false}
        switch index {
        case 4:jump(cue.entry.lower)
        case 5:jump(cue.entry.upper)
        default:navigate(index.isMultiple(of:2) ? -1:1)
        }
        return true
    }
    func jump(_ index:Int){
        guard index>=cue.entry.lower,index<=cue.entry.upper else {return}
        cue.index = index;advanceLive()
    }
    func navigate(_ step:Int){
        let before = cue.index
        cue.move(step)
        guard before != cue.index else {return}
        advanceLive()
    }
    private func advanceLive(){
        if follow,let live,live.cue.entry.id==cue.entry.id,!live.black {
            var next = live.cue
            guard next.entry.modified==cue.entry.modified,next.entry.chapter==cue.entry.chapter else {follow = false;return}
            next.index = cue.index
            next.count = cue.count
            guard !next.shown.isEmpty else {return}
            transition(Frame(cue:next,themes:live.themes,outputs:live.outputs,black:false))
        }
    }
}

extension Suite {
    public static func mapBackgrounds(_ raw:Data,_ transform:(URL)throws->URL)throws->Data {
        var value = try decode(raw)
        for i in value.themes.indices where !value.themes[i].image.isEmpty {
            value.themes[i].image = try transform(URL(fileURLWithPath:value.themes[i].image)).path
        }
        return try JSONEncoder().encode(value)
    }
}
