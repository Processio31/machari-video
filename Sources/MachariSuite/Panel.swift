import SwiftUI
import UniformTypeIdentifiers

let emerald = Color(red:0.11,green:0.80,blue:0.57)
let amber = Color(red:0.95,green:0.68,blue:0.27)
func option(_ name:String,_ value:Binding<String>,_ options:[String])->some View {
    Picker(name,selection:value){ForEach(options,id:\.self){Text($0).tag($0)}}
}
func controlLine<Content:View>(@ViewBuilder _ content:()->Content)->some View {
    ScrollView(.horizontal,showsIndicators:false){HStack(spacing:6){content()}.padding(.vertical,2)}.fixedSize(horizontal:false,vertical:true)
}
public struct LiveTextPanel:View {
    @ObservedObject var m = Suite.shared
    @State private var section = "Qour’an"
    @State private var query = ""
    @State private var editor:Entry?
    @State private var jump = "1"
    @State private var onlyStars = false
    @FocusState private var controlling:Bool
    public init(){}
    public var body:some View {
        VStack(spacing:5) {
            HStack(spacing:3) {
                tab("Qour'an", icon:"book", kind:.quran)
                tab("Chant", icon:"music.note", kind:.song)
                Menu {
                    ForEach(["Tableau de bord","Événements","Médias","Thèmes graphiques","Projection","Connecteurs","Paramètres"],id:\.self) { name in
                        Button(name == "Paramètres" ? "Préférences générales" : name) {section = name}
                    }
                } label: {Label("Outils",systemImage:"square.grid.2x2")}
                .fixedSize()
            }
            if section == Kind.song.rawValue || section == Kind.text.rawValue {
                option("Catégorie",$section,[Kind.song.rawValue,Kind.text.rawValue])
                    .labelsHidden().pickerStyle(.segmented)
            } else if Kind(rawValue:section) == nil {
                Text(section).font(.headline).frame(maxWidth:.infinity,alignment:.leading)
            }
            controlLine {
                Button("Paramètres"){TextSettingsWindow.shared.show()}
                Button(m.live == nil ? "Diffuser":"Actualiser"){m.send();controlling = true}
                    .buttonStyle(.borderedProminent).tint(emerald)
                if m.live != nil {
                    Button("Retirer"){m.remove()}.buttonStyle(.borderedProminent).tint(.red)
                    Button(m.hidden ? "Réafficher":"Masquer"){m.hidden.toggle()}
                }
                Button("Noir"){m.send(black:true)}
                if m.resources != nil {Toggle("Aperçu régie",isOn:$m.preview)}
            }
            if !m.message.isEmpty {
                HStack {Text(m.message).foregroundStyle(amber).lineLimit(3);Spacer();Button("OK"){m.message = ""}}
            }
            if let kind = Kind(rawValue:section) {
                navigation
                ScrollView {
                    VStack(alignment:.leading,spacing:9) {
                        HStack(spacing:5) {
                            monitor("PRÉPARATION",false)
                            monitor(m.hidden ? "MASQUÉ":m.live==nil ? "HORS ANTENNE":"SALLE",true)
                        }.frame(maxHeight:230)
                        if kind == .quran && m.cue.entry.kind == .quran {quran}
                        library(kind)
                    }
                }
            } else if section=="Événements" {RundownPanel()}
            else if section=="Thèmes graphiques" || section=="Projection" || section=="Médias" {OutputEditor()}
            else if section=="Connecteurs" {ConnectorView()}
            else {dashboard}
        }.padding(7).controlSize(.small).tint(emerald).background(Color(red:0.066,green:0.086,blue:0.094))
        .sheet(item:$editor){entry in EntryEditor(entry:entry)}
        .onChange(of:section){_,new in query = "";if let kind = Kind(rawValue:new),kind != m.cue.entry.kind {
            m.choose(m.data.entries.first(where:{$0.kind==kind}) ?? Entry(kind:kind))
        }}
        .onAppear {section = m.cue.entry.kind.rawValue;jump = String(m.cue.index)}
        .onChange(of:m.cue.index){_,i in jump = String(i)}
        .onChange(of:m.collection){_,new in section = new}
        .onChange(of:controlling){_,v in m.keyboardActive = v}
        .onDisappear{m.keyboardActive = false}
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)){_ in m.save()}
    }
    private func tab(_ title:String,icon:String,kind:Kind)->some View {
        let active = section == kind.rawValue || (kind == .song && section == Kind.text.rawValue)
        return Button {
            if !active {section = kind.rawValue}
        } label: {
            Label(title,systemImage:icon)
                .font(.headline)
                .foregroundStyle(active ? emerald:Color.secondary)
                .frame(maxWidth:.infinity,minHeight:32)
                .background(active ? emerald.opacity(0.13):Color.white.opacity(0.04))
                .overlay(alignment:.bottom) {Rectangle().fill(active ? emerald:Color.clear).frame(height:2)}
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected:[])
    }
    func monitor(_ label:String,_ live:Bool)->some View {
        VStack(spacing:0){
            HStack{
                Text(label).bold()
                Spacer()
                Text(live ? m.live?.cue.label ?? "—":m.cue.label).lineLimit(1)
            }.font(.caption).foregroundStyle(.black).padding(4).background(live ? (m.live==nil ? Color.gray:Color.red):emerald)
            ZStack{
                Color.black
                if live {TextOutput("Salle")} else {TextCanvas(frame:m.prepared,route:"Salle")}
            }.aspectRatio(16/9,contentMode:.fit)
        }.onTapGesture{controlling = true}
    }
    var navigation:some View {
        VStack(alignment:.leading,spacing:3){
            controlLine {
                Button("⏮"){go(m.cue.entry.lower)}
                Button("◀"){m.navigate(-1);controlling = true}
                Text("\(m.cue.index) / \(m.cue.entry.upper)").monospacedDigit()
                Button("▶"){m.navigate(1);controlling = true}
                Button("⏭"){go(m.cue.entry.upper)}
                TextField("Nº",text:$jump).frame(width:45).onSubmit{go(Int(jump) ?? 0)}
                Stepper("\(m.cue.count) "+(m.cue.entry.kind == .quran ? "ayat":"lignes"),value:$m.cue.count,in:1...286)
                Toggle("Groupe",isOn:$m.cue.grouped)
                if m.cue.entry.kind != .quran {
                    Toggle("Couplet",isOn:$m.cue.verse)
                    Button("Refrain"){go(m.cue.entry.refrain)}
                }
                Toggle("Suivi direct",isOn:$m.follow).disabled(m.live?.cue.entry.id != m.cue.entry.id)
            }
            HStack {
                Text(controlling ? "Clavier actif":"Cliquer ici pour activer le clavier").foregroundStyle(emerald)
                if m.cue.next<=m.cue.entry.upper {
                    Text("Ensuite · "+m.cue.entry.lines.dropFirst(m.cue.next-1).prefix(min(m.cue.count,m.cue.entry.upper-m.cue.next+1)).joined(separator:"   ")).lineLimit(2)
                }
            }.font(.caption).onTapGesture {controlling = true}
        }.focusable().focused($controlling).focusEffectDisabled()
        .onKeyPress {key in
            guard key.modifiers.isEmpty else {return .ignored}
            let symbols:[KeyEquivalent:String] = [.leftArrow:"←",.rightArrow:"→",.upArrow:"↑",.downArrow:"↓",.home:"Début",.end:"Fin"]
            return m.press(symbols[key.key] ?? key.characters) ? .handled:.ignored
        }
    }
    func go(_ index:Int){
        guard index>=m.cue.entry.lower,index<=m.cue.entry.upper else {return}
        m.jump(index);controlling = true
    }
    var quran:some View {
        VStack(alignment:.leading) {
            if Corpus.shared.chapters.isEmpty {Text("Corpus absent ou invalide").foregroundStyle(.red)}
            else {
                controlLine {
                    Picker("Sourate",selection:Binding(get:{m.cue.entry.chapter},set:{n in
                        var entry = Entry();entry.chapter = n;entry.end = entry.lines.count;m.choose(entry)
                    })){ForEach(Corpus.shared.chapters){s in Text(s.name).tag(s.id)}}.frame(width:257)
                    Stepper("De \(m.cue.entry.start)",value:$m.cue.entry.start,in:1...max(1,m.cue.entry.end))
                    Stepper("À \(m.cue.entry.end)",value:$m.cue.entry.end,in:m.cue.entry.start...max(m.cue.entry.start,m.cue.entry.lines.count))
                    Button("Mémoriser"){var e = m.cue.entry;e.id = UUID();e.theme = m.data.outputs["Salle"]?.theme ?? 0;m.store(e)}
                }.onChange(of:m.cue.entry.start){_,i in m.follow = false;m.cue.index = i}
                 .onChange(of:m.cue.entry.end){_,i in m.follow = false;m.cue.index = min(i,m.cue.index)}
                Link("Tanzil Project · Uthmani 1.1 · 114 sourates",destination:URL(string:"https://tanzil.net/")!).font(.caption)
            }
        }
    }
    func library(_ kind:Kind)->some View {
        let entries = m.data.entries.filter{$0.kind==kind && (!onlyStars || $0.favorite) && ($0.name+" "+$0.category+" "+$0.artist+" "+$0.content).localizedStandardContains(query.isEmpty ? " ":query)}
        return LazyVStack(alignment:.leading,spacing:4){
            HStack {
                TextField("Rechercher un nom, une référence ou un passage",text:$query)
                Toggle("Favoris",isOn:$onlyStars)
                if kind != .quran {Button("+ Nouveau"){editor = Entry(kind:kind)}}
            }
            if kind == .quran && !query.isEmpty {
                ForEach(matches,id:\.self){hit in
                    Button(hit[2]){if let n = Int(hit[0]),let i = Int(hit[1]){
                        var entry = Entry();entry.chapter = n;entry.start = i;entry.end = entry.lines.count
                        m.choose(entry);query = ""
                    }}.lineLimit(1)
                }
            }
            ForEach(entries){entry in
                HStack {
                    Button(entry.favorite ? "★":"☆"){if let i = m.data.entries.firstIndex(where:{$0.id==entry.id}){m.data.entries[i].favorite.toggle()}}
                    Button(entry.name){m.choose(entry);controlling = true}
                    Text(entry.category).foregroundStyle(.secondary)
                    if kind != .quran {Button("Modifier"){editor = entry}}
                }
            }
            if m.cue.entry.kind==kind {
                let lines = m.cue.entry.lines
                ForEach(lines.indices,id:\.self){i in
                    if i>=m.cue.entry.lower-1 && i<m.cue.entry.upper && (query.isEmpty || lines[i].localizedStandardContains(query)) {
                        let live = !m.hidden && m.live?.black == false && m.live?.cue.entry.id==m.cue.entry.id && m.live?.cue.shown.contains(i)==true
                        Button {go(i+1)} label:{
                            HStack {
                                Text("\(i+1)").monospacedDigit().foregroundStyle(.secondary)
                                m.cue.entry.formattedLine(i,text:lines[i]).font(kind == .quran ? .custom("Amiri Quran",size:21):.body)
                            }.frame(maxWidth:.infinity,alignment:kind == .quran ? .trailing:.leading).padding(6)
                                .background(live ? Color.red.opacity(0.27):m.cue.shown.contains(i) ? emerald.opacity(0.21):Color.white.opacity(0.035))
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }
    var matches:[[String]] {
        var result = [[String]]()
        let parts = query.split(separator:":").compactMap{Int($0)}
        for s in Corpus.shared.chapters {
            if s.name.localizedStandardContains(query) || parts.first==s.id {
                let n = parts.count==2 ? parts[1]:1
                if n>0 && s.lines.indices.contains(n-1) {result.append([String(s.id),String(n),s.name+" · \(n)"])}
            } else if query.count>=3 {
                for (i,line) in s.lines.enumerated() where line.contains(query) {
                    result.append([String(s.id),String(i+1),s.name+" · \(i+1) "+line])
                    if result.count>=25 {return result}
                }
            }
        }
        return result
    }
    var dashboard:some View {
        ScrollView{
            VStack(alignment:.leading,spacing:9){
                Text("MACHARI   /   LIVE TEXT").bold().foregroundStyle(emerald)
                Text(m.data.events[m.data.eventIndex].name).font(.title2)
                Text("\(m.data.entries.count) éléments · \(Corpus.shared.chapters.count) sourates")
                Text("Raccourcis quand le clavier Live Text est actif").bold()
                HStack{
                    ForEach(0..<2,id:\.self){i in
                        Text(i==0 ? "Précédent":"Suivant")
                        TextField("Touche",text:$m.data.keys[i]).frame(width:60)
                    }
                    Button("Flèches"){m.data.keys = ["←","→"]}
                }
                if m.resources != nil {
                    option("Si le poste Live Text se déconnecte",Binding(get:{m.data.fallback ?? "Conserver"},set:{m.data.fallback = $0}),["Conserver","Masquer","Noir"])
                }
                Text("Récents").bold()
                ForEach(m.data.recent,id:\.self){id in
                    if let entry = m.data.entries.first(where:{$0.id==id}) {
                        Button(entry.name){m.choose(entry);section = entry.kind.rawValue}
                    }
                }
                TransferButtons()
            }.frame(maxWidth:.infinity,alignment:.leading)
        }
    }
}
struct EntryEditor:View {
    @State var entry:Entry
    @StateObject private var selection = PhraseSelection()
    @Environment(\.dismiss) var dismiss
    var body:some View {
        VStack {
            TextField("Titre",text:$entry.title)
            HStack{TextField("Langue",text:$entry.language);TextField("Collection",text:$entry.category);TextField("Interprète",text:$entry.artist)}
            TextField("Commentaires",text:$entry.comment)
            HStack {
                Button {selection.view?.toggle(.boldFontMask)} label: {Label("Gras",systemImage:"bold")}
                    .keyboardShortcut("b",modifiers:.command).disabled(!selection.available)
                Button {selection.view?.toggle(.italicFontMask)} label: {Label("Italique",systemImage:"italic")}
                    .keyboardShortcut("i",modifiers:.command).disabled(!selection.available)
                Button {selection.view?.underline(nil)} label: {Label("Souligner",systemImage:"underline")}
                    .keyboardShortcut("u",modifiers:.command).disabled(!selection.available)
                    .help("Sélectionnez une lettre ou un mot. Cliquez à nouveau pour retirer le soulignement.")
                ColorPicker("Couleur",selection:Binding(get:{selection.ink},set:{selection.ink = $0;selection.view?.paint($0)}),supportsOpacity:false)
                    .disabled(!selection.available)
                Button("Appliquer"){selection.view?.paint(selection.ink)}.disabled(!selection.available)
                Button("Couleur du thème"){selection.view?.paint(nil)}.disabled(!selection.available)
            }.controlSize(.small)
            HStack {
                Button("Ajouter un couplet"){entry.content += "\n\n"};Text("Une ligne par phrase · Séparer les couplets par une ligne vide")}
            UnderlineEditor(entry:$entry,selection:selection).frame(maxWidth:.infinity,maxHeight:.infinity)
            HStack{
                Button("Importer TXT / RTF"){
                    let p = NSOpenPanel();p.allowedContentTypes = [.plainText,.rtf]
                    if p.runModal() == .OK,let url = p.url {
                        do {
                            if url.pathExtension.lowercased()=="rtf" {entry.content = try NSAttributedString(url:url,options:[:],documentAttributes:nil).string}
                            else {entry.content = try String(contentsOf:url,encoding:.utf8)}
                            entry.underlines = nil;entry.emphasis = nil
                            if entry.title.isEmpty {entry.title = url.deletingPathExtension().lastPathComponent}
                        }catch{NSAlert(error:error).runModal()}
                    }
                }
                Stepper("Refrain · \(entry.refrain)",value:$entry.refrain,in:1...max(1,entry.lines.count))
                Picker("Thème",selection:$entry.theme){ForEach(Suite.shared.data.themes.indices,id:\.self){i in Text(Suite.shared.data.themes[i].name).tag(i)}}
                Button("Annuler"){dismiss()}
                Button("Enregistrer"){Suite.shared.store(entry);dismiss()}.disabled(!entry.valid || entry.title.isEmpty)
            }
        }.padding().frame(width:730,height:485)
    }
}

@MainActor final class TextSettingsWindow {
    static let shared = TextSettingsWindow()
    private var window:NSWindow?
    func show() {
        if let window {window.makeKeyAndOrderFront(nil);return}
        let w = NSWindow(contentRect:NSRect(x:0,y:0,width:780,height:720),styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
        w.title = "Machari Live Text · Paramètres"
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView:TextSettings())
        w.center()
        w.setFrameAutosaveName("Machari.TextSettings")
        window = w
        w.makeKeyAndOrderFront(nil)
    }
}

struct TextSettings:View {
    @ObservedObject var m = Suite.shared
    @State private var edit:Entry?
    var body:some View {
        VStack(alignment:.leading) {
            HStack {
                Text(m.cue.entry.kind.rawValue).bold().foregroundStyle(emerald)
                Text("Préparation · Actualiser pour passer à l’antenne").foregroundStyle(.secondary)
                Spacer()
                if m.cue.entry.kind != .quran {
                    Button("Modifier"){edit = m.cue.entry}
                    Button("Nouveau"){edit = Entry(kind:m.cue.entry.kind)}
                }
            }
            DisclosureGroup("Raccourcis · clavier Live Text") {
                HStack {
                    ForEach(0..<6,id:\.self) { i in
                        VStack {
                            Text(["Précédent","Suivant","Précédent","Suivant","Premier","Dernier"][i])
                            TextField("Touche",text:Binding(get:{m.bindings[i]},set:{ value in
                                var all = m.bindings
                                all[i] = value
                                m.data.keys = Array(all.prefix(2))
                                m.data.extraKeys = Array(all.suffix(4))
                            }))
                        }
                    }
                    Button("Par défaut"){m.data.keys = ["←","→"];m.data.extraKeys = nil}
                }
            }
            OutputEditor()
        }.padding().frame(minWidth:660,minHeight:430).tint(emerald).preferredColorScheme(.dark)
        .sheet(item:$edit){EntryEditor(entry:$0)}
    }
}
