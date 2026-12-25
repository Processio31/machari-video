import SwiftUI
import Network

struct OutputEditor:View {
    @ObservedObject var m = Suite.shared
    @State var route = "Salle"
    @State var screen = 0
    var dest:Binding<Destination> {Binding(get:{m.data.outputs[route] ?? Destination()},set:{m.data.outputs[route] = $0})}
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:9) {
                Text("Sorties et position · choisir Personnalisé pour déplacer et redimensionner").foregroundStyle(emerald)
                option("Destination", $route,["Salle","Program","Retour","Web"]).pickerStyle(.segmented)
                HStack{
                    Toggle("Active",isOn:dest.enabled)
                    option("Mode",dest.mode,["Plein écran","Incrustation","Bandeau","Partagé","Personnalisé"])
                    option("Format",dest.aspect,["16:9","4:3","Vertical","Libre"])
                }
                if dest.wrappedValue.aspect=="Libre" {
                    Stepper("Largeur \(dest.wrappedValue.width)",value:dest.width,in:240...7680,step:10)
                    Stepper("Hauteur \(dest.wrappedValue.height)",value:dest.height,in:240...4320,step:10)
                }
                if route=="Retour" {
                    Toggle("Afficher le compte à rebours du conducteur",isOn:Binding(get:{m.data.returnTimer ?? false},set:{m.data.returnTimer = $0}))
                }
                if route=="Salle" || route=="Retour" {
                    HStack{
                        Picker("Écran",selection:$screen){ForEach(NSScreen.screens.indices,id:\.self){i in Text(NSScreen.screens[i].localizedName).tag(i)}}
                        Button("Projeter"){
                            guard NSScreen.screens.indices.contains(screen) else {return}
                            Projectors.shared.show(route,screen:NSScreen.screens[screen])
                        }
                        Button("Fermer"){Projectors.shared.close(route)}
                    }
                    Text("Échap ferme les projections. Diffuser ou actualiser pour appliquer les changements.").font(.caption)
                }
                TextCanvas(frame:m.prepared,route:route).overlay {
                    if dest.wrappedValue.mode=="Personnalisé" {
                        GeometryReader { geo in
                            Rectangle().strokeBorder(.white.opacity(0.5),style:StrokeStyle(lineWidth:1,dash:[4,4]))
                                .padding(min(geo.size.width,geo.size.height)*0.05)
                        }.allowsHitTesting(false)
                        ZoneEditor(dest:dest)
                    }
                }.aspectRatio(dest.wrappedValue.ratio,contentMode:.fit).frame(maxHeight:185).background(.black)
                Picker("Thème partagé",selection:dest.theme){
                    ForEach(m.data.themes.indices,id:\.self){i in Text(m.data.themes[i].name).tag(i)}
                }
                HStack{
                    Button("Dupliquer le thème"){
                        var copy = m.data.themes[dest.wrappedValue.theme]
                        copy.id = UUID();copy.name += " · Copie"
                        m.data.themes.append(copy);dest.theme.wrappedValue = m.data.themes.count-1
                    }
                    if route=="Salle",m.data.entries.contains(where:{$0.id==m.cue.entry.id}) {
                        Button("Associer au texte"){m.syncTheme()}
                    }
                }
                ThemeEditor(t:$m.data.themes[dest.wrappedValue.theme])
            }
        }
    }
}
extension Binding where Value == String {
    var themeColor: Binding<Color> {
        Binding<Color>(get: { Color(suite: wrappedValue) }, set: { color in
            guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
            // Keep the existing theme format, including for wide-gamut Mac displays.
            wrappedValue = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent]
                .map { String(format: "%02X", Int((Swift.min(1, Swift.max(0, $0)) * 255).rounded())) }
                .joined()
        })
    }
}

