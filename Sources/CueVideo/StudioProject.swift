import MachariSuite
import SwiftUI
import Combine
import AVFoundation
import CueATEM

struct StudioProject: Codable {
    struct Asset: Codable { var id: UUID; var url: URL }
    var version = 1
    var media: [Asset]
    var music: URL?
    var cameras: [PTZCamera]
    var pictures: [String:String]
    var sources: [VolunteerSource]
    var tracks: [Strip]
    var mainDevice: String?
    var headphoneDevice: String?
    var transitions: TakeSettings
    var scenes: [Composition]
    var titles: [Graphic]
    var overlays: [Graphic?]
    var fps: Int
    var height: Int
    var favorites: Set<UUID>?
    var shelf: ShelfLayout?
    var suite:Data?
    var portable:[String:String]?

    static func snapshot() -> Self {
        let config = Booth.shared.store.config
        let bus = StudioBus.shared
        let art = Artwork.shared
        return StudioProject(media: bus.clips.map { Asset(id: $0.id, url: $0.url) },
             music: (bus.music.currentItem?.asset as? AVURLAsset)?.url,
             cameras: config.cameras, pictures: config.pictures, sources: config.sources,
             tracks: AudioDesk.shared.tracks, mainDevice: MixOutput.uid(AudioDesk.shared.mainID),
             headphoneDevice: MixOutput.uid(AudioDesk.shared.cueID), transitions: bus.fx,
             scenes: art.scenes, titles: art.titles, overlays: art.slots,
             fps: VideoProfile.shared.fps, height: VideoProfile.shared.height, favorites: art.favorites,shelf:Shelf.shared.layout)
    }

    func validate() throws {
        func unique<T: Identifiable>(_ items: [T]) -> Bool { Set(items.map(\.id)).count == items.count }
        let graphics = scenes.flatMap(\.layers) + titles + overlays.compactMap { $0 }
        let ids = media.map(\.id) + cameras.map(\.id) + scenes.map(\.id)
        if let shelf {
            guard unique(shelf.entries), unique(shelf.feeds), shelf.feeds.allSatisfy({ $0.valid && (1...240).contains($0.fps) && (0...2).contains($0.crop) }),
                Set(shelf.feeds.map(\.id)).isDisjoint(with:ids) else { throw CocoaError(.fileReadCorruptFile) }
        }
        guard version == 1, overlays.count == 4, unique(tracks), unique(titles), unique(sources),
              Set(ids).count == ids.count, [720,1080,2160].contains(height), [25,30,50,60].contains(fps),
              tracks.filter({ $0.kind == "main" }).map(\.id) == ["main"],
              tracks.contains(where: { $0.kind == "music" && $0.id == "music" }),
              (0.1...10).contains(transitions.duration), (0.25...3).contains(transitions.zoom),
              tracks.allSatisfy({ (0...1).contains($0.volume) && (-24...24).contains($0.gain) &&
                  (0...2000).contains($0.delay) && (-1...1).contains($0.pan) &&
                  [$0.low, $0.mid, $0.high].allSatisfy { abs($0) <= 15 } &&
                  (1...20).contains($0.ratio) && (-60...0).contains($0.threshold) && (0...63).contains($0.channel) }),
              tracks.filter({ $0.kind == "network" }).allSatisfy({ t in
                  if t.address.isEmpty { return true }
                  guard let url = URLComponents(string: t.address) else { return false }
                  return url.user == nil && url.password == nil && url.query == nil
              }),
              !cameras.contains(where: { $0.rtspAddressHasLogin }),
              media.allSatisfy({ $0.url.isFileURL }), music?.isFileURL != false,
              transitions.sting?.isFileURL != false, transitions.mask?.isFileURL != false,
              scenes.allSatisfy({ unique($0.layers) }),
              graphics.allSatisfy({ g in
                  (0.02...2).contains(g.w) && (0.02...2).contains(g.h) && (1...86400).contains(g.seconds) &&
                  (0...86400).contains(g.duration) && (0...30).contains(g.wait) && (0...5).contains(g.speed) &&
                  (0...3).contains(g.cropX) && (0...3).contains(g.cropY) && (8...260).contains(g.size) &&
                  (g.file == nil || g.file?.isFileURL == true || (g.kind == .web && g.file?.scheme == "https"))
              }) else { throw CocoaError(.fileReadCorruptFile) }
    }
}

final class ProjectStore: ObservableObject {
    static let shared = ProjectStore()
    @Published var note = ""
    var path: URL { Booth.shared.store.url.deletingLastPathComponent().appendingPathComponent("studio-v1.json") }
    private var bag = Set<AnyCancellable>()
    private var enabled = false

