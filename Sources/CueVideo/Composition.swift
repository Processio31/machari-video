import SwiftUI
import AVFoundation
import WebKit
import CueATEM

enum ElementType: String, Codable, CaseIterable {
    case media = "Source", text = "Texte", lower = "Bandeau", box = "Forme", web = "HTML"
}
enum TitleMode: String, Codable, CaseIterable {
    case fixed = "Fixe", ticker = "Défilement", clock = "Horloge", countdown = "Compte à rebours"
}
enum KeyType: String, Codable, CaseIterable {
    case off = "Sans filtre", chroma = "Chroma", luma = "Luma", subject = "Sujet · Vision"
}
enum Entrance: String, Codable, CaseIterable {
    case none = "Cut", dissolve = "Fondu", left = "Gauche", rise = "Bas", zoom = "Zoom"
    case reveal = "Révélation", line = "Ligne", sequence = "Nom puis fonction", geo = "Géométrie", mask = "Masque"
    var animation: AnyTransition {
        switch self {
        case .reveal,.line,.sequence,.geo,.mask:
            return .modifier(active: MotionMask(phase:0,motion:self),identity:MotionMask(phase:1,motion:self))
        case .none: return .identity
        case .dissolve: return .opacity
        case .left: return .move(edge: .leading).combined(with: .opacity)
        case .rise: return .move(edge: .bottom).combined(with: .opacity)
        case .zoom: return .scale.combined(with: .opacity)
        }
    }
}
struct Graphic: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = "Calque"
    var kind = ElementType.media
    var source: UUID?
    var file: URL?
    var x = 0.0, y = 0.0, w = 1.0, h = 1.0
    var angle = 0.0, opacity = 1.0, radius = 0.0, border = 0.0, shadow = 0.0
    var cropX = 0.0, cropY = 0.0
    var locked = false, hidden = false, aspect = true
    var primary = "#FFFFFF", accent = "#11DCC8", backing = "#102137"
    var fill = 0.92
    var title = "Prénom Nom", subtitle = "Fonction"
    var font = "Helvetica Neue", size = 56.0, bold = true, spacing = 0.0, align = 0
    var outline = 0.0, mode = TitleMode.fixed, seconds = 60.0
    var key = KeyType.off, keyColor = "#00FF00", threshold = 0.32, softness = 0.08, spill = 0.0
    var design = 1
    var enter = Entrance.left, leave = Entrance.dissolve, speed = 0.4, duration = 0.0, wait = 0.0
    var lastDuration: Double?
    var start = Date()
    func copy() -> Graphic { var g = self; g.id = UUID(); return g }

    static let styles = ["Intervenant", "Nom et fonction", "Information", "Institution", "Conférence",
                         "Podcast", "Minimal", "Fil info", "Avec logo", "Plein écran", "Sous-titre"] + Signature.all.map(\.name)
    static func titleStyle(_ i: Int) -> Graphic {
        if i >= 11 { return Signature.all[i-11].make(i-11) }
        var g = Graphic(name: styles[i], kind: .lower, x: 0.055, y: 0.75, w: 0.56, h: 0.16, design: i)
        switch i {
        case 0: g.subtitle = ""; g.w = 0.4; g.h = 0.11; g.fill = 0.8
        case 2: g.title = "À suivre"; g.subtitle = "Programme de la soirée"; g.accent = "#FF7256"; g.w = 0.89
        case 3: g.font = "Georgia"; g.backing = "#123353"; g.accent = "#E6BD6F"; g.align = 1
        case 4: g.accent = "#ABC8FF"; g.backing = "#173EB3"; g.radius = 18; g.subtitle = "Conférence"
        case 5: g.accent = "#FF93DD"; g.backing = "#42184C"; g.radius = 72; g.enter = .rise; g.subtitle = "Podcast"
        case 6: g.backing = "#FFFFFF"; g.primary = "#122435"; g.accent = "#245673"; g.fill = 1; g.size = 46; g.w = 0.4
        case 7: g.mode = .ticker; g.x = 0; g.w = 1; g.h = 0.085; g.y = 0.895; g.title = "Les dernières informations"; g.subtitle = ""; g.size = 42; g.seconds = 12
        case 8: g.w = 0.65; g.accent = "#F2C14E"
        case 9: g.x = 0; g.y = 0; g.w = 1; g.h = 1; g.title = "Titre"; g.subtitle = "Événement"; g.align = 1; g.size = 112; g.enter = .zoom
        case 10: g.kind = .text; g.title = "Sous-titre"; g.subtitle = ""; g.x = 0.1; g.w = 0.8; g.h = 0.1; g.y = 0.84; g.align = 1; g.fill = 0.62; g.size = 44
        default: break
        }
        return g
    }
}
struct Composition: Identifiable, Codable, Equatable {
    var id = UUID()
    var name = "Scène"
    var layers: [Graphic] = []
    var visible: Set<UUID> { Set(layers.filter { !$0.hidden && $0.kind == .media }.compactMap(\.source)) }

