import SwiftUI
import ScreenCaptureKit
import AVFoundation

struct AddInput: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var booth: Booth
    @ObservedObject var ndi = NDIMonitor.shared
    @State private var draft = InputSpec()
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
            Text("Ajouter une source").font(.title2.bold())
            HStack(alignment:.top,spacing:22) {
                ScrollView {
                    VStack(alignment:.leading,spacing:4) {
                        ForEach(InputKind.allCases,id:\.self) { kind in
                            Button {
                                draft = InputSpec(kind:kind)
                                error = ""
                                if kind == .device { detect() }
                                if kind == .color { draft.address = "#1C6677" }
                                if kind == .ndi { ndi.scan() }
                            } label: {
                                Text(kind.rawValue).padding(7).frame(maxWidth:.infinity,alignment:.leading)
                                    .background(kind == draft.kind ? T.accent.opacity(0.25) : .clear,in:RoundedRectangle(cornerRadius:5))
                            }.buttonStyle(.plain)
                        }
                    }
                }.frame(width:210)
                Divider()
                VStack(alignment:.leading,spacing:14) {
                    Text(draft.kind.rawValue).font(.headline)
                    detail
                    if !error.isEmpty { Text(error).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true) }
                    Spacer()
                    HStack {
                        Button("Annuler") { dismiss() }.keyboardShortcut(.cancelAction)
                        Spacer()
                        Button(buttonTitle) { add() }.buttonStyle(.borderedProminent).disabled(!ready)
                    }
                }.frame(width:385)
            }
        }.padding(20).frame(height:535).onAppear { detect() }
    }
    var buttonTitle:String {
        switch draft.kind {
        case .audio,.still,.movie:return "Choisir un fichier…"
        case .ptz:return "Configurer les PTZ"
        case .display,.window:return "Ajouter et capturer"
        default:return "Ajouter"
        }
    }
    var ready:Bool {
        switch draft.kind {
        case .ptz,.audio,.still,.movie:return true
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
        case .ptz: Text("Ajoute une caméra et règle le réseau, le protocole de pilotage et son flux dans les réglages PTZ.")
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
        Button("Actualiser") { detect() }
        if cameras.isEmpty { Text("Aucune webcam ou carte détectée par macOS.").foregroundStyle(.orange) }
        if let d = selected {
            Picker("Format",selection:$draft.format) {
                ForEach(d.formats.indices,id:\.self) { i in
                    let desc = d.formats[i].formatDescription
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
        draft.address = cameras.first?.uniqueID ?? ""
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
        let spec = draft
        Shelf.shared.layout.feeds.append(spec)
        if [.rtsp,.rtmp,.srt].contains(spec.kind) || !spec.mic.isEmpty {
            AudioDesk.shared.tracks.append(Strip(id:spec.id.uuidString,name:spec.name,kind:spec.mic.isEmpty ? "network":"mic",
                address:spec.mic.isEmpty ? spec.address:spec.mic,camera:spec.id,mute:true,afv:true))
        }
        if spec.needsStart { Task { await InputHub.shared.start(spec) } }
        if bus.preview == nil { bus.preview = .feed(spec) }
        dismiss()
    }
}