    func start() {
        let config = Booth.shared.store
        guard !config.readOnly else { return }
        if FileManager.default.fileExists(atPath: path.path) {
            do { try restore(path, includeCameras: false) }
            catch {
                note = "Projet illisible. Sauvegarde auto suspendue."
                return
            }
        }
        observe()
    }
    private func observe() {
        guard !enabled else { return }
        enabled = true
        let bus = StudioBus.shared, art = Artwork.shared
        let audio = AudioDesk.shared, profile = VideoProfile.shared
        func changes<P: Publisher>(_ p: P) -> AnyPublisher<Void,Never> where P.Failure == Never {
            p.dropFirst().map { _ in () }.eraseToAnyPublisher()
        }
        Publishers.MergeMany([changes(Shelf.shared.$layout),changes(bus.$clips), changes(bus.$fx), changes(bus.$musicName),
            changes(art.$favorites),changes(art.$scenes), changes(art.$titles), changes(art.$slots), changes(audio.$tracks),
            changes(audio.$cueID), changes(audio.$mainID), changes(profile.$fps), changes(profile.$height), changes(Booth.shared.store.$config)])
            .debounce(for: .milliseconds(550), scheduler: RunLoop.main)
            .sink { [weak self] in self?.save() }.store(in: &bag)
    }
    func save() {
        guard enabled else { return }
        do { try write(path); note = "" }
        catch { note = "Échec de sauvegarde · vérifier les sources et les URL sans identifiants." }
    }
    func write(_ url: URL) throws {
        var project = StudioProject.snapshot()
        if url != path {project.suite = try Suite.shared.archive()}
        try project.validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted,.sortedKeys]
        let bytes = try encoder.encode(project)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: url, options: .atomic)
    }
    func restore(_ url: URL, includeCameras: Bool) throws {
        var p = try JSONDecoder().decode(StudioProject.self, from: Data(contentsOf: url))
        try p.resolve(in:url.deletingLastPathComponent())
        try p.validate()
        let bus = StudioBus.shared, art = Artwork.shared, audio = AudioDesk.shared
        guard bus.live == nil, !bus.fading, bus.rehearsal == nil else { throw CocoaError(.userCancelled) }
        let clips = p.media.compactMap { StudioClip($0.url, id: $0.id) }
        let missing = p.media.filter { asset in !clips.contains { $0.id == asset.id } }
        let musicMissing = p.music.map { !FileManager.default.fileExists(atPath: $0.path) } ?? false
        if includeCameras && (!missing.isEmpty || musicMissing) { throw CocoaError(.fileReadNoSuchFile) }
        if includeCameras,let suite = p.suite {try Suite.shared.restore(suite)}
        InputHub.shared.reset()
        audio.stopInputs()
        bus.music.pause()
        bus.music.replaceCurrentItem(with: nil)
        bus.musicName = ""
        for i in 0..<4 { art.clear(i) }
        bus.preview = nil
        audio.tracks = p.tracks
        audio.restoreDevices(main: p.mainDevice, phones: p.headphoneDevice)
        if includeCameras {
            Booth.shared.store.update { c in c.cameras = p.cameras; c.sources = p.sources; c.pictures = p.pictures }
        }
        Shelf.shared.layout = p.shelf ?? ShelfLayout()
        bus.clips = clips
        clips.forEach { bus.prepare($0) }
        if let file = p.music, FileManager.default.fileExists(atPath: file.path) {
            bus.music.replaceCurrentItem(with: AVPlayerItem(url: file))
            bus.musicName = file.lastPathComponent
            audio.prepare(bus.music,id: "music")
        }
        bus.fx = p.transitions
        art.scenes = p.scenes
        art.titles = p.titles
        if p.favorites == nil { art.titles += (11..<Graphic.styles.count).map(Graphic.titleStyle) }
        art.preview = nil
        art.favorites = p.favorites ?? []
        art.slots = p.overlays
        VideoProfile.shared.height = p.height
        VideoProfile.shared.fps = p.fps
        if !missing.isEmpty || (p.music != nil && bus.musicName.isEmpty) {
            bus.error = "Médias indisponibles. Rebranche le volume et relance avant d’enregistrer."
            throw CocoaError(.fileReadNoSuchFile)
        }
    }
    func choose(importing: Bool) {
        let panel: NSSavePanel = importing ? NSOpenPanel() : NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Machari.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            if importing {
                let confirm = NSAlert()
                confirm.messageText = "Charger ce projet de confiance ?"
                confirm.informativeText = "Les réglages actuels, caméras et sources seront remplacés. Les entrées audio seront fermées. Le projet peut contenir des pages web."
                confirm.addButton(withTitle: "Charger")
                confirm.addButton(withTitle: "Annuler")
                guard confirm.runModal() == .alertFirstButtonReturn else { return }
                if enabled { try write(path.deletingLastPathComponent().appendingPathComponent("studio-previous.json")) }
                try restore(url, includeCameras: true)
                observe()
                save()
            } else { try write(url) }
        } catch { StudioBus.shared.error = error.localizedDescription }
    }
}

struct ProjectMenu: View {
    @ObservedObject var store = ProjectStore.shared
    @ObservedObject var bus = StudioBus.shared
    @ObservedObject var profile = VideoProfile.shared
    var body: some View {
        Menu {
            Button("Copier avec les médias…"){store.exportFolder()}
            Button("Exporter la configuration…") { store.choose(importing: false) }
            Button("Importer au noir…") { store.choose(importing: true) }.disabled(bus.live != nil || bus.fading)
            Divider()
            Picker("Hauteur de sortie", selection: $profile.height) {
                ForEach([720,1080,2160],id: \.self) { Text("\($0)p").tag($0) }
            }
            Picker("Cadence RTSP", selection: $profile.fps) {
                ForEach([25,30,50,60],id: \.self) { Text("\($0) i/s").tag($0) }
            }
            if !store.note.isEmpty { Text(store.note) }
        } label: { Image(systemName: store.note.isEmpty ? "folder" : "exclamationmark.triangle.fill") }
        .fixedSize().help(store.note.isEmpty ? "Projet et format de sortie" : store.note)
    }
}