    static let layouts = ["Image dans l’image","Côte à côte","Superposition","Trio","Mosaïque","Interview","Podcast","Présentation","Libre"]
    static func layout(_ i: Int, sources: [StudioInput]) -> Composition {
        let frames: [[Double]]
        switch i {
        case 0: frames = [[0,0,1,1],[0.65,0.61,0.31,0.31]]
        case 1: frames = [[0,0,0.5,1],[0.5,0,0.5,1]]
        case 2: frames = [[0,0,1,0.5],[0,0.5,1,0.5]]
        case 3: frames = [[0,0,0.66,1],[0.66,0,0.34,0.5],[0.66,0.5,0.34,0.5]]
        case 4: frames = [[0,0,0.5,0.5],[0.5,0,0.5,0.5],[0,0.5,0.5,0.5],[0.5,0.5,0.5,0.5]]
        case 5: frames = [[0.04,0.15,0.45,0.66],[0.51,0.15,0.45,0.66]]
        case 6: frames = [[0.03,0.08,0.3,0.78],[0.35,0.08,0.3,0.78],[0.67,0.08,0.3,0.78]]
        case 7: frames = [[0.74,0.3,0.25,0.4],[0.01,0.09,0.72,0.82]]
        default: frames = []
        }
        return Composition(name: layouts[i], layers: frames.enumerated().map { n, f in
            var g = Graphic(name: "Plan \(n+1)", source: n < sources.count ? sources[n].id : nil,
                            x: f[0], y: f[1], w: f[2], h: f[3])
            if i == 5 || i == 6 { g.radius = 30; g.border = 3 }
            return g
        })
    }
}

final class Artwork: ObservableObject {
    static let shared = Artwork()
    @Published var scenes: [Composition] = []
    @Published var titles: [Graphic] = (0..<Graphic.styles.count).map(Graphic.titleStyle)
    @Published var slots = Array<Graphic?>(repeating: nil, count: 4)
    @Published var onAir = Array<Graphic?>(repeating: nil, count: 4)
    @Published var waiting = Set<Int>()
    @Published var retiring:[Int:(Graphic,Date)] = [:]
    @Published var preview: Graphic?
    @Published var pending: [Int:UUID] = [:]
    @Published var deadlines: [Int:Date] = [:]
    @Published var favorites = Set<UUID>()
    private var jobs: [Int:DispatchWorkItem] = [:]
    private var delayed: [Int:DispatchWorkItem] = [:]

    func favorite(_ id: UUID) {
        if favorites.contains(id) { favorites.remove(id) } else { favorites.insert(id) }
    }
    func previewToggle(_ graphic: Graphic) {
        var g = graphic
        g.start = Date()
        g.hidden = false
        withAnimation(.easeInOut(duration:g.speed)) { preview = preview?.id == g.id ? nil : g }
    }
    func cancelPending(_ i: Int) {
        delayed.removeValue(forKey:i)?.cancel()
        pending[i] = nil
        waiting.remove(i)
    }
    func clear(_ i: Int, keepPending: Bool = false) {
        if !keepPending { cancelPending(i) }
        jobs.removeValue(forKey:i)?.cancel()
        deadlines[i] = nil
        let speed = onAir[i]?.speed ?? 0
        if let old = onAir[i],speed > 0 {
            let time = Date()
            retiring[i] = (old,time)
            DispatchQueue.main.asyncAfter(deadline:.now()+speed) { if self.retiring[i]?.1 == time { self.retiring[i] = nil } }
        }
        withAnimation(.easeInOut(duration:speed)) { onAir[i] = nil }
        StudioBus.shared.syncPlayers()
    }
    func schedule(_ i:Int,seconds:Double) {
        jobs.removeValue(forKey:i)?.cancel()
        deadlines[i] = nil
        guard onAir[i] != nil, seconds > 0 else { return }
        deadlines[i] = Date().addingTimeInterval(seconds)
        let hide = DispatchWorkItem { [weak self] in self?.clear(i,keepPending:true) }
        jobs[i] = hide
        DispatchQueue.main.asyncAfter(deadline:.now()+seconds,execute:hide)
    }
    func extend(_ i:Int,seconds:Double) {
        guard let end = deadlines[i] else { return }
        schedule(i,seconds:max(0,end.timeIntervalSinceNow)+seconds)
    }
    func show(_ i:Int,_ graphic:Graphic) {
        cancelPending(i)
        pending[i] = graphic.id
        waiting.insert(i)
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.pending[i] == graphic.id else { return }
            self.pending[i] = nil
            self.waiting.remove(i)
            self.delayed[i] = nil
            var g = graphic
            g.start = Date()
            g.hidden = false
            withAnimation(.easeInOut(duration:g.speed)) { self.onAir[i] = g }
            StudioBus.shared.syncPlayers()
            self.schedule(i,seconds:g.duration > 0 ? g.duration + (g.enter == .none ? 0 : g.speed) : 0)
        }
        delayed[i] = work
        if graphic.wait > 0 { DispatchQueue.main.asyncAfter(deadline:.now()+graphic.wait,execute:work) }
        else { work.perform() }
    }
}