struct ThemeEditor:View {
    @Binding var t:Theme
    let motions = ["Cut","Fondu","Haut","Bas","Gauche","Droite","Masque"]
    var body:some View {
        VStack {
            TextField("Nom du thème",text:$t.name)
            HStack{
                option("Fond",$t.background,["Uni","Dégradé","Géométrie","Arche","Image","Vidéo","Transparent"])
                Button("Image / vidéo…"){
                    let p = NSOpenPanel();p.allowedContentTypes = [.image,.mpeg4Movie,.quickTimeMovie]
                    if p.runModal() == .OK,let url = p.url {t.image = url.path;t.background = ["mov","mp4","m4v"].contains(url.pathExtension.lowercased()) ? "Vidéo":"Image"}
                }
                if Suite.shared.cue.entry.kind == .quran {
                    Toggle("Sourate",isOn:Binding(get:{t.chapterName ?? t.reference},set:{t.chapterName = $0}))
                }
                Toggle("Nº",isOn:$t.numbers);Toggle("Référence",isOn:$t.reference)
            }
            HStack {
                ForEach(["Texte","Accent","Fond","Dégradé"],id:\.self){s in
                    let b = s=="Texte" ? $t.foreground:s=="Accent" ? $t.accent:s=="Fond" ? $t.back:$t.gradient
                    ColorPicker(s, selection:b.themeColor, supportsOpacity:false)
                        .frame(maxWidth:.infinity)
                        .help("Choisir une couleur dans le nuancier macOS")
                }
            }
            HStack{
                if Suite.shared.cue.entry.kind == .quran {
                    option("Police coranique",Binding(get:{t.quranFont ?? "Amiri Quran"},set:{t.quranFont = $0}),Array(Set(["Amiri Quran"]+NSFontManager.shared.availableFontFamilies)).sorted())
                } else {option("Police",$t.font,NSFontManager.shared.availableFontFamilies)}
                Toggle("Gras",isOn:$t.bold)
            }
            HStack{option("Aligner",$t.align,["Gauche","Centre","Droite"]);option("Position",$t.position,["Haut","Centre","Bas"])}
            Grid(alignment:.leading){
                setting("Taille",$t.size,15...170)
                setting("Interligne",$t.spacing,0...35)
                setting("Marges %",$t.margin,1...30)
                setting("Opacité fond",$t.opacity,0...1)
                setting("Ombre",$t.shadow,0...10)
                setting("Relief",$t.stroke,0...4)
                setting("Durée (s)",$t.duration,0...4)
            }
            option("Entre deux passages",Binding(get:{t.changeMotion ?? "Entrée et sortie"},set:{t.changeMotion = $0 == "Entrée et sortie" ? nil:$0}),["Entrée et sortie"]+motions)
            Text("Animations").foregroundStyle(emerald)
            HStack{option("Entrée",$t.motion,motions);option("Sortie",$t.exit,motions);option("Courbe",$t.curve,["Douce","Linéaire"])}
        }
    }
    func setting(_ label:String,_ v:Binding<Double>,_ range:ClosedRange<Double>)->some View {
        GridRow{Text(label);Slider(value:v,in:range);Text(v.wrappedValue,format:.number.precision(.fractionLength(2))).monospacedDigit()}
    }
}

