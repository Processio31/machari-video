import SwiftUI
import UniformTypeIdentifiers

public struct RundownPanel:View {
    @ObservedObject var m = Suite.shared
    @State private var columns = false
    @State private var mode = "Tableau"
    @State private var detail = false
    @State private var edit = false
    @State private var report = ""
    @State private var importing = false
    @State private var drag:UUID?
    public init(){}
    public var body:some View {
        VStack(spacing:5) {
            controlLine {
                Label("Gestion des programmes",systemImage:"list.number").bold().foregroundStyle(amber)
                Picker("",selection:Binding(get:{m.data.eventIndex},set:{i in
                    m.data.eventIndex = i;m.selected = nil;m.filter = "Toutes";m.runVersion &+= 1;m.macroGeneration = UUID()
                })){ForEach(m.data.events.indices,id:\.self){i in
                    Text((m.data.events[i].archived ? "Archives · ":"")+m.data.events[i].name).tag(i)
                }}.frame(width:165).disabled(m.event.active != nil)
                Menu("Événement"){
                    Button("Nouveau"){newEvent(false)}.disabled(m.event.active != nil)
                    Button("Dupliquer"){newEvent(true)}.disabled(m.event.active != nil)
                    Button("Modifier"){edit = true}
                    Button("Colonnes et couleurs…"){columns = true}
                    Button("Dupliquer la séquence"){
                        if let i = m.selectedIndex {
                            var copy = m.event.rows[i].reset();copy.fixed = nil;copy.title += " · Copie"
                            m.event.rows.insert(copy,at:i+1);m.selected = copy.id
                        }
                    }.disabled(m.selectedIndex==nil)
                    Button(m.event.archived ? "Désarchiver":"Archiver"){m.event.archived.toggle()}
                    Button("Importer un programme…"){importing = true}
                    Button("Exporter…"){ScheduleTransfer.export(m.event)}
                    Button("Contrôle technique"){report = m.report().joined(separator:"\n")}
                }
                option("",$mode,["Tableau","Cartes","Régie","Coordination"]).labelsHidden().frame(width:120)
                Button("+ Séquence"){add(0)}
                Button("+ Sous-séquence"){add(1)}.disabled(m.selectedIndex==nil)
            }
            TimelineView(.periodic(from:.now,by:1)){tick in status(tick.date)}
            if mode != "Coordination" {
                controlLine {
                    option("Ressources",$m.filter,["Toutes","Sélection","En cours","Suivante","Favoris","Permanentes"]).frame(width:198)
                    if let i = m.selectedIndex {
                        let row = m.event.rows[i]
                        Button("Fiche"){detail = true}
                        if row.running {
                            action(row.paused==nil ? "Pause":"Reprendre",row)
                            action("Terminer",row)
                        } else {
                            action("Préparer",row)
                            action("Démarrer",row)
                            Menu("État"){ForEach(["Prête","En attente","À préparer","Reporter","Ignorer"],id:\.self){op in action(op,row)}}
                        }
                        Button("Suivante"){if let next = m.event.rows.dropFirst(i+1).first(where:{!$0.complete}) {select(next)}}
                    }
                }
                if !m.message.isEmpty {Button(m.message+"  ×"){m.message = ""}.foregroundStyle(amber)}
                list
                if let i = m.selectedIndex {quick(m.event.rows[i])}
            } else {Spacer()}
        }.controlSize(.small).padding(6).tint(amber).background(Color(red:0.083,green:0.085,blue:0.10))
        .sheet(isPresented:$columns){ColumnSettings(event:$m.event)}
        .sheet(isPresented:$edit){EventForm(event:$m.event)}
        .sheet(isPresented:$detail){if let i = m.selectedIndex {RowForm(row:m.event.rows[i])}}
        .sheet(isPresented:$importing){ScheduleImport()}
        .sheet(isPresented:Binding(get:{!report.isEmpty},set:{if !$0 {report = ""}})){
            VStack{ScrollView{Text(report).textSelection(.enabled)};Button("Fermer"){report = ""}}.padding().frame(width:550,height:360)
        }
    }
    func newEvent(_ copy:Bool){
        var e = copy ? m.event:ShowEvent()
        if copy {e.name += " · Copie";e.id = UUID();e.archived = false;e.rows = e.rows.map{$0.reset()}}
        m.data.events.append(e);m.data.eventIndex = m.data.events.count-1
        m.selected = nil;m.filter = "Toutes";m.runVersion &+= 1;m.macroGeneration = UUID();edit = true
    }
    func add(_ depth:Int){
        var row = SequenceItem()
        if let i = m.selectedIndex,depth>0 {
            m.event.rows[i].collapsed = false
            row.depth = min(8,m.event.rows[i].depth+1)
            m.event.rows.insert(row,at:i+1)
        } else {m.event.rows.append(row)}
        m.selected = row.id;detail = true
    }
    func select(_ row:SequenceItem){m.selected = row.id;m.filter = "Sélection"}
    func action(_ op:String,_ r:SequenceItem)->some View {
        Button(op){
            var bypass = false
            if op=="Démarrer" && !r.outstanding.isEmpty {
                let a = NSAlert()
                a.messageText = "Postes non prêts · "+r.outstanding.joined(separator:", ")
                a.addButton(withTitle:"Annuler");a.addButton(withTitle:"Démarrer quand même")
                guard a.runModal() == .alertSecondButtonReturn else {return}
                bypass = true
            }
            if !m.action(op,id:r.id,override:bypass){m.message = "État incompatible · vérifier la séquence active"}
        }
    }
    func status(_ now:Date)->some View {
        let e = m.event,estimate = e.schedule(now)
        return VStack(alignment:.leading,spacing:4){
            if let row = e.active,let i = e.rows.firstIndex(where:{$0.id==row.id}){
                let elapsed = row.elapsed(now),left = Double(row.minutes)*60-elapsed
                HStack{
                    Text("● "+row.title).bold().foregroundStyle(.red)
                    Spacer()
                    Text(clockText(elapsed))
                    Text("Reste "+clockText(left)).foregroundStyle(left<0 ? .red:left<=Double(e.alertMinutes ?? 1)*60 ? amber:emerald)
                }.font(mode=="Coordination" ? .title:.headline)
                Text("Écart "+clockText((row.began ?? now).timeIntervalSince(e.schedule()[i]))+" · événement "+clockText(now.timeIntervalSince(e.start)))
            }
            HStack{
                if let next = e.next,let i = e.rows.firstIndex(where:{$0.id==next.id}){Text("Ensuite   "+hour(estimate[i])+"  "+next.title).lineLimit(1)}
                Spacer()
                Text("Fin estimée  "+hour(estimate.last))
            }
        }.monospacedDigit().padding(7).background(.white.opacity(0.045))
    }
    var list:some View {
        let rows = m.event.rows,times = m.event.schedule()
        return ScrollView([.vertical,.horizontal]) {
            if rows.isEmpty {Text("Ajouter une séquence ou importer un programme.").padding()}
            else {
                LazyVStack(alignment:.leading,spacing:3) {
                    if mode=="Tableau" {
                        HStack{
                            Text("HORAIRE").frame(width:69);Text("DURÉE").frame(width:49)
                            Text("SÉQUENCE").frame(width:198,alignment:.leading)
                            Text("ÉTAT").frame(width:105);Text("PRÊT").frame(width:30)
                            ForEach(m.event.visibleFields,id:\.self){name in Text(name).frame(width:107,alignment:.leading)}
                        }.padding(.horizontal,7).font(.caption2).foregroundStyle(.secondary)
                    }
                    ForEach(rows.indices,id:\.self){i in
                        let r = rows[i]
                        if m.event.visible(i) && (mode != "Régie" || r.running || r.id==m.selected || r.id==m.event.next?.id) {
                            card(r,i,times[i]).id(r.id)
                        }
                    }
                    Color.clear.frame(height:20).contentShape(Rectangle()).onDrop(of:[UTType.text],isTargeted:nil){_ in move(rows.count)}
                }
            }
        }.defaultScrollAnchor(.topLeading)
    }
    func move(_ to:Int)->Bool {
        guard let i = m.event.rows.firstIndex(where:{$0.id==drag}) else {return false}
        m.event.move(i,to);drag = nil;return true
    }
    func card(_ r:SequenceItem,_ i:Int,_ date:Date)->some View {
        VStack(alignment:.leading) {
            HStack{
                Text(hour(date)).frame(width:69)
                Text("\(r.minutes) min").frame(width:49)
                Button(r.collapsed ? "▸":"▾"){m.event.rows[i].collapsed.toggle()}.buttonStyle(.plain)
                Text(r.title).bold().padding(.leading,CGFloat(r.depth)*12).frame(width:170,alignment:.leading).lineLimit(1)
                Text(r.state).frame(width:105).foregroundStyle(m.event.colors?[r.state].map{Color(suite:$0)} ?? r.color)
                Text("\(5-r.outstanding.count)/5").foregroundStyle(emerald)
                if mode=="Tableau" {
                    ForEach(m.event.visibleFields,id:\.self){name in
                        Text(r.field(name,planned:date)).frame(width:107,alignment:.leading).lineLimit(2)
                    }
                }
            }
            if mode=="Cartes" {Text(r.speaker+" · "+r.notes);Text(m.catalog.filter{r.refs.contains($0.id)}.map(\.label).joined(separator:" • ")).foregroundStyle(.secondary)}
        }.padding(7).background(r.id==m.selected ? amber.opacity(0.17):Color.white.opacity(0.04))
        .contentShape(Rectangle()).onTapGesture(count:2){select(r);detail = true}.onTapGesture{select(r)}
        .onDrag{drag = r.id;return NSItemProvider(object:r.id.uuidString as NSString)}
        .onDrop(of:[UTType.text],isTargeted:nil){_ in move(i)}
    }
    func quick(_ r:SequenceItem)->some View {
        controlLine {
            Text(r.title).bold()
            ForEach(m.catalog.filter{r.refs.contains($0.id) || m.data.permanent.contains($0.id)}){ref in
                if ref.id.hasPrefix("audio/"){Text(ref.label).foregroundStyle(.secondary)} else {Button(ref.label){m.prepare(ref.id)}}
            }
            Button("Macro manuelle"){m.fire(r,"Manuel")}.disabled(!r.actions.contains{$0.phase=="Manuel"})
            Button("Annuler les actions différées"){m.macroGeneration = UUID()}
        }
    }
}

