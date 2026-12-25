import MachariSuite
import SwiftUI

@MainActor func connectSuite(){
    let suite = Suite.shared
    suite.resources = {
        let media = ProductionHost.shared.sources.map{SuiteResource($0.id.uuidString,"Vidéo · "+Shelf.shared.name($0))}
        let graphics = Artwork.shared.titles.map{SuiteResource("title/"+$0.id.uuidString,"Habillage · "+$0.name)}
        let audio = AudioDesk.shared.tracks.map{SuiteResource("audio/"+$0.id,"Audio · "+$0.name)}
        let ptz = Booth.shared.ptz
        var presets = [SuiteResource]()
        for camera in ptz.cameras {
            for (n,name) in ptz.presetNames(camera).sorted(by:{$0.key<$1.key}) where (1...99).contains(n) {
                presets.append(SuiteResource("ptz/"+camera.id.uuidString+"/"+String(n),"PTZ · "+camera.name+" · "+name))
            }
        }
        let effects = TakeStyle.allCases.filter{$0 != .stinger || StudioBus.shared.fx.sting != nil}.map{SuiteResource("effect/"+$0.rawValue,"Transition · "+$0.rawValue)}
        let cues = [SuiteResource("confirm/program","Confirmer · passer le Preview à l’antenne"),SuiteResource("confirm/title","Confirmer · diffuser l’habillage préparé sur O1"),SuiteResource("confirm/text","Confirmer · diffuser le texte préparé"),SuiteResource("confirm/remove","Confirmer · retirer Live Text")]
        return media+graphics+audio+presets+effects+cues
    }
    suite.prepareResource = {id in
        let bus = StudioBus.shared
        if id.hasPrefix("effect/"),let style = TakeStyle(rawValue:String(id.dropFirst(7))),!bus.fading {
            guard style != .stinger || bus.fx.sting != nil else {return false}
            bus.fx.style = style;return true
        }
        if id.hasPrefix("ptz/"){
            let fields = id.split(separator:"/")
            let ptz = Booth.shared.ptz
            guard fields.count==3,let camera = ptz.cameras.first(where:{$0.id.uuidString==String(fields[1])}),
                  let n = Int(fields[2]),(1...99).contains(n),ptz.presetNames(camera)[n] != nil,
                  bus.live?.visible.contains(camera.id) != true,!bus.fading,
                  !Artwork.shared.onAir.contains(where:{$0?.source==camera.id}) else {return false}
            ptz.recall(n,camera:camera.id)
            return true
        }
        if id=="confirm/program",bus.preview != nil,!bus.fading {
            bus.begin(bus.fx);return true
        }
        if id=="confirm/title",let graphic = Artwork.shared.preview {
            Artwork.shared.show(0,graphic);return true
        }
        if let source = ProductionHost.shared.sources.first(where:{$0.id.uuidString==id}),!bus.fading {
            bus.preview = source;return true
        }
        let art = Artwork.shared
        if let title = art.titles.first(where:{"title/"+$0.id.uuidString==id}) {
            if art.preview?.id != title.id {art.previewToggle(title)}
            return true
        }
        return false
    }
    suite.diagnostics = {
        let host = ProductionHost.shared
        var rows:[String] = []
        rows.append("Réseau · "+(host.running ? host.url:"session fermée"))
        let count = host.users.filter{$0["online"] as? Bool == true}.count
        rows.append("Postes connectés · "+String(count))
        rows.append("ISO · "+(host.worker.str("status").isEmpty ? "à vérifier":host.worker.str("status")))
        rows.append("YouTube · "+YouTubeDesk.shared.phase)
        rows.append("Audio · "+(AudioDesk.shared.warning ?? "vérifier les vumètres et l’écoute"))
        rows.append("Caméras · vérifier les retours des "+String(Booth.shared.ptz.cameras.count)+" caméras")
        let folder = host.production.folder ?? FileManager.default.homeDirectoryForCurrentUser
        let stats = try? FileManager.default.attributesOfFileSystem(forPath:folder.path)
        if let free = stats?[.systemFreeSize] as? NSNumber {
            rows.append("Disque · "+ByteCountFormatter.string(fromByteCount:free.int64Value,countStyle:.file))
        }
        for clip in StudioBus.shared.clips where !FileManager.default.fileExists(atPath:clip.url.path){rows.append("Média manquant · "+clip.url.lastPathComponent)}
        return rows
    }
}
