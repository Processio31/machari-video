import SwiftUI

struct Signature {
    let name: String
    let fill: String
    let accent: String
    let motion: Entrance
    let width: Double
    init(_ name: String,_ fill: String,_ accent: String,_ motion: Entrance,_ width: Double = 0.57) {
        self.name = name; self.fill = fill; self.accent = accent; self.motion = motion; self.width = width
    }
    static let all: [Signature] = [
        .init("Journal · Édition", "#061B39", "#FF4354", .line, 0.88),
        .init("Journal · Duplex", "#18388A", "#68DCFF", .mask, 0.62),
        .init("Conférence · Forum", "#171B42", "#A3AEFF", .sequence),
        .init("Interview · Portrait", "#152434", "#2BEBBD", .left, 0.46),
        .init("Podcast · Fréquence", "#33133F", "#FF88D1", .geo),
        .init("Institutionnel · Tribune", "#092340", "#D7C7A1", .rise, 0.66),
        .init("Minimaliste · Trait", "#111722", "#F8F9FF", .line, 0.41),
        .init("Élégant · Or mat", "#151412", "#DBB672", .sequence, 0.65),
        .init("Événement · Scène", "#45156E", "#FFBE6A", .geo),
        .init("Info · Flash", "#B61236", "#FFFFFF", .left, 0.91),
        .init("Intervenant · Repère", "#0A414D", "#71FBE0", .reveal),
        .init("Logo · Cartouche", "#0F2947", "#5ADBFF", .mask),
        .init("Fil · Actualités", "#111D30", "#FF7945", .rise, 1),
        .init("Vertical · Coulisses", "#181C2B", "#FBCC48", .line, 0.45),
        .init("Plein écran · Ouverture", "#142144", "#58F6DF", .sequence, 1),
        .init("Conférence · Agora", "#161E28", "#B2EE77", .reveal, 0.71),
        .init("Interview · Signature", "#312332", "#FFC8B8", .dissolve, 0.51),
        .init("Événement · Gala", "#281B18", "#FFD98C", .mask, 0.68),
        .init("Podcast · Capsule", "#173A34", "#B7EE51", .zoom, 0.5),
        .init("Fil · Agenda", "#172C51", "#7DE8FF", .rise, 1),
        .init("Minimaliste · Papier", "#F8FAFC", "#134EC0", .reveal, 0.5),
        .init("Plein écran · Entracte", "#30194C", "#FFBBD7", .geo, 1)
    ]
    func make(_ n: Int) -> Graphic {
        var g = Graphic(name: name,kind: .lower,x: 0.05,y: 0.75,w: width,h: 0.16,
                        accent: accent,backing: fill,design: 11+n,enter: motion,leave: motion,speed: 0.55)
        switch n {
        case 0,1,9: g.title = "Édition spéciale"; g.subtitle = "Les titres du jour"; g.bold = true
        case 3,16: g.radius = 18; g.x = 0.95 - width
        case 4,18: g.radius = 90; g.subtitle = "Invité du podcast"
        case 5,7,17: g.font = "Georgia"; g.align = 1; g.x = (1-width)/2; g.spacing = 2
        case 6: g.fill = 0.38; g.bold = false; g.shadow = 8
        case 8,15: g.size = 64; g.spacing = 2
        case 11: g.radius = 16; g.subtitle = "Organisation"
        case 12,19:
            g.x = 0; g.y = 0.895; g.h = 0.09; g.size = 42; g.mode = .ticker
            g.seconds = 16; g.title = "Prochain rendez-vous · Le programme de la soirée"; g.subtitle = ""
        case 13: g.angle = -90; g.x = -0.15; g.y = 0.45; g.h = 0.10; g.size = 42
        case 14,21:
            g.x = 0; g.y = 0; g.h = 1; g.align = 1; g.size = 115; g.fill = 1
            g.title = n == 14 ? "Bienvenue" : "Entracte"; g.subtitle = "Machari Broadcast"
        case 20: g.primary = "#132440"; g.size = 48; g.fill = 1
        default: break
        }
        return g
    }
}

struct MotionMask: AnimatableModifier {
    var phase: Double
    let motion: Entrance
    var animatableData: Double { get { phase } set { phase = newValue } }
    func body(content: Content) -> some View {
        content.mask {
            GeometryReader { geo in
                switch motion {
                case .geo:
                    Circle().frame(width: hypot(geo.size.width,geo.size.height)*phase)
                        .position(x: geo.size.width/2,y: geo.size.height/2)
                case .line:
                    Rectangle().scaleEffect(x: min(1,phase*2.5), y: max(0.026,(phase-0.4)/0.6), anchor: .leading)
                case .sequence:
                    VStack(spacing: 0) {
                        Rectangle().scaleEffect(x: min(1,phase*1.8),anchor: .leading)
                        Rectangle().scaleEffect(x: max(0,phase*2-1),anchor: .leading)
                    }
                case .mask: Rectangle().scaleEffect(x: 1,y: phase,anchor: .bottom)
                default: Rectangle().scaleEffect(x: phase,y: 1,anchor: .leading)
                }
            }
        }
    }
}