@MainActor final class WebLayer:ObservableObject {
    static let shared = WebLayer()
    @Published var link = ""
    var listener:NWListener?
    private var lastKey = "",png = Data()
    func stop(){listener?.cancel();listener = nil;link = ""}
    func start() {
        let path = "/"+UUID().uuidString
        do {
            let params = NWParameters.tcp
            params.requiredLocalEndpoint = .hostPort(host:"127.0.0.1",port:.any)
            let server = try NWListener(using:params)
            listener = server
            server.stateUpdateHandler = { [weak self,weak server] state in
                DispatchQueue.main.async {
                guard let self,let server,self.listener === server else {return}
                if case .ready = state,let port = server.port {self.link = "http://127.0.0.1:\(port)\(path)"}
                if case .failed(let reason) = state {self.stop();Suite.shared.message = reason.localizedDescription}
            }
            }
            server.newConnectionHandler = { [weak self] c in
                c.start(queue:.main)
                c.receive(minimumIncompleteLength:1,maximumLength:8192){data,_,_,_ in
                    DispatchQueue.main.async {
                    guard let self,let data,let request = String(data:data,encoding:.utf8) else {c.cancel();return}
                    var payload = Data(),type = "text/html",status = "200 OK"
                    if request.hasPrefix("GET \(path) ") {
                        payload = Data("""
                        <style>body{margin:0;background:transparent}img{width:100%;height:100%;object-fit:contain}</style><img><script>
                        const out=document.querySelector('img');function poll(){const f=new Image();f.onload=()=>{out.src=f.src;setTimeout(poll,120)};f.onerror=()=>setTimeout(poll,900);f.src=location.pathname+'/layer?'+Date.now()}poll()
                        </script>
                        """.utf8)
                    } else if request.hasPrefix("GET \(path)/layer?") {
                        type = "image/png";payload = self.picture()
                    } else {status = "404 Not Found"}
                    var response = Data("HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(payload.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n".utf8)
                    response.append(payload)
                    c.send(content:response,completion:.contentProcessed{_ in c.cancel()})
                }
            }
            }
            server.start(queue:.main)
        }catch {Suite.shared.message = error.localizedDescription}
    }
    func picture()->Data {
        let m = Suite.shared,now = Date()
        let key = (m.live?.id.uuidString ?? "off")+String(m.hidden)
        if key==lastKey && !m.animating && m.live?.moving("Web") != true {return png}
        let d = m.live?.outputs["Web"] ?? Destination()
        let width = min(1920,1080*d.ratio),height = width/d.ratio
        let content = ZStack{Color.clear;TextOutput("Web").composite(now)}.frame(width:width,height:height)
        if let img = ImageRenderer(content:content).cgImage {
            png = NSBitmapImageRep(cgImage:img).representation(using:.png,properties:[:]) ?? Data()
            lastKey = m.animating ? "":key
        }
        return png
    }
}
struct ConnectorView:View {
    @ObservedObject var server = WebLayer.shared
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Source navigateur · OBS / vMix").font(.headline)
            Text("Sur cet ordinateur, utiliser l’adresse locale avec le profil Web. Le lien change à chaque démarrage.")
            if server.link.isEmpty {Button("Ouvrir la sortie web"){server.start()}}
            else {
                Text(server.link).textSelection(.enabled)
                Button("Copier"){NSPasteboard.general.clearContents();NSPasteboard.general.setString(server.link,forType:.string)}
                Button("Fermer la sortie"){server.stop()}
            }
            Divider()
            Text("Poste distant · ouvrir le lien HTTPS de Production dans le navigateur, avec une invitation Live Text.")
            NetworkPicker()
            Spacer()
        }
    }
}

struct ZoneEditor:View {
    @Binding var dest:Destination
    @State private var anchor:CGRect?
    var body:some View {
        GeometryReader { g in
            let z = dest.zone
            let size = g.size
            Rectangle().fill(emerald.opacity(0.08)).overlay(Rectangle().stroke(emerald,lineWidth:1))
                .frame(width:z.width*size.width,height:z.height*size.height)
                .position(x:z.midX*size.width,y:z.midY*size.height)
                .gesture(drag(size,false))
            Rectangle().fill(emerald).frame(width:15,height:15)
                .position(x:z.maxX*size.width,y:z.maxY*size.height)
                .gesture(drag(size,true))
        }
    }
    func drag(_ size:CGSize,_ resize:Bool)->some Gesture {
        DragGesture(coordinateSpace:.global).onChanged{value in
            if anchor == nil {anchor = dest.zone}
            guard var r = anchor,size.width>0,size.height>0 else {return}
            let x = value.translation.width/size.width,y = value.translation.height/size.height
            if resize {
                r.size.width = min(1-r.minX,max(0.12,r.width+x))
                r.size.height = min(1-r.minY,max(0.12,r.height+y))
            } else {
                r.origin.x = min(1-r.width,max(0,r.minX+x))
                r.origin.y = min(1-r.height,max(0,r.minY+y))
            }
            dest.region = r
        }.onEnded{_ in anchor = nil}
    }
}
