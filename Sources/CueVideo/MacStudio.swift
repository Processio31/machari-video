import MachariSuite
import SwiftUI
import AVFoundation
import CueATEM

struct MacStudio: View {
    @ObservedObject var bus = StudioBus.shared
    @ObservedObject var yt = YouTubeDesk.shared
    @ObservedObject var model = Broadcast.shared
    var body: some View {
        WorkspaceCanvas()
        .sheet(isPresented:$yt.panel) { YouTubePanel() }
        .sheet(isPresented:$model.panel) { PublishPanel() }
        .alert("Machari Broadcast", isPresented: Binding(get: { bus.error != nil }, set: { _ in bus.error = nil })) {
            Button("OK") { bus.error = nil }
        } message: { Text(bus.error ?? "") }
    }
}

struct StudioModule:View {
    let key:Module
    let openWindow:OpenWindowAction
    @ObservedObject var art = Artwork.shared
    @ObservedObject var bus = StudioBus.shared
    @EnvironmentObject var booth: Booth
    @EnvironmentObject var ptz: PTZController

    private let previewColor = Color(red: 0.24, green: 0.84, blue: 0.47)
    private let liveColor = Color(red: 1, green: 0.27, blue: 0.34)
    @ObservedObject var shelf = Shelf.shared
    @ObservedObject var workspace = StudioWorkspace.shared
    var body: some View {
        switch key {
        case .text:LiveTextPanel()
        case .rundown:RundownPanel()
        case .preview,.program:monitor(key == .program)
        case .effects:ScrollView([.horizontal,.vertical]) { transitions }.fixedSize(horizontal:false,vertical:false)
        case .ptz: joystick
        case .mixer:mixer
        case .stream,.record: ScrollView(.horizontal) { BroadcastBar(open:openWindow,recording:key == .record) }
        case .sources,.scenes,.titles:
            StudioDock(section:key == .sources ? 0:key == .scenes ? 1:2).padding(5)
        default: if let i = Module.channels.firstIndex(of:key) {StudioDock(section:i+3)}
        }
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
                if !live { PreviewGraphic(); TextOutput(rehearsal:true) }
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
        }.frame(width:120)
    }

    @ViewBuilder private var joystick:some View {
            if case .camera(let c) = bus.preview, !(bus.live?.visible.contains(c.id) ?? false) && !art.onAir.contains(where: { $0?.source == c.id }) && !bus.fading {
                HStack {
                    Joystick { x, y in ptz.drive(x: x, y: y, camera: c.id) }
                        onEnd: { ptz.stopDrive(camera: c.id) }.frame(width: 74, height: 74)
                    ZoomRocker { ptz.zoom($0, camera: c.id) }.frame(width: 32, height: 82)
                }.id(c.id).onDisappear { ptz.stopDrive(camera: c.id); ptz.zoom(0, camera: c.id) }
            } else {Text("Choisir une caméra hors antenne en prévisualisation").font(.caption).padding(6)}
    }

    private var mixer: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                MixerRack(expanded: $workspace.layout.vertical)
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