struct EventForm:View {
    @Binding var event:ShowEvent
    @Environment(\.dismiss) var dismiss
    var body:some View {
        Form{
            TextField("Événement",text:$event.name);TextField("Lieu",text:$event.place)
            DatePicker("Début",selection:$event.start);DatePicker("Fin cible",selection:$event.end)
            TextField("Organisateur",text:$event.organizer);TextField("Équipe",text:$event.team)
            TextField("Configuration AV",text:$event.configuration);TextField("Description",text:$event.notes)
            Button("Fermer"){dismiss()}
        }.padding().frame(width:465)
    }
}
struct RowForm:View {
    @State var row:SequenceItem
    @State var originalReadiness = [String:String]()
    @ObservedObject var m = Suite.shared
    @Environment(\.dismiss) var dismiss
    var body:some View {
        VStack {
            TextField("Intitulé",text:$row.title)
            HStack{TextField("Intervenant",text:$row.speaker);TextField("Zone",text:$row.zone)}
            HStack{
                Stepper("\(row.minutes) min",value:$row.minutes,in:1...1440)
                Stepper("Niveau \(row.depth)",value:$row.depth,in:0...8)
                Toggle("Heure fixe",isOn:Binding(get:{row.fixed != nil},set:{row.fixed = $0 ? m.event.start:nil}))
                if row.fixed != nil {DatePicker("",selection:Binding(get:{row.fixed ?? m.event.start},set:{row.fixed = $0}))}
            }
            TextField("Commentaires",text:$row.notes)
            ForEach(m.event.columns ?? [],id:\.self){name in
                TextField(name,text:Binding(get:{row.custom?[name] ?? ""},set:{v in
                    var values = row.custom ?? [:];values[name] = v;row.custom = values
                }))
            }
            ScrollView {
                VStack(alignment:.leading){
                    ForEach(departments,id:\.self){role in
                        HStack{
                            Text(role).frame(width:120,alignment:.leading)
                            option("",Binding(get:{row.ready[role] ?? readiness[0]},set:{row.ready[role] = $0}),readiness).frame(width:162)
                            TextField("Consigne",text:Binding(get:{row.instructions[role] ?? ""},set:{row.instructions[role] = $0}))
                        }
                    }
                    Divider()
                    Text("RESSOURCES   /   Cliquer sur + pour ajouter une action de préparation").font(.caption.bold()).foregroundStyle(amber)
                    ForEach(m.catalog){ref in
                        HStack {
                            Toggle(ref.label,isOn:Binding(get:{row.refs.contains(ref.id)},set:{on in
                                if on {row.refs.insert(ref.id)} else {row.refs.remove(ref.id);row.actions.removeAll{$0.ref==ref.id}}
                            }))
                            Spacer()
                            Button(m.data.favorites.contains(ref.id) ? "★":"☆"){if !m.data.favorites.insert(ref.id).inserted {m.data.favorites.remove(ref.id)}}
                            Toggle("Permanent",isOn:Binding(get:{m.data.permanent.contains(ref.id)},set:{on in
                                if on {m.data.permanent.insert(ref.id)} else {m.data.permanent.remove(ref.id)}
                            }))
                            if !ref.id.hasPrefix("audio/"){Button("+"){row.refs.insert(ref.id);row.actions.append(CueAction(ref:ref.id))}}
                        }
                    }
                }
            }
            ScrollView {ForEach($row.actions){$a in
                HStack{
                    Text(m.catalog.first{$0.id==a.ref}?.label ?? "Absent").lineLimit(1)
                    option("",$a.phase,["Manuel","Préparer","Démarrer","Terminer"])
                    Stepper("+\(a.delay) s",value:$a.delay,in:0...600)
                    Button("↑"){if let i = row.actions.firstIndex(where:{$0.id==a.id}),i>0 {row.actions.swapAt(i,i-1)}}
                    Button("−"){row.actions.removeAll{$0.id==a.id}}
                }
            }
            }.frame(height:min(110,CGFloat(row.actions.count)*33))
            HStack {
                Button("Annuler"){dismiss()}
                Button("Valider"){
                    if let i = m.event.rows.firstIndex(where:{$0.id==row.id}) {
                        let current = m.event.rows[i]
                        for role in departments where row.ready[role] == originalReadiness[role] {
                            row.ready[role] = current.ready[role]
                        }
                        row.began = current.began;row.finished = current.finished;row.paused = current.paused;row.pauses = current.pauses;row.state = current.state
                        m.event.rows[i] = row
                    }
                    dismiss()
                }
            }
        }.padding().frame(width:675,height:525).onAppear {originalReadiness = row.ready}
    }
}
