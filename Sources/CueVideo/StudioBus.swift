import SwiftUI
import AVFoundation
import UniformTypeIdentifiers
import CueATEM

final class StudioClip: Identifiable {
    let id = UUID()
    let url: URL
    let image: NSImage?
    let player: AVPlayer?

    init?(_ url: URL) {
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
    var id: UUID {
        switch self { case .camera(let c): return c.id; case .clip(let c): return c.id }
    }
    var name: String {
        switch self { case .camera(let c): return c.name; case .clip(let c): return c.url.lastPathComponent }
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

    private func mix() {
        let volume = muted ? 0 : master
        live?.player?.volume = muteVideo ? 0 : video * volume
        music.volume = muteBed ? 0 : bed * volume
    }

    func take(fade: Bool, black: Bool = false) {
        guard !fading, black || (preview != nil && preview?.id != live?.id) else { return }
        let previous = live
        previous?.player?.pause()
        previous?.player?.isMuted = true
        fading = fade
        live = black ? nil : preview
        if !black || previous != nil { preview = previous }
        mix()
        live?.player?.isMuted = false
        live?.player?.play()
        if fade {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                self.fading = false
            }
        }
        if let player = previous?.player {
            DispatchQueue.main.asyncAfter(deadline: .now() + (fade ? 0.5 : 0)) {
                if player !== self.live?.player { player.seek(to: .zero) }
            }
        }
    }

    func load(audio: Bool) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = audio ? [.audio] : [.image, .movie]
        panel.allowsMultipleSelection = !audio
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if audio {
                guard AVURLAsset(url: url).isPlayable else { error = url.lastPathComponent; continue }
                music.pause()
                music.replaceCurrentItem(with: AVPlayerItem(url: url))
                musicName = url.lastPathComponent
                mix()
            } else if let clip = StudioClip(url) {
                clips.append(clip)
                if preview == nil { preview = .clip(clip) }
            } else { error = url.lastPathComponent }
        }
    }
}

// One AVPlayer per clip keeps the control monitor and the projector synchronized.
struct ClipLayer: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layer = AVPlayerLayer(player: player)
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {
        (view.layer as? AVPlayerLayer)?.player = player
    }
}

struct CleanCamera: View {
    let picture: CameraPicture
    @State private var frame: CGImage?
    @State private var active: CameraPicture?
    var body: some View {
        Color.black.overlay {
            if let frame { Image(decorative: frame, scale: 1).resizable().scaledToFit() }
        }
        .onAppear { active = picture; picture.retain() }
        .onDisappear { active?.release(); active = nil }
        .onReceive(picture.frames) { frame = $0 }
    }
}

private struct FeedID: Hashable { let camera: PTZCamera; let ndi: String? }

struct StudioPicture: View {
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
                else if let player = clip.player { ClipLayer(player: player) }
            case nil: EmptyView()
            }
        }.clipped()
    }
}

struct ProgramPicture: View {
    @ObservedObject var bus = StudioBus.shared
    var body: some View {
        ZStack {
            StudioPicture(source: bus.live).id(bus.live?.id)
                .transition(.opacity)
        }
        .animation(bus.fading ? .linear(duration: 0.5) : nil, value: bus.live?.id)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
    }
}
