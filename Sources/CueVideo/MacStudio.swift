import SwiftUI
import AVFoundation
import CueATEM

struct MacStudio: View {
    @ObservedObject var bus = StudioBus.shared
    @EnvironmentObject var booth: Booth
    @EnvironmentObject var ptz: PTZController
    @Environment(\.openWindow) private var openWindow
    private let orange = Color(red: 1, green: 0.59, blue: 0.14)
    private let green = Color(red: 0.24, green: 0.84, blue: 0.47)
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
                HStack(alignment: .top, spacing: 10) {
                    library
                    mixer.frame(width: 276)
                }
            }.padding(12)
        }
        .background(Color(red: 0.045, green: 0.06, blue: 0.085))
        .foregroundStyle(.white)
        .alert("Fichier illisible", isPresented: Binding(get: { bus.error != nil }, set: { _ in bus.error = nil })) {
            Button("OK") { bus.error = nil }
        } message: { Text(bus.error ?? "") }
    }

    private func monitor(_ live: Bool) -> some View {
        let input = live ? bus.live : bus.preview
        let color = live ? green : orange
        return VStack(spacing: 0) {
            HStack {
                Image(systemName: live ? "record.circle" : "rectangle.on.rectangle")
                Text(live ? "DIRECT" : "PRÉVISUALISATION").tracking(0.7)
                Spacer()
                Text(input?.name ?? (live ? "Noir" : "Choisir une source")).lineLimit(1)
            }.font(.sans(12, .bold)).foregroundStyle(.black)
                .padding(.horizontal, 10).frame(height: 28).background(color)
            ZStack {
                if live { ProgramPicture() } else { StudioPicture(source: input) }
                if input == nil {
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
            action("CUT", "Espace") { bus.take(fade: false) }
            action("Fondu", "0,5 s · Entrée") { bus.take(fade: true) }
            Button("Noir") { bus.take(fade: true, black: true) }
                .buttonStyle(.bordered).controlSize(.large)
            Divider()
            Button { openWindow(id: "program") } label: {
                Label("Sortie", systemImage: "display.2").frame(width: 96, height: 28)
            }.help("Déplacer la fenêtre programme sur le second écran et passer en plein écran.")
            if case .camera(let c) = bus.preview, c.id != bus.live?.id {
                HStack {
                    Joystick { x, y in ptz.drive(x: x, y: y, camera: c.id) }
                        onEnd: { ptz.stopDrive(camera: c.id) }.frame(width: 74, height: 74)
                    ZoomRocker { ptz.zoom($0, camera: c.id) }.frame(width: 32, height: 82)
                }.id(c.id).onDisappear { ptz.stopDrive(camera: c.id); ptz.zoom(0, camera: c.id) }
            }
        }.frame(width: 120)
    }

    private func action(_ title: String, _ detail: String, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(spacing: 2) {
                Text(title).font(.sans(16, .bold))
                Text(detail).font(.sans(11)).foregroundStyle(.secondary)
            }.frame(width: 116, height: 50).background(T.surfaceRaised, in: RoundedRectangle(cornerRadius: 5))
        }.buttonStyle(PressStyle()).disabled(bus.preview == nil || bus.fading)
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
        let live = bus.live?.id == source.id
        let next = bus.preview?.id == source.id
        let color = live ? green : (next ? orange : T.surfaceRaised)
        return Button { bus.preview = source } label: {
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
                    if next { bus.preview = nil }
                    bus.clips.removeAll { $0.id == clip.id }
                }.disabled(live || bus.fading)
            }
        }
    }

    private var mixer: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Label("Mixeur audio · Mac", systemImage: "slider.vertical.3").font(.sans(14, .bold))
                channel("Master", $bus.master, $bus.muted)
                Divider()
                channel("Vidéo en direct", $bus.video, $bus.muteVideo)
                transport(bus.live?.player)
                Divider()
                channel("Musique", $bus.bed, $bus.muteBed)
                Button(bus.musicName.isEmpty ? "Charger un fichier audio…" : bus.musicName) {
                    bus.load(audio: true)
                }.lineLimit(1).truncationMode(.middle)
                transport(bus.musicName.isEmpty ? nil : bus.music)
            }.padding(12)
        }.background(T.surface)
    }

    private func channel(_ name: String, _ level: Binding<Float>, _ mute: Binding<Bool>) -> some View {
        HStack {
            Button { mute.wrappedValue.toggle() } label: {
                Image(systemName: mute.wrappedValue ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .foregroundStyle(mute.wrappedValue ? Color.red : green)
            }.help("Couper ou rétablir le son")
            Text(name).font(.sans(12, .medium))
            Slider(value: level, in: 0...1).tint(green).accessibilityLabel(name)
            Text("\(Int(level.wrappedValue * 100)) %").font(.sans(11)).monospacedDigit().frame(width: 40)
        }
    }

    private func transport(_ player: AVPlayer?) -> some View {
        HStack {
            Button { player?.seek(to: .zero) } label: { Image(systemName: "backward.end.fill") }.help("Revenir au début")
            Button { player?.play() } label: { Image(systemName: "play.fill") }.help("Lecture")
            Button { player?.pause() } label: { Image(systemName: "pause.fill") }.help("Pause")
        }.disabled(player == nil)
    }
}
