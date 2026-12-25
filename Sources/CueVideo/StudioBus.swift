import MachariSuite
import SwiftUI
import AVFoundation
import UniformTypeIdentifiers
import CueATEM

final class StudioClip: Identifiable {
    let id: UUID
    let url: URL
    let image: NSImage?
    let player: AVPlayer?

    init?(_ url: URL, id: UUID = UUID()) {
        self.id = id
        self.url = url
        if let still = NSImage(contentsOf: url), still.isValid {
            image = still
            player = nil
        } else {
            guard AVURLAsset(url: url).isPlayable else { return nil }
            image = nil
            player = AVPlayer(url: url)
            player?.isMuted = true
        }
    }
}

enum StudioInput: Identifiable {
    case camera(PTZCamera)
    case clip(StudioClip)
    case scene(Composition)
    case feed(InputSpec)
    var visible: Set<UUID> {
        if case .scene(let scene) = self { return scene.visible }
        return [id]
    }
    var id: UUID {
        switch self { case .feed(let f): return f.id; case .camera(let c): return c.id; case .clip(let c): return c.id; case .scene(let s): return s.id }
    }
    var name: String {
        switch self { case .feed(let f): return f.name; case .camera(let c): return c.name; case .clip(let c): return c.url.lastPathComponent; case .scene(let s): return s.name }
    }
    var player: AVPlayer? {
        if case .clip(let c) = self { return c.player }
        return nil
    }
}

final class StudioBus: ObservableObject {
    static let shared = StudioBus()
    @Published var clips: [StudioClip] = []
    @Published var preview: StudioInput?
    @Published private(set) var live: StudioInput?
    @Published private(set) var fading = false
    @Published var musicName = ""
    @Published var error: String?
    let music = AVPlayer()
    @Published var master: Float = 0.8 { didSet { mix() } }
    @Published var video: Float = 1 { didSet { mix() } }
    @Published var bed: Float = 0.5 { didSet { mix() } }
    @Published var muted = false { didSet { mix() } }
    @Published var muteVideo = false { didSet { mix() } }
    @Published var muteBed = false { didSet { mix() } }

    func prepare(_ clip: StudioClip) {
        guard let player = clip.player else { return }
        let desk = AudioDesk.shared
        let key = clip.id.uuidString
        if !desk.tracks.contains(where: { $0.id == key }) {
            desk.tracks.append(Strip(id: key, name: clip.url.lastPathComponent, kind: "clip"))
        }
        desk.prepare(player, id: key)
    }

    private func mix() {
        if self === StudioBus.shared { return }
        let volume = muted ? 0 : master
        live?.player?.volume = muteVideo ? 0 : video * volume
        music.volume = muteBed ? 0 : bed * volume
    }

    @Published var fx = TakeSettings()
    @Published var run: TransitionRun?
    @Published var rehearsal: TransitionRun?
    @Published var manualPosition = 0.0

    func take(fade: Bool, black: Bool = false) {
        var settings = fx
        if black { settings.style = .black } else if !fade { settings.style = .cut }
        begin(settings)
    }

    func begin(_ settings: TakeSettings, test: Bool = false, manual: Bool = false) {
        guard !fading, rehearsal == nil else { return }
        let black = settings.style == .black
        let edited: Bool
        if case .scene(let a) = preview, case .scene(let b) = live { edited = a != b }
        else { edited = false }
        guard black || (preview != nil && (preview?.id != live?.id || edited)) else { return }
        if settings.style == .stinger {
            guard let url = settings.sting, AVURLAsset(url: url).isPlayable else {
                error = "Sélectionne une vidéo Stinger lisible."
                return
            }
        }
        let transition = TransitionRun(from: live, to: black ? nil : preview, effect: settings, manual: manual)
        if test {
            rehearsal = transition
            transition.play { [weak self] in self?.rehearsal = nil }
            return
        }
        fading = settings.style != .cut
        if fading { run = transition }
        if manual { return }
        activate(transition)
        if fading {
            transition.play { [weak self] in self?.finish(transition) }
        } else { finish(transition) }
    }

    func scrub(_ position: Double) {
        guard rehearsal == nil else { return }
        if run == nil && position > 0 { begin(fx, manual: true) }
        guard let run, run.manual else { return }
        manualPosition = position
        run.amount = position
        if position >= 1 { activate(run); finish(run) }
        else if position <= 0 { self.run = nil; fading = false }
    }

    private func activate(_ t: TransitionRun) {
        if case .scene(var scene) = t.to {
            for i in scene.layers.indices { scene.layers[i].start = Date() }
            live = .scene(scene)
        } else { live = t.to }
        if t.from != nil || t.to != nil { preview = t.from }
        mix()
        syncPlayers()
    }

    func updateLiveText(_ scene: Composition) {
        guard !fading, case .scene(var current) = live, current.id == scene.id else { return }
        for i in current.layers.indices where [.text,.lower].contains(current.layers[i].kind) {
            guard var replacement = scene.layers.first(where: { $0.id == current.layers[i].id }),
                  replacement.kind == current.layers[i].kind else { continue }
            replacement.start = current.layers[i].start
            current.layers[i] = replacement
        }
        live = .scene(current)
    }

