import SwiftUI
import CoreImage
import UniformTypeIdentifiers

extension YEvent {
    func copyLink() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString,forType:.string)
    }
    var visibility:String { ["private":"Privé","public":"Public","unlisted":"Non répertorié"][draft.privacy] ?? draft.privacy }
    var qr:NSImage? { makeQR(url) }
}
func makeQR(_ url:URL) -> NSImage? {
        guard let f = CIFilter(name:"CIQRCodeGenerator") else {return nil}
        f.setValue(Data(url.absoluteString.utf8),forKey:"inputMessage")
        guard let output = f.outputImage else {return nil}
        let rep = NSCIImageRep(ciImage:output.transformed(by:.init(scaleX:6,y:6)))
        let image = NSImage(size:rep.size)
        image.addRepresentation(rep)
        return image
}
struct YouTubeStatus:View {
    @ObservedObject var yt = YouTubeDesk.shared
    var body:some View {
        let health = ["good":"Excellent","ok":"Acceptable","bad":"Faible"][yt.health] ?? "Sans données"
        HStack {
            Text("YouTube · "+yt.phase)
            Text(health).foregroundStyle(yt.health == "good" ? Color.green : yt.health == "ok" ? .orange : yt.health == "bad" ? .red : .gray)
            if let count = yt.current?.viewers,!count.isEmpty {Label(count,systemImage:"person.2")}
            if !yt.warning.isEmpty {Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(.orange).help(yt.warning)}
        }
    }
}
struct YouTubePanel:View {
    @ObservedObject var yt = YouTubeDesk.shared
    @ObservedObject var live = Broadcast.shared.stream
    @Environment(\.openWindow) var open
    @State private var search = ""
    @State private var confirm = false
    @State private var tab = 0
    var locked:Bool { yt.busy || live.active || yt.current != nil }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                YouTubeStatus()
                if yt.busy {ProgressView().controlSize(.small)}
                Spacer()
                Button("Fermer"){yt.panel = false}
            }
            if !yt.warning.isEmpty {Text(yt.warning).foregroundStyle(.orange).textSelection(.enabled)}
            if live.active {Text("Envoi local · "+live.message+" · "+live.stats)}
            if yt.store.creating && !yt.busy {
                Text("Création non confirmée. Vérifiez vos événements YouTube pour éviter un doublon.")
                Button("J’ai vérifié, autoriser une nouvelle création"){yt.store.creating = false}
            }
            TabView(selection:$tab) {
                ScrollView {
                    VStack(alignment:.leading,spacing:12) {
                        if let e = yt.current { event(e); Text("Paramètres figés pour cet événement. La reprise conserve le même lien.")
                            Button("Quitter cette préparation sans supprimer la vidéo YouTube"){yt.releasePreparation()}.disabled(live.active || yt.busy) }
                        else { editor.disabled(locked) }
                    }.padding()
                }.tabItem { Text("Préparer") }.tag(0)
                accounts.padding().tabItem {Text("Comptes de diffusion")}.tag(1)
                templates.padding().tabItem {Text("Modèles")}.tag(2)
                VStack {
                    TextField("Rechercher par titre ou identifiant",text:$search)
                    List(yt.store.history.filter {search.isEmpty || $0.draft.title.localizedCaseInsensitiveContains(search) || $0.id.contains(search)}) { e in
                        event(e)
                        Button("Réutiliser les réglages"){yt.draft = e.draft;yt.draft.id = UUID();tab = 0}.disabled(locked)
                    }
                }.padding().tabItem {Text("Historique des directs")}.tag(3)
                List(yt.log.indices,id:\.self) {Text(yt.log[$0]).textSelection(.enabled)}.tabItem {Text("Journal")}.tag(4)
            }
            HStack {
                if yt.current == nil {
                    Button("Créer et obtenir le lien"){yt.perform {try await yt.prepare()}}.disabled(locked || yt.store.creating)
                } else {
                    Button("Arrêter le direct",role:.destructive){confirm = true}.disabled(yt.busy)
                }
                Spacer()
                Text(yt.current?.visibility ?? (yt.draft.privacy == "private" ? "Privé" : yt.draft.privacy))
                Button(yt.current == nil ? "Démarrer le direct YouTube" : "Démarrer / reprendre"){yt.start(open)}
                    .buttonStyle(.borderedProminent).disabled(yt.busy || live.active || yt.store.creating)
            }
        }.padding(20).frame(width:760,height:620)
        .confirmationDialog("Terminer le direct YouTube ?",isPresented:$confirm,titleVisibility:.visible) {
            Button("Terminer et conserver la vidéo",role:.destructive){yt.stop()}
        }
    }
    @State private var clientID = ""
    @State private var clientSecret = ""
    var googleButton:some View {
        Button("Se connecter avec Google"){yt.connect()}
            .buttonStyle(.borderedProminent).disabled(yt.busy || live.active)
    }
    var accounts:some View {
        VStack(alignment:.leading) {
            Toggle("Piloter YouTube depuis la barre principale (désactivé pour RTMP manuel)",isOn:$yt.store.managed).disabled(locked)
            Text("Choisis ton compte et autorise la chaîne YouTube dans ton navigateur.")
            googleButton
            if GoogleLive.bundledClient == nil {
                DisclosureGroup("Configuration initiale de Machari Broadcast",isExpanded:$yt.configureClient) {
                    VStack(alignment:.leading) {
                        Text("À configurer une fois sur ce Mac. Utilise uniquement le client OAuth de bureau de Machari Broadcast avec YouTube Data API v3 activée. Ne saisis jamais ton mot de passe Google ici.")
                        HStack {
                            Link("Activer YouTube Data API v3",destination:URL(string:"https://console.cloud.google.com/apis/library/youtube.googleapis.com")!)
                            Link("Créer un client de bureau",destination:URL(string:"https://console.cloud.google.com/auth/clients")!)
                        }
                        TextField("Identifiant client Google",text:$clientID)
                        SecureField("Secret du client de bureau",text:$clientSecret)
                        Button("Enregistrer dans le Trousseau et se connecter") {
                            yt.installClient(clientID,clientSecret)
                            clientSecret = ""
                        }.disabled(clientID.isEmpty || clientSecret.isEmpty)
                    }
                }.disabled(yt.busy || live.active)
            }
            List(yt.store.channels) { c in
                HStack {
                    AsyncImage(url:URL(string:c.logo)){image in image.resizable()} placeholder:{Color.gray}.frame(width:36,height:36).clipShape(Circle())
                    Text(c.name);Spacer()
                    Button("Sélectionner"){yt.draft.channel = c.id;yt.store.managed = true;tab = 0}.disabled(locked)
                    Button("Déconnecter de ce Mac"){yt.disconnect(c.id)}.disabled(yt.busy || live.active || yt.current?.draft.channel == c.id)
                }
            }
        }
    }
    var editor:some View {
        VStack(alignment:.leading,spacing:10) {
            Picker("Chaîne",selection:$yt.draft.channel) {
                Text("Choisir une chaîne").tag("")
                ForEach(yt.store.channels){Text($0.name).tag($0.id)}
            }
            if yt.store.channels.isEmpty { Button("Se connecter avec Google"){tab = 1;yt.connect()}.buttonStyle(.borderedProminent) }
            TextField("Titre · {date} pour la date du direct",text:$yt.draft.title)
            Text("Description")
            TextEditor(text:$yt.draft.description).frame(height:65)
            HStack {
                Button("Miniature JPEG ou PNG…"){
                    let p = NSOpenPanel()
                    p.allowedContentTypes = [.png,.jpeg]
                    if p.runModal() == .OK {yt.draft.photo = p.url}
                }
                if let file = yt.draft.photo { Text(file.lastPathComponent);Button("Retirer"){yt.draft.photo = nil} }
            }
            HStack {
                Text("Catégorie YouTube (ID)");TextField("22",text:$yt.draft.category).frame(width:55)
                Text("Langue");TextField("fr",text:$yt.draft.language).frame(width:60)
                TextField("Mots-clés séparés par des virgules",text:$yt.draft.tags)
            }
            Picker("Visibilité",selection:$yt.draft.privacy) {
                Text("Privé").tag("private");Text("Non répertorié").tag("unlisted");Text("Public").tag("public")
            }.pickerStyle(.segmented)
            Picker("Cette vidéo est-elle conçue pour les enfants ?",selection:$yt.draft.kids){
                Text("Choisir").tag(nil as Bool?);Text("Oui").tag(Optional(true));Text("Non").tag(Optional(false))
            }
            Toggle("Contenu modifié ou synthétique",isOn:$yt.draft.synthetic)
            HStack {
                Toggle("Intégration web",isOn:$yt.draft.embed)
                Toggle("DVR",isOn:$yt.draft.dvr)
                Picker("Latence",selection:$yt.draft.latency){
                    Text("Normale").tag("normal");Text("Faible").tag("low");Text("Ultra-faible").tag("ultraLow")
                }
            }
            Toggle("Programmer l’événement · démarrage manuel",isOn:$yt.draft.scheduled)
            if yt.draft.scheduled {DatePicker("Début prévu",selection:$yt.draft.date)}
            Toggle("Enregistrer sur YouTube dès le début (désactivation soumise à autorisation)",isOn:$yt.draft.archive)
            Text("Chat, commentaires et restriction d’âge ne sont pas réglables ici.").foregroundStyle(.secondary)
            EncodeForm(options:$yt.draft.video,network:true)
        }
    }
    var templates:some View {
        VStack {
            HStack {
                TextField("Nom du modèle",text:$yt.draft.name)
                Button("Enregistrer le modèle") {
                    let d = yt.draft
                    yt.store.templates.removeAll{$0.id == d.id}
                    yt.store.templates.append(d)
                }
                Button("Nouveau"){yt.draft = YDraft();tab = 0}
            }
            List(yt.store.templates){d in
                HStack {
                    Text(d.name);Spacer()
                    Button("Modifier / charger"){yt.draft = d;tab = 0}
                    Button("Dupliquer"){var copy = d;copy.id = UUID();copy.name += " · copie";yt.store.templates.append(copy)}
                    Button(yt.store.preferred == d.id ? "★ Par défaut":"Par défaut"){yt.store.preferred = d.id}
                    Button("Supprimer"){yt.store.templates.removeAll{$0.id == d.id};if yt.store.preferred == d.id {yt.store.preferred = nil}}
                }
            }
        }.disabled(locked)
    }
    func event(_ e:YEvent)->some View {
        HStack {
            if let url = e.draft.photo,let image = NSImage(contentsOf:url){Image(nsImage:image).resizable().scaledToFit().frame(width:78)}
            VStack(alignment:.leading,spacing:5) {
                Text(e.draft.title).font(.headline)
                Text((yt.store.channels.first{$0.id == e.draft.channel}?.name ?? e.draft.channel)+" · "+e.visibility+" · "+e.state)
                Text("Création "+e.created.formatted())
                if let start = e.start {Text("Début "+start.formatted())
                    if let end = e.end {Text("Fin "+end.formatted()+" · \(Int(end.timeIntervalSince(start))) s")}
                }
                if !e.viewers.isEmpty {Text("Dernier relevé · "+e.viewers+" spectateurs")}
                Text(e.url.absoluteString).textSelection(.enabled)
                HStack {
                    Button("Copier le lien"){e.copyLink()}
                    Link("Ouvrir la vidéo",destination:e.url)
                    ShareLink(item:e.url){Text("Partager")}
                }.buttonStyle(.bordered)
                if e.draft.privacy == "private" {Text("Le lien privé ne donne aucun droit d’accès.").foregroundStyle(.secondary)}
            }
            Spacer()
            if let qr = e.qr {Image(nsImage:qr).resizable().interpolation(.none).frame(width:110,height:110).padding(6).background(.white)}
        }.padding(.vertical,6)
    }
}
