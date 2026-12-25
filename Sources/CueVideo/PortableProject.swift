import MachariSuite
import SwiftUI

extension StudioProject {
    // All relative destinations are resolved under the chosen event directory.
    mutating func mapFiles(_ transform:(URL)throws->URL)throws {
        for i in media.indices {media[i].url = try transform(media[i].url)}
        music = try music.map(transform)
        transitions.mask = try transitions.mask.map(transform)
        transitions.sting = try transitions.sting.map(transform)
        for i in titles.indices {titles[i].file = try titles[i].file.map(transform)}
        for i in overlays.indices {
            if let file = overlays[i]?.file {overlays[i]?.file = try transform(file)}
        }
        for i in scenes.indices {
            for j in scenes[i].layers.indices {
                if let file = scenes[i].layers[j].file {scenes[i].layers[j].file = try transform(file)}
            }
        }
        if let raw = suite {suite = try Suite.mapBackgrounds(raw,transform)}
    }
    mutating func pack(at folder:URL)throws {
        try validate()
        var files = [String:String]()
        let assets = folder.appendingPathComponent("Médias")
        try FileManager.default.createDirectory(at:assets,withIntermediateDirectories:true)
        try mapFiles {url in
            guard url.isFileURL,files[url.path]==nil else {return url}
            let src = url.resolvingSymlinksInPath()
            guard try src.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile==true else {throw CocoaError(.fileReadUnsupportedScheme)}
            let name = UUID().uuidString+"-"+url.lastPathComponent
            try FileManager.default.copyItem(at:src,to:assets.appendingPathComponent(name))
            files[url.path] = name
            return url
        }
        portable = files
        try JSONEncoder().encode(self).write(to:folder.appendingPathComponent("Machari.json"),options:.withoutOverwriting)
    }
    mutating func resolve(in folder:URL)throws {
        guard let mapping = portable else {return}
        let base = folder.appendingPathComponent("Médias").resolvingSymlinksInPath()
        guard base.deletingLastPathComponent().standardizedFileURL.path==folder.resolvingSymlinksInPath().standardizedFileURL.path else {throw CocoaError(.fileReadNoPermission)}
        try mapFiles {url in
            guard url.isFileURL else {return url}
            guard let name = mapping[url.path],!name.contains("/"),!name.hasPrefix(".") else {throw CocoaError(.fileReadCorruptFile)}
            let file = base.appendingPathComponent(name).resolvingSymlinksInPath()
            guard file.deletingLastPathComponent().path==base.path,try file.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile==true else {throw CocoaError(.fileReadNoSuchFile)}
            return file
        }
        portable = nil
    }
}
extension ProjectStore {
    func exportFolder(){
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true;panel.canChooseFiles = false
        panel.prompt = "Copier le projet et les médias"
        guard panel.runModal() == .OK,let parent = panel.url else {return}
        let folder = parent.appendingPathComponent("Machari-"+productionStamp())
        do {
            var snapshot = StudioProject.snapshot()
            snapshot.suite = try Suite.shared.archive()
            let project = snapshot
            note = "Copie en cours…"
            DispatchQueue.global(qos:.utility).async {
                do {
                    var copy = project
                    try copy.pack(at:folder)
                    DispatchQueue.main.async {self.note = "";NSWorkspace.shared.activateFileViewerSelecting([folder])}
                } catch {DispatchQueue.main.async {self.note = error.localizedDescription}}
            }
        } catch {note = error.localizedDescription}
    }
}
