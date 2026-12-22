import SwiftUI
import AVFoundation

enum TakeStyle: String, Codable, CaseIterable {
    case cut = "Cut", fade = "Fondu", black = "Fondu au noir", dip = "Couleur"
    case slide = "Glissement", wipe = "Balayage", zoom = "Zoom", push = "Poussée"
    case luma = "Luma", stinger = "Stinger"
}
struct TakeSettings: Codable, Equatable {
    var style = TakeStyle.fade
    var duration = 0.5
    var direction = 0
    var curve = 1
    var color = "#141C33"
    var zoom = 1.5
    var switchPoint = 0.5
    var mask: URL?
    var sting: URL?
    var favorites: [String:TakeStyle] = ["1": .fade, "2": .wipe, "3": .push]
    func progress(_ x: Double) -> Double {
        let v = min(1, max(0, x))
        switch curve {
        case 1: return v * v * (3 - 2 * v)
        case 2: return v * v
        case 3: return 1 - (1 - v) * (1 - v)
        default: return v
        }
    }
}

extension Color {
    init(studioHex: String) {
        let h = UInt32(studioHex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0
        self.init(red: Double(h >> 16 & 255)/255, green: Double(h >> 8 & 255)/255, blue: Double(h & 255)/255)
    }
    var studioHex: String {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return "#000000" }
        return String(format: "#%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }
}
extension Binding where Value == String {
    var pigment: Binding<Color> { Binding<Color>(get: { Color(studioHex: wrappedValue) }, set: { wrappedValue = $0.studioHex }) }
}

final class TransitionRun: ObservableObject {
    @Published var amount = 0.0
    let from: StudioInput?
    let to: StudioInput?
    let effect: TakeSettings
    let start = ProcessInfo.processInfo.systemUptime
    let manual: Bool
    var timer: Timer?
    var mask: NSImage?
    var player: AVPlayer?
    init(from: StudioInput?, to: StudioInput?, effect: TakeSettings, manual: Bool) {
        self.from = from
        self.to = to
        self.effect = effect
        self.manual = manual
        if effect.style == .luma, let url = effect.mask { mask = NSImage(contentsOf: url) }
        if effect.style == .stinger, let url = effect.sting {
            let video = AVPlayer(url: url)
            video.isMuted = true
            player = video
        }
    }
    func play(_ finish: @escaping () -> Void) {
        if let player {
            let seconds = player.currentItem?.asset.duration.seconds ?? 0
            player.playImmediately(atRate: seconds.isFinite && seconds > 0 ? Float(seconds/effect.duration) : 1)
        }
        let tick = Timer(timeInterval: 1/60.0, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            self.amount = min(1, (ProcessInfo.processInfo.systemUptime - self.start) / self.effect.duration)
            if self.amount >= 1 { timer.invalidate(); finish() }
        }
        timer = tick
        RunLoop.main.add(tick, forMode: .common)
    }
    deinit { timer?.invalidate(); player?.pause() }
}

struct TransitionPicture: View {
    @Environment(\.exportingProgram) var export
    @ObservedObject var run: TransitionRun
    var body: some View {
        GeometryReader { geo in
            let e = run.effect
            let p = e.progress(run.amount)
            let dx: CGFloat = e.direction == 0 ? geo.size.width : (e.direction == 1 ? -geo.size.width : 0)
            let dy: CGFloat = e.direction == 2 ? geo.size.height : (e.direction == 3 ? -geo.size.height : 0)
            let a = StudioPicture(source: run.from)
            let b = StudioPicture(source: run.to)
            ZStack {
                switch e.style {
                case .cut: b
                case .fade, .black: a; b.opacity(p)
                case .dip:
                    Color(studioHex: e.color)
                    a.opacity(max(0, 1 - p * 2))
                    b.opacity(max(0, 2 * p - 1))
                case .slide: a; b.offset(x: dx * (p-1), y: dy * (p-1))
                case .push: a.offset(x: dx * p, y: dy * p); b.offset(x: dx * (p-1), y: dy * (p-1))
                case .wipe: a; b.mask { Rectangle().offset(x: dx * (p-1), y: dy * (p-1)) }
                case .zoom:
                    a.scaleEffect(1 + (e.zoom - 1) * p)
                    b.scaleEffect(1 + (1/e.zoom - 1) * (1-p)).opacity(p)
                case .luma:
                    a
                    b.mask {
                        Group {
                            if let mask = run.mask { Image(nsImage: mask).resizable() }
                            else { RadialGradient(colors: [.white,.black], center: .center, startRadius: 0, endRadius: hypot(geo.size.width,geo.size.height)/2) }
                        }.saturation(0).brightness(p * 1.2 - 0.6).contrast(12).compositingGroup().luminanceToAlpha()
                    }
                case .stinger:
                    if p < e.switchPoint { a } else { b }
                    if let player = run.player { if export { ExportVideo(player:player) } else { ClipLayer(player:player) } }
                }
            }.frame(width: geo.size.width, height: geo.size.height).clipped()
        }
    }
}

struct EffectPanel: View {
    @ObservedObject var bus = StudioBus.shared
    @State private var key = "1"
    var body: some View {
        Form {
            Picker("Transition", selection: $bus.fx.style) {
                ForEach(TakeStyle.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            if bus.fx.style != .cut {
                HStack {
                    Slider(value: $bus.fx.duration, in: 0.1...10, step: 0.1)
                    Text(String(format: "%.1f s", bus.fx.duration)).monospacedDigit()
                }
                Picker("Courbe", selection: $bus.fx.curve) {
                    Text("Linéaire").tag(0); Text("Douce").tag(1)
                    Text("Accélération").tag(2); Text("Décélération").tag(3)
                }
                if [.slide,.wipe,.push].contains(bus.fx.style) {
                    Picker("Direction", selection: $bus.fx.direction) {
                        Text("→").tag(0); Text("←").tag(1); Text("↓").tag(2); Text("↑").tag(3)
                    }.pickerStyle(.segmented)
                }
                if bus.fx.style == .zoom { Slider(value: $bus.fx.zoom, in: 0.25...3) { Text("Zoom") } }
                if bus.fx.style == .dip { ColorPicker("Couleur", selection: $bus.fx.color.pigment, supportsOpacity: false) }
                if bus.fx.style == .luma || bus.fx.style == .stinger {
                    let isMask = bus.fx.style == .luma
                    Button((isMask ? bus.fx.mask : bus.fx.sting)?.lastPathComponent ?? (isMask ? "Choisir un masque…" : "Choisir une vidéo…")) {
                        let panel = NSOpenPanel()
                        panel.allowedContentTypes = isMask ? [.image] : [.movie]
                        if panel.runModal() == .OK, let url = panel.url {
                            if isMask { bus.fx.mask = url } else { bus.fx.sting = url }
                        }
                    }
                    if !isMask { Slider(value: $bus.fx.switchPoint, in: 0.05...0.95) { Text("Coupe") } }
                }
            }
            HStack {
                TextField("Touche", text: $key).frame(width: 105)
                Button("Associer") { bus.fx.favorites[key.lowercased()] = bus.fx.style }
                    .disabled(key.count != 1 || !key.allSatisfy { $0.isLetter || $0.isNumber })
            }
            ForEach(bus.fx.favorites.keys.sorted(), id: \.self) { k in
                HStack {
                    Text(k.uppercased() + "  ·  " + (bus.fx.favorites[k]?.rawValue ?? ""))
                    Button("Supprimer") { bus.fx.favorites[k] = nil }
                }
            }
            Button("Tester en prévisualisation") { bus.begin(bus.fx, test: true) }.disabled(bus.preview == nil || bus.fading)
        }.padding().frame(width: 350)
    }
}

struct TransitionControls: View {
    @ObservedObject var bus = StudioBus.shared
    @State private var editing = false
    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 4) {
                Button("CUT") { bus.take(fade: false) }.disabled(bus.preview == nil || bus.fading)
                Button("Noir") { bus.take(fade: true, black: true) }.disabled(bus.fading)
            }
            Button { bus.begin(bus.fx) } label: {
                VStack {
                    Text(bus.fx.style.rawValue).font(.headline)
                    Text(String(format: "%.1f s · ↵",bus.fx.duration)).font(.caption)
                }.frame(width: 110, height: 44).background(T.surfaceRaised, in: RoundedRectangle(cornerRadius: 5))
            }.buttonStyle(.plain).disabled(bus.fading || (bus.preview == nil && bus.fx.style != .black))
            Button { editing = true } label: { Label("Transition", systemImage: "slider.horizontal.3") }
                .disabled(bus.fading).popover(isPresented: $editing) { EffectPanel() }
            HStack {
                Text("T").font(.caption.bold())
                Slider(value: Binding(get: { bus.manualPosition }, set: { bus.scrub($0) }), in: 0...1)
                    .disabled((bus.fading && bus.run?.manual != true) || [.cut,.stinger].contains(bus.fx.style))
            }.help("T-Bar · revenir à 0 pour annuler ou aller à 100 % pour valider")
        }
    }
}
