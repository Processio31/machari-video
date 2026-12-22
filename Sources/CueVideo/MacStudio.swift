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
    @AppStorage("studio.wide") private var wide = false
    @AppStorage("studio.split") private var split = 0.53
    @State private var splitStart: CGFloat?
    @ObservedObject var shelf = Shelf.shared

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    monitor(false)
                    transitions
                    monitor(true)
                }
                .frame(height: max(285,min(geo.size.height * split,geo.size.height-228)))
                Capsule().fill(T.lineStrong).frame(width:76,height:4)
                    .frame(maxWidth:.infinity).frame(height:14).contentShape(Rectangle())
                    .gesture(DragGesture(coordinateSpace:.global).onChanged { v in
                        if splitStart == nil { splitStart = split }
                        split = min(0.74,max(0.31,(splitStart ?? split)+v.translation.height/geo.size.height))
                    }.onEnded { _ in splitStart = nil })
                HSplitView {
                    if !wide { StudioDock(library: AnyView(SourceShelf())).frame(minWidth: 580) }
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
                Text(input.map(shelf.name) ?? (live ? "Noir" : "Choisir une source")).lineLimit(1)
            }.font(.sans(12, .bold)).foregroundStyle(.black)
                .padding(.horizontal, 10).frame(height: 28).background(color)
            ZStack {
                if live { ProgramPicture() } else if let test = bus.rehearsal { TransitionPicture(run: test) } else { StudioPicture(source: input) }
                if input == nil && (live || art.preview == nil) && bus.run == nil && bus.rehearsal == nil && (!live || art.onAir.allSatisfy { $0 == nil }) {
                    Label(live ? "Sortie au noir" : "Sélectionner une caméra ou un média",
                          systemImage: live ? "display" : "square.grid.2x2")
                        .foregroundStyle(.secondary).font(.sans(14, .medium))
                }
                if !live { PreviewGraphic() }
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

    private var mixer: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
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