struct WebGraphic: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.mediaTypesRequiringUserActionForPlayback = .all
        let view = WKWebView(frame: .zero, configuration: config)
        view.setValue(false, forKey: "drawsBackground")
        if url.isFileURL { view.loadFileURL(url, allowingReadAccessTo: url) }
        else if url.scheme == "https" { view.load(URLRequest(url: url)) }
        FrameLibrary.shared.register(view,url)
        return view
    }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}

struct TitleGraphic: View {
    let g: Graphic
    private var color: Color { Color(studioHex: g.primary) }
    private var accent: Color { Color(studioHex: g.accent) }
    private var alignment: Alignment { g.align == 1 ? .center : (g.align == 2 ? .trailing : .leading) }
    func lettering(_ string: String) -> some View {
        Text(string).font(.custom(g.font, size: g.size)).fontWeight(g.bold ? .bold : .regular)
            .tracking(g.spacing).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.25)
            .background {
                if g.outline > 0 {
                    ZStack {
                        ForEach(0..<8, id: \.self) { i in
                            Text(string).font(.custom(g.font, size: g.size)).fontWeight(g.bold ? .bold : .regular)
                                .tracking(g.spacing).foregroundStyle(.black).lineLimit(1).minimumScaleFactor(0.25)
                                .offset(x: cos(Double(i)*0.7854)*g.outline, y: sin(Double(i)*0.7854)*g.outline)
                        }
                    }
                }
            }
    }
    @ViewBuilder var headline: some View {
        switch g.mode {
        case .fixed: lettering(g.title)
        case .ticker:
            TimelineView(.animation(minimumInterval: 1/30)) { tick in
                let t = max(0, tick.date.timeIntervalSince(g.start) / max(1,g.seconds)).truncatingRemainder(dividingBy: 1)
                GeometryReader { geo in
                    let bounds = geo.size
                    lettering(g.title).fixedSize().visualEffect { view, proxy in
                        view.offset(x: bounds.width - t * (bounds.width + proxy.size.width), y: (bounds.height-proxy.size.height)/2)
                    }
                }.clipped()
            }
        case .clock: TimelineView(.periodic(from: .now, by: 1)) { tick in lettering(tick.date.formatted(date: .omitted, time: .standard)) }
        case .countdown:
            TimelineView(.periodic(from: .now, by: 1)) { tick in
                let left = max(0, Int(ceil(g.seconds - tick.date.timeIntervalSince(g.start))))
                lettering(String(format: "%02d:%02d", left/60, left%60))
            }
        }
    }
    @ViewBuilder private var ornament: some View {
        switch g.design {
        case 11,20,23,30:
            Image(systemName: g.design == 20 ? "bolt.fill" : "dot.radiowaves.left.and.right")
                .font(.system(size:44,weight:.black)).foregroundStyle(Color(studioHex:g.backing))
                .frame(width:120).frame(maxHeight:.infinity).background(accent)
        case 12,13,19,26:
            HStack(spacing:8) { ForEach(0..<3,id: \.self) { i in Rectangle().fill(accent.opacity(1-Double(i)*0.25)).frame(width: Double(24-i*8)) } }
                .rotationEffect(.degrees(-16)).padding(.leading,32)
        case 15,29:
            Image(systemName:"waveform").font(.system(size:72,weight:.semibold)).foregroundStyle(accent).padding(.leading,45)
        case 16,18,28: Image(systemName:"diamond.fill").font(.system(size:35)).foregroundStyle(accent).padding(.leading,35)
        case 14,17,21,22,24,27,31: Rectangle().fill(accent).frame(width: g.design == 17 ? 4 : 15)
        case 0,1: Rectangle().fill(accent).frame(width: 12)
        case 2,7:
            Image(systemName: g.design == 7 ? "text.line.first.and.arrowtriangle.forward" : "info.circle.fill")
                .font(.system(size: min(58, g.h * 520), weight: .bold))
                .foregroundStyle(Color(studioHex: g.backing)).frame(width: 124).frame(maxHeight: .infinity)
                .background(accent)
        case 4:
            HStack(spacing: 12) {
                ForEach(0..<3, id: \.self) { i in
                    Rectangle().fill(accent.opacity(1 - Double(i)*0.25)).frame(width: 14)
                }
            }.rotationEffect(.degrees(18)).padding(.leading, 32)
        case 5:
            HStack(spacing: 6) {
                ForEach([22,40,65,35,55,18], id: \.self) { n in
                    Capsule().fill(accent).frame(width: 7,height: CGFloat(n))
                }
            }.padding(.leading, 50)
        case 8: if g.file == nil { Rectangle().fill(accent).frame(width: 16) }
        default: EmptyView()
        }
    }

    var body: some View {
        HStack(spacing: 24) {
            if g.kind == .lower { ornament }
            if let file = g.file, let image = NSImage(contentsOf: file) {
                Image(nsImage: image).resizable().scaledToFit().frame(width: min(160,g.h * 830))
            }
            VStack(spacing: 5) {
                headline.frame(maxWidth: .infinity, alignment: alignment)
                if !g.subtitle.isEmpty {
                    Text(g.subtitle).font(.custom(g.font, size: g.size * 0.62)).foregroundStyle(accent)
                        .lineLimit(1).minimumScaleFactor(0.3).frame(maxWidth: .infinity, alignment: alignment)
                }
            }.padding(.horizontal, 22)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(studioHex: g.backing).opacity(g.fill))
            .overlay(alignment: .bottom) {
                if g.kind == .lower && (g.design == 3 || g.design == 6) {
                    Rectangle().fill(accent).frame(height: g.design == 3 ? 8 : 3)
                }
            }
            .overlay(alignment: .top) {
                if g.kind == .lower && g.design == 3 { Rectangle().fill(accent).frame(height: 3) }
            }
    }
}

