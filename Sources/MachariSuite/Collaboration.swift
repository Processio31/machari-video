import Foundation

extension Suite {
    public func remoteState()->[String:Any] {
        let times = event.schedule()
        let rows:[[String:Any]] = event.rows.enumerated().map {i,r in
            ["id":r.id.uuidString,"title":r.title,"time":hour(times[i]),"minutes":r.minutes,
             "state":r.state,"ready":r.ready,"instructions":r.instructions,"elapsed":Int(r.elapsed(Date())),
             "refs":Array(r.refs),"speaker":r.speaker,"depth":r.depth]
        }
        let chapters = Corpus.shared.chapters.map{["name":$0.name,"count":String($0.lines.count)]}
        let texts = data.entries.map{["id":$0.id.uuidString,"label":$0.kind.rawValue+" · "+$0.name]}
        let lines = cue.entry.lines
        let liveLines = live?.cue.entry.lines ?? []
        let actual = live?.cue.shown.compactMap{liveLines.indices.contains($0) ? liveLines[$0]:nil} ?? []
        let text:[String:Any] = ["version":revision,"chapters":chapters,"library":texts,"label":cue.label,
            "lines":cue.shown.map{lines[$0]},"air":actual,"active":live != nil,"hidden":hidden,
            "black":live?.black ?? false,"count":cue.count,"group":cue.grouped,"follow":follow,
            "index":cue.index,"last":cue.entry.upper,"themes":data.themes.map(\.name),
            "program":data.outputs["Program"]?.theme ?? 8,"room":data.outputs["Salle"]?.theme ?? 0]
        return ["textDesk":text,"rundown":["name":event.name,"version":runVersion,"rows":rows,
              "selected":selected?.uuidString ?? "","active":event.active?.id.uuidString ?? "","next":event.next?.id.uuidString ?? ""] as [String:Any]]
    }
    public func command(_ d:[String:Any])->Bool {
        guard let op = d["op"] as? String,let version = d["version"] as? Int,let task = d["task"] as? String else {return false}
        if op=="textCue" {
            guard version==revision else {return false}
            switch task {
            case "passage":
                guard let n = d["chapter"] as? Int,let c = Corpus.shared.chapters.first(where:{$0.id==n}),
                      let a = d["start"] as? Int,let b = d["end"] as? Int,a>=1,b>=a,b<=c.lines.count else {return false}
                choose(Entry(chapter:n,start:a,end:b));collection = Kind.quran.rawValue
            case "entry":
                guard let e = data.entries.first(where:{$0.id.uuidString==d["id"] as? String}) else {return false}
                choose(e);collection = e.kind.rawValue
            case "format":
                guard let n = d["count"] as? Int,(1...286).contains(n),let group = d["group"] as? Bool,
                      let room = d["room"] as? Int,let program = d["program"] as? Int,
                      data.themes.indices.contains(room),data.themes.indices.contains(program) else {return false}
                cue.count = n;cue.grouped = group
                data.outputs["Salle"]?.theme = room;data.outputs["Program"]?.theme = program
            case "next":navigate(1)
            case "previous":navigate(-1)
            case "send":guard !cue.shown.isEmpty else {return false};send();follow = d["follow"] as? Bool ?? false
            case "remove":remove()
            case "hide":guard live != nil else {return false};hidden.toggle();revision &+= 1
            default:return false
            }
            return true
        }
        guard version==runVersion,let i = event.rows.firstIndex(where:{$0.id.uuidString==d["id"] as? String}) else {return false}
        let id = event.rows[i].id
        if op=="readyCue",let role = d["department"] as? String,departments.contains(role),readiness.contains(task) {
            event.rows[i].ready[role] = task;return true
        }
        guard op=="runCue" else {return false}
        if task=="select" {selected = id;runVersion &+= 1;return true}
        return action(task,id:id,override:d["override"] as? Bool == true,remote:true)
    }
    #if DEBUG
    public func seedChecks(){
        event.rows = [SequenceItem(title:"Accueil"),SequenceItem(title:"Clôture")]
    }
    #endif
}
