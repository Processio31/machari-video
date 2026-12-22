#if DEBUG
import AppKit
import SwiftUI
import ScreenCaptureKit
import CoreImage
import AVFoundation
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

    @MainActor static func programTest() async {
        let window = NSWindow(contentRect:NSRect(x:40,y:40,width:960,height:540),styleMask:[.borderless],backing:.buffered,defer:false)
        window.contentView = NSHostingView(rootView:ProgramWindow().booth())
        window.title = "Programme de contrôle"
        window.orderFront(nil)
        let settings = EncodeOptions(height:720,fps:25,bitrate:3400,hardware:false)
        let q = PCMQueue()
        let encoder = ProgramEncoder(settings,network:false,audio:q)
        encoder.report = { print("ENCODE",$0,$1,$2);fflush(stdout) }
        encoder.failure = { msg in print("ERREUR",msg);fflush(stdout) }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".mp4")
        do {
            try await Task.sleep(nanoseconds:500_000_000)
            try await encoder.start(file.path,window:window)
            for i in 0..<90 {
                q.put(1920) { sample in Stereo(repeating:0.03*sin(Float(sample)*Float.pi/24)) }
                if i == 30 { StudioBus.shared.take(fade:true) }
                if i == 60 { Artwork.shared.clear(0) }
                try await Task.sleep(nanoseconds:40_000_000)
            }
            encoder.stop()
            try await Task.sleep(nanoseconds:1_000_000_000)
            print("FICHIER",file.path)
            exit(0)
        } catch { print("ÉCHEC",error.localizedDescription);encoder.stop();exit(1) }
    }
    static func checkYouTube() {
        var template = YDraft()
        precondition(template.privacy == "private" && template.kids == nil)
        template.channel = "channel"
        template.kids = false
        let first = template.fresh()
        precondition(first.id != template.fresh().id && !first.title.contains("{date}"))
        let event = YEvent(id:"video1",draft:first,stream:"stream1")
        var saved = YStore()
        saved.history = [event]
        saved.pending = true
        saved.templates = [template]
        let bytes = try! JSONEncoder().encode(saved)
        let restored = try! JSONDecoder().decode(YStore.self,from:bytes)
        precondition(restored.pending && restored.history.first?.stream == "stream1")
        precondition(restored.history.first?.url.absoluteString == "https://www.youtube.com/watch?v=video1")
        precondition(restored.templates.first?.kids == false && event.qr != nil)
        precondition(GoogleLive.query(["state":"x+y&z"]) == "state=x%2By%26z")
        precondition(GoogleLive.desktopClient("123-test.apps.googleusercontent.com","test") != nil)
        precondition(GoogleLive.desktopClient("123-test.apps.googleusercontent.com.invalid","test") == nil)
        precondition(GoogleLive.desktopClient("123-test.apps.googleusercontent.com"," ") == nil)
        print("YouTube offline checks OK")
    }
    static func productionWAV() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:folder)}
        for path in ["Audio multipiste","Journaux"] {
            try FileManager.default.createDirectory(at:folder.appendingPathComponent(path),withIntermediateDirectories:true)
        }
        let audio = ProductionAudio()
        let render = MixRender()
        let lanes = [MixLane(),MixLane()]
        render.update(zip(lanes,Strip.defaults).map {MixRender.Route(lane:$0.0,config:$0.1,enabled:true)})
        let taps = try audio.start(folder:folder,tracks:Strip.defaults,mode:"both",bits:24)
        render.setTaps(taps)
        var l = [Float](repeating:0,count:1024),r = l
        for _ in 0..<12 {
            lanes[1].queue.put(1024){_ in Stereo(0.5,-0.5)}
            render.block(1024,left:&l,right:&r)
        }
        render.setTaps([:]);audio.stop();audio.queue.sync {}
        let urls = try FileManager.default.contentsOfDirectory(at:folder.appendingPathComponent("Audio multipiste"),includingPropertiesForKeys:nil)
        precondition(urls.count==4)
        for url in urls {
            let file = try AVAudioFile(forReading:url)
            precondition(file.length==12288)
            let pcm = AVAudioPCMBuffer(pcmFormat:file.processingFormat,frameCapacity:1024)!
            try file.read(into:pcm)
            let expected:Float = url.lastPathComponent.contains("0-Master-post") ? 0.2 : url.lastPathComponent.contains("1-Musique-raw") ? 0.5 : 0.25
            precondition(abs(pcm.floatChannelData![0][500]-expected)<0.001)
        }
        print("OK WAV · quatre pistes 24 bits, niveaux et longueurs")
    }
    static func run() {
        try! productionWAV()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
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
                if bus.fading { print("Diagnostic",bus.run?.amount as Any,bus.run?.timer?.isValid as Any, Thread.isMainThread) }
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
        precondition(art.titles.count >= 31)
        var g = Graphic.titleStyle(11)
        g.duration = 0.18
        g.speed = 0
        art.show(0,g)
        var edited = g
        edited.title = "Hors antenne"
        art.previewToggle(edited)
        precondition(art.onAir[0]?.id == g.id && art.onAir[0]?.title == g.title)
        art.extend(0,seconds:2)
        RunLoop.main.run(until: Date().addingTimeInterval(0.28))
        precondition(art.onAir[0] != nil)
        art.schedule(0,seconds:0.1)
        RunLoop.main.run(until: Date().addingTimeInterval(0.22))
        precondition(art.onAir[0] == nil && art.preview?.title == edited.title)
        art.previewToggle(edited)
        g.wait = 0.1
        art.show(0,g)
        art.cancelPending(0)
        RunLoop.main.run(until: Date().addingTimeInterval(0.18))
        precondition(art.onAir[0] == nil && art.pending.isEmpty)
        print("OK aperçu, minuteurs et annulation")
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
        let z = Shelf()
        z.layout.reconcile([a.id,b.id])
        let first = z.layout.entries[0], second = z.layout.entries[1]
        z.rename(first,name:"Plan large")
        z.duplicate(first,name:"Copie")
        z.layout.move(second.id,onto:first.id)
        z.layout.reconcile([a.id,b.id])
        precondition(z.layout.entries.count == 3 && z.layout.entries[0].source == b.id && z.layout.entries[1].alias == "Plan large")
        let saved = try! JSONDecoder().decode(ShelfLayout.self,from:JSONEncoder().encode(z.layout))
        precondition(saved.entries.map(\.id) == z.layout.entries.map(\.id))
        z.layout.reconcile([b.id])
        precondition(z.layout.entries.count == 1)
        precondition(InputSpec(kind:.rtsp,address:"rtsp://127.0.0.1/test").valid)
        precondition(!InputSpec(kind:.rtmp,address:"file:///invalid").valid)
        print("OK sources")
        for i in EncodeOptions.presets.indices {
            var profile = PublishProfile()
            profile.video.preset(i)
            try! profile.video.validate()
            let url = try! profile.destination("LOCAL-ONLY")
            precondition(!profile.video.args(network:true,check:false).joined().contains("LOCAL-ONLY"))
            precondition(!String(decoding:try! JSONEncoder().encode(profile),as:UTF8.self).contains("LOCAL-ONLY"))
            precondition(url.hasSuffix("/LOCAL-ONLY"))
        }
        print("OK profils")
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
        checkYouTube()
        exit(0)
    }
}
#endif
