import SwiftUI
import CueATEM

struct EditorTarget: Identifiable {
    var id = UUID()
    var scene: Composition
    var title = false
    var slot: Int?
}

struct StudioDock: View {
    @ObservedObject var bus = StudioBus.shared
    @ObservedObject var art = Artwork.shared
    @EnvironmentObject var ptz: PTZController
    @State private var section = 0
    @State private var target: EditorTarget?
    @State private var channel = 0
    let library: AnyView
    var sources: [StudioInput] { ptz.cameras.map(StudioInput.camera) + bus.clips.map(StudioInput.clip) }
    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Picker("Bibliothèque", selection: $section) {
                    Text("Sources").tag(0); Text("Scènes").tag(1); Text("Habillages").tag(2)
                }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 288)
                Spacer()
                ForEach(0..<4, id: \.self) { i in channelButton(i) }
                ProjectMenu()
            }
            switch section {
            case 1: sceneList
            case 2: titles
            default: library
            }
        }.frame(maxHeight: .infinity, alignment: .top)
        .sheet(item: $target) { item in LayerEditor(target: item) }
    }

    private func channelButton(_ i: Int) -> some View {
        let active = art.onAir[i] != nil || art.waiting.contains(i)
        return Button {
            if active { art.clear(i) }
            else if let g = art.slots[i] { art.show(i,g) }
            else { assign(i, Graphic.titleStyle(1)) }
        } label: {
            Text("O\(i+1)").font(.system(size: 12, weight: .bold)).frame(width: 23)
        }.buttonStyle(.borderedProminent).tint(active ? .red : art.slots[i] != nil ? .blue : T.surfaceRaised)
        .help((art.slots[i]?.name ?? "Configurer le canal") + " · clic droit pour modifier")
        .contextMenu {
            Button("Modifier l’incrustation") { assign(i, art.slots[i] ?? Graphic.titleStyle(1)) }
            ForEach(sources) { src in
                Button(src.name) {
                    art.slots[i] = Graphic(name: src.name, source: src.id, x: 0.68, y: 0.06, w: 0.27, h: 0.27)
                }
            }
            Button("Vider le canal") { art.clear(i); art.slots[i] = nil }
        }
    }

    func assign(_ i: Int, _ g: Graphic) {
        target = EditorTarget(scene: Composition(name: g.name, layers: [g]), title: true, slot: i)
    }
    private var sceneList: some View {
        VStack {
            HStack {
                Menu("Nouvelle scène") {
                    ForEach(Composition.layouts.indices, id: \.self) { i in
                        Button(Composition.layouts[i]) { target = EditorTarget(scene: Composition.layout(i, sources: sources)) }
                    }
                }.fixedSize()
                Spacer()
                Text("Clic pour prévisualiser").font(.caption).foregroundStyle(.secondary)
            }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 165))]) {
                    ForEach(art.scenes) { scene in
                        VStack {
                            Button { if !bus.fading { bus.preview = .scene(scene) } } label: {
                                Color.black.aspectRatio(16/9,contentMode: .fit).overlay { ScenePicture(scene: scene) }
                                    .overlay(Rectangle().strokeBorder(bus.live?.id == scene.id ? Color.red : (bus.preview?.id == scene.id ? .green : .gray), lineWidth: 2))
                            }.buttonStyle(.plain)
                            HStack {
                                Text(scene.name).lineLimit(1); Spacer()
                                Button { target = EditorTarget(scene: scene) } label: { Image(systemName: "slider.horizontal.3") }
                            }
                        }.contextMenu {
                            Button("Dupliquer") { var copy = scene; copy.id = UUID(); copy.name += " · copie"; art.scenes.append(copy) }
                            Button("Supprimer", role: .destructive) {
                                if bus.preview?.id == scene.id { bus.preview = nil }
                                art.scenes.removeAll { $0.id == scene.id }
                            }.disabled(bus.live?.id == scene.id || bus.fading)
                        }
                    }
                }
            }
        }.padding(8).background(T.surface)
    }
    private var titles: some View {
        VStack {
            HStack {
                Menu("Nouveau modèle") {
                    ForEach(Graphic.styles.indices,id: \.self) { i in
                        Button(Graphic.styles[i]) { target = EditorTarget(scene: Composition(layers: [.titleStyle(i)]), title: true) }
                    }
                }.fixedSize()
                Spacer()
                Picker("Canal", selection: $channel) {
                    ForEach(0..<4,id: \.self) { Text("O\($0+1)").tag($0) }
                }.pickerStyle(.segmented).frame(width: 225)
            }
            ScrollView {
                LazyVStack {
                    ForEach(art.titles) { g in
                        HStack {
                            Circle().fill(Color(studioHex: g.accent)).frame(width: 9)
                            VStack(alignment: .leading) {
                                Text(g.name).bold()
                                Text(g.title + "  " + g.subtitle).font(.caption).foregroundStyle(.secondary)
                            }.lineLimit(1)
                            Spacer()
                            Button("Éditer") { target = EditorTarget(scene: Composition(layers: [g]), title: true) }
                            Button("Affecter") { art.slots[channel] = g }
                            Button("Diffuser O\(channel+1)") { art.slots[channel] = g; art.show(channel,g) }
                                .buttonStyle(.borderedProminent).tint(.red)
                        }.padding(7).background(T.surfaceRaised).contextMenu {
                            Button("Dupliquer") { art.titles.insert(g.copy(), at: 0) }
                            Button("Supprimer",role: .destructive) { art.titles.removeAll { $0.id == g.id } }
                        }
                    }
                }
            }
        }.padding(8).background(T.surface)
    }
}

