import MachariSuite
import SwiftUI
import CueATEM

struct ShelfEntry: Codable, Identifiable {
    var id = UUID()
    var source: UUID
    var alias: String?
}
struct ShelfLayout: Codable {
    var entries: [ShelfEntry] = []
    var feeds: [InputSpec] = []
    mutating func reconcile(_ ids: [UUID]) {
        let known = Set(ids)
        entries.removeAll { !known.contains($0.source) }
        var seen = Set(entries.map(\.source))
        for id in ids where seen.insert(id).inserted { entries.append(ShelfEntry(source:id)) }
    }
    mutating func move(_ from: UUID, onto target: UUID) {
        guard let a = entries.firstIndex(where: { $0.id == from }),
              let b = entries.firstIndex(where: { $0.id == target }), a != b else { return }
        let entry = entries.remove(at:a)
        entries.insert(entry,at:b)
    }
}
final class Shelf: ObservableObject {
    static let shared = Shelf()
    @Published var layout = ShelfLayout()
    @Published var adding = false
    var inputs: [StudioInput] { layout.feeds.map(StudioInput.feed) }
    func name(_ src: StudioInput) -> String {
        layout.entries.first { $0.source == src.id }?.alias ?? src.name
    }
    func duplicate(_ entry: ShelfEntry, name:String) {
        guard let index = layout.entries.firstIndex(where:{ $0.id == entry.id }) else { return }
        layout.entries.insert(ShelfEntry(source:entry.source,alias:name+" · copie"),at:index+1)
    }
    func rename(_ entry: ShelfEntry, name:String) {
        let title = name.trimmingCharacters(in:.whitespacesAndNewlines)
        if let i = layout.entries.firstIndex(where:{ $0.id == entry.id }) {
            layout.entries[i].alias = title.isEmpty ? nil : title
        }
    }
}

struct SourceShelf: View {
    @ObservedObject var suite = Suite.shared
    @EnvironmentObject var ptz: PTZController
    @EnvironmentObject var booth: Booth
    @ObservedObject var bus = StudioBus.shared
    @ObservedObject var shelf = Shelf.shared
    @ObservedObject var art = Artwork.shared
    @AppStorage("shelf.width") private var width = 193.0
    @AppStorage("shelf.list") private var list = false
    @AppStorage("shelf.kind") private var filter = 0
    @State private var editing:InputSpec?
    @State private var rename: ShelfEntry?
    @State private var title = ""
    @State private var enlarged: StudioInput?
    private var inputs: [StudioInput] {
        ptz.cameras.map(StudioInput.camera) + bus.clips.map(StudioInput.clip) + shelf.inputs
    }
    var body: some View {
        let sources = inputs
        let entries = shelf.layout.entries.filter { e in
            suite.accepts(e.source.uuidString) && (filter == 0 || (filter == 1 ? ptz.cameras.contains { $0.id == e.source } : bus.clips.contains { $0.id == e.source }))
        }
        return VStack(spacing:8) {
            ScrollView(.horizontal,showsIndicators:false) { HStack(spacing:8) {
                SourceAction(title:"+ Ajouter une source", prominent:true) { filter = 0; shelf.adding = true }
                Picker("Filtre",selection:$filter) {
                    Text("Tout").tag(0); Text("PTZ").tag(1); Text("Médias").tag(2)
                }.labelsHidden().pickerStyle(.segmented).frame(width:178)
                Spacer()
                Image(systemName:"rectangle.on.rectangle")
                Slider(value:$width,in:115...460,step:5).frame(minWidth:65,maxWidth:155).help("Taille des aperçus")
                Button { list.toggle() } label: { Image(systemName:list ? "square.grid.2x2" : "list.bullet") }
                    .help(list ? "Grille" : "Liste")
            } }.fixedSize(horizontal:false,vertical:true)
            if entries.isEmpty {
                ContentUnavailableView("Aucune source",systemImage:"video.badge.plus",description:Text("Choisis un périphérique, un flux ou un fichier."))
            } else {
                ScrollView {
                    LazyVGrid(columns:[list ? GridItem(.flexible()) : GridItem(.adaptive(minimum:width),spacing:8)],spacing:8) {
                        ForEach(entries) { entry in
                            if let src = sources.first(where: { $0.id == entry.source }) {
                                card(entry,src)
                            }
                        }
                    }
                }
            }
        }.padding(9).background(T.surface).frame(maxHeight:.infinity,alignment:.top)
        .onChange(of:sources.map(\.id),initial:true) { _,ids in
            var next = shelf.layout
            next.reconcile(ids)
            shelf.layout = next
        }
        .sheet(item:$editing) { AddInput(existing:$0) }
        .sheet(isPresented:$shelf.adding) { AddInput() }
        .sheet(item:$enlarged) { input in
            VStack {
                HStack { Text(shelf.name(input)).font(.headline); Spacer(); Button("Fermer") { enlarged = nil }.keyboardShortcut(.cancelAction) }
                StudioPicture(source:input).aspectRatio(16/9,contentMode:.fit)
            }.padding().frame(width:840)
        }
        .alert("Renommer la source",isPresented:Binding(get:{rename != nil},set:{ if !$0 {rename = nil} })) {
            TextField("Nom",text:$title)
            Button("Enregistrer") { if let rename { shelf.rename(rename,name:title) } }
            Button("Annuler",role:.cancel) {}
        }
    }

