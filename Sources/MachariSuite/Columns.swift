import SwiftUI
extension ShowEvent {
    static let baseColumns = ["Intervenant","Zone","Début réel","Fin réelle","Durée réelle","Écart","Notes"]
    var visibleFields:[String] {(Self.baseColumns+(columns ?? [])).filter{hidden?.contains($0) != true}}
}
extension SequenceItem {
    func field(_ key:String,planned:Date)->String {
        switch key {
        case "Intervenant":return speaker
        case "Zone":return zone
        case "Début réel":return hour(began)
        case "Fin réelle":return hour(finished)
        case "Durée réelle":return clockText(elapsed(Date()))
        case "Écart":return began.map{clockText($0.timeIntervalSince(planned))} ?? "—"
        case "Notes":return notes
        default:return custom?[key] ?? ""
        }
    }
}
struct ColumnSettings:View {
    @Binding var event:ShowEvent
    @Environment(\.dismiss) var dismiss
    @State var name = ""
    var body:some View {
        let all = ShowEvent.baseColumns+(event.columns ?? [])
        VStack(alignment:.leading){
            Text("Colonnes du tableau").bold()
            HStack{
                TextField("Nouvelle colonne",text:$name)
                Button("Ajouter"){event.columns = (event.columns ?? [])+[name];name = ""}.disabled(name.isEmpty || all.contains(name) || all.count>=20)
            }
            ScrollView {
                VStack(alignment:.leading){
                    ForEach(all,id:\.self){field in
                        Toggle(field,isOn:Binding(get:{event.hidden?.contains(field) != true},set:{visible in
                            var h = event.hidden ?? []
                            if visible {h.remove(field)} else {h.insert(field)}
                            event.hidden = h
                        }))
                    }
                    Divider()
                    Text("Couleurs d’état · RRGGBB").bold()
                    ForEach(["À préparer","En préparation","Prête","En attente","En cours","En pause","Terminée","Reportée","Annulée"],id:\.self){status in
                        HStack{
                            Text(status);Spacer()
                            TextField("Auto",text:Binding(get:{event.colors?[status] ?? ""},set:{v in
                                var c = event.colors ?? [:];c[status] = v.isEmpty ? nil:v;event.colors = c
                            })).frame(width:90)
                        }
                    }
                }
            }
            Stepper("Alerte à \(event.alertMinutes ?? 1) min",value:Binding(get:{event.alertMinutes ?? 1},set:{event.alertMinutes = $0}),in:1...30)
            Button("Fermer"){dismiss()}
        }.padding().frame(width:400,height:500)
    }
}
