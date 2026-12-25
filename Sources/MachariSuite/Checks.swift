#if DEBUG
import SwiftUI
@MainActor public func suiteChecks(){
    var stored = ""
    let picker = Binding<String>(get:{stored},set:{stored = $0}).themeColor
    for value in ["FFFFFF","000000","E9C679","075C47","071827"] {
        picker.wrappedValue = Color(suite:value)
        precondition(stored == value)
    }
    print("OK nuancier Live Text et conservation des couleurs")
    let corpus = Corpus.shared
    precondition(corpus.chapters.count==114 && corpus.chapters.flatMap(\.lines).count==6236)
    precondition(corpus.fontReady,"Police indisponible")
    var sample = Entry(kind:.text,content:"Été\n\nعَرَبِيّ")
    let editor = UnderlineEditor(entry:Binding(get:{sample},set:{sample = $0}),selection:PhraseSelection())
    let delegate = editor.makeCoordinator()
    let view = PhraseView(frame:NSRect(x:0,y:0,width:400,height:120))
    view.string = sample.content
    view.delegate = delegate
    for part in ["É","عَرَبِيّ"] {
        let span = (view.string as NSString).range(of:part)
        view.setSelectedRange(span)
        view.underline(nil)
        precondition(sample.underlines == [span])
        view.toggle(.boldFontMask)
        view.toggle(.italicFontMask)
        view.paint(Color(suite:"E9C679"))
        precondition(sample.emphasis == [PhraseStyle(range:span,bold:true,italic:true,color:"E9C679")])
        let copy = try! JSONDecoder().decode(Entry.self,from:JSONEncoder().encode(sample))
        precondition(copy.underlines == [span] && copy.emphasis == sample.emphasis)
        let index = part == "É" ? 0:1
        let image = ImageRenderer(content:copy.formattedLine(index,text:copy.lines[index]).font(.system(size:36)).padding()).nsImage
        precondition(image != nil)
        view.underline(nil)
        view.toggle(.boldFontMask)
        precondition(sample.emphasis?.first?.italic == true)
        view.toggle(.italicFontMask)
        view.paint(nil)
        precondition(sample.underlines == nil && sample.emphasis == nil)
    }
    print("OK gras, italique, couleur, soulignement, sauvegarde, rendu et retrait")
    let m = Suite.shared
    precondition(m.press("↓") && m.cue.index == 2 && m.live == nil)
    precondition(m.press("Fin") && m.cue.index == 7)
    precondition(m.press("Début") && m.cue.index == 1)
    m.send()
    m.follow = true
    precondition(m.press("→") && m.live?.cue.index == 2)
    m.data.keys = ["a","b"]
    precondition(m.press("a") && m.live?.cue.index == 1)
    m.follow = false
    m.data.keys = ["←","→"]
    let onAir = m.live?.id
    TextSettingsWindow.shared.show()
    m.data.outputs["Program"]?.mode = "Partagé"
    precondition(m.live?.id == onAir && m.live?.outputs["Program"]?.mode != "Partagé")
    m.data.outputs["Program"]?.mode = "Bandeau"
    print("OK raccourcis, suivi direct, fenêtre et isolation des réglages")
    m.cue.count = 3
    m.send()
    let saved = m.live!.id
    m.navigate(1)
    precondition(m.cue.index==4 && m.live?.cue.index==1 && m.live?.id==saved)
    m.navigate(1);m.navigate(1)
    precondition(m.cue.index==7 && m.cue.shown.count==1 && m.cue.entry.chapter==1)
    m.cue.grouped = false;m.navigate(-1)
    precondition(m.cue.index==6)
    let song = Entry(kind:.song,title:"Test",content:"Été\nعَرَبِيّ\n\nLigne 3")
    precondition(song.blocks.count==2 && song.lines.count==3)
    m.store(song)
    m.cue.verse = true;m.navigate(1)
    precondition(m.cue.index==3)
    let raw = try! m.archive()
    try! m.restore(raw)
    precondition(m.data.entries.first?.content==song.content && m.live?.id==saved)
    for route in ["Salle","Program","Web"] {
        let v = TextOutput(route).composite(Date().addingTimeInterval(6)).frame(width:1280,height:720)
        let cg = ImageRenderer(content:v).cgImage!
        let rep = NSBitmapImageRep(cgImage:cg)
        let png = rep.representation(using:.png,properties:[:])!
        precondition(png.count>9000)
        if route=="Web" {precondition(rep.colorAt(x:0,y:0)!.alphaComponent==0)}
        if let folder = ProcessInfo.processInfo.environment["MACHARI_CHECK_DIR"] {try! png.write(to:URL(fileURLWithPath:folder).appendingPathComponent(route+".png"))}
    }
    print("OK navigation, suivi, export, instantanés de salle, bandeau et transparence")
    let server = WebLayer.shared
    server.start()
    let deadline = Date().addingTimeInterval(4)
    while server.link.isEmpty && Date()<deadline {RunLoop.main.run(until:Date().addingTimeInterval(0.02))}
    precondition(server.link.hasPrefix("http://127.0.0.1:"))
    for suffix in ["","/layer?check"] {
        let done = DispatchSemaphore(value:0)
        URLSession.shared.dataTask(with:URL(string:server.link+suffix)!){bytes,response,_ in
            precondition((response as? HTTPURLResponse)?.statusCode==200 && (bytes?.count ?? 0)>200)
            done.signal()
        }.resume()
        while done.wait(timeout:.now()) != .success {
            precondition(Date()<deadline)
            RunLoop.main.run(until:Date().addingTimeInterval(0.01))
        }
    }
    server.stop()
    print("OK source navigateur · HTTP et PNG")
    m.choose(Entry(chapter:2,start:282,end:282))
    m.send()
    let long = TextOutput("Salle").composite(Date().addingTimeInterval(6)).frame(width:1280,height:720)
    let bitmap = NSBitmapImageRep(cgImage:ImageRenderer(content:long).cgImage!)
    if let folder = ProcessInfo.processInfo.environment["MACHARI_CHECK_DIR"] {try! bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:folder).appendingPathComponent("Long.png"))}
    let table = [["Heure","Durée","Intitulé"],["21:15","10","Début · عَرَبِيّ"]]
    for ext in ["xlsx","csv"] {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+"."+ext)
        _ = try! ScheduleTransfer.table(url,rows:table)
        let result = try! ScheduleTransfer.read(url)
        precondition(table==result)
        try? FileManager.default.removeItem(at:url)
    }
    let a = SequenceItem(title:"Ouverture"), b = SequenceItem(title:"Récitation")
    m.event.rows = [a,b]
    let t = Date()
    m.selected = b.id
    precondition(m.event.active == nil && !m.action("Démarrer",id:a.id))
    precondition(m.action("Démarrer",id:a.id,override:true,now:t))
    precondition(m.event.next?.id==b.id && !m.action("Démarrer",id:b.id,override:true))
    precondition(m.action("Pause",id:a.id,now:t.addingTimeInterval(10)))
    precondition(m.action("Reprendre",id:a.id,now:t.addingTimeInterval(40)))
    precondition(m.action("Terminer",id:a.id,now:t.addingTimeInterval(50)))
    precondition(m.event.rows[0].elapsed(t)==20)
    m.event.rows[1].refs.insert("b")
    m.filter = "Sélection";m.data.permanent.insert("global")
    precondition(m.accepts("b") && m.accepts("global") && !m.accepts("c"))
    print("OK XLSX / CSV, sélection, validation, pause, reprise, durée et filtrage")
    m.data.fallback = "Masquer";m.remoteOwner = "text"
    m.disconnected(["text"]);precondition(!m.hidden)
    m.disconnected([]);precondition(m.hidden)
    m.send()
    let screens = NSScreen.screens
    if !screens.isEmpty {
        let w = NSWindow(contentRect:NSRect(x:10,y:15,width:1040,height:680),styleMask:[.titled,.resizable],backing:.buffered,defer:false)
        w.isReleasedWhenClosed = false
        for (name,view) in [("LiveText",AnyView(LiveTextPanel())),("Rundown",AnyView(RundownPanel()))] {
            let root = NSHostingView(rootView:view.preferredColorScheme(.dark))
            root.sizingOptions = []
            w.contentView = root;w.orderFront(nil)
            RunLoop.main.run(until:Date().addingTimeInterval(0.25))
            root.layoutSubtreeIfNeeded()
            if let folder = ProcessInfo.processInfo.environment["MACHARI_CHECK_DIR"],let bitmap = root.bitmapImageRepForCachingDisplay(in:root.bounds){
                root.cacheDisplay(in:root.bounds,to:bitmap)
                try! bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:folder).appendingPathComponent(name+".png"))
            }
        }
        w.close()
    }
    print("OK Tanzil · texte intégral, ordre, empreintes et police")
}
#endif