    private var playing = Set<UUID>()
    func syncPlayers() {
        guard self === StudioBus.shared else { return }
        var active = live?.visible ?? []
        for g in Artwork.shared.onAir.compactMap({ $0 }) where g.kind == .media {
            if let id = g.source { active.insert(id) }
        }
        let audio = AudioDesk.shared
        audio.active = active
        if let run, !run.manual { active.formUnion(run.from?.visible ?? []) }
        for clip in clips {
            guard let player = clip.player else { continue }
            if active.contains(clip.id) && !playing.contains(clip.id) {
                audio.ensureOutput()
                player.isMuted = false
                player.play()
            } else if !active.contains(clip.id) && playing.contains(clip.id) {
                player.pause()
                player.isMuted = true
                player.seek(to: .zero)
                audio.lane(clip.id.uuidString).queue.clear()
            }
        }
        playing = active
    }

    private func finish(_ t: TransitionRun) {
        run = nil
        fading = false
        manualPosition = 0
        syncPlayers()
    }

    func load(audio: Bool,only: UTType? = nil) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = only.map { [$0] } ?? (audio ? [.audio] : [.image,.movie])
        panel.allowsMultipleSelection = !audio
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if audio {
                guard AVURLAsset(url: url).isPlayable else { error = url.lastPathComponent; continue }
                music.pause()
                music.replaceCurrentItem(with: AVPlayerItem(url: url))
                AudioDesk.shared.prepare(music, id: "music")
                AudioDesk.shared.ensureOutput()
                musicName = url.lastPathComponent
                mix()
            } else if let clip = StudioClip(url) {
                prepare(clip)
                clips.append(clip)
                if preview == nil { preview = .clip(clip) }
            } else { error = url.lastPathComponent }
        }
    }
}

// One AVPlayer per clip keeps the control monitor and the projector synchronized.
struct ClipLayer: NSViewRepresentable {
    let player: AVPlayer
    var stretch = false
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layer = AVPlayerLayer(player: player)
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {
        (view.layer as? AVPlayerLayer)?.player = player
        (view.layer as? AVPlayerLayer)?.videoGravity = stretch ? .resize : .resizeAspect
    }
}

struct CleanCamera: View {
    @Environment(\.exportingProgram) var export
    let picture: CameraPicture
    var graphic: Graphic?
    @StateObject private var filter = FrameKey()
    @State private var frame: CGImage?
    @State private var active: CameraPicture?
    var body: some View {
        Group {
            if export {
                if let frame = picture.liveImage {
                    let result = graphic.flatMap { FrameLibrary.shared.keyed($0,frame) } ?? frame
                    Image(decorative:result,scale:1).resizable().scaledToFit()
                }
            } else if case .rtsp(let url, let camera) = picture, graphic == nil || graphic?.key == .off {
                RTSPVideo(feed: RTSPFeedHub.shared.feed(url,camera: camera),studio: true, stretch: graphic?.aspect == false)
            } else { converted }
        }
        .onAppear { active = picture; picture.retain() }
        .onDisappear { active?.release(); active = nil }
    }
    private var converted: some View {
        Color.clear.overlay {
            if let frame = graphic?.key == nil || graphic?.key == .off ? frame : filter.output {
                if graphic?.aspect == false { Image(decorative: frame, scale: 1).resizable() }
                else { Image(decorative: frame, scale: 1).resizable().scaledToFit() }
            }
        }
        .onReceive(picture.frames) { image in
            if let graphic, graphic.key != .off { filter.apply(image, graphic, movie: true) }
            else { frame = image }
        }
    }
}

private struct FeedID: Hashable { let camera: PTZCamera; let ndi: String? }

struct StudioPicture: View {
    @Environment(\.exportingProgram) var export
    let source: StudioInput?
    var tile = false
    @EnvironmentObject var ptz: PTZController
    @EnvironmentObject var store: ConfigStore
    var body: some View {
        Color.black.overlay {
            switch source {
            case .camera(let camera):
                if let current = ptz.cameras.first(where: { $0.id == camera.id }),
                   let picture = CameraPicture.of(current, store, role: tile ? .tile : .monitor) {
                    CleanCamera(picture: picture).id(FeedID(camera: current, ndi: store.ndi(current.atemInput)))
                } else if tile { Image(systemName: "video.slash").foregroundStyle(.gray) }
            case .clip(let clip):
                if let image = clip.image { Image(nsImage: image).resizable().scaledToFit() }
                else if let player = clip.player { if export { ExportVideo(player:player) } else { ClipLayer(player:player) } }
            case .feed(let spec): InputPicture(spec,tile:tile)
            case .scene(let scene): ScenePicture(scene: scene)
            case nil: EmptyView()
            }
        }.clipped()
    }
}

struct ProgramPicture: View {
    @Environment(\.exportingProgram) var exporting
    @ObservedObject var bus = StudioBus.shared
    var body: some View {
        ZStack {
            if let run = bus.run { TransitionPicture(run: run) }
            else { StudioPicture(source: bus.live) }
            OnAirGraphics()
            if exporting {TextOutput().composite(Date())} else {TextOutput()}
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.black)
    }
}