struct GraphicView: View {
    @Environment(\.exportingProgram) var export
    let g: Graphic
    @EnvironmentObject var ptz: PTZController
    @EnvironmentObject var store: ConfigStore
    @ObservedObject var bus = StudioBus.shared
    @ViewBuilder private var bodyContent: some View {
        switch g.kind {
        case .box: Color(studioHex: g.accent)
        case .text, .lower: TitleGraphic(g: g)
        case .web: if let file = g.file { OutputPage(url:file) }
        case .media:
            if let spec = Shelf.shared.layout.feeds.first(where: { $0.id == g.source }) {
                InputPicture(spec)
            } else if let camera = ptz.cameras.first(where: { $0.id == g.source }),
               let picture = CameraPicture.of(camera, store, role: .monitor) {
                CleanCamera(picture: picture, graphic: g).id(camera)
            } else if let clip = bus.clips.first(where: { $0.id == g.source }) {
                if let image = clip.image { KeyedStill(image: image, graphic: g).id(clip.id) }
                else if let player = clip.player {
                    if export { ExportVideo(player:player,g:g) } else if g.key == .off { ClipLayer(player: player, stretch: !g.aspect) }
                    else { KeyedMovie(player: player, graphic: g).id(clip.id) }
                }
            }
        }
    }
    var body: some View {
        let width = 1920*g.w, height = 1080*g.h
        bodyContent.frame(width: width * (1 + g.cropX), height: height * (1 + g.cropY))
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: g.radius))
            .overlay(RoundedRectangle(cornerRadius: g.radius).strokeBorder(Color(studioHex: g.accent), lineWidth: g.border))
            .shadow(color: .black.opacity(g.shadow > 0 ? 0.8 : 0), radius: g.shadow, y: g.shadow/2)
            .opacity(g.opacity).rotationEffect(.degrees(g.angle))
    }
}

struct StageSurface<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        GeometryReader { geo in
            let scale = min(geo.size.width/1920, geo.size.height/1080)
            ZStack(alignment: .topLeading) {
                Color.clear
                content()
            }.frame(width: 1920, height: 1080).clipped().scaleEffect(scale)
                .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

struct ScenePicture: View {
    let scene: Composition
    var body: some View {
        StageSurface {
            ForEach(scene.layers) { layer in
                if !layer.hidden {
                    GraphicView(g: layer).offset(x: layer.x*1920, y: layer.y*1080)
                }
            }
        }
    }
}
struct OnAirGraphics: View {
    @Environment(\.exportingProgram) var export
    @ObservedObject var art = Artwork.shared
    var body: some View {
        StageSurface {
            ForEach(0..<4, id: \.self) { i in
                if export {
                    if let layer = art.onAir[i] { ExportOverlay(g:layer,leaving:nil) }
                    else if let old = art.retiring[i] { ExportOverlay(g:old.0,leaving:old.1) }
                } else if let layer = art.onAir[i] {
                    GraphicView(g: layer).offset(x: layer.x*1920, y: layer.y*1080)
                        .id(layer.start).transition(.asymmetric(insertion: layer.enter.animation, removal: layer.leave.animation))
                        .zIndex(Double(i+1))
                }
            }
        }.allowsHitTesting(false)
    }
}
