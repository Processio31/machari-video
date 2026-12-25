import SwiftUI

// Only send editable fields. File paths and source addresses stay on the Mac.
@MainActor final class OperatorGraphics {
    private let art = Artwork.shared
    private var cache = [UUID:(Graphic,String,YMap)]()
    private var rendered = Set<String>()
    private let styles = Graphic.styles.indices.map(Graphic.titleStyle)
    private let conflict = InputError("Modèle modifié sur un autre poste. Rechargez la version actuelle.")
    private var logos:[UUID:URL] {
        var items = [UUID:URL]()
        for clip in StudioBus.shared.clips where clip.image != nil {items[clip.id] = clip.url}
        for g in art.titles + art.slots.compactMap({$0}) where g.kind == .lower || g.kind == .text {
            if let file = g.file,file.isFileURL {items[g.id] = file}
        }
        return items
    }
    private var library:[Graphic] {
        var seen = Set<UUID>()
        return (art.titles + art.slots.compactMap{$0}).filter{seen.insert($0.id).inserted}
    }
    private func fields(_ g:Graphic)->YMap {
        var data:YMap = ["name":g.name,"text":g.title,"subtitle":g.subtitle,"duration":g.duration,
            "x":g.x,"y":g.y,"w":g.w,"h":g.h,"angle":g.angle,"opacity":g.opacity,"radius":g.radius,
            "accent":g.accent,"primary":g.primary,"backing":g.backing,"fill":g.fill,
            "font":g.font,"size":g.size,"bold":g.bold,"spacing":g.spacing,"align":g.align,
            "enter":g.enter.rawValue,"leave":g.leave.rawValue,"speed":g.speed,"wait":g.wait,
            "mode":g.mode.rawValue,"seconds":g.seconds,"kind":g.kind.rawValue]
        if g.file != nil && (g.kind == .lower || g.kind == .text) {data["logo"] = g.id.uuidString}
        return data
    }
    func reset(){rendered.removeAll()}
    func snapshot(_ state:inout YMap,send:([String:String])->Void) {
        let items = library
        var pictures = [String:String]()
        let ids = Set(items.map(\.id))
        cache = cache.filter{ids.contains($0.key)}
        let editable = Set(art.titles.map(\.id))
        state["titles"] = items.map { g -> YMap in
            if cache[g.id]?.0 != g {cache[g.id] = (g,UUID().uuidString,fields(g))}
            let (_,version,values) = cache[g.id]!
            if pictures.count<2 && !rendered.contains(version) {
                let view = ZStack {
                    LinearGradient(colors:[Color(studioHex:"#394A62"),Color(studioHex:"#182536")],startPoint:.topLeading,endPoint:.bottomTrailing)
                    StageSurface {GraphicView(g:g).offset(x:g.x*1920,y:g.y*1080)}
                }.frame(width:256,height:144).clipped().booth().environment(\.exportingProgram,true)
                if let cg = ImageRenderer(content:view).cgImage,
                   let bytes = NSBitmapImageRep(cgImage:cg).representation(using:.jpeg,properties:[.compressionFactor:0.72]) {
                    pictures[version] = bytes.base64EncodedString()
                    rendered.insert(version)
                }
            }
            var row = values
            row["id"] = g.id.uuidString
            row["version"] = version
            row["editable"] = editable.contains(g.id)
            row["favorite"] = art.favorites.contains(g.id)
            return row
        }
        rendered.formIntersection(cache.values.map{$0.1})
        if !pictures.isEmpty {send(pictures)}
        state["styles"] = styles.map(fields)
        state["motions"] = Entrance.allCases.map(\.rawValue)
        state["modes"] = TitleMode.allCases.map(\.rawValue)
        state["logos"] = logos.map {["id":$0.key.uuidString,"name":$0.value.lastPathComponent]}.sorted{$0["id"]!<$1["id"]!}
        state["checking"] = art.preview?.id.uuidString ?? ""
        state["checkedText"] = art.preview?.title ?? ""
    }
    func apply(_ d:YMap) throws {
        let op = d.str("op")
        let existing = library.first{$0.id.uuidString == d.str("id")}
        var g:Graphic
        if let n = d["style"] as? Int,styles.indices.contains(n),op=="newTitle" {
            g = Graphic.titleStyle(n)
        } else {
            guard let item = existing,let cached = cache[item.id],cached.0==item,cached.1==d.str("version") else {throw conflict}
            g = item
        }
        let index = art.titles.firstIndex{$0.id==g.id}
        if op=="favorite" {
            guard art.favorites.contains(g.id) != (d["on"] as? Bool) else {throw conflict}
            art.favorite(g.id);return
        }
        if op=="deleteTitle" {
            guard let index,!art.onAir.contains(where:{$0?.id==g.id}),!art.pending.values.contains(g.id) else {throw InputError("Retirez le modèle des canaux avant suppression.")}
            if art.preview?.id==g.id {art.preview = nil}
            for i in art.slots.indices where art.slots[i]?.id==g.id {art.slots[i] = nil}
            art.favorites.remove(g.id);art.titles.remove(at:index);return
        }
        let data = d.obj("draft")
        func number(_ k:String,_ old:Double,_ range:ClosedRange<Double>) -> Double {
            guard let n = data[k] as? Double,range.contains(n) else {return old}
            return n
        }
        func string(_ k:String,_ old:String,_ length:Int=220)->String {
            guard let v = data[k] as? String else {return old}
            return String(v.prefix(length))
        }
        func color(_ k:String,_ old:String)->String {
            let v = data.str(k)
            return v.range(of:"^#[0-9a-fA-F]{6}$",options:.regularExpression) == nil ? old : v
        }
        g.name = string("name",g.name,90)
        if g.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {throw InputError("Nom requis")}
        if g.kind == .lower || g.kind == .text {
            g.title = string("text",g.title,1500);g.subtitle = string("subtitle",g.subtitle,500)
            g.font = string("font",g.font,100);g.bold = data["bold"] as? Bool ?? g.bold
            g.size = number("size",g.size,8...260);g.spacing = number("spacing",g.spacing,-5...30)
            g.align = Int(number("align",Double(g.align),0...2))
            g.primary = color("primary",g.primary);g.backing = color("backing",g.backing)
            g.fill = number("fill",g.fill,0...1)
            g.mode = TitleMode(rawValue:data.str("mode")) ?? g.mode
            g.seconds = number("seconds",g.seconds,1...86400)
            if let logo = data["logo"] as? String {
                if logo.isEmpty {g.file = nil}
                else if let id = UUID(uuidString:logo),let url = logos[id] {g.file = url}
                else {throw InputError("Logo indisponible sur le Mac")}
            }
        }
        g.accent = color("accent",g.accent)
        g.duration = number("duration",g.duration,0...86400);g.wait = number("wait",g.wait,0...30)
        g.x = number("x",g.x,-2...2);g.y = number("y",g.y,-2...2)
        g.w = number("w",g.w,0.02...2);g.h = number("h",g.h,0.02...2)
        g.angle = number("angle",g.angle,-360...360);g.radius = number("radius",g.radius,0...540)
        g.opacity = number("opacity",g.opacity,0...1);g.speed = number("speed",g.speed,0...5)
        g.enter = Entrance(rawValue:data.str("enter")) ?? g.enter
        g.leave = Entrance(rawValue:data.str("leave")) ?? g.leave
        switch op {
        case "saveTitle":
            guard let index else {throw conflict}
            art.titles[index] = g
        case "newTitle","duplicateTitle":
            guard art.titles.count<512 else {throw InputError("Bibliothèque pleine")}
            if op=="duplicateTitle" {g = g.copy();g.name += " · copie"}
            art.titles.insert(g,at:0)
        case "pretitle":
            if d["hide"] as? Bool == true {
                guard art.preview?.id==g.id else {throw conflict}
                art.previewToggle(g)
            } else {
                if art.preview?.id==g.id {art.preview = nil}
                art.previewToggle(g)
            }
        case "title":
            guard let i = d["slot"] as? Int,art.slots.indices.contains(i),
                  d.str("before")==((art.pending[i] ?? art.onAir[i]?.id)?.uuidString ?? "") else {throw conflict}
            art.slots[i] = g;art.show(i,g)
        default:throw conflict
        }
    }
}
