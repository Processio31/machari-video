import SwiftUI
import AVFoundation
import CueATEM

struct MacStudio: View {
    @ObservedObject var art = Artwork.shared
    @ObservedObject var bus = StudioBus.shared
    @EnvironmentObject var booth: Booth
    @EnvironmentObject var ptz: PTZController
    @Environment(\.openWindow) private var openWindow
    private let previewColor = Color(red: 0.24, green: 0.84, blue: 0.47)
    private let liveColor = Color(red: 1, green: 0.27, blue: 0.34)
    @State private var wide = false
    @State private var filter = 0

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    monitor(false)
                    transitions
                    monitor(true)
                }
                .frame(height: min(geo.size.height * 0.56, (geo.size.width - 180) * 9 / 32 + 30))
                HSplitView {
                    if !wide { StudioDock(library: AnyView(library)).frame(minWidth: 580) }
                    mixer.frame(minWidth: 340, idealWidth: 370)
                }
            }.padding(12)
        }
        .background(Color(red: 0.045, green: 0.06, blue: 0.085))
        .foregroundStyle(.white)
        .alert("Machari Broadcast", isPresented: Binding(get: { bus.error != nil }, set: { _ in bus.error = nil })) {
            Button("OK") { bus.error = nil }
        } message: { Text(bus.error ?? "") }
    }

    private func monitor(_ live: Bool) -> some View {
        let input = live ? bus.live : bus.preview
        let color = live ? liveColor : previewColor
        return VStack(spacing: 0) {
            HStack {
                Image(systemName: live ? "record.circle" : "rectangle.on.rectangle")
                Text(live ? "DIRECT" : "PRÉVISUALISATION").tracking(0.7)
                Spacer()
                Text(input?.name ?? (live ? "Noir" : "Choisir une source")).lineLimit(1)
            }.font(.sans(12, .bold)).foregroundStyle(.black)
                .padding(.horizontal, 10).frame(height: 28).background(color)
            ZStack {
                if live { ProgramPicture() } else if let test = bus.rehearsal { TransitionPicture(run: test) } else { StudioPicture(source: input) }
                if input == nil && bus.run == nil && bus.rehearsal == nil && (!live || art.onAir.allSatisfy { $0 == nil }) {
                    Label(live ? "Sortie au noir" : "Sélectionner une caméra ou un média",
                          systemImage: live ? "display" : "square.grid.2x2")
                        .foregroundStyle(.secondary).font(.sans(14, .medium))
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(Rectangle().strokeBorder(color, lineWidth: 2))
    }

    private var transitions: some View {
        VStack(spacing: 8) {
            TransitionControls()
            Divider()
            Button { openWindow(id: "program") } label: {
                Label("Sortie", systemImage: "display.2").frame(width: 96, height: 28)
            }.help("Déplacer la fenêtre programme sur le second écran et passer en plein écran.")
            if case .camera(let c) = bus.preview, !(bus.live?.visible.contains(c.id) ?? false) && !art.onAir.contains(where: { $0?.source == c.id }) && !bus.fading {
                HStack {
                    Joystick { x, y in ptz.drive(x: x, y: y, camera: c.id) }
                        onEnd: { ptz.stopDrive(camera: c.id) }.frame(width: 74, height: 74)
                    ZoomRocker { ptz.zoom($0, camera: c.id) }.frame(width: 32, height: 82)
                }.id(c.id).onDisappear { ptz.stopDrive(camera: c.id); ptz.zoom(0, camera: c.id) }
            }
        }.frame(width: 120)
    }

    private var library: some View {
        let cameras = ptz.cameras.map(StudioInput.camera)
        let media = bus.clips.map(StudioInput.clip)
        let sources = filter == 1 ? cameras : (filter == 2 ? media : cameras + media)
        return VStack(spacing: 8) {
            HStack {
                Picker("Sources", selection: $filter) {
                    Text("Tout").tag(0)
                    Text("PTZ (\(cameras.count))").tag(1)
                    Text("Médias (\(media.count))").tag(2)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 270)
                Spacer()
                Button("Configurer les PTZ") { booth.show(.setup) }
                Button { filter = 0; bus.load(audio: false) } label: {
                    Label("Importer", systemImage: "plus")
                }.buttonStyle(.borderedProminent).tint(.blue)
            }
            if sources.isEmpty {
                ContentUnavailableView("Aucune source", systemImage: "video.badge.plus",
                    description: Text("Ajoute une caméra PTZ ou importe une image ou une vidéo."))
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 158, maximum: 260), spacing: 8)], spacing: 8) {
                        ForEach(sources) { source in tile(source) }
                    }
                }
            }
        }.padding(10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).background(T.surface)
    }

    private func tile(_ source: StudioInput) -> some View {
        let live = bus.live?.visible.contains(source.id) == true || Artwork.shared.onAir.contains { $0?.source == source.id }
        let next = bus.preview?.visible.contains(source.id) == true
        let color = live ? liveColor : (next ? previewColor : T.surfaceRaised)
        return Button { if bus.run?.manual != true { bus.preview = source } } label: {
            VStack(spacing: 0) {
                HStack(spacing: 5) {
                    if live || next { Image(systemName: live ? "record.circle" : "eye") }
                    Text(source.name).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    if source.player != nil { Image(systemName: "film") }
                }.font(.sans(12, .semibold)).padding(.horizontal, 7).frame(height: 24)
                    .foregroundStyle(live || next ? Color.black : Color.white).background(color)
                Color.black.aspectRatio(16/9, contentMode: .fit).overlay { StudioPicture(source: source, tile: true) }
            }.overlay(Rectangle().strokeBorder(color, lineWidth: 2))
        }.buttonStyle(PressStyle()).help("Prévisualiser " + source.name)
        .contextMenu {
            if case .clip(let clip) = source {
                Button("Retirer de la régie") {
                    if bus.preview?.id == source.id { bus.preview = nil }
                    AudioDesk.shared.tracks.removeAll { $0.id == clip.id.uuidString }
                    bus.clips.removeAll { $0.id == clip.id }
                }.disabled(live || bus.fading || Artwork.shared.scenes.contains { $0.layers.contains { $0.source == source.id } })
            }
        }
    }

    private var mixer: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                StudioVitals()
                MixerRack(expanded: $wide)
                if let player = bus.live?.player { HStack { Text("Vidéo"); transport(player) } }
                Button(bus.musicName.isEmpty ? "Charger un fichier audio…" : bus.musicName) {
                    bus.load(audio: true)
                }.lineLimit(1).truncationMode(.middle)
                transport(bus.musicName.isEmpty ? nil : bus.music)
            }.padding(12)
        }.background(T.surface)
    }

    private func transport(_ player: AVPlayer?) -> some View {
        HStack {
            Button { player?.seek(to: .zero) } label: { Image(systemName: "backward.end.fill") }.help("Revenir au début")
            Button { AudioDesk.shared.ensureOutput(); player?.play() } label: { Image(systemName: "play.fill") }.help("Lecture")
            Button { player?.pause() } label: { Image(systemName: "pause.fill") }.help("Pause")
        }.disabled(player == nil)
    }
}
