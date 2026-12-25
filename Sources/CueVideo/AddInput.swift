import CueATEM
import SwiftUI
import ScreenCaptureKit
import AVFoundation

struct AddInput: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var booth: Booth
    @ObservedObject var ndi = NDIMonitor.shared
    let existing:InputSpec?
    @State private var draft:InputSpec
    @State private var trial:InputSpec?
    @EnvironmentObject var ptz:PTZController
    init(existing:InputSpec? = nil) {
        self.existing = existing
        var copy = existing ?? InputSpec()
        copy.id = UUID()
        _draft = State(initialValue:copy)
    }
    func stopTrial() {
        if let trial { InputHub.shared.discardTrial(trial.id) }
        trial = nil
    }
    @State private var cameras: [AVCaptureDevice] = []
    @State private var mics: [AVCaptureDevice] = []
    @State private var screens: [SCDisplay] = []
    @State private var windows: [SCWindow] = []
    @State private var error = ""
    var selected: AVCaptureDevice? { cameras.first { $0.uniqueID == draft.address } }
    var rates:[Int] {
        guard let d = selected,d.formats.indices.contains(draft.format) else { return [] }
        let ranges = d.formats[draft.format].videoSupportedFrameRateRanges
        return Set(ranges.flatMap { r in
            [Int(r.maxFrameRate.rounded()),Int(r.minFrameRate.rounded())] + [24,25,30,50,60].filter { Double($0) >= r.minFrameRate && Double($0) <= r.maxFrameRate }
        }).filter { $0 > 0 }.sorted()
    }
    var body: some View {
        VStack(alignment:.leading,spacing:15) {
            Text(existing == nil ? "Ajouter une source":"Modifier la source").font(.title2.bold())
            HStack(alignment:.top,spacing:22) {
                ScrollView {
                    VStack(alignment:.leading,spacing:4) {
                        ForEach(InputKind.allCases.filter {existing == nil || [.device,.ptz,.rtsp,.rtmp,.srt,.ndi,.display,.window,.web].contains($0)},id:\.self) { kind in
                            SourceAction(title:kind.rawValue, prominent:kind == draft.kind) {
                                stopTrial()
                                draft = InputSpec(kind:kind)
                                error = ""
                                if kind == .device { detect() }
                                if kind == .color { draft.address = "#1C6677" }
                                if kind == .ndi { ndi.scan() }
                            }.frame(maxWidth:.infinity)
                        }
                    }
                }.frame(width:210)
                Divider()
                VStack(alignment:.leading,spacing:14) {
                    Text(draft.kind.rawValue).font(.headline)
                    ScrollView { VStack(alignment:.leading,spacing:9) {
                        detail
                        if [.device,.rtsp,.rtmp,.srt,.ndi].contains(draft.kind) {
                            SourceAction(title:trial == nil ? "Prévisualiser":"Fermer l’aperçu",enabled:trial != nil || ready) {
                                if trial != nil {stopTrial();return}
                                var test = draft
                                test.id = UUID()
                                test.mic = ""
                                trial = test
                            }
                            if let trial {
                                InputPicture(trial,tile:true).frame(width:340,height:190).background(.black)
                                    .task(id:trial.id){if !Task.isCancelled {await InputHub.shared.start(trial)}}
                            }
                        }
                    }}
                    if !error.isEmpty { Text(error).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true) }
                    Spacer()
                    HStack {
                        Button("Annuler") { dismiss() }.keyboardShortcut(.cancelAction)
                        Spacer()
                        SourceAction(title:buttonTitle, enabled:ready, prominent:true) { add() }
                    }
                }.frame(width:385)
            }
        }.padding(20).frame(height:600).onAppear { if draft.kind == .device {detect()} }
        .onDisappear {stopTrial()}
        .onChange(of:draft) {_,_ in stopTrial()}
    }
    var buttonTitle:String {
        if existing != nil {return "Appliquer"}
        switch draft.kind {
        case .audio,.still,.movie:return "Choisir un fichier…"
        case .ptz:return "Configurer les PTZ"
        case .display,.window:return "Ajouter et capturer"
        default:return "Ajouter"
        }
    }
    var ready:Bool {
        switch draft.kind {
        case .ptz:return existing == nil
        case .audio,.still,.movie:return true
        case .device:return selected != nil && rates.contains(draft.fps)
        default:return !draft.address.isEmpty && draft.valid
        }
    }
    @ViewBuilder var detail:some View {
        switch draft.kind {
        case .device: physical
        case .display,.window:
            Text("Autorise la capture dans Réglages Système → Confidentialité et sécurité. Pour une présentation, choisis sa fenêtre ou l’écran du diaporama.")
            Button("Détecter les écrans et fenêtres") { Task { await enumerate() } }
            Picker("Source",selection:$draft.address) {
                Text("Sélectionner").tag("")
                if draft.kind == .display {
                    ForEach(screens,id:\.displayID) { screen in
                        Text("Écran \(screen.displayID) · \(screen.width) × \(screen.height)").tag(String(screen.displayID))
                    }
                } else {
                    ForEach(windows,id:\.windowID) { win in Text(win.title ?? "").tag(String(win.windowID)) }
                }
            }
            Picker("Cadence",selection:$draft.fps) { ForEach([25,30,50,60],id:\.self) { Text("\($0) i/s").tag($0) } }
        case .ptz:
            ForEach(ptz.cameras,id:\.id) { camera in
                Button(camera.name) { draft = InputSpec(name:camera.name,kind:.rtsp,address:camera.rtspURL(.main)) }
            }
            Text("Ajoute une caméra et règle le réseau, le protocole de pilotage et son flux dans les réglages PTZ.")
        case .ndi:
            if ndi.hasRuntime {
                Picker("NDI",selection:$draft.address) {
                    Text("Choisir une source").tag("")
                    ForEach(ndi.sources,id:\.self) { Text($0).tag($0) }
                }
            } else { Text("Le runtime NDI est nécessaire.").foregroundStyle(.orange) }
        case .still,.movie: Text("Importer les fichiers locaux pris en charge par macOS. Les vidéos sonorisées reçoivent une piste dans le mixeur.")
        case .audio: Text("Remplacer la piste Musique du mixeur. La lecture reste manuelle.")
        default:
            TextField("Nom de la source",text:$draft.name)
            if draft.kind == .color { ColorPicker("Couleur",selection:$draft.address.pigment,supportsOpacity:false) }
            else if draft.kind == .text { TextField("Texte",text:$draft.address,axis:.vertical) }
            else {
                TextField(draft.kind == .web ? "https://…" : "URL du flux",text:$draft.address)
                Text(draft.kind == .web ? "Page HTTPS sans identifiants." : "Flux direct sans identifiants ni paramètres. La piste audio associée démarre en sourdine.").font(.caption)
            }
        }
    }
    @ViewBuilder var physical:some View {
        Picker("Périphérique",selection:$draft.address) {
            Text("Sélectionner").tag("")
            ForEach(cameras,id:\.uniqueID) { Text($0.localizedName).tag($0.uniqueID) }
        }.onChange(of:draft.address) { _,_ in selectFormat() }
        SourceAction(title:"Actualiser") { detect() }
        if cameras.isEmpty { Text("Aucune webcam ou carte détectée par macOS.").foregroundStyle(.orange) }
        if let d = selected {
            Picker("Format",selection:$draft.format) {
                let formats = d.formats
                ForEach(formats.indices,id:\.self) { i in
                    let desc = formats[i].formatDescription
                    let size = desc.dimensions
                    let code = desc.mediaSubType.rawValue
                    let four = String(bytes:[24,16,8,0].map { UInt8(truncatingIfNeeded:code >> $0) },encoding:.ascii) ?? ""
                    Text("\(size.width) × \(size.height) · \(four) · #\(i)").tag(i)
                }
            }.onChange(of:draft.format) { _,_ in fixRate() }
            Picker("Cadence",selection:$draft.fps) { ForEach(rates,id:\.self) { Text("\($0) i/s").tag($0) } }
            Picker("Micro",selection:$draft.mic) {
                Text("Désactivé").tag("")
                ForEach(mics,id:\.uniqueID) { Text($0.localizedName).tag($0.uniqueID) }
            }
            Text("Le micro choisi rejoint le mixeur en sourdine.").font(.caption)
            Toggle("Miroir",isOn:$draft.mirror)
            Picker("Rotation",selection:$draft.angle) { ForEach([0,90,180,270],id:\.self) { Text("\($0)°").tag($0) } }
            Slider(value:$draft.crop,in:0...2) { Text("Recadrage") }
        }
    }
    func fixRate() { draft.fps = rates.contains(30) ? 30 : (rates.first ?? 30) }
    func selectFormat() {
        guard let d = selected else { return }
        draft.format = d.formats.firstIndex(of:d.activeFormat) ?? 0
        fixRate()
    }
    func detect() {
        cameras = AVCaptureDevice.DiscoverySession(deviceTypes:[.builtInWideAngleCamera,.external,.continuityCamera],mediaType:.video,position:.unspecified).devices
        mics = AVCaptureDevice.DiscoverySession(deviceTypes:[.microphone,.external],mediaType:.audio,position:.unspecified).devices
        guard draft.kind == .device else { return }
        if selected == nil { draft.address = cameras.first?.uniqueID ?? "" }
        if !mics.contains(where: { $0.uniqueID == draft.mic }) { draft.mic = "" }
        if let d = selected, d.formats.indices.contains(draft.format), rates.contains(draft.fps),existing?.address == draft.address { return }
        selectFormat()
    }
    @MainActor func enumerate() async {
        do {
            let c = try await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
            screens = c.displays
            windows = c.windows.filter { !($0.title ?? "").isEmpty && $0.owningApplication?.processID != getpid() }
            error = ""
        } catch { self.error = error.localizedDescription }
    }
    func add() {
        guard ready else { return }
        let bus = StudioBus.shared
        switch draft.kind {
        case .ptz: dismiss(); booth.show(.setup); return
        case .still,.movie,.audio:
            let kind = draft.kind
            dismiss()
            DispatchQueue.main.async { bus.load(audio:kind == .audio,only:kind == .still ? .image : kind == .movie ? .movie : .audio) }
            return
        case .device: draft.name = selected?.localizedName ?? ""
        case .window: draft.name = windows.first { String($0.windowID) == draft.address }?.title ?? ""
        case .ndi: draft.name = draft.address
        case .rtmp,.srt:
            if InputHub.ffmpeg == nil { error = "FFmpeg requis";return }
        default: break
        }
        if draft.name.isEmpty { draft.name = draft.kind.rawValue }
        stopTrial()
        var spec = draft
        let desk = AudioDesk.shared
        var previous:Strip?
        if let existing {
            guard !bus.fading,bus.live?.visible.contains(existing.id) != true,
                  !Artwork.shared.onAir.contains(where:{$0?.source == existing.id}),
                  let index = Shelf.shared.layout.feeds.firstIndex(where:{$0.id == existing.id}) else {
                error = "Source à l’antenne ou indisponible";return
            }
            spec.id = existing.id
            spec.name = existing.name
            previous = desk.tracks.first{$0.id == existing.id.uuidString}
            InputHub.shared.stop(existing.id)
            Shelf.shared.layout.feeds[index] = spec
            if bus.preview?.id == spec.id { bus.preview = .feed(spec) }
        } else { Shelf.shared.layout.feeds.append(spec) }
        if [.rtsp,.rtmp,.srt].contains(spec.kind) || !spec.mic.isEmpty {
            var strip = previous ?? Strip(id:spec.id.uuidString,name:spec.name,kind:spec.mic.isEmpty ? "network":"mic",
                address:spec.mic.isEmpty ? spec.address:spec.mic,camera:spec.id,mute:true,afv:true)
            strip.kind = spec.mic.isEmpty ? "network":"mic"
            strip.address = spec.mic.isEmpty ? spec.address:spec.mic
            if let i = desk.tracks.firstIndex(where:{$0.id == strip.id}) {desk.tracks[i] = strip}
            else {desk.tracks.append(strip)}
        } else if previous != nil {desk.detach(spec.id.uuidString)}
        if spec.needsStart { Task { await InputHub.shared.start(spec) } }
        if bus.preview == nil { bus.preview = .feed(spec) }
        dismiss()
    }
}

// AppKit target/action keeps source selection independent of SwiftUI button
// gesture callbacks while a sheet is being presented or dismissed.
struct SourceAction: NSViewRepresentable {
    let title: String
    var enabled = true
    var prominent = false
    let action: () -> Void

    @MainActor final class Target: NSObject {
        var performAction: (() -> Void)?
        @objc func click(_ sender: NSButton) {
            guard sender.isEnabled, let action = performAction else { return }
            action()
        }
    }

    func makeCoordinator() -> Target { Target() }
    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(title:title,target:context.coordinator,action:#selector(Target.click(_:)))
        button.bezelStyle = .rounded
        return button
    }
    func updateNSView(_ button: NSButton, context: Context) {
        context.coordinator.performAction = action
        button.title = title
        button.isEnabled = enabled
        button.bezelColor = prominent ? .systemBlue : nil
    }
}
