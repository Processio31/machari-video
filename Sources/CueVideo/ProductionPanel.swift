import SwiftUI
import Foundation

private func localIPs() -> [String] {
    var head:UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&head)==0,let head else {return ["127.0.0.1"]}
    defer {freeifaddrs(head)}
    var ips = Set<String>()
    for p in sequence(first:head,next:{$0.pointee.ifa_next}) {
        guard let a = p.pointee.ifa_addr,Int32(a.pointee.sa_family)==AF_INET else {continue}
        var name = [CChar](repeating:0,count:Int(NI_MAXHOST))
        if getnameinfo(a,socklen_t(a.pointee.sa_len),&name,socklen_t(name.count),nil,0,NI_NUMERICHOST)==0 {
            let ip = String(cString:name)
            let parts = ip.split(separator:".").compactMap{Int($0)}
            if ip.hasPrefix("10.") || ip.hasPrefix("192.168.") || (parts.count==4 && parts[0]==172 && (16...31).contains(parts[1])) {ips.insert(ip)}
        }
    }
    return ips.sorted()+["127.0.0.1"]
}

struct ProductionPanel:View {
    @ObservedObject var audio = AudioDesk.shared
    @ObservedObject var relay = Broadcast.shared.relay
    @ObservedObject var host = ProductionHost.shared
    @Environment(\.openWindow) var open
    @State private var ip = localIPs().first ?? "127.0.0.1"
    @State private var roles = Set(["Observateur"])
    @State private var profile = ""
    @State private var selected = ""
    @State private var domain = "video"
    @State private var confirm = false
    private var names:[String] {ProductionHost.standard + host.production.profiles.keys.sorted()}
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text("MACHARI   /   PRODUCTIONS").font(.headline).tracking(1)
                Spacer()
                Text(host.running ? "●  Collaboration":"Autonome").foregroundStyle(host.running ? Color.green:.secondary)
                if host.running {Button("Fermer la session"){confirm = true}}
                else {Button("Ouvrir sur le réseau"){host.start(ip,open:open)}.buttonStyle(.borderedProminent).disabled(host.production.folder == nil)}
            }
            if !host.message.isEmpty { Text(host.message).foregroundStyle(.orange) }
            TabView {
                setup.padding().tabItem {Text("Production")}
                ScrollView {access.padding()}.tabItem {Text("Opérateurs")}
                ScrollView {report.padding()}.tabItem {Text("Technique")}
            }
        }.padding(20).preferredColorScheme(.dark)
        .confirmationDialog("Fermer la session et les pistes WAV ? Le direct et l’enregistrement Program continuent. Arrêter séparément les ISO.",isPresented:$confirm,titleVisibility:.visible) {
            Button("Fermer la session",role:.destructive){host.stop()}
        }
    }
    private var setup:some View {
        let p = $host.productions[host.index]
        return VStack(alignment:.leading,spacing:12) {
            Group {
                HStack {
                    Picker("Production",selection:$host.index) {
                        ForEach(host.productions.indices,id:\.self) { i in Text(host.productions[i].name).tag(i) }
                    }
                    Button("Nouvelle"){host.productions.append(Production());host.index = host.productions.count-1;roles = ["Observateur"]}
                }
                TextField("Nom de l’événement",text:p.name)
                TextField("Lieu",text:p.place)
                DatePicker("Date",selection:p.date)
                Picker("Interface réseau",selection:$ip) {
                    ForEach(localIPs(),id:\.self){Text($0=="127.0.0.1" ? "Cet ordinateur uniquement":$0).tag($0)}
                }
                HStack {
                    Button("Choisir le stockage…") {
                        let dialog = NSOpenPanel();dialog.canChooseDirectories = true;dialog.canChooseFiles = false
                        if dialog.runModal() == .OK,let url = dialog.url {
                            p.folder.wrappedValue = url.appendingPathComponent(safeName(host.production.name)+"-"+productionStamp())
                        }
                    }
                    Text(host.production.folder?.path ?? "Un dossier distinct sera créé.").lineLimit(2)
                }
                HStack {
                    Button("Restaurer la régie enregistrée") {
                        do { if let url = host.production.folder {try ProjectStore.shared.restore(url.appendingPathComponent("studio.json"),includeCameras:true);host.message = "Configuration restaurée"} }
                        catch {host.message = "Restauration impossible. Vérifier les médias et mettre Program au noir."}
                    }.disabled(host.production.folder == nil || Broadcast.shared.record.active || Broadcast.shared.stream.active)
                    Button("Importer un projet…"){ProjectStore.shared.choose(importing:true)}
                }
            }.disabled(host.running)
            Button("Sauvegarder la configuration") {
                do {try host.save();host.message = "Configuration sauvegardée"}catch {host.message = error.localizedDescription}
            }
            Text("Le Mac conserve les sources et les identifiants. Restaurer la régie avant d’ouvrir une production existante.").font(.caption)
            Spacer()
        }
    }
    private var access:some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Droits de l’invitation ou du poste sélectionné").font(.headline)
            LazyVGrid(columns:[GridItem(.adaptive(minimum:150),alignment:.leading)],alignment:.leading) {
                ForEach(names,id:\.self) { name in
                    Toggle(name,isOn:Binding(get:{roles.contains(name)},set:{if $0 {roles.insert(name)} else {roles.remove(name)}}))
                }
            }
            if !host.running {
                HStack {
                    TextField("Profil personnalisé",text:$profile)
                    Button("Créer à partir des rôles cochés") {
                        host.productions[host.index].profiles[profile] = Array(roles);profile = ""
                    }.disabled(profile.isEmpty || roles.isEmpty || names.contains(profile) || !roles.isSubset(of:Set(ProductionHost.standard)))
                }
            } else if let url = URL(string:host.url),!host.url.isEmpty {
                HStack {
                    VStack(alignment:.leading) {
                        Text(host.url).font(.title2).textSelection(.enabled)
                        Button("Inviter · 5 minutes"){host.admin("invite",roles:Array(roles))}.disabled(roles.isEmpty)
                        TimelineView(.periodic(from:Date(),by:1)) { context in
                            if context.date<host.until && !host.code.isEmpty {
                                Text(host.code).font(.title.monospaced()).textSelection(.enabled)
                                Text(host.until,style:.timer)
                                Button("Copier le lien privé") {
                                    NSPasteboard.general.clearContents();NSPasteboard.general.setString(host.url+"/#"+host.code,forType:.string)
                                }
                            }
                        }
                    }
                    Spacer()
                    if let image = makeQR(url) {Image(nsImage:image).resizable().interpolation(.none).frame(width:132,height:132).padding(10).background(.white)}
                }
                Text("QR de connexion · transmettre le code séparément. Vérifier l’empreinte SHA-256 du certificat sur chaque poste.")
                Text(host.fingerprint).font(.caption.monospaced()).textSelection(.enabled)
                Button("Afficher le certificat public"){NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:host.certificate)])}
                Divider()
                ForEach(host.users.indices,id:\.self) {i in
                    let u = host.users[i]
                    Button {
                        selected = u.str("id");roles = Set(u["roles"] as? [String] ?? [])
                    } label:{
                        HStack {
                            Text(u["online"] as? Bool == true ? "●":"○")
                            Text(u.str("name")+" · "+u.str("ip"))
                            Spacer();Text((u["roles"] as? [String] ?? []).joined(separator:", "))
                            Text("\(u["ms"] as? Int ?? 0) ms")
                        }
                    }.tint(selected == u.str("id") ? .teal:.secondary)
                }
                HStack {
                    Button("Appliquer les rôles"){host.admin("assign",id:selected,roles:Array(roles))}.disabled(roles.isEmpty || selected.isEmpty)
                    Button("Déconnecter"){host.admin("kick",id:selected);selected = ""}.disabled(selected.isEmpty)
                    Picker("Verrou",selection:$domain) {
                        ForEach(["video","ptz","audio","graphics","youtube","record"],id:\.self){Text($0).tag($0)}
                    }
                    Button("Réserver"){host.admin("lock",id:selected,key:domain)}.disabled(selected.isEmpty)
                    Button("Libérer"){host.admin("lock",key:domain)}
                }
            }
        }.onChange(of:host.index) {_,_ in roles = ["Observateur"]}
    }
    private var report:some View {
        VStack(alignment:.leading,spacing:12) {
            Text(host.stats).monospacedDigit()
            Stepper("Moniteurs distants · 384 × 216 · cible \(host.fps) i/s",value:$host.fps,in:1...5)
            HStack {
                Picker("WAV 48 kHz",selection:$host.mode) {
                    Text("Brut").tag("raw");Text("Après traitement").tag("post");Text("Les deux").tag("both")
                }.disabled(host.wav)
                Picker("Bits",selection:$host.bits){Text("16").tag(16);Text("24").tag(24)}.disabled(host.wav)
                Button(host.wav ? "Arrêter WAV":"Enregistrer WAV") {
                    do {try host.audioRecord(!host.wav)} catch {host.message = error.localizedDescription}
                }.disabled(!host.running)
            }
            DisclosureGroup("Pistes WAV") {
                ForEach(audio.tracks) { track in
                    Toggle(track.name,isOn:Binding(get:{!host.excluded.contains(track.id)},set:{
                        if $0 {host.excluded.remove(track.id)} else {host.excluded.insert(track.id)}
                    })).disabled(host.wav)
                }
            }
            if !host.worker.isEmpty {
                Text("ISO · "+host.worker.str("status"))
                if host.worker["program"] as? Bool == true || relay.active {
                    Text("Envoi Program + Master par RTMP non chiffré sur le port 19350. Réseau privé de confiance uniquement. Profil de l’enregistrement local.").foregroundStyle(.orange)
                    HStack {
                        Button(relay.active ? "Arrêter le relais":"Envoyer au poste ISO"){host.toggleRelay()}
                        Text(relay.message+" "+relay.stats)
                    }
                }
            }
            Button("Tester le stockage et l’encodeur Program") {
                do {
                    try host.save()
                    try ProgramEncoder.check(Broadcast.shared.config.recording,network:false)
                    host.message = "Écriture du projet et encodeur vérifiés"
                } catch {host.message = error.localizedDescription}
            }.disabled(Broadcast.shared.record.active || Broadcast.shared.stream.active)
            ForEach(host.recent.indices,id:\.self) { i in
                let item = host.recent[i]
                Text(item.str("time")+"  "+item.str("who")+"  "+item.str("text"))
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}