    private func card(_ entry:ShelfEntry,_ src:StudioInput) -> some View {
        let live = bus.live?.visible.contains(src.id) == true || art.onAir.contains { $0?.source == src.id }
        let next = bus.preview?.visible.contains(src.id) == true
        let tint = live ? Color.red : next ? .green : T.surfaceRaised
        let label = entry.alias ?? src.name
        let layout = list ? AnyLayout(HStackLayout(spacing:8)) : AnyLayout(VStackLayout(spacing:0))
        return layout {
            Button { if bus.run?.manual != true { bus.preview = src } } label: {
                Color.black.aspectRatio(16/9,contentMode:.fit)
                    .overlay { StudioPicture(source:src,tile:true) }.clipped()
                    .overlay(alignment:.topLeading) {
                        if live || next { Text(live ? "DIRECT":"PRÉVU").font(.caption.bold()).foregroundStyle(.black).padding(3).background(tint) }
                    }
            }.buttonStyle(.plain).frame(width:list ? min(width,350) : nil)
            HStack(spacing:4) {
                Text(label).lineLimit(1).font(.system(size:12,weight:.medium))
                Spacer(minLength:0)
                Button { enlarged = src } label: { Image(systemName:"arrow.up.left.and.arrow.down.right") }.buttonStyle(.plain).help("Agrandir")
                Menu { actions(entry,src,label,live) } label: { Image(systemName:"ellipsis") }.menuStyle(.borderlessButton).fixedSize()
            }.padding(6)
        }.background(T.surfaceRaised).overlay(Rectangle().strokeBorder(tint,lineWidth:2))
        .contextMenu { actions(entry,src,label,live) }
        .draggable(entry.id.uuidString)
        .dropDestination(for:String.self) { items,_ in
            guard let raw = items.first,let id = UUID(uuidString:raw) else { return false }
            shelf.layout.move(id,onto:entry.id)
            return true
        }
    }
    @ViewBuilder func actions(_ entry:ShelfEntry,_ src:StudioInput,_ label:String,_ live:Bool) -> some View {
        Button("Agrandir") { enlarged = src }
        Button("Renommer") { title = label; rename = entry }
        Button("Dupliquer la vignette") { shelf.duplicate(entry,name:label) }
        if case .clip(let clip) = src {
            Button("Copie indépendante") {
                if let copy = StudioClip(clip.url) { bus.prepare(copy); bus.clips.append(copy) }
            }
        }
        if case .camera = src { Button("Configurer les PTZ") { booth.show(.setup) } }
        if case .feed(let spec) = src, spec.needsStart {
            Button("Modifier la source…") { editing = spec }.disabled(live || bus.fading)
            FeedSwitch(spec:spec)
        }
        if shelf.layout.entries.filter({ $0.source == src.id }).count > 1 {
            Button("Retirer la vignette") { shelf.layout.entries.removeAll { $0.id == entry.id } }
        } else if !ptz.cameras.contains(where: { $0.id == src.id }) {
            Button("Retirer la source",role:.destructive) {
                if bus.preview?.id == src.id { bus.preview = nil }
                AudioDesk.shared.detach(src.id.uuidString)
                bus.clips.removeAll { $0.id == src.id }
                InputHub.shared.stop(src.id)
                shelf.layout.feeds.removeAll { $0.id == src.id }
            }.disabled(live || bus.fading || art.scenes.contains { $0.layers.contains { $0.source == src.id } })
        }
    }
}
