import SwiftUI
import PDFKit
import Vision
import UniformTypeIdentifiers

enum ScheduleTransfer {
    static func table(_ url:URL,rows:[[String]]? = nil)throws->[[String]] {
        let p = Process(),pipe = Pipe()
        p.executableURL = URL(fileURLWithPath:"/usr/bin/python3")
        p.arguments = ["-I",Corpus.assets.appendingPathComponent("sheet.py").path,url.path]
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {if rows != nil {try? FileManager.default.removeItem(at:temp)}}
        if let rows {try JSONEncoder().encode(rows).write(to:temp);p.arguments?.append(temp.path)}
        p.standardOutput = pipe
        try p.run()
        let raw = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus==0 else {throw CocoaError(.fileReadCorruptFile)}
        return rows == nil ? try JSONDecoder().decode([[String]].self,from:raw):[]
    }
    static func recognize(_ image:NSImage)throws->String {
        guard let cg = image.cgImage(forProposedRect:nil,context:nil,hints:nil) else {throw CocoaError(.fileReadCorruptFile)}
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.automaticallyDetectsLanguage = true
        req.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage:cg).perform([req])
        return (req.results ?? []).compactMap{$0.topCandidates(1).first?.string}.joined(separator:"\n")
    }
    static func read(_ url:URL)throws->[[String]] {
        let ext = url.pathExtension.lowercased()
        if ["xlsx","csv","tsv"].contains(ext){return try table(url)}
        var source = ""
        if let pdf = PDFDocument(url:url),ext=="pdf" {
            for i in 0..<min(100,pdf.pageCount) {
                guard let page = pdf.page(at:i) else {continue}
                if let text = page.string,!text.isEmpty {source += text+"\n"}
                else {source += try recognize(page.thumbnail(of:CGSize(width:1800,height:2400),for:.mediaBox))+"\n"}
            }
        } else if let img = NSImage(contentsOf:url) {source = try recognize(img)}
        return source.split(whereSeparator:{$0.isNewline}).map{line in
            var fields = line.split(maxSplits:2,whereSeparator:{$0.isWhitespace}).map(String.init)
            if fields.first?.contains(":") != true {return ["","",String(line)]}
            if fields.count==2 || Int(fields[1])==nil {fields.insert("",at:1)}
            return fields
        }
    }
    static func export(_ e:ShowEvent) {
        let p = NSSavePanel();p.nameFieldStringValue = "Rundown.xlsx"
        let menu = NSPopUpButton(frame:NSRect(x:0,y:0,width:230,height:26))
        menu.addItems(withTitles:["Technique","Public","Ressources","Rapport"]+departments)
        p.accessoryView = menu
        guard p.runModal() == .OK,let url = p.url else {return}
        let mode = menu.titleOfSelectedItem ?? "Technique"
        let times = e.schedule()
        let catalog = Suite.shared.catalog
        var rows = [["Heure","Durée (min)","Intitulé","Intervenant","Lieu"]]
        if mode != "Public" {rows[0] += ["État","Début réel","Fin réelle","Durée réelle","Consignes","Ressources"]}
        for (i,r) in e.rows.enumerated(){
            if mode=="Public" && r.state=="Annulée"{continue}
            var row = [hour(times[i]),String(r.minutes),r.title,r.speaker,r.zone]
            if mode != "Public" {
                let refs = catalog.filter{r.refs.contains($0.id)}.map(\.label).joined(separator:" | ")
                let instructions = departments.contains(mode) ? r.instructions[mode] ?? "":r.notes
                row += [r.state,hour(r.began),hour(r.finished),clockText(r.elapsed(Date())),instructions,refs]
            }
            rows.append(row)
        }
        do {
            if url.pathExtension.lowercased()=="pdf" {
                let view = NSTextView(frame:NSRect(x:0,y:0,width:1080,height:CGFloat(90+rows.count*60)))
                view.font = .systemFont(ofSize:13);view.textColor = .black;view.backgroundColor = .white
                view.string = e.name+"\n\n"+rows.map{$0.joined(separator:"   |   ")}.joined(separator:"\n\n")
                try view.dataWithPDF(inside:view.bounds).write(to:url)
            } else if ["xlsx","csv"].contains(url.pathExtension.lowercased()) {_ = try table(url,rows:rows)}
            else {Suite.shared.message = "Utiliser une extension .xlsx, .csv ou .pdf"}
        }catch {Suite.shared.message = error.localizedDescription}
    }
}
struct ScheduleImport:View {
    @State var rows = [[String]]()
    @State var columns = [0,1,2,3,4]
    @State var header = true
    @State var warning = ""
    @ObservedObject var m = Suite.shared
    @Environment(\.dismiss) var dismiss
    var body:some View {
        VStack {
            Button("Ouvrir Excel, CSV, PDF ou image…"){
                let p = NSOpenPanel()
                if p.runModal() == .OK,let url = p.url {
                    do {
                        rows = try ScheduleTransfer.read(url)
                        header = ["xlsx","csv","tsv"].contains(url.pathExtension.lowercased())
                        let n = max(5,rows.map(\.count).max() ?? 0)
                        rows = rows.map{$0+Array(repeating:"",count:n-$0.count)}
                        columns = [0,1,2,3,4]
                        warning = rows.isEmpty ? "Aucune ligne reconnue":"Vérifier les horaires et les durées en minutes."
                    }catch{warning = error.localizedDescription}
                }
            }
            if !rows.isEmpty {
                Toggle("Première ligne = en-têtes",isOn:$header)
                HStack{
                    ForEach(0..<5,id:\.self){c in
                        VStack {
                            Text(["Heure","Durée","Intitulé","Intervenant","Zone"][c])
                            Picker("",selection:$columns[c]){
                                ForEach(rows[0].indices,id:\.self){i in Text("\(i+1) "+rows[0][i]).tag(i)}
                            }.labelsHidden()
                        }
                    }
                }
                ScrollView {
                    LazyVStack{
                        ForEach(rows.indices,id:\.self){i in
                            if !header || i>0 {
                                HStack{
                                    ForEach(0..<5,id:\.self){c in TextField("",text:$rows[i][columns[c]])}
                                    Button("−"){rows.remove(at:i)}
                                }
                            }
                        }
                    }
                }
            }
            Text(warning).foregroundStyle(amber)
            HStack{
                Button("Annuler"){dismiss()}
                Button("Valider et ajouter"){commit()}.disabled(rows.count <= (header ? 1:0))
            }
        }.padding().frame(width:740,height:460)
    }
    func commit(){
        var additions = [SequenceItem]()
        var prior = m.event.rows.isEmpty ? Date.distantPast:m.event.schedule().last!
        for (i,r) in rows.enumerated() where !header || i>0 {
            let v = columns.map{r[$0].trimmingCharacters(in:.whitespacesAndNewlines)}
            var h = v[0].replacingOccurrences(of:"h",with:":").split(separator:":").compactMap{Int($0)}
            if let d = Double(v[0]),d.isFinite,d>=0,d<100000 {
                let n = Int(((d-floor(d))*1440).rounded());h = [n/60,n%60]
            }
            let length = Double(v[1]) ?? 0
            guard h.count>=2,(0..<24).contains(h[0]),(0..<60).contains(h[1]),length>0,length<=1440,!v[2].isEmpty,
                  let fixed = Calendar.current.date(bySettingHour:h[0],minute:h[1],second:0,of:m.event.start)
            else {warning = "Ligne \(i+1) · corriger heure, durée ou intitulé";return}
            guard fixed>=prior else {warning = "Ligne \(i+1) · chevauchement";return}
            var row = SequenceItem(title:v[2],speaker:v[3],zone:v[4])
            row.minutes = max(1,Int((length<1 ? length*1440:length).rounded()))
            row.fixed = fixed;prior = fixed.addingTimeInterval(Double(row.minutes)*60)
            additions.append(row)
        }
        m.event.rows += additions;dismiss()
    }
}
