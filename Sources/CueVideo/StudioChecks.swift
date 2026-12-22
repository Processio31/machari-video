#if DEBUG
import AppKit
import CoreImage
import CueATEM

enum StudioChecks {
    static func preview(_ file: String) {
        let studio = StudioBus.shared
        let art = Artwork.shared
        guard let logo = StudioClip(URL(fileURLWithPath: file)) else { return }
        studio.clips = [logo]
        let blue = Graphic(name: "Fond", kind: .box, accent: "#111D37")
        let icon = Graphic(name: "Logo", source: logo.id, x: 0.3, y: 0.06, w: 0.4, h: 0.62)
        var lower = Graphic.titleStyle(4)
        lower.title = "Machari Broadcast"
        lower.subtitle = "RÉGIE  /  MULTICAMÉRA"
        lower.w = 0.62
        let current = Composition(name: "Ouverture", layers: [blue,icon])
        var next = Graphic.titleStyle(9)
        next.title = "Bienvenue"
        next.subtitle = "MACHARI   /   LIVE"
        next.backing = "#132E37"
        let upcoming = Composition(name: "Accueil", layers: [next])
        art.scenes = [current,upcoming]
        art.slots[0] = lower
        studio.preview = .scene(current)
        studio.take(fade: false)
        studio.preview = .scene(upcoming)
        art.show(0,lower)
    }

    static func run() {
        let bus = StudioBus()
        let a = StudioInput.camera(PTZCamera())
        let b = StudioInput.camera(PTZCamera())
        bus.preview = a
        bus.take(fade: false)
        precondition(bus.live?.id == a.id)
        bus.preview = b
        bus.scrub(0.35)
        precondition(bus.live?.id == a.id && bus.run?.to?.id == b.id)
        bus.scrub(0)
        precondition(!bus.fading && bus.live?.id == a.id)
        bus.scrub(1)
        precondition(bus.live?.id == b.id && bus.preview?.id == a.id)
        for style in TakeStyle.allCases {
            var setting = TakeSettings()
            setting.style = style
            setting.duration = 0.1
            if style == .stinger {
                guard let file = ProcessInfo.processInfo.environment["CUEVIDEO_STING"] else { continue }
                setting.sting = URL(fileURLWithPath: file)
            }
            bus.preview = bus.live?.id == a.id ? b : a
            let target = bus.preview?.id
            bus.begin(setting)
            precondition(bus.live?.id == (style == .black ? nil : target))
            if style != .cut {
                precondition(bus.fading)
                RunLoop.main.run(until: Date().addingTimeInterval(0.22))
                precondition(!bus.fading)
            }
            print("OK", style.rawValue)
        }
        print("OK T-Bar")
        for i in Composition.layouts.indices {
            let scene = Composition.layout(i, sources: [a,b])
            let decoded = try! JSONDecoder().decode(Composition.self, from: JSONEncoder().encode(scene))
            precondition(scene == decoded)
            if i < 8 { precondition(decoded.visible == [a.id,b.id]) }
        }
        let art = Artwork.shared
        for i in 0..<4 { art.show(i, Graphic.titleStyle(i)) }
        art.clear(2)
        precondition(art.onAir.compactMap { $0 }.count == 3)
        for i in 0..<4 { art.clear(i) }
        print("OK layouts + overlays")
        let green = CIImage(color: CIColor(red: 0, green: 1, blue: 0))
        let img = Matte.context.createCGImage(green, from: CGRect(x: 0,y: 0,width: 4,height: 4))!
        var graphic = Graphic()
        for key in [KeyType.chroma,.luma] {
            graphic.key = key
            let filtered = Matte.process(img, graphic, movie: false)!
            let pixel = NSBitmapImageRep(cgImage: filtered).colorAt(x: 1,y: 1)!
            precondition(key == .chroma ? pixel.alphaComponent < 0.01 : pixel.alphaComponent > 0.99)
        }
        print("OK Chroma + Luma")
        let project = StudioProject.snapshot()
        try! project.validate()
        let data = try! JSONEncoder().encode(project)
        var again = try! JSONDecoder().decode(StudioProject.self, from: data)
        try! again.validate()
        precondition(again.tracks == project.tracks && again.titles == project.titles && again.overlays.count == 4)
        again.transitions.duration = 0
        precondition((try? again.validate()) == nil)
        print("OK configuration")
        let view = StudioBus()
        let scene = Composition(layers: [Graphic.titleStyle(2)])
        view.preview = .scene(scene)
        view.take(fade: false)
        var draft = scene
        draft.layers[0].title = "TEST"
        view.preview = .scene(draft)
        if case .scene(let original) = view.live { precondition(original.layers[0].title != "TEST") }
        view.updateLiveText(draft)
        if case .scene(let live) = view.live { precondition(live.layers[0].title == "TEST") }
        print("OK texte en direct")
        let mixer = MixRender()
        let main = MixLane(), music = MixLane()
        mixer.update([.init(lane: main, config: Strip.defaults[0],enabled: true),
                      .init(lane: music, config: Strip.defaults[1],enabled: true)])
        music.queue.put(1024) { _ in Stereo(0.5,-0.5) }
        var l = [Float](repeating: 0,count: 1024), r = l
        mixer.block(1024, left: &l, right: &r)
        precondition(abs(l[500] - 0.2) < 0.001 && abs(r[500]+0.2) < 0.001)
        precondition(abs(main.read().0 - 0.2) < 0.001)
        print("OK master PCM")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let file = folder.appendingPathComponent("test.json")
        art.scenes = [Composition.layout(4,sources: [a,b])]
        let expected = art.scenes
        try! ProjectStore.shared.write(file)
        art.scenes = []
        try! ProjectStore.shared.restore(file, includeCameras: false)
        precondition(art.scenes == expected && StudioBus.shared.live == nil && !art.onAir.contains { $0 != nil })
        try? FileManager.default.removeItem(at: folder)
        print("OK export / import")
        if let address = ProcessInfo.processInfo.environment["CUEVIDEO_AUDIO_LOCAL"],
           address.hasPrefix("http://127.0.0.1:") {
            let input = PCMQueue()
            let reader = StreamAudio(address: address,queue: input)!
            reader.start()
            RunLoop.main.run(until: Date().addingTimeInterval(1.3))
            var audio = [Stereo](repeating: .zero,count: 4096)
            input.pop(audio.count, into: &audio)
            let peak = audio.map { abs($0.x) }.max()!
            reader.stop()
            print("PCM réseau",peak)
            precondition(peak > 0.001 && peak < 0.03)
        }
        exit(0)
    }
}
#endif
