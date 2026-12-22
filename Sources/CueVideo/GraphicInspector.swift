import SwiftUI
import UniformTypeIdentifiers

struct GraphicInspector: View {
    @Binding var g: Graphic
    var sources: [StudioInput]
    @State private var address = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Nom du calque", text: $g.name)
            Picker("Type", selection: $g.kind) {
                ForEach(ElementType.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.onChange(of: g.kind) { _,_ in g.file = nil }
            switch g.kind {
            case .media: media
            case .text, .lower: lettering
            case .web:
                TextField("https://…", text: $address).onSubmit {
                    if let url = URL(string: address), url.scheme == "https" { g.file = url }
                }
                Button("Ouvrir un fichier HTML") { choose(.html) }
                Text(g.file?.lastPathComponent ?? "Valider l’adresse avec Entrée").font(.caption)
            case .box: ColorPicker("Remplissage", selection: $g.accent.pigment, supportsOpacity: false)
            }
            Divider()
            geometry
            Divider()
            animation
        }.disabled(g.locked).padding(10)
    }

    private var media: some View {
        Group {
            Picker("Source", selection: $g.source) {
                Text("Aucune").tag(UUID?.none)
                ForEach(sources) { src in Text(src.name).tag(Optional(src.id)) }
            }
            Picker("Détourage",selection: $g.key) {
                ForEach(KeyType.allCases,id: \.self) { Text($0.rawValue).tag($0) }
            }
            if g.key == .chroma {
                HStack {
                    ColorPicker("Clé", selection: $g.keyColor.pigment,supportsOpacity: false)
                    Button("Vert") { g.keyColor = "#00FF00" }; Button("Bleu") { g.keyColor = "#0000FF" }
                }
                value("Reflets", $g.spill, 0...1)
            }
            if g.key == .chroma || g.key == .luma {
                value("Seuil", $g.threshold, 0...1)
                value("Douceur", $g.softness, 0.001...0.6)
            }
            if g.key == .subject { Text("Vision · sujet sur image, personnes sur vidéo. Vérifier le résultat avant diffusion.").font(.caption) }
        }
    }

    private var lettering: some View {
        Group {
            Picker("Texte", selection: $g.mode) {
                ForEach(TitleMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            TextField("Titre", text: $g.title)
            TextField("Fonction ou sous-titre", text: $g.subtitle)
            if g.mode == .countdown || g.mode == .ticker {
                TextField("Durée en secondes", value: $g.seconds, format: .number)
                    .onChange(of: g.seconds) { _, v in g.seconds = min(86400,max(1,v)); g.start = Date() }
                Button("Redémarrer") { g.start = Date() }
            }
            Picker("Police", selection: $g.font) {
                ForEach(NSFontManager.shared.availableFontFamilies.sorted(),id: \.self) { Text($0).tag($0) }
            }
            HStack {
                Toggle("Gras", isOn: $g.bold)
                Picker("Aligner",selection: $g.align) {
                    Image(systemName: "text.alignleft").tag(0)
                    Image(systemName: "text.aligncenter").tag(1)
                    Image(systemName: "text.alignright").tag(2)
                }.pickerStyle(.segmented)
            }
            value("Corps", $g.size, 8...260)
            value("Approche", $g.spacing, -3...20)
            value("Contour", $g.outline, 0...8)
            HStack {
                ColorPicker("Texte",selection: $g.primary.pigment,supportsOpacity: false)
                ColorPicker("Fond",selection: $g.backing.pigment,supportsOpacity: false)
            }
            value("Fond", $g.fill, 0...1)
            HStack {
                Button("Logo…") { choose(.image) }
                if g.file != nil { Button("Retirer le logo") { g.file = nil } }
            }
        }
    }
    private var geometry: some View {
        Group {
            Text("Disposition").font(.headline)
            Toggle("Conserver les proportions", isOn: $g.aspect)
            value("X", $g.x, -1...1)
            value("Y", $g.y, -1...1)
            value("Largeur", $g.w, 0.02...2)
            value("Hauteur", $g.h, 0.02...2)
            value("Rotation", $g.angle, -180...180)
            value("Opacité", $g.opacity, 0...1)
            value("Recadrage X", $g.cropX, 0...3)
            value("Recadrage Y", $g.cropY, 0...3)
            ColorPicker("Accent et bordure", selection: $g.accent.pigment, supportsOpacity: false)
            value("Bordure", $g.border, 0...32)
            value("Ombre", $g.shadow, 0...60)
            value("Arrondi", $g.radius, 0...360)
        }
    }
    private var animation: some View {
        Group {
            Text("Animation du canal").font(.headline)
            Picker("Entrée", selection: $g.enter) {
                ForEach(Entrance.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Picker("Sortie", selection: $g.leave) {
                ForEach(Entrance.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            value("Animation · s", $g.speed, 0...5)
            value("Attente · s", $g.wait, 0...30)
            value("Affichage · s", $g.duration, 0...120)
            Text("0 s d’affichage = maintien à l’antenne").font(.caption)
        }
    }
    private func value(_ label: String, _ amount: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack {
            Text(label).font(.caption).frame(width: 84, alignment: .leading)
            Slider(value: amount, in: range)
            TextField(label, value: Binding(get: { amount.wrappedValue },set: { amount.wrappedValue = min(range.upperBound,max(range.lowerBound,$0)) }),
                      format: .number.precision(.fractionLength(0...3))).frame(width: 60)
        }
    }
    private func choose(_ type: UTType) {
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [type]
        if picker.runModal() == .OK { g.file = picker.url }
    }
}
