import SwiftUI

let departments = ["Réalisation","Habillage","Son","Live Text","Enregistrement"]
let readiness = ["À préparer","En préparation","Prêt","Problème"]
func clockText(_ value:Double)->String {
    let v = Int(abs(value))
    return (value<0 ? "−":"")+String(format:"%02d:%02d:%02d",v/3600,v/60%60,v%60)
}
func hour(_ date:Date?)->String {date?.formatted(date:.omitted,time:.standard) ?? "—"}
extension SequenceItem {
    var complete:Bool {["Terminée","Annulée","Reportée"].contains(state)}
    var running:Bool {began != nil && finished==nil && !complete}
    var outstanding:[String] {departments.filter{ready[$0] != "Prêt"}}
    var color:Color {
        switch state {
        case "En cours":return .red
        case "Prête":return emerald
        case "Terminée":return .blue
        case "En préparation","En pause":return amber
        default:return .gray
        }
    }
    func reset()->Self {
        var c = self;c.id = UUID();c.began = nil;c.finished = nil;c.paused = nil;c.pauses = 0;c.ready = [:];c.state = "À préparer"
        return c
    }
}
extension ShowEvent {
    var active:SequenceItem? {rows.first(where:{$0.running})}
    var next:SequenceItem? {
        let start = rows.firstIndex(where:{$0.running}).map{$0+1} ?? 0
        return rows.dropFirst(start).first{!$0.complete}
    }
    func schedule(_ now:Date? = nil)->[Date] {
        var cursor = start
        var result = [Date]()
        for r in rows {
            let time = now==nil ? (r.fixed ?? cursor):(r.began ?? r.fixed ?? cursor)
            result.append(time)
            let planned = time.addingTimeInterval(Double(r.minutes)*60)
            if let now {
                if r.running {cursor = now.addingTimeInterval(max(0,Double(r.minutes)*60-r.elapsed(now)))}
                else if let end = r.finished {cursor = end}
                else if !r.complete {cursor = planned}
            } else {cursor = planned}
        }
        result.append(cursor)
        return result
    }
    func visible(_ index:Int)->Bool {
        var depth = rows[index].depth
        for row in rows.prefix(index).reversed() where row.depth<depth {
            if row.collapsed {return false}
            depth = row.depth
        }
        return true
    }
    mutating func move(_ from:Int,_ to:Int){
        guard rows.indices.contains(from),to>=0,to<=rows.count else {return}
        var end = from+1
        while end<rows.count && rows[end].depth>rows[from].depth {end += 1}
        guard to<from || to>end else {return}
        rows.move(fromOffsets:IndexSet(integersIn:from..<end),toOffset:to)
    }
}
extension Suite {
    var event:ShowEvent {
        get{data.events[data.eventIndex]}
        set{data.events[data.eventIndex] = newValue;runVersion &+= 1}
    }
    var selectedIndex:Int? {event.rows.firstIndex{$0.id==selected}}
    var catalog:[SuiteResource] {
        (resources?() ?? [])+data.entries.map{SuiteResource("text/"+$0.id.uuidString,$0.kind.rawValue+" · "+$0.name)}
    }
    public func accepts(_ id:String)->Bool {
        if filter=="Toutes" || data.permanent.contains(id) {return true}
        switch filter {
        case "Favoris":return data.favorites.contains(id)
        case "Permanentes":return false
        case "En cours":return event.active?.refs.contains(id)==true
        case "Suivante":return event.next?.refs.contains(id)==true
        default:return event.rows.first(where:{$0.id==selected})?.refs.contains(id)==true
        }
    }
    func prepare(_ ref:String) {
        if ref.hasPrefix("confirm/") || ref.hasPrefix("ptz/") {
            guard let resource = catalog.first(where:{$0.id==ref}) else {message = "Action indisponible";return}
            let alert = NSAlert()
            alert.messageText = resource.label
            alert.informativeText = "Cette action peut modifier la production en direct."
            alert.addButton(withTitle:"Annuler");alert.addButton(withTitle:"Exécuter")
            guard alert.runModal() == .alertSecondButtonReturn else {macroGeneration = UUID();return}
            if ref=="confirm/text" {send();return}
            if ref=="confirm/remove" {remove();return}
        }
        if let entry = data.entries.first(where:{"text/"+$0.id.uuidString==ref}) {choose(entry);collection = entry.kind.rawValue}
        else if prepareResource?(ref) != true {macroGeneration = UUID();message = "Préparation manuelle requise ou ressource absente · "+ref}
    }
    func fire(_ row:SequenceItem,_ phase:String){
        let actions = row.actions.filter{$0.phase==phase}
        guard !actions.isEmpty else {return}
        let generation = UUID()
        macroGeneration = generation
        execute(actions[...],row:row.id,generation:generation)
    }
    private func execute(_ actions:ArraySlice<CueAction>,row:UUID,generation:UUID){
        guard let item = actions.first else {return}
        DispatchQueue.main.asyncAfter(deadline:.now()+Double(min(600,max(0,item.delay)))){[weak self] in
            guard let self,self.macroGeneration==generation,self.event.rows.contains(where:{$0.id==row && $0.refs.contains(item.ref)}) else {return}
            self.prepare(item.ref)
            self.execute(actions.dropFirst(),row:row,generation:generation)
        }
    }
    @discardableResult func action(_ op:String,id:UUID,override:Bool = false,now:Date = Date(),remote:Bool = false)->Bool {
        guard let i = event.rows.firstIndex(where:{$0.id==id}) else {return false}
        var row = event.rows[i]
        switch op {
        case "Préparer":
            guard !row.running else {return false}
            row.state = "En préparation"
        case "Démarrer":
            guard !row.running,event.active==nil,!row.complete,override || row.outstanding.isEmpty else {return false}
            row.began = now;row.finished = nil;row.paused = nil;row.pauses = 0;row.state = "En cours"
        case "Pause":
            guard row.running,row.paused==nil else {return false}
            row.paused = now;row.state = "En pause"
        case "Reprendre":
            guard let p = row.paused,row.running else {return false}
            row.pauses += now.timeIntervalSince(p);row.paused = nil;row.state = "En cours"
        case "Terminer":
            guard row.running else {return false}
            if let p = row.paused {row.pauses += now.timeIntervalSince(p);row.paused = nil}
            row.finished = now;row.state = "Terminée"
        case "Reporter","Ignorer","En attente","À préparer","Prête":
            guard !row.running else {return false}
            row.state = op=="Reporter" ? "Reportée":op=="Ignorer" ? "Annulée":op
        default:return false
        }
        event.rows[i] = row
        if op != "Préparer" {macroGeneration = UUID()}
        if !remote {fire(row,op)}
        return true
    }
    func report()->[String] {
        let known = Set(catalog.map(\.id)),times = event.schedule()
        var issues = diagnostics?() ?? []
        issues.append(Corpus.shared.fontReady && Corpus.shared.chapters.count==114 ? "Corpus et police chargés":"Vérifier le corpus et Amiri Quran")
        for t in data.themes where ["Image","Vidéo"].contains(t.background) && !FileManager.default.fileExists(atPath:t.image) {issues.append("Fond manquant · "+t.name)}
        for (i,r) in event.rows.enumerated(){
            if i>0 && times[i]<times[i-1].addingTimeInterval(Double(event.rows[i-1].minutes)*60){issues.append("Chevauchement · "+r.title)}
            for ref in r.refs.subtracting(known){issues.append("Introuvable · \(r.title) · \(ref)")}
            if !r.outstanding.isEmpty {issues.append(r.title+" · vérifier "+r.outstanding.joined(separator:", "))}
        }
        if times.last!>event.end {issues.append("Fin prévue dépassée")}
        return issues
    }
}