struct PreviewGraphic: View {
    @ObservedObject var art = Artwork.shared
    var body: some View {
        StageSurface {
            if let g = art.preview {
                GraphicView(g: g).offset(x: g.x*1920,y: g.y*1080)
                    .id(g.start).transition(.asymmetric(insertion:g.enter.animation,removal:g.leave.animation))
            }
        }.allowsHitTesting(false)
    }
}

struct TimingControl: View {
    @Binding var g: Graphic
    @State private var custom = false
    var body: some View {
        VStack(alignment: .leading) {
            Picker("Mode",selection: Binding(get:{ g.duration > 0 },set:{ g.duration = $0 ? max(1,g.lastDuration ?? 10) : 0 })) {
                Text("Manuel").tag(false); Text("Automatique").tag(true)
            }.pickerStyle(.segmented)
            if g.duration > 0 {
                HStack {
                    ForEach([5,10,15,30,60],id:\.self) { s in
                        Button("\(s) s") { set(s); custom = false }.controlSize(.small)
                    }
                }
                Button("Durée personnalisée") { custom = true }
                if custom || ![5,10,15,30,60].contains(g.duration) {
                    Stepper("\(Int(g.duration)/60) min",value: Binding(get:{ Int(g.duration)/60 },set:{ set($0*60+Int(g.duration)%60) }),in:0...1440)
                    Stepper("\(Int(g.duration)%60) s",value: Binding(get:{ Int(g.duration)%60 },set:{ set(Int(g.duration)/60*60+$0) }),in:0...59)
                    TextField("Secondes",value:Binding(get:{ Int(g.duration) },set:{ set($0) }),format:.number)
                }
            }
        }
    }
    func set(_ v: Int) { g.duration = Double(min(86400,max(1,v))); g.lastDuration = g.duration }
}

struct TitleRow: View {
    @ObservedObject var art = Artwork.shared
    let g: Graphic
    let channel: Int
    var edit: () -> Void
    @State private var timing = false
    var body: some View {
        let active = art.onAir[channel]?.id == g.id
        let queued = art.pending[channel] == g.id
        let checking = art.preview?.id == g.id
        return HStack(spacing: 9) {
            ZStack {
                LinearGradient(colors:[Color(studioHex:"#394A62"),Color(studioHex:"#182536")],startPoint:.topLeading,endPoint:.bottomTrailing)
                StageSurface { GraphicView(g:g).offset(x:g.x*1920,y:g.y*1080) }
            }.frame(width: 128,height:72).clipped().onTapGesture { art.previewToggle(g) }
            VStack(alignment:.leading,spacing:6) {
                HStack {
                    Button { art.favorite(g.id) } label: {
                        Image(systemName: art.favorites.contains(g.id) ? "star.fill":"star").foregroundStyle(.yellow)
                    }.buttonStyle(.plain)
                    Text(g.name).font(.headline).lineLimit(1)
                    Spacer()
                    Button(g.duration > 0 ? "\(Int(g.duration)) s" : "Manuel") { timing = true }
                        .popover(isPresented:$timing) {
                            if let i = art.titles.firstIndex(where:{ $0.id == g.id }) {
                                TimingControl(g:$art.titles[i]).padding().frame(width:340)
                            }
                        }
                }
                Text(g.title + "  " + g.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                HStack(spacing: 5) {
                    Button(checking ? "Masquer" : "Aperçu") { art.previewToggle(g) }
                    Button("Modifier",action:edit)
                    Menu {
                        Button("Affecter à O\(channel+1)") { art.slots[channel] = g }
                        Button("Dupliquer") { art.titles.insert(g.copy(),at:0) }
                        Button("Supprimer",role:.destructive) { art.titles.removeAll { $0.id == g.id } }
                            .disabled(art.onAir.contains { $0?.id == g.id } || art.pending.values.contains(g.id))
                    } label: { Image(systemName:"ellipsis") }.fixedSize()
                    Spacer()
                    Button(active ? "Retirer" : queued ? "Annuler" : "Diffuser") {
                        if active { art.clear(channel) }
                        else if queued { art.cancelPending(channel) }
                        else { art.slots[channel] = g; art.show(channel,g) }
                    }.buttonStyle(.borderedProminent).tint(active ? .red : .blue)
                }.controlSize(.small)
            }
        }.padding(7).background(T.surfaceRaised,in:RoundedRectangle(cornerRadius:6))
    }
}
struct TimedChannels: View {
    var only:Int? = nil
    @ObservedObject var art = Artwork.shared
    var body: some View {
        ForEach(0..<4,id:\.self) { i in
            if (only == nil || only == i), let g = art.onAir[i] {
                HStack {
                    Text("O\(i+1) · \(g.name)").lineLimit(1).foregroundStyle(.red)
                    Spacer()
                    if let end = art.deadlines[i] {
                        TimelineView(.periodic(from:.now,by:0.25)) { tick in
                            let left = max(0,Int(ceil(end.timeIntervalSince(tick.date))))
                            Text(String(format:"%02d:%02d",left/60,left%60)).monospacedDigit()
                        }
                        Button("+10 s") { art.extend(i,seconds:10) }
                        Button("Relancer") { art.schedule(i,seconds:g.duration) }
                    }
                    Button("Retirer") { art.clear(i) }.buttonStyle(.borderedProminent).tint(.red)
                }.font(.caption).controlSize(.small)
            }
        }
    }
}
