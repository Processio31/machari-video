import SwiftUI
struct TransferButtons:View {
    @ObservedObject var model = Suite.shared
    var body:some View {
        HStack {
            Button("Exporter la suite…"){
                let p = NSSavePanel();p.nameFieldStringValue = "Machari.json"
                if p.runModal() == .OK,let url = p.url {
                    do {try model.archive().write(to:url,options:.atomic)} catch {model.message = error.localizedDescription}
                }
            }
            Button("Restaurer la suite…"){
                let p = NSOpenPanel();p.allowedContentTypes = [.json]
                if p.runModal() == .OK,let url = p.url {
                    let a = NSAlert()
                    a.messageText = "Remplacer les bibliothèques et les événements de la suite ?"
                    a.addButton(withTitle:"Restaurer");a.addButton(withTitle:"Annuler")
                    guard a.runModal() == .alertFirstButtonReturn else {return}
                    do {try model.restore(Data(contentsOf:url))} catch {model.message = error.localizedDescription}
                }
            }
        }
    }
}