struct LayerEditor: View {
    let target: EditorTarget
    @State private var scene: Composition
    @State private var selected: UUID?
    @State private var magnet = true
    @State private var guides = true
    @State private var origin: Graphic?
    @ObservedObject var art = Artwork.shared
    @ObservedObject var bus = StudioBus.shared
    @EnvironmentObject var ptz: PTZController
    @Environment(\.dismiss) var dismiss
    var sources: [StudioInput] { ptz.cameras.map(StudioInput.camera) + bus.clips.map(StudioInput.clip) }

    init(target: EditorTarget) {
        self.target = target
        _scene = State(initialValue: target.scene)
        _selected = State(initialValue: target.scene.layers.last?.id)
    }
    var body: some View {
        VStack {
            HStack {
                if !target.title { TextField("Nom de scène", text: $scene.name).frame(width: 170) }
                Toggle("Repères",isOn: $guides)
                Toggle("Magnétisme",isOn: $magnet)
                Spacer()
                Button("Annuler") { dismiss() }
                if !target.title && bus.live?.id == scene.id && !bus.fading &&
                    scene.layers.contains(where: { $0.kind == .text || $0.kind == .lower }) {
                    Button("Textes en direct") { bus.updateLiveText(scene) }
                        .help("Appliquer les modifications des textes existants au programme")
                }
                if let i = target.slot, art.onAir[i] != nil {
                    Button("Actualiser O\(i+1) en direct") {
                        guard var layer = scene.layers.first else { return }
                        layer.start = art.onAir[i]?.start ?? Date()
                        art.onAir[i] = layer
                        art.slots[i] = layer
                        bus.syncPlayers()
                    }.tint(.red)
                }
                Button("Enregistrer") { save() }.buttonStyle(.borderedProminent)
            }
            HSplitView {
                VStack {
                    canvas.aspectRatio(16/9, contentMode: .fit)
                    if !target.title { layerList }
                    Spacer(minLength: 0)
                }.frame(minWidth: 440).padding(6)
                ScrollView {
                    if let i = scene.layers.firstIndex(where: { $0.id == selected }) {
                        GraphicInspector(g: $scene.layers[i], sources: sources).id(scene.layers[i].id)
                    } else { Text("Ajouter ou sélectionner un calque").padding() }
                }.frame(minWidth: 316, idealWidth: 330)
            }
        }.padding().frame(minWidth: 880, idealWidth: 1040, minHeight: 530, idealHeight: 650)
            .background(T.bg)
    }
    func save() {
        if target.title, let g = scene.layers.first {
            if let i = target.slot { art.slots[i] = g }
            else if let index = art.titles.firstIndex(where: { $0.id == g.id }) { art.titles[index] = g }
            else { art.titles.insert(g, at: 0) }
        } else {
            if let i = art.scenes.firstIndex(where: { $0.id == scene.id }) { art.scenes[i] = scene }
            else { art.scenes.append(scene) }
            if !bus.fading { bus.preview = .scene(scene) }
        }
        dismiss()
    }
    private var canvas: some View {
        GeometryReader { geo in
            let scale = min(geo.size.width/1920, geo.size.height/1080)
            StageSurface {
                Color(studioHex: "#212938")
                ForEach($scene.layers) { $layer in
                    if !layer.hidden {
                        GraphicView(g: layer)
                            .contentShape(Rectangle())
                            .overlay(Rectangle().strokeBorder(selected == layer.id ? Color.cyan : .white.opacity(0.2), lineWidth: 4))
                            .gesture(drag($layer, resize: false, scale: scale))
                            .onTapGesture { selected = layer.id }
                            .overlay(alignment: .bottomTrailing) {
                                if selected == layer.id && !layer.locked {
                                    Rectangle().fill(.cyan).frame(width: 42, height: 42)
                                        .gesture(drag($layer, resize: true, scale: scale))
                                }
                            }.offset(x: layer.x*1920, y: layer.y*1080)
                    }
                }
                if guides {
                    ZStack {
                        Rectangle().inset(by: 0).stroke(.white.opacity(0.45),style: StrokeStyle(lineWidth: 2,dash: [12,12]))
                            .padding(.horizontal,96).padding(.vertical,54)
                        Rectangle().fill(.white.opacity(0.35)).frame(width: 2)
                        Rectangle().fill(.white.opacity(0.35)).frame(height: 2)
                    }.allowsHitTesting(false)
                }
            }
        }
    }
    func drag(_ binding: Binding<Graphic>, resize: Bool, scale: Double) -> some Gesture {
        DragGesture(coordinateSpace: .global).onChanged { event in
            guard !binding.wrappedValue.locked, scale > 0 else { return }
            if origin == nil { origin = binding.wrappedValue }
            guard let start = origin else { return }
            selected = start.id
            var g = start
            let x = event.translation.width / (1920 * scale), y = event.translation.height / (1080 * scale)
            func snap(_ v: Double, _ size: Double) -> Double {
                let targets = [0,0.05,0.5-size/2,0.95-size,1-size]
                return magnet ? targets.first { abs(v-$0) < 0.012 } ?? v : v
            }
            if resize {
                g.w = min(2,max(0.03,start.w+x))
                g.h = min(2,max(0.03,g.aspect ? start.h*g.w/start.w : start.h+y))
            } else {
                g.x = min(0.98,max(0.02-g.w,snap(start.x+x,g.w)))
                g.y = min(0.98,max(0.02-g.h,snap(start.y+y,g.h)))
            }
            binding.wrappedValue = g
        }.onEnded { _ in origin = nil }
    }
    private var layerList: some View {
        VStack {
            HStack {
                Menu("Ajouter") {
                    ForEach(sources) { source in
                        Button(source.name) { add(Graphic(name: source.name, source: source.id)) }
                    }
                    ForEach([ElementType.text,.box,.web], id: \.self) { kind in
                        Button(kind.rawValue) { add(Graphic(name: kind.rawValue,kind: kind,x: 0.1,y: 0.1,w: 0.55,h: 0.2,subtitle: "")) }
                    }
                    Menu("Habillage") { ForEach(art.titles) { g in Button(g.name) { add(g.copy()) } } }
                }.fixedSize()
                Spacer()
                if let i = scene.layers.firstIndex(where: { $0.id == selected }) {
                    Button("↑") { scene.layers.swapAt(i,i+1) }.disabled(i+1 >= scene.layers.count || scene.layers[i].locked)
                    Button("↓") { scene.layers.swapAt(i,i-1) }.disabled(i == 0 || scene.layers[i].locked)
                    Button("Dupliquer") { add(scene.layers[i].copy()) }
                    Button("Supprimer") { scene.layers.remove(at: i); selected = nil }.disabled(scene.layers[i].locked)
                }
            }
            ScrollView {
                ForEach(scene.layers.reversed()) { g in
                    HStack {
                        Button(g.name) { selected = g.id }.buttonStyle(.plain)
                        Spacer()
                        Button { change(g.id) { $0.hidden.toggle() } } label: { Image(systemName: g.hidden ? "eye.slash" : "eye") }
                        Button { change(g.id) { $0.locked.toggle() } } label: { Image(systemName: g.locked ? "lock" : "lock.open") }
                    }.padding(4).background(selected == g.id ? T.accent.opacity(0.24) : T.surface)
                }
            }
        }
    }
    func add(_ layer: Graphic) { scene.layers.append(layer); selected = layer.id }
    func change(_ id: UUID, _ edit: (inout Graphic) -> Void) {
        if let i = scene.layers.firstIndex(where: { $0.id == id }) { edit(&scene.layers[i]) }
    }
}
